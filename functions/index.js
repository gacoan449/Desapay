"use strict";

const crypto = require("crypto");

const {
  onRequest,
  onCall,
  HttpsError,
} = require("firebase-functions/v2/https");

const {
  defineSecret,
} = require("firebase-functions/params");

const logger = require("firebase-functions/logger");
const {onSchedule} = require("firebase-functions/v2/scheduler");
const admin = require("firebase-admin");

admin.initializeApp();

const db = admin.firestore();

/*
|--------------------------------------------------------------------------
| SECRET
|--------------------------------------------------------------------------
*/

const TRIPAY_PRIVATE_KEY =
  defineSecret("TRIPAY_PRIVATE_KEY");

const DIGIFLAZZ_USERNAME =
  defineSecret("DIGIFLAZZ_USERNAME");

const DIGIFLAZZ_API_KEY =
  defineSecret("DIGIFLAZZ_API_KEY");

const EDPOIN_API_KEY =
  defineSecret("EDPOIN_API_KEY");

const EDPOIN_USERNAME =
  defineSecret("EDPOIN_USERNAME");

/*
|--------------------------------------------------------------------------
| KONSTANTA
|--------------------------------------------------------------------------
*/

const REGION = "asia-southeast2";

const DIGIFLAZZ_BASE_URL =
  "https://api.digiflazz.com/v1";

const EDPOIN_BASE_URL =
  "https://api.edpoin.com";

const BALANCE_FIELD = "balance";

const ALLOWED_STATUS = new Set([
  "PAID",
  "UNPAID",
  "EXPIRED",
  "FAILED",
]);

const ALLOWED_TRIPAY_EVENTS = new Set([
  "payment_status",
]);

const MAX_ADMIN_ADJUSTMENT =
  100000000;

const MAX_REQUEST_ID_LENGTH = 100;

/*
|--------------------------------------------------------------------------
| HELPER
|--------------------------------------------------------------------------
*/

function sendJson(
  res,
  statusCode,
  data
) {
  return res
    .status(statusCode)
    .json(data);
}

function isAccountDisabled(userData) {
  const data = userData || {};
  const status = String(data.status || data.accountStatus || "")
    .trim()
    .toLowerCase();
  return data.disabled === true ||
    data.isDisabled === true ||
    data.isBlocked === true ||
    data.isActive === false ||
    ["disabled", "inactive", "blocked", "banned", "suspended", "nonaktif",
      "non-aktif", "non aktif", "tidak aktif", "dinonaktifkan", "diblokir"].includes(status);
}

function toSafeInteger(value) {
  const number = Number(value);

  if (
    !Number.isSafeInteger(number)
  ) {
    return null;
  }

  return number;
}

function md5(value) {
  return crypto
    .createHash("md5")
    .update(value, "utf8")
    .digest("hex");
}

function generateRefId(uid) {
  const random =
    crypto
      .randomBytes(6)
      .toString("hex");

  return `dp-${Date.now()}-${uid.slice(
    0,
    8
  )}-${random}`;
}

function isValidRequestId(value) {
  if (
    typeof value !== "string"
  ) {
    return false;
  }

  const requestId =
    value.trim();

  if (!requestId) {
    return true;
  }

  if (
    requestId.length >
    MAX_REQUEST_ID_LENGTH
  ) {
    return false;
  }

  return /^[A-Za-z0-9_-]+$/.test(
    requestId
  );
}

function normalizeString(value) {
  return typeof value === "string"
    ? value.trim()
    : "";
}

function generateSignature(
  rawBody,
  privateKey
) {
  return crypto
    .createHmac(
      "sha256",
      privateKey
    )
    .update(rawBody, "utf8")
    .digest("hex");
}

function verifySignature(
  rawBody,
  receivedSignature,
  privateKey
) {
  if (
    !rawBody ||
    !receivedSignature ||
    !privateKey
  ) {
    return false;
  }

  try {
    const expected =
      generateSignature(
        rawBody,
        privateKey
      );

    const expectedBuffer =
      Buffer.from(
        expected,
        "hex"
      );

    const normalizedSignature =
      receivedSignature
        .trim()
        .toLowerCase();

    if (
      !/^[0-9a-f]+$/.test(
        normalizedSignature
      )
    ) {
      return false;
    }

    if (
      normalizedSignature.length !==
      64
    ) {
      return false;
    }

    const receivedBuffer =
      Buffer.from(
        normalizedSignature,
        "hex"
      );

    if (
      expectedBuffer.length !==
      receivedBuffer.length
    ) {
      return false;
    }

    return crypto.timingSafeEqual(
      expectedBuffer,
      receivedBuffer
    );
  } catch (_) {
    return false;
  }
}

/*
|--------------------------------------------------------------------------
| DIGIFLAZZ HELPER
|--------------------------------------------------------------------------
*/

async function digiflazzRequest(
  endpoint,
  body
) {
  const response =
    await fetch(
      `${DIGIFLAZZ_BASE_URL}/${endpoint}`,
      {
        method: "POST",

        headers: {
          "Content-Type":
            "application/json",
        },

        body: JSON.stringify(body),
      }
    );

  const text =
    await response.text();

  let data;

  try {
    data =
      JSON.parse(text);
  } catch (_) {
    throw new Error(
      "Response Digiflazz bukan JSON."
    );
  }

  if (!response.ok) {
    throw new Error(
      `HTTP Digiflazz ${response.status}`
    );
  }

  return data;
}

function digiflazzCredentials() {
  const username =
    DIGIFLAZZ_USERNAME.value();

  const apiKey =
    DIGIFLAZZ_API_KEY.value();

  if (
    !username ||
    !apiKey
  ) {
    throw new Error(
      "Credential Digiflazz belum dikonfigurasi."
    );
  }

  return {
    username,
    apiKey,
  };
}

/*
|--------------------------------------------------------------------------
| EDPOIN HELPER
|--------------------------------------------------------------------------
*/

function edpoinCredentials() {
  const username =
    EDPOIN_USERNAME.value();

  const apiKey =
    EDPOIN_API_KEY.value();

  if (
    !username ||
    !apiKey
  ) {
    throw new Error(
      "Credential EDPOIN belum dikonfigurasi."
    );
  }

  return {
    username,
    apiKey,
  };
}

async function edpoinRequest(
  endpoint,
  body
) {
  const response =
    await fetch(
      `${EDPOIN_BASE_URL}/${endpoint}`,
      {
        method: "POST",

        headers: {
          "Content-Type":
            "application/json",
        },

        body: JSON.stringify(body),
      }
    );

  const text =
    await response.text();

  let data;

  try {
    data =
      JSON.parse(text);
  } catch (_) {
    throw new Error(
      "Response EDPOIN bukan JSON."
    );
  }

  if (!response.ok) {
    throw new Error(
      `HTTP EDPOIN ${response.status}`
    );
  }

  return data;
}

/*
|--------------------------------------------------------------------------
| ADMIN CHECK
|--------------------------------------------------------------------------
*/

async function checkAdmin(
  uid,
  allowedRoles = ["super_admin", "finance", "cs", "marketing", "ops"],
  token = null
) {
  if (!uid || !token) return false;

  try {
    const authUser = await admin.auth().getUser(uid);
    const role = authUser.customClaims && authUser.customClaims.adminRole;
    if (typeof role !== "string" || !allowedRoles.includes(role)) return false;
    if (token.adminRole !== role) return false;
    const firebaseClaims = token.firebase || {};
    if (firebaseClaims.sign_in_second_factor !== "totp") return false;
    return true;
  } catch (error) {
    logger.warn("Admin custom claim verification failed", {uid, code: error.code || "unknown"});
    return false;
  }
}

/*
|--------------------------------------------------------------------------
| PRODUCT PRICE TRUST
|--------------------------------------------------------------------------
*/

async function getTrustedProductPrice(
  buyerSkuCode
) {
  const sku =
    String(
      buyerSkuCode || ""
    ).trim();

  if (!sku) {
    throw new HttpsError(
      "invalid-argument",
      "SKU produk wajib diisi."
    );
  }

  if (sku.length > 100) {
    throw new HttpsError(
      "invalid-argument",
      "SKU produk terlalu panjang."
    );
  }

  const productSnap =
    await db
      .collection("products")
      .doc(sku)
      .get();

  if (!productSnap.exists) {
    throw new HttpsError(
      "not-found",
      "Produk tidak ditemukan."
    );
  }

  const product =
    productSnap.data() || {};

  if (
    product.active !== true
  ) {
    throw new HttpsError(
      "failed-precondition",
      "Produk sedang tidak tersedia."
    );
  }

  if (
    product.isTest === true
  ) {
    throw new HttpsError(
      "failed-precondition",
      "Produk test tidak dapat digunakan."
    );
  }

  let price =
    toSafeInteger(
      product.sellingPrice ??
        product.selling_price ??
        product.hargaJual ??
        product.harga_jual
    );

  if (
    price === null ||
    price <= 0
  ) {
    const cost =
      toSafeInteger(
        product.cost
      ) ?? 0;

    const margin =
      toSafeInteger(
        product.margin
      ) ?? 0;

    price =
      cost + margin;
  }

  if (
    price === null ||
    price <= 0 ||
    !Number.isSafeInteger(
      price
    )
  ) {
    throw new HttpsError(
      "failed-precondition",
      "Harga produk tidak valid."
    );
  }

  return {
    price,
    product,
  };
}

async function writeLegacyDigiflazzHistory({
  refId, uid, buyerSkuCode, productName, category, customerNo, amount, status, providerData = {},
}) {
  const historyRef = db.collection("transactions").doc(refId);
  const existing = await historyRef.get();
  const payload = {
    transactionId: refId,
    requestId: refId,
    uid,
    sku: buyerSkuCode,
    buyer_sku_code: buyerSkuCode,
    productName: productName || buyerSkuCode,
    category: category || null,
    customerNo,
    amount: toSafeInteger(amount) ?? 0,
    sellingPrice: toSafeInteger(amount) ?? 0,
    status,
    providerStatus: providerData.status || null,
    providerRc: providerData.rc || null,
    message: providerData.message || null,
    sn: providerData.sn || null,
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  };
  if (!existing.exists) payload.createdAt = admin.firestore.FieldValue.serverTimestamp();
  await historyRef.set(payload, {merge: true});
}

/*
|--------------------------------------------------------------------------
| SALDO - DEBIT TRANSAKSI DIGIFLAZZ
|--------------------------------------------------------------------------
*/

async function debitUserBalanceForDigiflazz({
  transactionRef,
  uid,
  amount,
  buyerSkuCode,
  customerNo,
}) {
  const userRef =
    db
      .collection("users")
      .doc(uid);

  const ledgerRef =
    db
      .collection("balance_ledger")
      .doc();

  const mutasiRef =
    db
      .collection("mutasi_saldo")
      .doc();

  return db.runTransaction(
    async (transaction) => {
      const transactionSnap =
        await transaction.get(
          transactionRef
        );

      if (
        !transactionSnap.exists
      ) {
        throw new Error(
          "TRANSACTION_NOT_FOUND"
        );
      }

      const transactionData =
        transactionSnap.data() ||
        {};

      if (
        transactionData.balanceDebited ===
        true
      ) {
        return {
          alreadyDebited: true,

          saldoAkhir:
            toSafeInteger(
              transactionData.saldoAkhir
            ) ?? 0,
        };
      }

      const userSnap =
        await transaction.get(
          userRef
        );

      if (!userSnap.exists) {
        throw new Error(
          "USER_NOT_FOUND"
        );
      }

      const userData =
        userSnap.data() || {};

      if (isAccountDisabled(userData)) {
        throw new Error("ACCOUNT_DISABLED");
      }

      const saldoSebelumnya =
        toSafeInteger(
          userData[BALANCE_FIELD]
        );

      if (
        saldoSebelumnya === null ||
        saldoSebelumnya < 0
      ) {
        throw new Error(
          "INVALID_BALANCE"
        );
      }

      if (
        !Number.isSafeInteger(
          amount
        ) ||
        amount <= 0
      ) {
        throw new Error(
          "INVALID_DEBIT_AMOUNT"
        );
      }

      if (
        saldoSebelumnya < amount
      ) {
        throw new Error(
          "INSUFFICIENT_BALANCE"
        );
      }

      const saldoBaru =
        saldoSebelumnya -
        amount;

      if (
        !Number.isSafeInteger(
          saldoBaru
        ) ||
        saldoBaru < 0
      ) {
        throw new Error(
          "BALANCE_OVERFLOW"
        );
      }

      transaction.update(
        userRef,
        {
          [BALANCE_FIELD]:
            saldoBaru,

          updatedAt:
            admin.firestore
              .FieldValue
              .serverTimestamp(),
        }
      );

      transaction.set(
        ledgerRef,
        {
          uid,

          type:
            "DEBIT",

          amount,

          before:
            saldoSebelumnya,

          after:
            saldoBaru,

          reason:
            `Pembelian ${buyerSkuCode} ke ${customerNo}`,

          source:
            "DIGIFLAZZ",

          transactionId:
            transactionRef.id,

          createdAt:
            admin.firestore
              .FieldValue
              .serverTimestamp(),
        }
      );

      transaction.set(
        mutasiRef,
        {
          uid,

          tipe:
            "KELUAR",

          nominal:
            amount,

          saldoAwal:
            saldoSebelumnya,

          saldoAkhir:
            saldoBaru,

          keterangan:
            `Pembelian ${buyerSkuCode} ke ${customerNo}`,

          sumber:
            "DIGIFLAZZ",

          transactionId:
            transactionRef.id,

          waktu:
            admin.firestore
              .FieldValue
              .serverTimestamp(),
        }
      );

      transaction.update(
        transactionRef,
        {
          balanceDebited:
            true,

          balanceRefunded:
            false,

          amount,

          saldoAwal:
            saldoSebelumnya,

          saldoAkhir:
            saldoBaru,

          debitLedgerId:
            ledgerRef.id,

          debitMutasiId:
            mutasiRef.id,

          updatedAt:
            admin.firestore
              .FieldValue
              .serverTimestamp(),
        }
      );

      return {
        alreadyDebited:
          false,

        saldoAkhir:
          saldoBaru,
      };
    }
  );
}

/*
|--------------------------------------------------------------------------
| SALDO - REFUND DIGIFLAZZ
|--------------------------------------------------------------------------
*/

async function refundDigiflazzBalance({
  transactionRef,
  reason,
}) {
  const ledgerRef =
    db
      .collection("balance_ledger")
      .doc();

  const mutasiRef =
    db
      .collection("mutasi_saldo")
      .doc();

  return db.runTransaction(
    async (transaction) => {
      const transactionSnap =
        await transaction.get(
          transactionRef
        );

      if (
        !transactionSnap.exists
      ) {
        throw new Error(
          "TRANSACTION_NOT_FOUND"
        );
      }

      const trx =
        transactionSnap.data() ||
        {};

      /*
      |------------------------------------------------------------
      | SUCCESS ADALAH TERMINAL STATE
      |------------------------------------------------------------
      |
      | Jangan pernah refund transaksi yang sudah dinyatakan
      | SUCCESS oleh sistem lokal.
      |
      */

      if (
        String(
          trx.status || ""
        )
          .trim()
          .toUpperCase() ===
        "SUCCESS"
      ) {
        return {
          refunded:
            false,

          reason:
            "TRANSACTION_ALREADY_SUCCESS",

          saldoAkhir:
            toSafeInteger(
              trx.saldoAkhir
            ) ?? 0,
        };
      }

      if (
        trx.balanceDebited !== true
      ) {
        return {
          refunded:
            false,

          reason:
            "BALANCE_NOT_DEBITED",
        };
      }

      if (
        trx.balanceRefunded === true
      ) {
        return {
          refunded:
            false,

          reason:
            "ALREADY_REFUNDED",

          saldoAkhir:
            toSafeInteger(
              trx.refundSaldoAkhir ??
                trx.saldoAkhir
            ) ?? 0,
        };
      }

      const uid =
        normalizeString(
          trx.uid
        );

      const amount =
        toSafeInteger(
          trx.amount
        );

      if (!uid) {
        throw new Error(
          "TRANSACTION_UID_MISSING"
        );
      }

      if (
        amount === null ||
        amount <= 0
      ) {
        throw new Error(
          "INVALID_REFUND_AMOUNT"
        );
      }

      const userRef =
        db
          .collection("users")
          .doc(uid);

      const userSnap =
        await transaction.get(
          userRef
        );

      if (!userSnap.exists) {
        throw new Error(
          "USER_NOT_FOUND"
        );
      }

      const userData =
        userSnap.data() || {};

      const saldoSebelumnya =
        toSafeInteger(
          userData[BALANCE_FIELD]
        );

      if (
        saldoSebelumnya === null ||
        saldoSebelumnya < 0
      ) {
        throw new Error(
          "INVALID_BALANCE"
        );
      }

      const saldoBaru =
        saldoSebelumnya +
        amount;

      if (
        !Number.isSafeInteger(
          saldoBaru
        )
      ) {
        throw new Error(
          "BALANCE_OVERFLOW"
        );
      }

      transaction.update(
        userRef,
        {
          [BALANCE_FIELD]:
            saldoBaru,

          updatedAt:
            admin.firestore
              .FieldValue
              .serverTimestamp(),
        }
      );

      transaction.set(
        ledgerRef,
        {
          uid,

          type:
            "CREDIT",

          amount,

          before:
            saldoSebelumnya,

          after:
            saldoBaru,

          reason:
            reason ||
            "Refund transaksi Digiflazz",

          source:
            "DIGIFLAZZ_REFUND",

          transactionId:
            transactionRef.id,

          createdAt:
            admin.firestore
              .FieldValue
              .serverTimestamp(),
        }
      );

      transaction.set(
        mutasiRef,
        {
          uid,

          tipe:
            "MASUK",

          nominal:
            amount,

          saldoAwal:
            saldoSebelumnya,

          saldoAkhir:
            saldoBaru,

          keterangan:
            reason ||
            "Refund transaksi Digiflazz",

          sumber:
            "DIGIFLAZZ_REFUND",

          transactionId:
            transactionRef.id,

          waktu:
            admin.firestore
              .FieldValue
              .serverTimestamp(),
        }
      );

      transaction.update(
        transactionRef,
        {
          balanceRefunded:
            true,

          refundAmount:
            amount,

          refundSaldoAwal:
            saldoSebelumnya,

          refundSaldoAkhir:
            saldoBaru,

          refundLedgerId:
            ledgerRef.id,

          refundMutasiId:
            mutasiRef.id,

          refundedAt:
            admin.firestore
              .FieldValue
              .serverTimestamp(),

          updatedAt:
            admin.firestore
              .FieldValue
              .serverTimestamp(),
        }
      );

      return {
        refunded:
          true,

        saldoAkhir:
          saldoBaru,
      };
    }
  );
}

/*
|--------------------------------------------------------------------------
| ADMIN UBAH SALDO
|--------------------------------------------------------------------------
*/

exports.adminAdjustBalance =
  onCall(
    {
      region: REGION,
      timeoutSeconds: 30,
      memory: "256MiB",
    },

    async (request) => {
      if (!request.auth) {
        throw new HttpsError(
          "unauthenticated",
          "Admin harus login."
        );
      }

      const adminUid =
        request.auth.uid;

      if (
        !(await checkAdmin(adminUid, ["finance", "super_admin"], request.auth.token))
      ) {
        throw new HttpsError(
          "permission-denied",
          "Akses hanya untuk admin."
        );
      }

      const data =
        request.data || {};

      const uid =
        normalizeString(
          data.uid
        );

      const alasan =
        typeof data.alasan === "string"
          ? data.alasan.trim()
          : typeof data.reason === "string"
              ? data.reason.trim()
              : "";

      const amount =
        toSafeInteger(
          data.amount
        );

      if (!uid) {
        throw new HttpsError(
          "invalid-argument",
          "UID user wajib diisi."
        );
      }

      if (uid.length > 128) {
        throw new HttpsError(
          "invalid-argument",
          "UID user tidak valid."
        );
      }

      if (!alasan) {
        throw new HttpsError(
          "invalid-argument",
          "Alasan perubahan saldo wajib diisi."
        );
      }

      if (
        alasan.length > 500
      ) {
        throw new HttpsError(
          "invalid-argument",
          "Alasan perubahan saldo terlalu panjang."
        );
      }

      if (
        amount === null ||
        amount === 0
      ) {
        throw new HttpsError(
          "invalid-argument",
          "Nominal saldo tidak valid."
        );
      }

      if (
        Math.abs(amount) >
        MAX_ADMIN_ADJUSTMENT
      ) {
        throw new HttpsError(
          "invalid-argument",
          "Nominal perubahan saldo terlalu besar."
        );
      }

      const idempotencyKey = normalizeString(
        data.idempotencyKey || data.idempotency_key || data.requestId || ""
      );
      if (!/^[A-Za-z0-9_-]{16,128}$/.test(idempotencyKey)) {
        throw new HttpsError(
          "invalid-argument",
          "Idempotency key wajib 16-128 karakter huruf, angka, _ atau -."
        );
      }

      const requestHash = crypto
        .createHash("sha256")
        .update(JSON.stringify({uid, amount, alasan}), "utf8")
        .digest("hex");
      const adjustmentId = `adj-${crypto
        .createHash("sha256")
        .update(`${adminUid}:${idempotencyKey}`, "utf8")
        .digest("hex")}`;

      const userRef =
        db
          .collection("users")
          .doc(uid);
      const ledgerRef = db.collection("balance_ledger").doc(adjustmentId);
      const auditRef = db.collection("audit_logs").doc(adjustmentId);

      try {
        const result =
          await db.runTransaction(
            async (transaction) => {
              const existingAuditSnap = await transaction.get(auditRef);
              if (existingAuditSnap.exists) {
                const existing = existingAuditSnap.data() || {};
                if (existing.requestHash !== requestHash) {
                  throw new HttpsError(
                    "already-exists",
                    "Idempotency key sudah dipakai untuk parameter penyesuaian yang berbeda."
                  );
                }
                return {
                  uid: existing.targetUid || uid,
                  before: existing.before,
                  after: existing.after,
                  amount: existing.amount,
                  mutasiId: existing.mutasiId || null,
                  reused: true,
                };
              }

              const userSnap =
                await transaction.get(
                  userRef
                );

              if (
                !userSnap.exists
              ) {
                throw new Error(
                  "USER_NOT_FOUND"
                );
              }

              const userData =
                userSnap.data() || {};

              const before =
                toSafeInteger(
                  userData[
                    BALANCE_FIELD
                  ]
                );

              if (
                before === null ||
                before < 0
              ) {
                throw new Error(
                  "INVALID_BALANCE"
                );
              }

              const after =
                before + amount;

              if (
                !Number.isSafeInteger(
                  after
                )
              ) {
                throw new Error(
                  "BALANCE_OVERFLOW"
                );
              }

              if (after < 0) {
                throw new Error(
                  "NEGATIVE_BALANCE"
                );
              }

              transaction.update(
                userRef,
                {
                  [BALANCE_FIELD]:
                    after,

                  updatedAt:
                    admin.firestore
                      .FieldValue
                      .serverTimestamp(),
                }
              );

              const mutasiRef =
                db
                  .collection(
                    "mutasi_saldo"
                  )
                  .doc();

              transaction.set(
                ledgerRef,
                {
                  uid,

                  type:
                    amount > 0
                      ? "CREDIT"
                      : "DEBIT",

                  amount:
                    Math.abs(
                      amount
                    ),

                  before,

                  after,

                  reason:
                    alasan,

                  source:
                    "ADMIN",

                  adminUid,

                  idempotencyKey,

                  createdAt:
                    admin.firestore
                      .FieldValue
                      .serverTimestamp(),
                }
              );

              transaction.set(
                mutasiRef,
                {
                  uid,

                  tipe:
                    amount > 0
                      ? "MASUK"
                      : "KELUAR",

                  nominal:
                    Math.abs(
                      amount
                    ),

                  saldoAwal:
                    before,

                  saldoAkhir:
                    after,

                  keterangan:
                    alasan,

                  sumber:
                    "ADMIN",

                  adminUid,

                  waktu:
                    admin.firestore
                      .FieldValue
                      .serverTimestamp(),
                }
              );

              transaction.create(auditRef, {
                action: "ADMIN_BALANCE_ADJUSTMENT",
                actorUid: adminUid,
                actorRole: request.auth.token.adminRole,
                targetUid: uid,
                resourceId: ledgerRef.id,
                mutasiId: mutasiRef.id,
                idempotencyKey,
                requestHash,
                amount,
                before,
                after,
                reason: alasan,
                createdAt: admin.firestore.FieldValue.serverTimestamp(),
              });

              return {
                uid,

                before,

                after,

                amount,

                ledgerId:
                  ledgerRef.id,

                mutasiId:
                  mutasiRef.id,
              };
            }
          );

        return {
          success:
            true,

          ...result,
        };
      } catch (error) {
        logger.error(
          "ADMIN SALDO GAGAL",
          error
        );

        switch (
          error.message
        ) {
          case "USER_NOT_FOUND":
            throw new HttpsError(
              "not-found",
              "User tidak ditemukan."
            );

          case "INVALID_BALANCE":
            throw new HttpsError(
              "failed-precondition",
              "Saldo user tidak valid."
            );

          case "NEGATIVE_BALANCE":
            throw new HttpsError(
              "failed-precondition",
              "Saldo tidak boleh negatif."
            );

          case "BALANCE_OVERFLOW":
            throw new HttpsError(
              "out-of-range",
              "Saldo melebihi batas aman."
            );

          default:
            throw new HttpsError(
              "internal",
              "Gagal mengubah saldo."
            );
        }
      }
    }
  );

/*
|--------------------------------------------------------------------------
| DIGIFLAZZ - PRICE LIST
|--------------------------------------------------------------------------
*/

exports.digiflazzPriceList =
  onCall(
    {
      region: REGION,
      timeoutSeconds: 60,
      memory: "256MiB",
      secrets: [
        DIGIFLAZZ_USERNAME,
        DIGIFLAZZ_API_KEY,
      ],
    },

    async (request) => {
      if (!request.auth) {
        throw new HttpsError(
          "unauthenticated",
          "Harus login."
        );
      }

      if (
        !(await checkAdmin(request.auth.uid, ["finance","super_admin"], request.auth.token))
      ) {
        throw new HttpsError(
          "permission-denied",
          "Hanya admin."
        );
      }

      try {
        const {
          username,
          apiKey,
        } =
          digiflazzCredentials();

        return await digiflazzRequest(
          "price-list",
          {
            cmd:
              "prepaid",

            username,

            sign:
              md5(
                username +
                  apiKey +
                  "pricelist"
              ),
          }
        );
      } catch (error) {
        logger.error(
          "DIGIFLAZZ PRICE LIST GAGAL",
          error
        );

        throw new HttpsError(
          "internal",
          "Gagal mengambil daftar produk."
        );
      }
    }
  );

/*
|--------------------------------------------------------------------------
| DIGIFLAZZ - CEK SALDO MODAL
|--------------------------------------------------------------------------
*/

exports.digiflazzCekSaldo =
  onCall(
    {
      region: REGION,
      timeoutSeconds: 30,
      memory: "256MiB",
      secrets: [
        DIGIFLAZZ_USERNAME,
        DIGIFLAZZ_API_KEY,
      ],
    },

    async (request) => {
      if (!request.auth) {
        throw new HttpsError(
          "unauthenticated",
          "Harus login."
        );
      }

      if (
        !(await checkAdmin(request.auth.uid, ["finance","super_admin"], request.auth.token))
      ) {
        throw new HttpsError(
          "permission-denied",
          "Hanya admin."
        );
      }

      try {
        const {
          username,
          apiKey,
        } =
          digiflazzCredentials();

        return await digiflazzRequest(
          "cek-saldo",
          {
            cmd:
              "deposit",

            username,

            sign:
              md5(
                username +
                  apiKey +
                  "depo"
              ),
          }
        );
      } catch (error) {
        logger.error(
          "DIGIFLAZZ CEK SALDO GAGAL",
          error
        );

        throw new HttpsError(
          "internal",
          "Gagal mengambil saldo Digiflazz."
        );
      }
    }
  );

/*
|--------------------------------------------------------------------------
| DIGIFLAZZ - KIRIM TRANSAKSI
|--------------------------------------------------------------------------
*/

exports.digiflazzKirimTransaksi =
  onCall(
    {
      region: REGION,
      timeoutSeconds: 90,
      memory: "256MiB",
      secrets: [
        DIGIFLAZZ_USERNAME,
        DIGIFLAZZ_API_KEY,
      ],
    },

    async (request) => {
      if (!request.auth) {
        throw new HttpsError(
          "unauthenticated",
          "Harus login."
        );
      }

      const uid =
        request.auth.uid;

      const data =
        request.data || {};

      const buyerSkuCode =
        normalizeString(
          data.buyer_sku_code
        );

      const customerNo =
        normalizeString(
          data.customer_no
        );

      const requestId =
        normalizeString(
          data.request_id
        );

      if (
        !buyerSkuCode ||
        !customerNo
      ) {
        throw new HttpsError(
          "invalid-argument",
          "Kode produk dan nomor pelanggan wajib diisi."
        );
      }

      if (
        buyerSkuCode.length >
          100 ||
        customerNo.length >
          100
      ) {
        throw new HttpsError(
          "invalid-argument",
          "Input transaksi tidak valid."
        );
      }

      if (
        !isValidRequestId(
          requestId
        )
      ) {
        throw new HttpsError(
          "invalid-argument",
          "Request ID tidak valid."
        );
      }

      try {
        const {
          price,
          product,
        } =
          await getTrustedProductPrice(
            buyerSkuCode
          );

        const refId =
          requestId
            ? `dp-${uid.slice(
                0,
                8
              )}-${requestId}`
            : generateRefId(
                uid
              );

        if (
          refId.length >
          180
        ) {
          throw new HttpsError(
            "invalid-argument",
            "Referensi transaksi terlalu panjang."
          );
        }

        const transaksiRef =
          db
            .collection(
              "digiflazz_transactions"
            )
            .doc(refId);

        const existingSnap =
          await transaksiRef.get();

        if (
          existingSnap.exists
        ) {
          const existing =
            existingSnap.data() ||
            {};

          if (
            existing.uid !==
            uid
          ) {
            throw new HttpsError(
              "permission-denied",
              "Transaksi tidak dapat diakses."
            );
          }

          const existingSku =
            normalizeString(
              existing.buyerSkuCode
            );

          const existingCustomerNo =
            normalizeString(
              existing.customerNo
            );

          const existingAmount =
            toSafeInteger(
              existing.amount
            );

          if (
            existingSku !==
              buyerSkuCode ||
            existingCustomerNo !==
              customerNo ||
            existingAmount !==
              price
          ) {
            throw new HttpsError(
              "already-exists",
              "Request ID sudah digunakan untuk transaksi berbeda."
            );
          }

          return {
            success:
              existing.status !==
              "FAILED",

            ref_id:
              refId,

            status:
              existing.status ||
              "PROCESSING",

            response:
              existing.response ||
              null,

            amount:
              existingAmount ??
              price,

            saldoAkhir:
              existing.saldoAkhir ??
              null,

            balanceDebited:
              existing.balanceDebited ===
              true,

            balanceRefunded:
              existing.balanceRefunded ===
              true,

            reused:
              true,
          };
        }

        const pinAuthorizationId =
          normalizeString(data.pin_authorization_id);

        if (!/^[a-f0-9]{64}$/i.test(pinAuthorizationId)) {
          throw new HttpsError(
            "failed-precondition",
            "Otorisasi PIN wajib untuk setiap pembelian."
          );
        }

        const pinAuthorizationRef =
          db.collection("pin_authorizations").doc(pinAuthorizationId);

        await db.runTransaction(async (transaction) => {
          const authorizationSnap = await transaction.get(pinAuthorizationRef);
          if (!authorizationSnap.exists) {
            throw new HttpsError("permission-denied", "Otorisasi PIN tidak valid.");
          }
          const authorization = authorizationSnap.data() || {};
          const expiresAt = authorization.expiresAt &&
            typeof authorization.expiresAt.toMillis === "function"
            ? authorization.expiresAt.toMillis()
            : 0;
          if (authorization.uid !== uid ||
              authorization.requestId !== requestId ||
              authorization.sku !== buyerSkuCode ||
              authorization.customerNo !== customerNo ||
              authorization.consumed === true ||
              expiresAt < Date.now()) {
            throw new HttpsError("permission-denied", "Otorisasi PIN tidak valid atau kedaluwarsa.");
          }
          transaction.update(pinAuthorizationRef, {
            consumed: true,
            consumedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
        });

        await transaksiRef.create(
          {
            uid,

            refId,

            buyerSkuCode,

            customerNo,

            productName:
              product.name ||
              product.nama ||
              "-",

            amount:
              price,

            status:
              "CREATED",

            balanceDebited:
              false,

            balanceRefunded:
              false,

            createdAt:
              admin.firestore
                .FieldValue
                .serverTimestamp(),

            updatedAt:
              admin.firestore
                .FieldValue
                .serverTimestamp(),
          }
        );

        await writeLegacyDigiflazzHistory({
          refId, uid, buyerSkuCode,
          productName: product.name || product.nama || buyerSkuCode,
          category: product.category || null,
          customerNo, amount: price, status: "PROCESSING",
        });

        try {
          await debitUserBalanceForDigiflazz(
            {
              transactionRef:
                transaksiRef,

              uid,

              amount:
                price,

              buyerSkuCode,

              customerNo,
            }
          );
        } catch (error) {
          await transaksiRef.set(
            {
              status:
                "FAILED",

              failureReason:
                error.message,

              updatedAt:
                admin.firestore
                  .FieldValue
                  .serverTimestamp(),
            },
            {
              merge:
                true,
            }
          );

          await writeLegacyDigiflazzHistory({
            refId, uid, buyerSkuCode,
            productName: product.name || product.nama || buyerSkuCode,
            category: product.category || null,
            customerNo, amount: price, status: "FAILED",
            providerData: {status: "Gagal", rc: error.message, message: "Transaksi tidak dapat didebit"},
          });

          switch (
            error.message
          ) {
            case "USER_NOT_FOUND":
              throw new HttpsError(
                "not-found",
                "Akun pengguna tidak ditemukan."
              );

            case "ACCOUNT_DISABLED":
              throw new HttpsError(
                "permission-denied",
                "Akun dinonaktifkan dan tidak dapat melakukan transaksi."
              );

            case "INVALID_BALANCE":
              throw new HttpsError(
                "failed-precondition",
                "Saldo pengguna tidak valid."
              );

            case "INSUFFICIENT_BALANCE":
              throw new HttpsError(
                "failed-precondition",
                "Saldo DesaPay tidak mencukupi."
              );

            case "INVALID_DEBIT_AMOUNT":
              throw new HttpsError(
                "failed-precondition",
                "Nominal transaksi tidak valid."
              );

            default:
              throw new HttpsError(
                "internal",
                "Gagal mengamankan saldo transaksi."
              );
          }
        }

        await transaksiRef.set(
          {
            status:
              "PROCESSING",

            updatedAt:
              admin.firestore
                .FieldValue
                .serverTimestamp(),
          },
          {
            merge:
              true,
          }
        );

        const {
          username,
          apiKey,
        } =
          digiflazzCredentials();

        const result =
          await digiflazzRequest(
            "transaction",
            {
              username,

              buyer_sku_code:
                buyerSkuCode,

              customer_no:
                customerNo,

              ref_id:
                refId,

              sign:
                md5(
                  username +
                    apiKey +
                    refId
                ),
            }
          );

        const resultData =
          result.data || {};

        const providerStatus =
          String(
            resultData.status ||
              ""
          )
            .trim()
            .toUpperCase();

        if (
          providerStatus ===
          "SUKSES"
        ) {
          await transaksiRef.set(
            {
              status:
                "SUCCESS",

              response:
                resultData,

              providerReference:
                resultData.ref_id ||
                resultData.sn ||
                resultData.reference ||
                null,

              completedAt:
                admin.firestore
                  .FieldValue
                  .serverTimestamp(),

              updatedAt:
                admin.firestore
                  .FieldValue
                  .serverTimestamp(),
            },
            {
              merge:
                true,
            }
          );

          await writeLegacyDigiflazzHistory({
            refId, uid, buyerSkuCode,
            productName: product.name || product.nama || buyerSkuCode,
            category: product.category || null,
            customerNo, amount: price, status: "SUCCESS", providerData: resultData,
          });

          return {
            success:
              true,

            ref_id:
              refId,

            status:
              "SUCCESS",

            response:
              resultData,
          };
        }

        if (
          providerStatus ===
          "GAGAL"
        ) {
          const refund =
            await refundDigiflazzBalance(
              {
                transactionRef:
                  transaksiRef,

                reason:
                  `Refund transaksi Digiflazz: ${
                    resultData.message ||
                    "Provider menyatakan gagal."
                  }`,
              }
            );

          await transaksiRef.set(
            {
              status:
                "FAILED",

              response:
                resultData,

              failureReason:
                resultData.message ||
                "Transaksi Digiflazz gagal.",

              refunded:
                refund.refunded ===
                  true ||
                refund.reason ===
                  "ALREADY_REFUNDED",

              updatedAt:
                admin.firestore
                  .FieldValue
                  .serverTimestamp(),
            },
            {
              merge:
                true,
            }
          );

          await writeLegacyDigiflazzHistory({
            refId, uid, buyerSkuCode,
            productName: product.name || product.nama || buyerSkuCode,
            category: product.category || null,
            customerNo, amount: price, status: "FAILED", providerData: resultData,
          });

          return {
            success:
              false,

            ref_id:
              refId,

            status:
              "FAILED",

            refunded:
              refund.refunded ===
                true ||
              refund.reason ===
                "ALREADY_REFUNDED",

            message:
              resultData.message ||
              "Transaksi gagal dan saldo telah dikembalikan.",

            response:
              resultData,
          };
        }

        await transaksiRef.set(
          {
            status:
              "PENDING",

            response:
              resultData,

            updatedAt:
              admin.firestore
                .FieldValue
                .serverTimestamp(),
          },
          {
            merge:
              true,
          }
        );

        await writeLegacyDigiflazzHistory({
          refId, uid, buyerSkuCode,
          productName: product.name || product.nama || buyerSkuCode,
          category: product.category || null,
          customerNo, amount: price, status: "PENDING", providerData: resultData,
        });

        return {
          success:
            true,

          ref_id:
            refId,

          status:
            "PENDING",

          response:
            resultData,
        };
      } catch (error) {
        if (
          error instanceof
          HttpsError
        ) {
          throw error;
        }

        logger.error(
          "DIGIFLAZZ TRANSAKSI GAGAL",
          error
        );

        throw new HttpsError(
          "internal",
          "Transaksi sedang diproses atau gagal terhubung ke provider."
        );
      }
    }
  );

/*
|--------------------------------------------------------------------------
| DIGIFLAZZ - CEK STATUS PREPAID
|--------------------------------------------------------------------------
*/

exports.digiflazzCekTransaksi =
  onCall(
    {
      region: REGION,
      timeoutSeconds: 60,
      memory: "256MiB",
      secrets: [
        DIGIFLAZZ_USERNAME,
        DIGIFLAZZ_API_KEY,
      ],
    },

    async (request) => {
      if (!request.auth) {
        throw new HttpsError(
          "unauthenticated",
          "Harus login."
        );
      }

      const refId =
        normalizeString(
          request.data?.ref_id
        );

      if (!refId) {
        throw new HttpsError(
          "invalid-argument",
          "Ref ID wajib diisi."
        );
      }

      if (
        refId.length > 180
      ) {
        throw new HttpsError(
          "invalid-argument",
          "Ref ID tidak valid."
        );
      }

      try {
        const transaksiRef =
          db
            .collection(
              "digiflazz_transactions"
            )
            .doc(refId);

        const transaksiSnap =
          await transaksiRef.get();

        if (
          !transaksiSnap.exists
        ) {
          throw new HttpsError(
            "not-found",
            "Transaksi tidak ditemukan."
          );
        }

        const transaksi =
          transaksiSnap.data() ||
          {};

        const isAdmin =
          await checkAdmin(request.auth.uid, ["finance", "cs", "super_admin"], request.auth.token);

        if (
          transaksi.uid !==
            request.auth.uid &&
          !isAdmin
        ) {
          throw new HttpsError(
            "permission-denied",
            "Tidak memiliki akses transaksi ini."
          );
        }

        /*
        |----------------------------------------------------------
        | TERMINAL STATE LOKAL
        |----------------------------------------------------------
        |
        | Kalau sudah SUCCESS atau sudah FAILED + refund,
        | jangan melakukan perubahan finansial ulang.
        |
        */

        const currentStatus = String(transaksi.status || "")
          .trim().toUpperCase();
        if (currentStatus === "SUCCESS" || currentStatus === "FAILED" ||
            currentStatus === "REFUND_PENDING") {
          return {
            success: currentStatus === "SUCCESS",
            ref_id: refId,
            status: currentStatus,
            response: transaksi.response || null,
            refunded: transaksi.balanceRefunded === true,
            reused: true,
          };
        }

        const buyerSkuCode =
          normalizeString(
            transaksi.buyerSkuCode
          );

        const customerNo =
          normalizeString(
            transaksi.customerNo
          );

        if (
          !buyerSkuCode ||
          !customerNo
        ) {
          throw new HttpsError(
            "failed-precondition",
            "Data transaksi tidak lengkap."
          );
        }

        const {
          username,
          apiKey,
        } =
          digiflazzCredentials();

        const result =
          await digiflazzRequest(
            "transaction",
            {
              cmd: "status",

              username,

              buyer_sku_code:
                buyerSkuCode,

              customer_no:
                customerNo,

              ref_id:
                refId,

              sign:
                md5(
                  username +
                    apiKey +
                    "status" +
                    refId
                ),
            }
          );

        const resultData =
          result.data || {};

        const providerStatus =
          String(
            resultData.status ||
              ""
          )
            .trim()
            .toUpperCase();

        if (providerStatus === "SUKSES" || providerStatus === "SUCCESS") {
          let transitioned = false;
          await db.runTransaction(async (transaction) => {
            transitioned = false;
            const latest = await transaction.get(transaksiRef);
            if (!latest.exists) return;
            const current = latest.data() || {};
            const currentStatus = normalizeString(current.status).toUpperCase();
            if (["SUCCESS", "FAILED", "REFUND_PENDING"].includes(currentStatus)) return;
            transaction.update(transaksiRef, {
              status: "SUCCESS",
              response: resultData,
              completedAt: admin.firestore.FieldValue.serverTimestamp(),
              updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
            transitioned = true;
          });
          const latest = await transaksiRef.get();
          const finalData = latest.data() || {};
          if (finalData.status === "SUCCESS") {
            await writeLegacyDigiflazzHistory({
              refId, uid: transaksi.uid, buyerSkuCode,
              productName: transaksi.productName || buyerSkuCode,
              category: transaksi.category || null,
              customerNo, amount: transaksi.amount, status: "SUCCESS", providerData: resultData,
            });
          }
          return {
            success: finalData.status === "SUCCESS",
            ref_id: refId,
            status: finalData.status || "PROCESSING",
            response: finalData.response || resultData,
            reused: !transitioned,
          };
        }

        if (providerStatus === "GAGAL" || providerStatus === "FAILED") {
          let claimed = false;
          await db.runTransaction(async (transaction) => {
            claimed = false;
            const latest = await transaction.get(transaksiRef);
            if (!latest.exists) return;
            const current = latest.data() || {};
            const currentStatus = normalizeString(current.status).toUpperCase();
            if (["SUCCESS", "FAILED", "REFUND_PENDING"].includes(currentStatus)) return;
            transaction.update(transaksiRef, {
              status: current.balanceDebited === true && current.balanceRefunded !== true
                ? "REFUND_PENDING" : "FAILED",
              response: resultData,
              failureReason: resultData.message || "Provider menyatakan transaksi gagal.",
              updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
            claimed = true;
          });
          if (!claimed) {
            const latest = await transaksiRef.get();
            const finalData = latest.data() || {};
            return {
              success: finalData.status === "SUCCESS",
              ref_id: refId,
              status: finalData.status || "PROCESSING",
              response: finalData.response || resultData,
              refunded: finalData.balanceRefunded === true,
              reused: true,
            };
          }

          const refund = await refundDigiflazzBalance({
            transactionRef: transaksiRef,
            reason: `Refund transaksi Digiflazz: ${resultData.message || "Provider menyatakan gagal."}`,
          });
          await transaksiRef.update({
            status: "FAILED",
            refunded: refund.refunded === true || refund.reason === "ALREADY_REFUNDED" ||
              refund.reason === "BALANCE_NOT_DEBITED",
            completedAt: admin.firestore.FieldValue.serverTimestamp(),
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
          await writeLegacyDigiflazzHistory({
            refId, uid: transaksi.uid, buyerSkuCode,
            productName: transaksi.productName || buyerSkuCode,
            category: transaksi.category || null,
            customerNo, amount: transaksi.amount, status: "FAILED", providerData: resultData,
          });
          return {
            success: false,
            ref_id: refId,
            status: "FAILED",
            refunded: refund.refunded === true || refund.reason === "ALREADY_REFUNDED",
            response: resultData,
          };
        }

        await transaksiRef.set(
          {
            status:
              "PENDING",

            response:
              resultData,

            updatedAt:
              admin.firestore
                .FieldValue
                .serverTimestamp(),
          },
          {
            merge:
              true,
          }
        );
        await writeLegacyDigiflazzHistory({
          refId, uid: transaksi.uid, buyerSkuCode,
          productName: transaksi.productName || buyerSkuCode,
          category: transaksi.category || null,
          customerNo, amount: transaksi.amount, status: "PENDING", providerData: resultData,
        });

        return {
          success:
            true,

          ref_id:
            refId,

          status:
            "PENDING",

          response:
            resultData,
        };
      } catch (error) {
        if (
          error instanceof
          HttpsError
        ) {
          throw error;
        }

        logger.error(
          "DIGIFLAZZ CEK STATUS GAGAL",
          error
        );

        throw new HttpsError(
          "internal",
          "Gagal mengecek status transaksi."
        );
      }
    }
  );

exports.reconcileLegacyDigiflazzTransactions = onSchedule(
  {
    schedule: "every 5 minutes",
    region: REGION,
    timeZone: "Asia/Jakarta",
    timeoutSeconds: 300,
    memory: "256MiB",
    secrets: [DIGIFLAZZ_USERNAME, DIGIFLAZZ_API_KEY],
  },
  async () => {
    const snapshot = await db.collection("digiflazz_transactions")
      .where("status", "in", ["PROCESSING", "PENDING", "REFUND_PENDING"])
      .limit(100).get();
    for (const doc of snapshot.docs) {
      const ref = doc.ref;
      const data = doc.data() || {};
      const status = normalizeString(data.status).toUpperCase();
      try {
        if (status === "REFUND_PENDING") {
          await refundDigiflazzBalance({transactionRef: ref, reason: "Percobaan ulang refund otomatis"});
          const latest = await ref.get();
          if (latest.exists && (latest.data() || {}).status !== "SUCCESS") {
            await ref.update({status: "FAILED", refunded: true, updatedAt: admin.firestore.FieldValue.serverTimestamp()});
            await writeLegacyDigiflazzHistory({
              refId: doc.id, uid: data.uid, buyerSkuCode: data.buyerSkuCode,
              productName: data.productName || data.buyerSkuCode, category: data.category || null,
              customerNo: data.customerNo, amount: data.amount, status: "FAILED",
              providerData: data.response || {status: "Gagal", message: "Refund berhasil dicoba ulang"},
            });
          }
          continue;
        }
        const updatedAt = data.updatedAt && typeof data.updatedAt.toMillis === "function"
          ? data.updatedAt.toMillis()
          : (data.createdAt && typeof data.createdAt.toMillis === "function" ? data.createdAt.toMillis() : 0);
        if (!updatedAt || Date.now() - updatedAt < 5 * 60 * 1000) continue;
        const refId = normalizeString(data.refId);
        const sku = normalizeString(data.buyerSkuCode);
        const customerNo = normalizeString(data.customerNo);
        if (!refId || !sku || !customerNo) continue;

        const {username, apiKey} = digiflazzCredentials();
        const result = await digiflazzRequest("transaction", {
          cmd: "status",
          username,
          buyer_sku_code: sku,
          customer_no: customerNo,
          ref_id: refId,
          sign: md5(username + apiKey + "status" + refId),
        });
        const provider = result.data || {};
        const providerStatus = normalizeString(provider.status).toUpperCase();

        if (providerStatus === "SUKSES" || providerStatus === "SUCCESS") {
          let transitioned = false;
          await db.runTransaction(async (tx) => {
            transitioned = false;
            const latest = await tx.get(ref);
            if (!latest.exists) return;
            const current = latest.data() || {};
            const currentStatus = normalizeString(current.status).toUpperCase();
            if (["SUCCESS", "FAILED", "REFUND_PENDING"].includes(currentStatus)) return;
            tx.update(ref, {
              status: "SUCCESS",
              response: provider,
              completedAt: admin.firestore.FieldValue.serverTimestamp(),
              updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
            transitioned = true;
          });
          if (transitioned) {
            await writeLegacyDigiflazzHistory({
              refId, uid: data.uid, buyerSkuCode: sku,
              productName: data.productName || sku, category: data.category || null,
              customerNo, amount: data.amount, status: "SUCCESS", providerData: provider,
            });
            await notifyAdminTransactionStatus(refId, "SUCCESS");
          }
        } else if (providerStatus === "GAGAL" || providerStatus === "FAILED") {
          let claimed = false;
          await db.runTransaction(async (tx) => {
            claimed = false;
            const latest = await tx.get(ref);
            if (!latest.exists) return;
            const current = latest.data() || {};
            const currentStatus = normalizeString(current.status).toUpperCase();
            if (["SUCCESS", "FAILED", "REFUND_PENDING"].includes(currentStatus)) return;
            tx.update(ref, {
              status: current.balanceDebited === true && current.balanceRefunded !== true ? "REFUND_PENDING" : "FAILED",
              response: provider,
              failureReason: provider.message || "Provider menyatakan transaksi gagal",
              updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
            claimed = true;
          });
          if (claimed) {
            await refundDigiflazzBalance({transactionRef: ref, reason: provider.message || "Provider menyatakan transaksi gagal"});
            const latest = await ref.get();
            if (latest.exists && (latest.data() || {}).status !== "SUCCESS") {
              await ref.update({status: "FAILED", refunded: true, completedAt: admin.firestore.FieldValue.serverTimestamp(), updatedAt: admin.firestore.FieldValue.serverTimestamp()});
              await writeLegacyDigiflazzHistory({
                refId, uid: data.uid, buyerSkuCode: sku,
                productName: data.productName || sku, category: data.category || null,
                customerNo, amount: data.amount, status: "FAILED", providerData: provider,
              });
            }
          }
        } else {
          await ref.update({
            lastReconciledAt: admin.firestore.FieldValue.serverTimestamp(),
            response: provider,
            updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
        }
      } catch (error) {
        logger.error("Rekonsiliasi transaksi Digiflazz gagal", {transactionId: doc.id, message: error.message});
      }
    }
  }
);

async function notifyAdminTransactionStatus(transactionId, status) {
  // Status transaksi sudah tersimpan; tidak membuat perubahan saldo di sini.
  logger.info("Status transaksi Digiflazz direkonsiliasi", {transactionId, status});
}

/*
|--------------------------------------------------------------------------
| DIGIFLAZZ - MINTA TIKET DEPOSIT
|--------------------------------------------------------------------------
*/

exports.digiflazzMintaDeposit =
  onCall(
    {
      region: REGION,
      timeoutSeconds: 60,
      memory: "256MiB",
      secrets: [
        DIGIFLAZZ_USERNAME,
        DIGIFLAZZ_API_KEY,
      ],
    },

    async (request) => {
      if (!request.auth) {
        throw new HttpsError(
          "unauthenticated",
          "Harus login."
        );
      }

      if (
        !(await checkAdmin(request.auth.uid, ["finance","super_admin"], request.auth.token))
      ) {
        throw new HttpsError(
          "permission-denied",
          "Hanya admin."
        );
      }

      const data =
        request.data || {};

      const amount =
        toSafeInteger(
          data.amount
        );

      const bank =
        normalizeString(
          data.Bank
        );

      const ownerName =
        normalizeString(
          data.owner_name
        );

      if (
        amount === null ||
        amount <= 0
      ) {
        throw new HttpsError(
          "invalid-argument",
          "Nominal deposit tidak valid."
        );
      }

      if (
        !bank ||
        !ownerName
      ) {
        throw new HttpsError(
          "invalid-argument",
          "Bank dan nama pemilik wajib diisi."
        );
      }

      if (
        bank.length > 100 ||
        ownerName.length > 150
      ) {
        throw new HttpsError(
          "invalid-argument",
          "Data deposit terlalu panjang."
        );
      }

      try {
        const {
          username,
          apiKey,
        } =
          digiflazzCredentials();

        const result =
          await digiflazzRequest(
            "deposit",
            {
              username,

              amount,

              Bank:
                bank,

              owner_name:
                ownerName,

              sign:
                md5(
                  username +
                    apiKey +
                    "deposit"
                ),
            }
          );

        await db
          .collection(
            "digiflazz_deposits"
          )
          .add(
            {
              adminUid:
                request.auth.uid,

              amount,

              bank,

              ownerName,

              response:
                result.data || {},

              createdAt:
                admin.firestore
                  .FieldValue
                  .serverTimestamp(),
            }
          );

        return result;
      } catch (error) {
        logger.error(
          "DIGIFLAZZ DEPOSIT GAGAL",
          error
        );

        throw new HttpsError(
          "internal",
          "Gagal membuat tiket deposit."
        );
      }
    }
  );

/*
|--------------------------------------------------------------------------
| TRIPAY CALLBACK
|--------------------------------------------------------------------------
*/

exports.tripayCallback =
  onRequest(
    {
      region: REGION,
      secrets: [
        TRIPAY_PRIVATE_KEY,
      ],
      cors: false,
      timeoutSeconds: 30,
      memory: "256MiB",
    },

    async (req, res) => {
      if (
        req.method !==
        "POST"
      ) {
        return sendJson(
          res,
          405,
          {
            success:
              false,

            message:
              "Method Not Allowed",
          }
        );
      }

      /*
      |------------------------------------------------------------
      | RAW BODY
      |------------------------------------------------------------
      |
      | Signature TriPay dihitung dari JSON callback asli.
      | Karena itu rawBody harus dipertahankan.
      |
      */

      if (
        !Buffer.isBuffer(
          req.rawBody
        )
      ) {
        logger.error(
          "TRIPAY CALLBACK RAW BODY TIDAK TERSEDIA"
        );

        return sendJson(
          res,
          500,
          {
            success:
              false,

            message:
              "Raw callback body tidak tersedia.",
          }
        );
      }

      const rawBody =
        req.rawBody.toString(
          "utf8"
        );

      if (
        !rawBody.trim()
      ) {
        return sendJson(
          res,
          400,
          {
            success:
              false,

            message:
              "Empty callback body.",
          }
        );
      }

      /*
      |------------------------------------------------------------
      | CALLBACK SIGNATURE
      |------------------------------------------------------------
      */

      const receivedSignature =
        req.get(
          "X-Callback-Signature"
        ) ||
        req.get(
          "x-callback-signature"
        ) ||
        req.get(
          "Signature"
        );

      if (
        !receivedSignature
      ) {
        return sendJson(
          res,
          401,
          {
            success:
              false,

            message:
              "Invalid callback signature.",
          }
        );
      }

      const privateKey =
        TRIPAY_PRIVATE_KEY.value();

      if (!privateKey) {
        return sendJson(
          res,
          500,
          {
            success:
              false,

            message:
              "Payment gateway belum dikonfigurasi.",
          }
        );
      }

      if (
        !verifySignature(
          rawBody,
          receivedSignature,
          privateKey
        )
      ) {
        return sendJson(
          res,
          401,
          {
            success:
              false,

            message:
              "Invalid callback signature.",
          }
        );
      }

      /*
      |------------------------------------------------------------
      | PARSE JSON
      |------------------------------------------------------------
      */

      let payload;

      try {
        payload =
          JSON.parse(
            rawBody
          );
      } catch (_) {
        return sendJson(
          res,
          400,
          {
            success:
              false,

            message:
              "Invalid JSON.",
          }
        );
      }

      /*
      |------------------------------------------------------------
      | CALLBACK EVENT
      |------------------------------------------------------------
      |
      | TriPay callback payment menggunakan:
      | X-Callback-Event: payment_status
      |
      */

      const callbackEvent =
        String(
          req.get(
            "X-Callback-Event"
          ) ||
            req.get(
              "x-callback-event"
            ) ||
            ""
        )
          .trim()
          .toLowerCase();

      if (
        !ALLOWED_TRIPAY_EVENTS.has(
          callbackEvent
        )
      ) {
        return sendJson(
          res,
          400,
          {
            success:
              false,

            message:
              "Callback event tidak dikenal.",
          }
        );
      }

      /*
      |------------------------------------------------------------
      | PAYLOAD
      |------------------------------------------------------------
      */

      const reference =
        normalizeString(
          payload.reference
        );

      const merchantRef =
        normalizeString(
          payload.merchant_ref
        );

      const status =
        String(
          payload.status || ""
        )
          .trim()
          .toUpperCase();

      const totalAmount =
        toSafeInteger(
          payload.total_amount
        );

      const amountReceived =
        toSafeInteger(
          payload.amount_received
        );

      if (
        !reference ||
        !merchantRef ||
        !status
      ) {
        return sendJson(
          res,
          400,
          {
            success:
              false,

            message:
              "Callback data tidak lengkap.",
          }
        );
      }

      if (
        reference.length >
          200 ||
        merchantRef.length >
          200
      ) {
        return sendJson(
          res,
          400,
          {
            success:
              false,

            message:
              "Reference callback tidak valid.",
          }
        );
      }

      if (
        !ALLOWED_STATUS.has(
          status
        )
      ) {
        return sendJson(
          res,
          400,
          {
            success:
              false,

            message:
              "Status transaksi tidak dikenal.",
          }
        );
      }

      if (
        totalAmount ===
          null ||
        totalAmount <= 0
      ) {
        return sendJson(
          res,
          400,
          {
            success:
              false,

            message:
              "Nominal transaksi tidak valid.",
          }
        );
      }

      if (
        amountReceived !==
          null &&
        amountReceived < 0
      ) {
        return sendJson(
          res,
          400,
          {
            success:
              false,

            message:
              "Nominal pembayaran tidak valid.",
          }
        );
      }

      const transaksiRef =
        db
          .collection(
            "topup_transactions"
          )
          .doc(merchantRef);

      try {
        const result =
          await db.runTransaction(
            async (
              transaction
            ) => {
              const transaksiSnap =
                await transaction.get(
                  transaksiRef
                );

              if (
                !transaksiSnap.exists
              ) {
                throw new Error(
                  "TRANSACTION_NOT_FOUND"
                );
              }

              const transaksi =
                transaksiSnap.data() ||
                {};

              const uid =
                normalizeString(
                  transaksi.uid
                );

              if (!uid) {
                throw new Error(
                  "TRANSACTION_UID_MISSING"
                );
              }

              const savedMerchantRef =
                normalizeString(
                  transaksi.merchantRef
                );

              if (
                savedMerchantRef !==
                merchantRef
              ) {
                throw new Error(
                  "MERCHANT_REFERENCE_MISMATCH"
                );
              }

              const expectedAmount =
                toSafeInteger(
                  transaksi.amount
                );

              if (
                expectedAmount ===
                    null ||
                expectedAmount <=
                    0
              ) {
                throw new Error(
                  "INVALID_TRANSACTION_AMOUNT"
                );
              }

              if (
                expectedAmount !==
                totalAmount
              ) {
                throw new Error(
                  "AMOUNT_MISMATCH"
                );
              }

              const currentStatus =
                String(
                  transaksi.status ||
                    "UNPAID"
                )
                  .toUpperCase();

              if (
                currentStatus ===
                "PAID"
              ) {
                return {
                  alreadyPaid:
                    true,

                  credited:
                    true,

                  uid,

                  saldoAkhir:
                    transaksi.saldoAkhir ??
                    null,
                };
              }

              if (
                status !==
                "PAID"
              ) {
                transaction.update(
                  transaksiRef,
                  {
                    status,

                    reference,

                    totalAmount,

                    amountReceived:
                      amountReceived ??
                      0,

                    updatedAt:
                      admin.firestore
                        .FieldValue
                        .serverTimestamp(),
                  }
                );

                return {
                  alreadyPaid:
                    false,

                  credited:
                    false,

                  status,
                };
              }

              const userRef =
                db
                  .collection(
                    "users"
                  )
                  .doc(uid);

              const userSnap =
                await transaction.get(
                  userRef
                );

              if (
                !userSnap.exists
              ) {
                throw new Error(
                  "USER_NOT_FOUND"
                );
              }

              const userData =
                userSnap.data() ||
                {};

              const saldoSebelumnya =
                toSafeInteger(
                  userData[
                    BALANCE_FIELD
                  ]
                );

              if (
                saldoSebelumnya ===
                    null ||
                saldoSebelumnya < 0
              ) {
                throw new Error(
                  "INVALID_USER_BALANCE"
                );
              }

              const saldoBaru =
                saldoSebelumnya +
                expectedAmount;

              if (
                !Number.isSafeInteger(
                  saldoBaru
                )
              ) {
                throw new Error(
                  "BALANCE_OVERFLOW"
                );
              }

              transaction.update(
                userRef,
                {
                  [BALANCE_FIELD]:
                    saldoBaru,

                  updatedAt:
                    admin.firestore
                      .FieldValue
                      .serverTimestamp(),
                }
              );

              const ledgerRef =
                db
                  .collection(
                    "balance_ledger"
                  )
                  .doc();

              transaction.set(
                ledgerRef,
                {
                  uid,

                  type:
                    "CREDIT",

                  amount:
                    expectedAmount,

                  before:
                    saldoSebelumnya,

                  after:
                    saldoBaru,

                  reason:
                    "Top Up Saldo via TriPay",

                  source:
                    "TRIPAY_CALLBACK",

                  merchantRef,

                  reference,

                  createdAt:
                    admin.firestore
                      .FieldValue
                      .serverTimestamp(),
                }
              );

              const mutasiRef =
                db
                  .collection(
                    "mutasi_saldo"
                  )
                  .doc();

              transaction.set(
                mutasiRef,
                {
                  uid,

                  tipe:
                    "MASUK",

                  nominal:
                    expectedAmount,

                  saldoAwal:
                    saldoSebelumnya,

                  saldoAkhir:
                    saldoBaru,

                  keterangan:
                    "Top Up Saldo via TriPay",

                  sumber:
                    "TRIPAY_CALLBACK",

                  merchantRef,

                  reference,

                  waktu:
                    admin.firestore
                      .FieldValue
                      .serverTimestamp(),
                }
              );

              transaction.update(
                transaksiRef,
                {
                  status:
                    "PAID",

                  reference,

                  totalAmount:
                    expectedAmount,

                  amountReceived:
                    amountReceived ??
                    0,

                  creditedAmount:
                    expectedAmount,

                  saldoAwal:
                    saldoSebelumnya,

                  saldoAkhir:
                    saldoBaru,

                  credited:
                    true,

                  balanceCredited:
                    true,

                  ledgerId:
                    ledgerRef.id,

                  mutasiId:
                    mutasiRef.id,

                  creditedAt:
                    admin.firestore
                      .FieldValue
                      .serverTimestamp(),

                  updatedAt:
                    admin.firestore
                      .FieldValue
                      .serverTimestamp(),
                }
              );

              return {
                alreadyPaid:
                  false,

                credited:
                  true,

                uid,

                saldoAkhir:
                  saldoBaru,
              };
            }
          );

        return sendJson(
          res,
          200,
          {
            success:
              true,

            ...result,
          }
        );
      } catch (error) {
        logger.error(
          "CALLBACK TRIPAY GAGAL",
          error
        );

        return sendJson(
          res,
          500,
          {
            success:
              false,

            message:
              "Callback processing failed.",
          }
        );
      }
    }
  );

/*
|--------------------------------------------------------------------------
| SALDO - DEBIT TRANSAKSI EDPOIN
|--------------------------------------------------------------------------
*/

async function debitUserBalanceForEdpoin({
  transactionRef,
  uid,
  amount,
  productCode,
  customerNo,
}) {
  const userRef =
    db
      .collection("users")
      .doc(uid);

  const ledgerRef =
    db
      .collection("balance_ledger")
      .doc();

  const mutasiRef =
    db
      .collection("mutasi_saldo")
      .doc();

  return db.runTransaction(
    async (transaction) => {
      const transactionSnap =
        await transaction.get(
          transactionRef
        );

      if (
        !transactionSnap.exists
      ) {
        throw new Error(
          "TRANSACTION_NOT_FOUND"
        );
      }

      const transactionData =
        transactionSnap.data() ||
        {};

      if (
        transactionData.balanceDebited ===
        true
      ) {
        return {
          alreadyDebited:
            true,

          saldoAkhir:
            toSafeInteger(
              transactionData.saldoAkhir
            ) ?? 0,
        };
      }

      const userSnap =
        await transaction.get(
          userRef
        );

      if (!userSnap.exists) {
        throw new Error(
          "USER_NOT_FOUND"
        );
      }

      const userData =
        userSnap.data() ||
        {};

      const accountStatus = normalizeString(
        userData.status || userData.accountStatus
      ).toLowerCase();
      if (userData.role !== "user" ||
          isAccountDisabled(userData)) {
        throw new Error("ACCOUNT_DISABLED");
      }

      const saldoSebelumnya =
        toSafeInteger(
          userData[
            BALANCE_FIELD
          ]
        );

      if (
        saldoSebelumnya ===
            null ||
        saldoSebelumnya < 0
      ) {
        throw new Error(
          "INVALID_BALANCE"
        );
      }

      if (
        !Number.isSafeInteger(
          amount
        ) ||
        amount <= 0
      ) {
        throw new Error(
          "INVALID_DEBIT_AMOUNT"
        );
      }

      if (
        saldoSebelumnya < amount
      ) {
        throw new Error(
          "INSUFFICIENT_BALANCE"
        );
      }

      const saldoBaru =
        saldoSebelumnya -
        amount;

      if (
        !Number.isSafeInteger(
          saldoBaru
        ) ||
        saldoBaru < 0
      ) {
        throw new Error(
          "BALANCE_OVERFLOW"
        );
      }

      transaction.update(
        userRef,
        {
          [BALANCE_FIELD]:
            saldoBaru,

          updatedAt:
            admin.firestore
              .FieldValue
              .serverTimestamp(),
        }
      );

      transaction.set(
        ledgerRef,
        {
          uid,

          type:
            "DEBIT",

          amount,

          before:
            saldoSebelumnya,

          after:
            saldoBaru,

          reason:
            `Pembelian EDPOIN ${productCode} ke ${customerNo}`,

          source:
            "EDPOIN",

          transactionId:
            transactionRef.id,

          createdAt:
            admin.firestore
              .FieldValue
              .serverTimestamp(),
        }
      );

      transaction.set(
        mutasiRef,
        {
          uid,

          tipe:
            "KELUAR",

          nominal:
            amount,

          saldoAwal:
            saldoSebelumnya,

          saldoAkhir:
            saldoBaru,

          keterangan:
            `Pembelian EDPOIN ${productCode} ke ${customerNo}`,

          sumber:
            "EDPOIN",

          transactionId:
            transactionRef.id,

          waktu:
            admin.firestore
              .FieldValue
              .serverTimestamp(),
        }
      );

      transaction.update(
        transactionRef,
        {
          balanceDebited:
            true,

          balanceRefunded:
            false,

          amount,

          saldoAwal:
            saldoSebelumnya,

          saldoAkhir:
            saldoBaru,

          debitLedgerId:
            ledgerRef.id,

          debitMutasiId:
            mutasiRef.id,

          updatedAt:
            admin.firestore
              .FieldValue
              .serverTimestamp(),
        }
      );

      return {
        alreadyDebited:
          false,

        saldoAkhir:
          saldoBaru,
      };
    }
  );
}

/*
|--------------------------------------------------------------------------
| SALDO - REFUND EDPOIN
|--------------------------------------------------------------------------
*/

async function refundEdpoinBalance({
  transactionRef,
  reason,
}) {
  const ledgerRef =
    db
      .collection("balance_ledger")
      .doc();

  const mutasiRef =
    db
      .collection("mutasi_saldo")
      .doc();

  return db.runTransaction(
    async (transaction) => {
      const transactionSnap =
        await transaction.get(
          transactionRef
        );

      if (
        !transactionSnap.exists
      ) {
        throw new Error(
          "TRANSACTION_NOT_FOUND"
        );
      }

      const trx =
        transactionSnap.data() ||
        {};

      /*
      |----------------------------------------------------------
      | SUCCESS ADALAH TERMINAL STATE
      |----------------------------------------------------------
      */

      if (
        String(
          trx.status || ""
        )
          .trim()
          .toUpperCase() ===
        "SUCCESS"
      ) {
        return {
          refunded:
            false,

          reason:
            "TRANSACTION_ALREADY_SUCCESS",

          saldoAkhir:
            toSafeInteger(
              trx.saldoAkhir
            ) ?? 0,
        };
      }

      if (
        trx.balanceDebited !==
        true
      ) {
        return {
          refunded:
            false,

          reason:
            "BALANCE_NOT_DEBITED",
        };
      }

      if (
        trx.balanceRefunded ===
        true
      ) {
        return {
          refunded:
            false,

          reason:
            "ALREADY_REFUNDED",

          saldoAkhir:
            toSafeInteger(
              trx.refundSaldoAkhir ??
                trx.saldoAkhir
            ) ?? 0,
        };
      }

      const uid =
        normalizeString(
          trx.uid
        );

      const amount =
        toSafeInteger(
          trx.amount
        );

      if (!uid) {
        throw new Error(
          "TRANSACTION_UID_MISSING"
        );
      }

      if (
        amount === null ||
        amount <= 0
      ) {
        throw new Error(
          "INVALID_REFUND_AMOUNT"
        );
      }

      const userRef =
        db
          .collection("users")
          .doc(uid);

      const userSnap =
        await transaction.get(
          userRef
        );

      if (!userSnap.exists) {
        throw new Error(
          "USER_NOT_FOUND"
        );
      }

      const userData =
        userSnap.data() ||
        {};

      const saldoSebelumnya =
        toSafeInteger(
          userData[
            BALANCE_FIELD
          ]
        );

      if (
        saldoSebelumnya ===
            null ||
        saldoSebelumnya < 0
      ) {
        throw new Error(
          "INVALID_BALANCE"
        );
      }

      const saldoBaru =
        saldoSebelumnya +
        amount;

      if (
        !Number.isSafeInteger(
          saldoBaru
        )
      ) {
        throw new Error(
          "BALANCE_OVERFLOW"
        );
      }

      transaction.update(
        userRef,
        {
          [BALANCE_FIELD]:
            saldoBaru,

          updatedAt:
            admin.firestore
              .FieldValue
              .serverTimestamp(),
        }
      );

      transaction.set(
        ledgerRef,
        {
          uid,

          type:
            "CREDIT",

          amount,

          before:
            saldoSebelumnya,

          after:
            saldoBaru,

          reason:
            reason ||
            "Refund transaksi EDPOIN",

          source:
            "EDPOIN_REFUND",

          transactionId:
            transactionRef.id,

          createdAt:
            admin.firestore
              .FieldValue
              .serverTimestamp(),
        }
      );

      transaction.set(
        mutasiRef,
        {
          uid,

          tipe:
            "MASUK",

          nominal:
            amount,

          saldoAwal:
            saldoSebelumnya,

          saldoAkhir:
            saldoBaru,

          keterangan:
            reason ||
            "Refund transaksi EDPOIN",

          sumber:
            "EDPOIN_REFUND",

          transactionId:
            transactionRef.id,

          waktu:
            admin.firestore
              .FieldValue
              .serverTimestamp(),
        }
      );

      transaction.update(
        transactionRef,
        {
          balanceRefunded:
            true,

          refundAmount:
            amount,

          refundSaldoAwal:
            saldoSebelumnya,

          refundSaldoAkhir:
            saldoBaru,

          refundLedgerId:
            ledgerRef.id,

          refundMutasiId:
            mutasiRef.id,

          refundedAt:
            admin.firestore
              .FieldValue
              .serverTimestamp(),

          updatedAt:
            admin.firestore
              .FieldValue
              .serverTimestamp(),
        }
      );

      return {
        refunded:
          true,

        saldoAkhir:
          saldoBaru,
      };
    }
  );
}

/*
|--------------------------------------------------------------------------
| EDPOIN - TRANSACTION REQUEST
|--------------------------------------------------------------------------
*/

exports.edpoinTransactionRequest =
  onCall(
    {
      region: REGION,
      timeoutSeconds: 90,
      memory: "256MiB",
      secrets: [
        EDPOIN_USERNAME,
        EDPOIN_API_KEY,
      ],
    },

    async (request) => {
      if (!request.auth) {
        throw new HttpsError(
          "unauthenticated",
          "Harus login."
        );
      }

      const uid =
        request.auth.uid;

      const data =
        request.data || {};

      const productCode =
        normalizeString(
          data.product_code
        );

      const customerNo =
        normalizeString(
          data.customer_no
        );

      const requestId =
        normalizeString(
          data.request_id
        );

      if (
        !productCode ||
        !customerNo
      ) {
        throw new HttpsError(
          "invalid-argument",
          "Kode produk dan nomor pelanggan wajib diisi."
        );
      }

      if (
        productCode.length >
          100 ||
        customerNo.length >
          100
      ) {
        throw new HttpsError(
          "invalid-argument",
          "Input transaksi tidak valid."
        );
      }

      if (
        !isValidRequestId(
          requestId
        )
      ) {
        throw new HttpsError(
          "invalid-argument",
          "Request ID tidak valid."
        );
      }

      try {
        const {
          price,
          product,
        } =
          await getTrustedProductPrice(
            productCode
          );

        const refId =
          requestId
            ? `dp-${uid.slice(
                0,
                8
              )}-${requestId}`
            : generateRefId(
                uid
              );

        if (
          refId.length >
          180
        ) {
          throw new HttpsError(
            "invalid-argument",
            "Referensi transaksi terlalu panjang."
          );
        }

        const transaksiRef =
          db
            .collection(
              "edpoin_transactions"
            )
            .doc(refId);

        const existingSnap =
          await transaksiRef.get();

        if (
          existingSnap.exists
        ) {
          const existing =
            existingSnap.data() ||
            {};

          if (
            existing.uid !==
            uid
          ) {
            throw new HttpsError(
              "permission-denied",
              "Transaksi tidak dapat diakses."
            );
          }

          const existingProduct =
            normalizeString(
              existing.productCode
            );

          const existingCustomerNo =
            normalizeString(
              existing.customerNo
            );

          const existingAmount =
            toSafeInteger(
              existing.amount
            );

          if (
            existingProduct !==
              productCode ||
            existingCustomerNo !==
              customerNo ||
            existingAmount !==
              price
          ) {
            throw new HttpsError(
              "already-exists",
              "Request ID sudah digunakan untuk transaksi berbeda."
            );
          }

          return {
            success:
              existing.status !==
              "FAILED",

            ref_id:
              refId,

            status:
              existing.status ||
              "PROCESSING",

            response:
              existing.response ||
              null,

            amount:
              existingAmount ??
              price,

            saldoAkhir:
              existing.saldoAkhir ??
              null,

            balanceDebited:
              existing.balanceDebited ===
              true,

            balanceRefunded:
              existing.balanceRefunded ===
              true,

            reused:
              true,
          };
        }

        const pinAuthorizationId =
          normalizeString(data.pin_authorization_id);
        if (!/^[a-f0-9]{64}$/i.test(pinAuthorizationId)) {
          throw new HttpsError(
            "failed-precondition",
            "Otorisasi PIN wajib untuk setiap pembelian."
          );
        }
        const pinAuthorizationRef =
          db.collection("pin_authorizations").doc(pinAuthorizationId);
        await db.runTransaction(async (transaction) => {
          const authorizationSnap = await transaction.get(pinAuthorizationRef);
          if (!authorizationSnap.exists) {
            throw new HttpsError("permission-denied", "Otorisasi PIN tidak valid.");
          }
          const authorization = authorizationSnap.data() || {};
          const expiresAt = authorization.expiresAt &&
            typeof authorization.expiresAt.toMillis === "function"
            ? authorization.expiresAt.toMillis()
            : 0;
          if (authorization.uid !== uid ||
              authorization.requestId !== requestId ||
              authorization.sku !== productCode ||
              authorization.customerNo !== customerNo ||
              authorization.consumed === true ||
              expiresAt < Date.now()) {
            throw new HttpsError("permission-denied", "Otorisasi PIN tidak valid atau kedaluwarsa.");
          }
          transaction.update(pinAuthorizationRef, {
            consumed: true,
            consumedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
        });

        await transaksiRef.create(
          {
            uid,

            refId,

            productCode,

            customerNo,

            productName:
              product.name ||
              product.nama ||
              "-",

            amount:
              price,

            status:
              "CREATED",

            balanceDebited:
              false,

            balanceRefunded:
              false,

            createdAt:
              admin.firestore
                .FieldValue
                .serverTimestamp(),

            updatedAt:
              admin.firestore
                .FieldValue
                .serverTimestamp(),
          }
        );

        try {
          await debitUserBalanceForEdpoin(
            {
              transactionRef:
                transaksiRef,

              uid,

              amount:
                price,

              productCode,

              customerNo,
            }
          );
        } catch (error) {
          await transaksiRef.set(
            {
              status:
                "FAILED",

              failureReason:
                error.message,

              updatedAt:
                admin.firestore
                  .FieldValue
                  .serverTimestamp(),
            },
            {
              merge:
                true,
            }
          );

          switch (
            error.message
          ) {
            case "USER_NOT_FOUND":
              throw new HttpsError(
                "not-found",
                "Akun pengguna tidak ditemukan."
              );

            case "ACCOUNT_DISABLED":
              throw new HttpsError(
                "permission-denied",
                "Akun dinonaktifkan dan tidak dapat melakukan transaksi."
              );

            case "INVALID_BALANCE":
              throw new HttpsError(
                "failed-precondition",
                "Saldo pengguna tidak valid."
              );

            case "INSUFFICIENT_BALANCE":
              throw new HttpsError(
                "failed-precondition",
                "Saldo DesaPay tidak mencukupi."
              );

            case "INVALID_DEBIT_AMOUNT":
              throw new HttpsError(
                "failed-precondition",
                "Nominal transaksi tidak valid."
              );

            default:
              throw new HttpsError(
                "internal",
                "Gagal mengamankan saldo transaksi."
              );
          }
        }

        await transaksiRef.set(
          {
            status:
              "PROCESSING",

            updatedAt:
              admin.firestore
                .FieldValue
                .serverTimestamp(),
          },
          {
            merge:
              true,
          }
        );

        const {
          username,
          apiKey,
        } =
          edpoinCredentials();

        const result =
          await edpoinRequest(
            "transaction",
            {
              username,

              api_key:
                apiKey,

              product_code:
                productCode,

              customer_no:
                customerNo,

              ref_id:
                refId,

              amount:
                price,

              sign:
                md5(
                  username +
                    apiKey +
                    refId
                ),
            }
          );

        const resultData =
          result.data ||
          {};

        const providerStatus =
          String(
            resultData.status ||
              result.status ||
              ""
          )
            .trim()
            .toUpperCase();

        if (
          providerStatus ===
            "SUKSES" ||
          providerStatus ===
            "SUCCESS"
        ) {
          await transaksiRef.set(
            {
              status:
                "SUCCESS",

              response:
                resultData,

              providerReference:
                resultData.ref_id ||
                resultData.reference ||
                resultData.sn ||
                null,

              completedAt:
                admin.firestore
                  .FieldValue
                  .serverTimestamp(),

              updatedAt:
                admin.firestore
                  .FieldValue
                  .serverTimestamp(),
            },
            {
              merge:
                true,
            }
          );

          return {
            success:
              true,

            ref_id:
              refId,

            status:
              "SUCCESS",

            response:
              resultData,
          };
        }

        if (
          providerStatus ===
            "GAGAL" ||
          providerStatus ===
            "FAILED" ||
          providerStatus ===
            "FAIL"
        ) {
          const refund =
            await refundEdpoinBalance(
              {
                transactionRef:
                  transaksiRef,

                reason:
                  `Refund transaksi EDPOIN: ${
                    resultData.message ||
                    result.message ||
                    "Provider menyatakan gagal."
                  }`,
              }
            );

          await transaksiRef.set(
            {
              status:
                "FAILED",

              response:
                resultData,

              failureReason:
                resultData.message ||
                result.message ||
                "Transaksi EDPOIN gagal.",

              refunded:
                refund.refunded ===
                  true ||
                refund.reason ===
                  "ALREADY_REFUNDED",

              updatedAt:
                admin.firestore
                  .FieldValue
                  .serverTimestamp(),
            },
            {
              merge:
                true,
            }
          );

          return {
            success:
              false,

            ref_id:
              refId,

            status:
              "FAILED",

            refunded:
              refund.refunded ===
                true ||
              refund.reason ===
                "ALREADY_REFUNDED",

            message:
              resultData.message ||
              result.message ||
              "Transaksi gagal dan saldo telah dikembalikan.",

            response:
              resultData,
          };
        }

        await transaksiRef.set(
          {
            status:
              "PENDING",

            response:
              resultData,

            updatedAt:
              admin.firestore
                .FieldValue
                .serverTimestamp(),
          },
          {
            merge:
              true,
          }
        );

        return {
          success:
            true,

          ref_id:
            refId,

          status:
            "PENDING",

          response:
            resultData,
        };
      } catch (error) {
        if (
          error instanceof
          HttpsError
        ) {
          throw error;
        }

        logger.error(
          "EDPOIN TRANSAKSI GAGAL",
          error
        );

        throw new HttpsError(
          "internal",
          "Transaksi sedang diproses atau gagal terhubung ke provider."
        );
      }
    }
  );


/*
|--------------------------------------------------------------------------
| DESAPAY - PENARIKAN SALDO (ATOMIC + IDEMPOTENT)
|--------------------------------------------------------------------------
*/

const WITHDRAWAL_MAX_AMOUNT = 100000000;

function validateWithdrawalDestination(data) {
  const destinationType = normalizeString(data.destination_type).toUpperCase();
  const destinationName = normalizeString(data.destination_name);
  const destinationAccount = normalizeString(data.destination_account);
  const destinationAccountName = normalizeString(data.destination_account_name);

  if (!["BANK", "E-WALLET"].includes(destinationType)) {
    throw new HttpsError("invalid-argument", "Jenis tujuan harus BANK atau E-WALLET.");
  }
  if (!destinationName || destinationName.length > 100 ||
      !destinationAccount || destinationAccount.length > 100 ||
      !destinationAccountName || destinationAccountName.length > 100) {
    throw new HttpsError("invalid-argument", "Nama layanan, nomor rekening/akun, dan nama pemilik wajib diisi dengan benar.");
  }

  return { destinationType, destinationName, destinationAccount, destinationAccountName };
}

exports.requestWithdrawal = onCall(
  { region: REGION, timeoutSeconds: 30, memory: "256MiB" },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Silakan login terlebih dahulu.");
    }

    const uid = request.auth.uid;
    const data = request.data || {};
    const requestId = normalizeString(data.request_id);
    const amount = toSafeInteger(data.amount);

    if (!/^[A-Za-z0-9_-]{8,80}$/.test(requestId)) {
      throw new HttpsError("invalid-argument", "ID permintaan wajib berupa 8-80 karakter huruf, angka, _ atau -.");
    }
    if (amount === null || amount <= 0 || amount > WITHDRAWAL_MAX_AMOUNT) {
      throw new HttpsError("invalid-argument", "Nominal penarikan tidak valid.");
    }

    const pin = typeof data.pin === "string" ? data.pin.trim() : "";
    if (!/^\d{6}$/.test(pin)) {
      throw new HttpsError("invalid-argument", "PIN transaksi 6 digit wajib diisi untuk penarikan.");
    }

    const destination = validateWithdrawalDestination(data);
    const withdrawalId = `wd-${crypto.createHash("sha256").update(`${uid}:${requestId}`, "utf8").digest("hex")}`;
    const withdrawalRef = db.collection("withdrawal_requests").doc(withdrawalId);
    const userRef = db.collection("users").doc(uid);
    const securityRef = db.collection("user_security").doc(uid);
    const ledgerRef = db.collection("balance_ledger").doc();
    const mutasiRef = db.collection("mutasi_saldo").doc();

    try {
      let pinError = null;
      const result = await db.runTransaction(async (transaction) => {
        pinError = null;
        const existingSnap = await transaction.get(withdrawalRef);
        if (existingSnap.exists) {
          const existing = existingSnap.data() || {};
          const sameRequest = existing.uid === uid &&
            existing.amount === amount &&
            existing.destinationType === destination.destinationType &&
            existing.destinationName === destination.destinationName &&
            existing.destinationAccount === destination.destinationAccount &&
            existing.destinationAccountName === destination.destinationAccountName;

          if (!sameRequest) {
            throw new HttpsError("already-exists", "ID permintaan sudah dipakai untuk data penarikan yang berbeda.");
          }
          return {
            success: true,
            request_id: withdrawalId,
            status: existing.status,
            saldoAkhir: existing.saldoAkhir,
            reused: true,
          };
        }

        const [userSnap, securitySnap] = await Promise.all([
          transaction.get(userRef),
          transaction.get(securityRef),
        ]);
        if (!userSnap.exists) {
          throw new HttpsError("not-found", "Akun pengguna tidak ditemukan.");
        }
        const userData = userSnap.data() || {};
        const accountStatus = normalizeString(userData.status).toUpperCase();
        if (userData.disabled === true || userData.isActive === false ||
            (accountStatus && !["AKTIF", "ACTIVE"].includes(accountStatus))) {
          throw new HttpsError("permission-denied", "Akun pengguna tidak aktif.");
        }
        const kycStatus = normalizeString(userData.kycStatus).toUpperCase();
        if (!["APPROVED", "TERVERIFIKASI"].includes(kycStatus)) {
          throw new HttpsError("failed-precondition", "Verifikasi KYC diperlukan sebelum penarikan saldo.");
        }
        if (!securitySnap.exists || !(securitySnap.data() || {}).pinHash) {
          throw new HttpsError("failed-precondition", "PIN transaksi belum dibuat.");
        }
        const secData = securitySnap.data() || {};
        const nowMs = Date.now();
        const lockedUntil = secData.lockedUntil && typeof secData.lockedUntil.toMillis === "function"
          ? secData.lockedUntil.toMillis()
          : 0;
        if (lockedUntil > nowMs) {
          pinError = "PIN terkunci sementara. Coba lagi nanti.";
          return null;
        }
        const expectedHash = crypto.scryptSync(pin, secData.pinSalt || "", 64);
        const actualHash = Buffer.from(String(secData.pinHash || ""), "hex");
        if (expectedHash.length !== actualHash.length ||
            !crypto.timingSafeEqual(expectedHash, actualHash)) {
          const attempts = (Number.isSafeInteger(secData.failedAttempts) ? secData.failedAttempts : 0) + 1;
          transaction.update(securityRef, {
            failedAttempts: attempts >= 5 ? 0 : attempts,
            lockedUntil: attempts >= 5 ? admin.firestore.Timestamp.fromMillis(nowMs + 15 * 60 * 1000) : null,
          });
          pinError = attempts >= 5
            ? "PIN salah. PIN dikunci selama 15 menit."
            : "PIN salah.";
          return null;
        }
        transaction.update(securityRef, {failedAttempts: 0, lockedUntil: null});

        const balanceBefore = toSafeInteger(userData[BALANCE_FIELD]);
        if (balanceBefore === null || balanceBefore < 0) {
          throw new HttpsError("failed-precondition", "Saldo pengguna tidak valid.");
        }
        if (balanceBefore < amount) {
          throw new HttpsError("failed-precondition", "Saldo tidak mencukupi untuk penarikan.");
        }

        const balanceAfter = balanceBefore - amount;
        const now = admin.firestore.FieldValue.serverTimestamp();

        transaction.update(userRef, {
          [BALANCE_FIELD]: balanceAfter,
          updatedAt: now,
        });
        transaction.create(withdrawalRef, {
          uid,
          requestId,
          amount,
          destinationType: destination.destinationType,
          destinationName: destination.destinationName,
          destinationAccount: destination.destinationAccount,
          destinationAccountName: destination.destinationAccountName,
          status: "PENDING",
          saldoAwal: balanceBefore,
          saldoAkhir: balanceAfter,
          refunded: false,
          createdAt: now,
          updatedAt: now,
        });
        transaction.create(ledgerRef, {
          uid,
          type: "DEBIT",
          amount,
          before: balanceBefore,
          after: balanceAfter,
          reason: "Penahanan saldo untuk permintaan penarikan",
          source: "WITHDRAWAL",
          transactionId: withdrawalId,
          createdAt: now,
        });
        transaction.create(mutasiRef, {
          uid,
          tipe: "KELUAR",
          nominal: amount,
          saldoAwal: balanceBefore,
          saldoAkhir: balanceAfter,
          keterangan: "Saldo ditahan untuk permintaan penarikan",
          sumber: "WITHDRAWAL",
          transactionId: withdrawalId,
          waktu: now,
        });

        return {
          success: true,
          request_id: withdrawalId,
          status: "PENDING",
          saldoAkhir: balanceAfter,
          reused: false,
        };
      });
      if (pinError) {
        throw new HttpsError("permission-denied", pinError);
      }
      return result;
    } catch (error) {
      if (error instanceof HttpsError) throw error;
      logger.error("Permintaan penarikan gagal", error);
      throw new HttpsError("internal", "Permintaan penarikan gagal diproses.");
    }
  }
);

exports.adminReviewWithdrawal = onCall(
  { region: REGION, timeoutSeconds: 30, memory: "256MiB" },
  async (request) => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Admin harus login.");
    }
    if (!(await checkAdmin(request.auth.uid, ["finance","super_admin"], request.auth.token))) {
      throw new HttpsError("permission-denied", "Akses hanya untuk admin.");
    }

    const data = request.data || {};
    const withdrawalId = normalizeString(data.request_id);
    const action = normalizeString(data.action).toUpperCase();
    const reason = normalizeString(data.reason).slice(0, 500);
    const transferProofUrl = normalizeString(
      data.transfer_proof_url || data.transferProofUrl || ""
    ).slice(0, 500);
    const transferReference = normalizeString(
      data.transfer_reference || data.transferReference || ""
    ).slice(0, 128);

    if (!withdrawalId || withdrawalId.length > 180 ||
        !["APPROVE", "REJECT"].includes(action)) {
      throw new HttpsError("invalid-argument", "ID permintaan atau tindakan admin tidak valid.");
    }
    if (action === "APPROVE" && !transferProofUrl && !transferReference) {
      throw new HttpsError("invalid-argument", "Bukti transfer atau nomor referensi wajib diisi untuk menyetujui penarikan.");
    }
    if (transferProofUrl && !/^https:\/\/[^\s]+$/i.test(transferProofUrl)) {
      throw new HttpsError("invalid-argument", "URL bukti transfer tidak valid.");
    }

    const withdrawalRef = db.collection("withdrawal_requests").doc(withdrawalId);
    const ledgerRef = db.collection("balance_ledger").doc();
    const mutasiRef = db.collection("mutasi_saldo").doc();
    const auditRef = db.collection("audit_logs").doc();

    try {
      return await db.runTransaction(async (transaction) => {
        const withdrawalSnap = await transaction.get(withdrawalRef);
        if (!withdrawalSnap.exists) {
          throw new HttpsError("not-found", "Permintaan penarikan tidak ditemukan.");
        }
        const withdrawal = withdrawalSnap.data() || {};
        const targetStatus = action === "APPROVE" ? "APPROVED" : "REJECTED";

        if (withdrawal.status !== "PENDING") {
          if (withdrawal.status === targetStatus) {
            return {
              success: true,
              request_id: withdrawalId,
              status: withdrawal.status,
              refunded: withdrawal.refunded === true,
              reused: true,
            };
          }
          throw new HttpsError("failed-precondition", "Permintaan sudah diproses dan tidak dapat diubah lagi.");
        }

        const now = admin.firestore.FieldValue.serverTimestamp();
        if (action === "APPROVE") {
          transaction.update(withdrawalRef, {
            status: "APPROVED",
            reviewedBy: request.auth.uid,
            reviewedAt: now,
            reviewReason: reason,
            transferProofUrl: transferProofUrl || null,
            transferReference: transferReference || null,
            updatedAt: now,
          });
          transaction.create(auditRef, {
            action: "WITHDRAWAL_APPROVED",
            actorUid: request.auth.uid,
            actorRole: request.auth.token.adminRole,
            targetUid: normalizeString(withdrawal.uid),
            resourceId: withdrawalId,
            before: {status: withdrawal.status},
            after: {
              status: "APPROVED",
              transferProofUrl: transferProofUrl || null,
              transferReference: transferReference || null,
            },
            reason,
            createdAt: now,
          });
          return { success: true, request_id: withdrawalId, status: "APPROVED", refunded: false, reused: false };
        }

        const uid = normalizeString(withdrawal.uid);
        const amount = toSafeInteger(withdrawal.amount);
        if (!uid || amount === null || amount <= 0) {
          throw new HttpsError("failed-precondition", "Data permintaan penarikan tidak valid.");
        }
        if (withdrawal.refunded === true) {
          throw new HttpsError("failed-precondition", "Saldo permintaan ini sudah dikembalikan.");
        }

        const userRef = db.collection("users").doc(uid);
        const userSnap = await transaction.get(userRef);
        if (!userSnap.exists) {
          throw new HttpsError("not-found", "Akun pengguna tidak ditemukan untuk pengembalian saldo.");
        }
        const userData = userSnap.data() || {};
        const balanceBefore = toSafeInteger(userData[BALANCE_FIELD]);
        if (balanceBefore === null || balanceBefore < 0) {
          throw new HttpsError("failed-precondition", "Saldo pengguna tidak valid.");
        }
        const balanceAfter = balanceBefore + amount;
        if (!Number.isSafeInteger(balanceAfter)) {
          throw new HttpsError("failed-precondition", "Saldo hasil pengembalian melampaui batas.");
        }

        transaction.update(userRef, { [BALANCE_FIELD]: balanceAfter, updatedAt: now });
        transaction.update(withdrawalRef, {
          status: "REJECTED",
          refunded: true,
          refundSaldoAwal: balanceBefore,
          refundSaldoAkhir: balanceAfter,
          reviewedBy: request.auth.uid,
          reviewedAt: now,
          reviewReason: reason || "Permintaan penarikan ditolak",
          updatedAt: now,
        });
        transaction.create(ledgerRef, {
          uid,
          type: "CREDIT",
          amount,
          before: balanceBefore,
          after: balanceAfter,
          reason: reason || "Pengembalian saldo penarikan yang ditolak",
          source: "WITHDRAWAL_REFUND",
          transactionId: withdrawalId,
          createdAt: now,
        });
        transaction.create(mutasiRef, {
          uid,
          tipe: "MASUK",
          nominal: amount,
          saldoAwal: balanceBefore,
          saldoAkhir: balanceAfter,
          keterangan: reason || "Pengembalian saldo penarikan yang ditolak",
          sumber: "WITHDRAWAL_REFUND",
          transactionId: withdrawalId,
          waktu: now,
        });
        transaction.create(auditRef, {
          action: "WITHDRAWAL_REJECTED_AND_REFUNDED",
          actorUid: request.auth.uid,
          actorRole: request.auth.token.adminRole,
          targetUid: uid,
          resourceId: withdrawalId,
          amount,
          before: {status: withdrawal.status, balance: balanceBefore},
          after: {status: "REJECTED", balance: balanceAfter},
          reason,
          createdAt: now,
        });

        return { success: true, request_id: withdrawalId, status: "REJECTED", refunded: true, saldoAkhir: balanceAfter, reused: false };
      });
    } catch (error) {
      if (error instanceof HttpsError) throw error;
      logger.error("Review penarikan gagal", error);
      throw new HttpsError("internal", "Status penarikan gagal diperbarui.");
    }
  }
);



/* ------------------------------------------------------------------
 * BELANJAKU CHECKOUT — server-authoritative price/stock/balance.
 * Release gate: settings/belanjaku.releaseEnabled must be true.
 * ------------------------------------------------------------------ */
exports.belanjakuCreateOrder = onCall({ region: REGION }, async (request) => {
  if (!request.auth || !request.auth.uid) {
    throw new HttpsError("unauthenticated", "Silakan login terlebih dahulu.");
  }
  const uid = request.auth.uid;
  const data = request.data || {};
  const paymentMethod = normalizeString(data.paymentMethod).toUpperCase();
  const areaId = normalizeString(data.areaId);
  const address = normalizeString(data.address);
  const phone = normalizeString(data.phone);
  const voucherCode = normalizeString(data.voucherCode).toUpperCase();
  if (voucherCode && !/^[A-Z0-9-]{3,24}$/.test(voucherCode)) {
    throw new HttpsError("invalid-argument", "Kode voucher tidak valid.");
  }
  const items = Array.isArray(data.items) ? data.items : [];
  if (!["COD", "BALANCE"].includes(paymentMethod)) {
    throw new HttpsError("invalid-argument", "Metode pembayaran tidak didukung.");
  }
  if (!areaId || !address || address.length < 8 || !phone || items.length < 1 || items.length > 30) {
    throw new HttpsError("invalid-argument", "Wilayah, alamat lengkap, nomor HP, dan barang wajib diisi.");
  }
  const cleanItems = [];
  const seen = new Set();
  for (const item of items) {
    const productId = normalizeString(item && item.productId);
    const quantity = toSafeInteger(item && item.quantity);
    if (!productId || seen.has(productId) || quantity === null || quantity < 1 || quantity > 100) {
      throw new HttpsError("invalid-argument", "Daftar barang tidak valid.");
    }
    seen.add(productId);
    cleanItems.push({ productId, quantity });
  }
  const userRef = db.collection("users").doc(uid);
  const settingsRef = db.collection("settings").doc("belanjaku");
  const areaRef = db.collection("belanjaku_delivery_areas").doc(areaId);
  const requestId = normalizeString(data.requestId);
  if (!/^[A-Fa-f0-9]{32}$/.test(requestId)) {
    throw new HttpsError("invalid-argument", "ID permintaan checkout tidak valid.");
  }
  const fingerprintData = { paymentMethod, areaId, address, phone, items: cleanItems };
  if (voucherCode) fingerprintData.voucherCode = voucherCode;
  const requestFingerprint = crypto.createHash("sha256")
    .update(JSON.stringify(fingerprintData), "utf8").digest("hex");
  const pinAuthorizationId = normalizeString(data.pinAuthorizationId);
  const orderId = crypto.createHash("sha256").update(uid + ":" + requestId, "utf8").digest("hex");
  const orderRef = db.collection("belanjaku_orders").doc(orderId);
  const voucherRef = voucherCode ? db.collection("belanjaku_vouchers").doc(voucherCode) : null;
  const ledgerRef = db.collection("balance_ledger").doc();
  const mutationRef = db.collection("mutasi_saldo").doc();
  return db.runTransaction(async (tx) => {
    let authorizationRefForConsume = null;
    // Idempotency: retries after a committed request return the original order.
    const existingOrderSnap = await tx.get(orderRef);
    if (existingOrderSnap.exists) {
      const existingOrder = existingOrderSnap.data() || {};
      if (existingOrder.uid !== uid || existingOrder.requestId !== requestId ||
          existingOrder.requestFingerprint !== requestFingerprint) {
        throw new HttpsError("already-exists", "ID checkout sudah digunakan untuk data pesanan berbeda. Mulai checkout baru.");
      }
      return {
        success: true,
        orderId: orderRef.id,
        subtotal: existingOrder.subtotal,
        shippingFee: existingOrder.shippingFee,
        discount: existingOrder.discount || 0,
        voucherCode: existingOrder.voucherCode || "",
        total: existingOrder.total,
        paymentStatus: existingOrder.paymentStatus,
        status: existingOrder.status,
        reused: true,
      };
    }
    if (paymentMethod === "BALANCE") {
      if (!/^[a-f0-9]{64}$/.test(pinAuthorizationId)) {
        throw new HttpsError("failed-precondition", "PIN pembayaran wajib diverifikasi.");
      }
      authorizationRefForConsume = db.collection("pin_authorizations").doc(pinAuthorizationId);
      const authSnap = await tx.get(authorizationRefForConsume);
      const auth = authSnap.exists ? authSnap.data() || {} : {};
      const expiresAt = auth.expiresAt && typeof auth.expiresAt.toMillis === "function" ? auth.expiresAt.toMillis() : 0;
      if (auth.uid !== uid || auth.requestId !== requestId || auth.sku !== "BELANJAKU_BALANCE" ||
          auth.customerNo !== requestFingerprint || auth.consumed === true || expiresAt < Date.now()) {
        throw new HttpsError("permission-denied", "Otorisasi PIN tidak valid atau kedaluwarsa.");
      }
    }
    const settingsSnap = await tx.get(settingsRef);
    const settings = settingsSnap.exists ? settingsSnap.data() || {} : {};
    if (settings.releaseEnabled !== true) {
      throw new HttpsError("failed-precondition", "Belanjaku belum dirilis oleh admin.");
    }
    const areaSnap = await tx.get(areaRef);
    if (!areaSnap.exists || areaSnap.data().isActive !== true) {
      throw new HttpsError("failed-precondition", "Wilayah pengiriman belum tersedia.");
    }
    const userSnap = await tx.get(userRef);
    if (!userSnap.exists) throw new HttpsError("not-found", "Akun pengguna tidak ditemukan.");
    const user = userSnap.data() || {};
    if (user.role !== "user") throw new HttpsError("permission-denied", "Hanya akun pembeli yang dapat membuat pesanan.");
    if (isAccountDisabled(user)) throw new HttpsError("permission-denied", "Akun tidak aktif.");
    const productRefs = cleanItems.map(i => db.collection("belanjaku_products").doc(i.productId));
    const productSnaps = [];
    for (const ref of productRefs) productSnaps.push(await tx.get(ref));
    let total = 0;
    const orderItems = [];
    for (let i = 0; i < cleanItems.length; i++) {
      const requested = cleanItems[i];
      const snap = productSnaps[i];
      if (!snap.exists) throw new HttpsError("not-found", "Salah satu produk tidak ditemukan.");
      const p = snap.data() || {};
      const price = toSafeInteger(p.price);
      const stock = toSafeInteger(p.stock);
      if (p.isActive !== true || p.status !== "available" || price === null || price <= 0 || stock === null || stock < requested.quantity) {
        throw new HttpsError("failed-precondition", "Produk tidak aktif atau stok tidak mencukupi: " + (p.name || requested.productId));
      }
      const lineTotal = price * requested.quantity;
      if (!Number.isSafeInteger(lineTotal) || !Number.isSafeInteger(total + lineTotal)) {
        throw new HttpsError("failed-precondition", "Total pesanan terlalu besar.");
      }
      total += lineTotal;
      orderItems.push({ productId: snap.id, name: String(p.name || ""), unit: String(p.unit || "pcs"), price, quantity: requested.quantity, lineTotal });
    }
    let voucher = null;
    let voucherUsedCount = null;
    if (voucherRef) {
      const voucherSnap = await tx.get(voucherRef);
      if (!voucherSnap.exists) throw new HttpsError("failed-precondition", "Kode voucher tidak ditemukan atau sudah tidak berlaku.");
      voucher = voucherSnap.data() || {};
      const nowMillis = Date.now();
      const startsAt = voucher.startsAt && typeof voucher.startsAt.toMillis === "function" ? voucher.startsAt.toMillis() : 0;
      const endsAt = voucher.endsAt && typeof voucher.endsAt.toMillis === "function" ? voucher.endsAt.toMillis() : 0;
      const usageLimit = toSafeInteger(voucher.usageLimit);
      voucherUsedCount = toSafeInteger(voucher.usedCount);
      const minSubtotal = toSafeInteger(voucher.minSubtotal);
      const value = toSafeInteger(voucher.value);
      if (voucher.isActive !== true || (startsAt && nowMillis < startsAt) ||
          (endsAt && nowMillis > endsAt) || usageLimit === null || voucherUsedCount === null ||
          voucherUsedCount >= usageLimit || minSubtotal === null || total < minSubtotal ||
          value === null || value < 1 || !["AMOUNT", "PERCENT"].includes(voucher.discountType)) {
        throw new HttpsError("failed-precondition", "Voucher tidak berlaku untuk pesanan ini.");
      }
    }
    const shippingFee = Math.max(0, toSafeInteger(settings.shippingFee) ?? 0);
    let discount = 0;
    if (voucher) {
      if (voucher.discountType === "AMOUNT") {
        discount = Math.min(total, toSafeInteger(voucher.value));
      } else {
        const maxDiscount = toSafeInteger(voucher.maxDiscount);
        if (maxDiscount === null || maxDiscount < 1 || voucher.value > 100) {
          throw new HttpsError("failed-precondition", "Pengaturan voucher tidak valid.");
        }
        const percentageDiscount = Number((BigInt(total) * BigInt(voucher.value)) / 100n);
        discount = Math.min(total, percentageDiscount, maxDiscount);
      }
      tx.update(voucherRef, {
        usedCount: voucherUsedCount + 1,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
    }
    const grossTotal = total + shippingFee;
    if (!Number.isSafeInteger(grossTotal)) throw new HttpsError("failed-precondition", "Total pesanan tidak valid.");
    const grandTotal = grossTotal - discount;
    if (!Number.isSafeInteger(grandTotal) || grandTotal < 0) throw new HttpsError("failed-precondition", "Total pesanan tidak valid.");
    for (let i = 0; i < cleanItems.length; i++) {
        const requested = cleanItems[i];
        const product = productSnaps[i].data() || {};
        const stock = toSafeInteger(product.stock);
        tx.update(productRefs[i], {
          stock: stock - requested.quantity,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
          ...(stock === requested.quantity ? { status: "out_of_stock" } : {}),
        });
    }
    if (authorizationRefForConsume) {
      tx.update(authorizationRefForConsume, { consumed: true, consumedAt: admin.firestore.FieldValue.serverTimestamp() });
    }
    const now = admin.firestore.FieldValue.serverTimestamp();
    let balanceBefore = null;
    let balanceAfter = null;
    if (paymentMethod === "BALANCE") {
      balanceBefore = toSafeInteger(user.balance);
      if (balanceBefore === null || balanceBefore < grandTotal) {
        throw new HttpsError("failed-precondition", "Saldo DesaPay tidak mencukupi.");
      }
      balanceAfter = balanceBefore - grandTotal;
      tx.update(userRef, { balance: balanceAfter, updatedAt: now });
      tx.create(ledgerRef, { uid, type: "DEBIT", amount: grandTotal, before: balanceBefore, after: balanceAfter, reason: "Pembayaran Belanjaku", source: "BELANJAKU_ORDER", transactionId: orderRef.id, createdAt: now });
      tx.create(mutationRef, { uid, tipe: "KELUAR", nominal: grandTotal, saldoAwal: balanceBefore, saldoAkhir: balanceAfter, keterangan: "Pembayaran Belanjaku #" + orderRef.id, sumber: "BELANJAKU_ORDER", transactionId: orderRef.id, waktu: now });
    }
    tx.create(orderRef, {
      uid, requestId, requestFingerprint, items: orderItems, itemCount: orderItems.reduce((n, item) => n + item.quantity, 0),
      subtotal: total, shippingFee, total: grandTotal, paymentMethod,
      discount, voucherCode,
      paymentStatus: paymentMethod === "BALANCE" ? "PAID" : "UNPAID",
      status: "NEW", areaId, areaName: String(areaSnap.data().name || ""),
      subdistrict: String(areaSnap.data().subdistrict || ""), address, phone,
      customerName: String(user.nama || user.name || user.displayName || ""),
      createdAt: now, updatedAt: now,
      ...(paymentMethod === "BALANCE" ? { balanceBefore, balanceAfter } : {}),
    });
    return { success: true, orderId: orderRef.id, subtotal: total, shippingFee, discount, voucherCode, total: grandTotal, paymentStatus: paymentMethod === "BALANCE" ? "PAID" : "UNPAID", status: "NEW" };
  });
});

/* BELANJAKU OPS: server-authoritative order lifecycle and courier assignment. */
exports.belanjakuAdminProcessOrder = onCall({ region: REGION }, async (request) => {
  if (!request.auth || !(await checkAdmin(request.auth.uid, ["ops","super_admin"], request.auth.token))) throw new HttpsError("permission-denied", "Hanya admin yang dapat memproses pesanan.");
  const data = request.data || {}, orderId = normalizeString(data.orderId), action = normalizeString(data.action).toUpperCase();
  if (!orderId || !["CONFIRM", "ASSIGN_AUTO", "CANCEL"].includes(action)) throw new HttpsError("invalid-argument", "Pesanan atau tindakan tidak valid.");
  const orderRef = db.collection("belanjaku_orders").doc(orderId);
  if (action === "ASSIGN_AUTO") {
    const os = await orderRef.get();
    if (!os.exists || os.data().status !== "CONFIRMED") throw new HttpsError("failed-precondition", "Pesanan harus dikonfirmasi sebelum penugasan.");
    const order = os.data() || {};
    const [users, activeOrders] = await Promise.all([
      db.collection("users").where("role", "==", "courier").get(),
      db.collection("belanjaku_orders")
        .where("status", "in", ["ASSIGNED", "ACCEPTED", "PICKED_UP", "ON_DELIVERY"])
        .select("courierUid")
        .get(),
    ]);
    const workloadByCourier = new Map();
    for (const activeDoc of activeOrders.docs) {
      const courierUid = (activeDoc.data() || {}).courierUid;
      if (typeof courierUid === "string" && courierUid) {
        workloadByCourier.set(courierUid, (workloadByCourier.get(courierUid) || 0) + 1);
      }
    }
    const candidates = [];
    for (const doc of users.docs) {
      const u = doc.data() || {}, areas = Array.isArray(u.serviceAreaIds) ? u.serviceAreaIds : [];
      if ((u.status && !["Aktif", "active", "ACTIVE"].includes(u.status)) || u.isActive === false || u.disabled === true) continue;
      if (areas.length && !areas.includes(order.areaId)) continue;
      candidates.push({
        uid: doc.id,
        workload: workloadByCourier.get(doc.id) || 0,
        areaMatch: areas.includes(order.areaId) ? 0 : 1,
      });
    }
    candidates.sort((a, b) => a.areaMatch - b.areaMatch || a.workload - b.workload || a.uid.localeCompare(b.uid));
    if (!candidates.length) throw new HttpsError("failed-precondition", "Belum ada kurir aktif yang melayani wilayah ini.");
    const chosen = candidates[0];
    const assignmentAuditRef = db.collection("audit_logs").doc();
    return db.runTransaction(async (tx) => {
      const snap = await tx.get(orderRef);
      if (!snap.exists || snap.data().status !== "CONFIRMED") throw new HttpsError("aborted", "Status pesanan berubah; muat ulang.");
      const previousStatus = snap.data().status;
      const now = admin.firestore.FieldValue.serverTimestamp();
      tx.update(orderRef, { courierUid: chosen.uid, assignedBy: request.auth.uid, assignedAt: now, status: "ASSIGNED", updatedAt: now, assignmentAlgorithm: "AREA_THEN_LOWEST_ACTIVE_WORKLOAD_V1" });
      tx.create(assignmentAuditRef, {
        action: "BELANJAKU_COURIER_ASSIGNED",
        actorUid: request.auth.uid,
        actorRole: request.auth.token.adminRole,
        resourceId: orderId,
        targetUid: chosen.uid,
        before: {status: previousStatus},
        after: {status: "ASSIGNED", courierUid: chosen.uid},
        createdAt: now,
      });
      return { success: true, orderId, courierUid: chosen.uid, workloadBeforeAssignment: chosen.workload };
    });
  }
  const orderAuditRef = db.collection("audit_logs").doc();
  return db.runTransaction(async (tx) => {
    const os = await tx.get(orderRef);
    if (!os.exists) throw new HttpsError("not-found", "Pesanan tidak ditemukan.");
    const order = os.data() || {}, now = admin.firestore.FieldValue.serverTimestamp();
    if (action === "CONFIRM") {
      if (order.status === "CONFIRMED") return { success: true, reused: true, status: order.status };
      if (order.status !== "NEW") throw new HttpsError("failed-precondition", "Hanya pesanan baru yang dapat dikonfirmasi.");
      tx.update(orderRef, { status: "CONFIRMED", confirmedBy: request.auth.uid, confirmedAt: now, updatedAt: now });
      tx.create(orderAuditRef, {
        action: "BELANJAKU_ORDER_CONFIRMED",
        actorUid: request.auth.uid,
        actorRole: request.auth.token.adminRole,
        resourceId: orderId,
        targetUid: normalizeString(order.uid),
        before: {status: order.status},
        after: {status: "CONFIRMED"},
        createdAt: now,
      });
      return { success: true, status: "CONFIRMED" };
    }
    if (["PICKED_UP", "ON_DELIVERY", "DELIVERED", "COMPLETED", "CANCELLED"].includes(order.status)) throw new HttpsError("failed-precondition", "Pesanan sudah terlalu jauh diproses untuk dibatalkan.");
    const items = Array.isArray(order.items) ? order.items : [], refs = items.map(i => db.collection("belanjaku_products").doc(String(i.productId))), snaps = [];
    for (const ref of refs) snaps.push(await tx.get(ref));
    let userRef = null, userSnap = null, before = null, after = null, amount = null;
    if (order.paymentMethod === "BALANCE" && order.paymentStatus === "PAID" && order.refunded !== true) {
      userRef = db.collection("users").doc(String(order.uid)); userSnap = await tx.get(userRef);
      if (!userSnap.exists) throw new HttpsError("failed-precondition", "Akun pembeli tidak ditemukan; refund perlu pemeriksaan admin.");
      before = toSafeInteger((userSnap.data() || {}).balance); amount = toSafeInteger(order.total);
      if (before === null || amount === null || amount <= 0 || !Number.isSafeInteger(before + amount)) throw new HttpsError("failed-precondition", "Data saldo/refund tidak valid.");
      after = before + amount;
    }
    for (let i = 0; i < refs.length; i++) {
      if (!snaps[i].exists) continue;
      const p = snaps[i].data() || {}, qty = toSafeInteger(items[i].quantity), stock = toSafeInteger(p.stock);
      if (qty === null || qty < 1 || stock === null || !Number.isSafeInteger(stock + qty)) throw new HttpsError("failed-precondition", "Stok tidak valid; pembatalan perlu pemeriksaan admin.");
      tx.update(refs[i], { stock: stock + qty, status: "available", updatedAt: now });
    }
    if (userRef) {
      const ledger = db.collection("balance_ledger").doc(), mutation = db.collection("mutasi_saldo").doc();
      tx.update(userRef, { balance: after, updatedAt: now });
      tx.create(ledger, { uid: order.uid, type: "CREDIT", amount, before, after, reason: "Refund pembatalan Belanjaku", source: "BELANJAKU_REFUND", transactionId: orderId, createdAt: now });
      tx.create(mutation, { uid: order.uid, tipe: "MASUK", nominal: amount, saldoAwal: before, saldoAkhir: after, keterangan: "Refund pembatalan Belanjaku #" + orderId, sumber: "BELANJAKU_REFUND", transactionId: orderId, waktu: now });
    }
    tx.update(orderRef, { status: "CANCELLED", paymentStatus: userRef ? "REFUNDED" : order.paymentStatus, refunded: Boolean(userRef), cancelledBy: request.auth.uid, cancelledAt: now, cancelReason: normalizeString(data.reason).slice(0, 300) || "Dibatalkan admin", updatedAt: now });
    tx.create(orderAuditRef, {
      action: "BELANJAKU_ORDER_CANCELLED",
      actorUid: request.auth.uid,
      actorRole: request.auth.token.adminRole,
      resourceId: orderId,
      targetUid: normalizeString(order.uid),
      before: {status: order.status, balance: before},
      after: {status: "CANCELLED", balance: after},
      amount,
      reason: normalizeString(data.reason).slice(0, 300),
      createdAt: now,
    });
    return { success: true, status: "CANCELLED", refunded: Boolean(userRef) };
  });
});

exports.belanjakuCourierUpdateOrder = onCall({ region: REGION }, async (request) => {
  if (!request.auth || !request.auth.uid) throw new HttpsError("unauthenticated", "Silakan login.");
  const uid = request.auth.uid, data = request.data || {}, orderId = normalizeString(data.orderId), action = normalizeString(data.action).toUpperCase();
  if (!orderId || !["ACCEPT", "PICK_UP", "START_DELIVERY", "DELIVER"].includes(action)) throw new HttpsError("invalid-argument", "Tindakan kurir tidak valid.");
  const orderRef = db.collection("belanjaku_orders").doc(orderId), userRef = db.collection("users").doc(uid);
  return db.runTransaction(async (tx) => {
    const us = await tx.get(userRef), os = await tx.get(orderRef);
    if (!us.exists || (us.data() || {}).role !== "courier") throw new HttpsError("permission-denied", "Fitur ini hanya untuk akun kurir.");
    if (!os.exists) throw new HttpsError("not-found", "Pesanan tidak ditemukan.");
    const order = os.data() || {};
    if (order.courierUid !== uid) throw new HttpsError("permission-denied", "Pesanan ini tidak ditugaskan kepada akun Anda.");
    const map = { ACCEPT: ["ASSIGNED", "ACCEPTED"], PICK_UP: ["ACCEPTED", "PICKED_UP"], START_DELIVERY: ["PICKED_UP", "ON_DELIVERY"], DELIVER: ["ON_DELIVERY", "DELIVERED"] }, pair = map[action];
    if (order.status === pair[1]) return { success: true, reused: true, status: pair[1] };
    if (order.status !== pair[0]) throw new HttpsError("failed-precondition", "Urutan status tidak valid; muat ulang pesanan.");
    const now = admin.firestore.FieldValue.serverTimestamp(), update = { status: pair[1], updatedAt: now };
    if (action === "DELIVER") {
      if (order.paymentMethod === "COD") {
        if (data.codCollected !== true) throw new HttpsError("failed-precondition", "Konfirmasi uang COD wajib sebelum menyelesaikan pengantaran.");
        update.paymentStatus = "PAID"; update.codCollectedBy = uid; update.codCollectedAt = now;
      }
      update.deliveredAt = now;
    }
    tx.update(orderRef, update);
    return { success: true, status: pair[1], paymentStatus: action === "DELIVER" && order.paymentMethod === "COD" ? "PAID" : order.paymentStatus };
  });
});
// Admin-only role provisioning. Public registration can only create role=user.
exports.belanjakuAdminSetCourierRole = onCall({ region: REGION }, async (request) => {
  if (!request.auth || !(await checkAdmin(request.auth.uid, ["ops","super_admin"], request.auth.token))) {
    throw new HttpsError("permission-denied", "Hanya admin yang dapat mengatur role kurir.");
  }
  const data = request.data || {};
  const uid = normalizeString(data.uid);
  const makeCourier = data.makeCourier === true;
  const areaIds = Array.isArray(data.serviceAreaIds)
    ? [...new Set(data.serviceAreaIds.filter(v => typeof v === "string").map(v => v.trim()).filter(Boolean))].slice(0, 50)
    : [];
  if (!uid || uid === request.auth.uid) {
    throw new HttpsError("invalid-argument", "UID target tidak valid.");
  }
  const userRef = db.collection("users").doc(uid);
  const courierAuditRef = db.collection("audit_logs").doc();
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(userRef);
    if (!snap.exists) throw new HttpsError("not-found", "Akun pengguna tidak ditemukan.");
    const user = snap.data() || {};
    if (user.role === "admin") throw new HttpsError("failed-precondition", "Role admin tidak dapat diubah melalui fungsi ini.");
    const now = admin.firestore.FieldValue.serverTimestamp();
    if (makeCourier) {
      if (!areaIds.length) throw new HttpsError("invalid-argument", "Pilih minimal satu wilayah layanan untuk kurir.");
      tx.update(userRef, { role: "courier", serviceAreaIds: areaIds, courierApproved: true, courierApprovedBy: request.auth.uid, courierApprovedAt: now, isActive: true, updatedAt: now });
      tx.create(courierAuditRef, {
        action: "BELANJAKU_COURIER_ROLE_GRANTED",
        actorUid: request.auth.uid,
        actorRole: request.auth.token.adminRole,
        targetUid: uid,
        before: {role: user.role || "user"},
        after: {role: "courier", serviceAreaIds: areaIds},
        createdAt: now,
      });
      return { success: true, uid, role: "courier", serviceAreaIds: areaIds };
    }
    tx.update(userRef, { role: "user", serviceAreaIds: admin.firestore.FieldValue.delete(), courierApproved: false, courierRevokedBy: request.auth.uid, courierRevokedAt: now, updatedAt: now });
    tx.create(courierAuditRef, {
      action: "BELANJAKU_COURIER_ROLE_REVOKED",
      actorUid: request.auth.uid,
      actorRole: request.auth.token.adminRole,
      targetUid: uid,
      before: {role: user.role || "courier"},
      after: {role: "user"},
      createdAt: now,
    });
    return { success: true, uid, role: "user" };
  });
});

exports.belanjakuSetRelease = onCall({ region: REGION }, async (request) => {
  if (!request.auth || !(await checkAdmin(request.auth.uid, ["ops","super_admin"], request.auth.token))) {
    throw new HttpsError("permission-denied", "Hanya admin yang dapat merilis Belanjaku.");
  }
  const enabled = request.data && request.data.enabled;
  if (typeof enabled !== "boolean") throw new HttpsError("invalid-argument", "Status rilis tidak valid.");
  const batch = db.batch();
  const now = admin.firestore.FieldValue.serverTimestamp();
  const settingRef = db.collection("settings").doc("belanjaku");
  const auditRef = db.collection("audit_logs").doc();
  batch.set(settingRef, {
    releaseEnabled: enabled,
    releaseUpdatedAt: now,
    releaseUpdatedBy: request.auth.uid,
  }, { merge: true });
  batch.set(auditRef, {
    action: "BELANJAKU_RELEASE_TOGGLED",
    actorUid: request.auth.uid,
    actorRole: request.auth.token.adminRole,
    resourceId: "settings/belanjaku",
    after: {releaseEnabled: enabled},
    createdAt: now,
  });
  await batch.commit();
  return { success: true, releaseEnabled: enabled };
});


// ---------------------------------------------------------------------------
// F3 — Role-scoped daily admin KPIs. Aggregate queries avoid downloading rows.
// ---------------------------------------------------------------------------
exports.adminGetDailyKpis = onCall(
  {region: REGION, timeoutSeconds: 30},
  async (request) => {
    if (!request.auth) {
      throw new HttpsError("unauthenticated", "Admin harus login.");
    }
    const allowed = ["super_admin", "finance", "cs", "marketing", "ops"];
    const isAllowed = await checkAdmin(
      request.auth.uid,
      allowed,
      request.auth.token
    );
    if (!isAllowed) {
      throw new HttpsError("permission-denied", "Role tidak diizinkan membaca KPI.");
    }

    const startMs = Number(request.data && request.data.startAtMs);
    const endMs = Number(request.data && request.data.endAtMs);
    if (!Number.isFinite(startMs) || !Number.isFinite(endMs) ||
        endMs <= startMs || endMs - startMs > 26 * 60 * 60 * 1000 ||
        endMs > Date.now() + 5 * 60 * 1000) {
      throw new HttpsError("invalid-argument", "Rentang tanggal KPI tidak valid.");
    }

    const role = request.auth.token.adminRole;
    const start = admin.firestore.Timestamp.fromMillis(startMs);
    const end = admin.firestore.Timestamp.fromMillis(endMs);
    const result = {role};

    const financeAccess = role === "finance" || role === "super_admin";
    const csAccess = role === "cs" || role === "super_admin";
    const marketingAccess = role === "marketing" || role === "super_admin";
    const opsAccess = role === "ops" || role === "super_admin";

    if (financeAccess) {
      const dayTransactions = db.collection("transactions")
        .where("createdAt", ">=", start)
        .where("createdAt", "<", end);
      const [allCount, failedCount, successfulTotals, pendingWithdrawals] =
        await Promise.all([
          dayTransactions.count().get(),
          dayTransactions.where("status", "==", "FAILED").count().get(),
          dayTransactions.where("status", "==", "SUCCESS").aggregate({
            omzet: admin.firestore.AggregateField.sum("amount"),
            margin: admin.firestore.AggregateField.sum("margin"),
            fee: admin.firestore.AggregateField.sum("fee"),
          }).get(),
          db.collection("withdrawal_requests")
            .where("status", "==", "PENDING").count().get(),
        ]);
      const totals = successfulTotals.data() || {};
      const omzet = Number(totals.omzet || 0);
      const margin = Number(totals.margin || 0);
      const fee = Number(totals.fee || 0);
      result.transactionCount = allCount.data().count || 0;
      result.failedCount = failedCount.data().count || 0;
      result.omzet = Number.isFinite(omzet) ? omzet : 0;
      result.marginNet = Number.isFinite(margin - fee) ? margin - fee : 0;
      result.withdrawalsPending = pendingWithdrawals.data().count || 0;
    }

    if (csAccess) {
      const [complaints, kyc] = await Promise.all([
        db.collection("keluhan_pelanggan")
          .where("status", "==", "Pending").count().get(),
        db.collection("users")
          .where("kycStatus", "==", "Pending").count().get(),
      ]);
      result.complaintsNew = complaints.data().count || 0;
      result.kycPending = kyc.data().count || 0;
    }

    if (marketingAccess) {
      const [promos, banners] = await Promise.all([
        db.collection("promos").count().get(),
        db.collection("banners").count().get(),
      ]);
      result.promosTotal = promos.data().count || 0;
      result.bannersTotal = banners.data().count || 0;
    }

    if (opsAccess) {
      const pendingOrders = await db.collection("belanjaku_orders")
        .where("status", "in", ["CONFIRMED", "ASSIGNED", "PREPARING"])
        .count().get();
      result.belanjakuOrdersPending = pendingOrders.data().count || 0;
    }

    return result;
  }
);


/* F3 Finance: read-only cursor-paginated product catalogue. */
exports.adminListProducts = onCall({region: REGION, timeoutSeconds: 30}, async (request) => {
  if (!request.auth ||
      !(await checkAdmin(request.auth.uid, ["finance", "super_admin"], request.auth.token))) {
    throw new HttpsError("permission-denied", "Akses Harga & Produk hanya untuk Finance atau Super Admin.");
  }
  const data = request.data || {};
  const pageSize = Number(data.pageSize || 25);
  if (!Number.isInteger(pageSize) || pageSize < 1 || pageSize > 50) {
    throw new HttpsError("invalid-argument", "Ukuran halaman produk tidak valid.");
  }
  const cursor = data.cursor == null ? null : String(data.cursor);
  if (cursor !== null && (!cursor || cursor.length > 1500)) {
    throw new HttpsError("invalid-argument", "Cursor produk tidak valid.");
  }
  let query = db.collection("products")
    .orderBy(admin.firestore.FieldPath.documentId(), "asc");
  if (cursor !== null) query = query.startAfter(cursor);
  const snapshot = await query.limit(pageSize + 1).get();
  const page = snapshot.docs.slice(0, pageSize);
  const items = page.map((doc) => {
    const product = doc.data() || {};
    return {
      sku: doc.id,
      name: String(product.product_name || product.productName || product.name || ""),
      category: String(product.category || ""),
      brand: String(product.brand || ""),
      price: Number.isSafeInteger(product.price) ? product.price : null,
      status: String(product.seller_product_status || product.buyer_product_status || product.status || ""),
    };
  });
  return {
    items,
    nextCursor: snapshot.docs.length > pageSize && page.length
      ? page[page.length - 1].id
      : null,
  };
});
