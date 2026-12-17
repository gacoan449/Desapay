"use strict";

const crypto = require("crypto");
const admin = require("firebase-admin");
const {defineSecret} = require("firebase-functions/params");
const {onDocumentCreated} = require("firebase-functions/v2/firestore");
const {onRequest} = require("firebase-functions/v2/https");
const {onSchedule} = require("firebase-functions/v2/scheduler");
const {trustedPrice, markBelowCostProduct} = require("./pricingFunctions.js");
const {expectedPriceMatches} = require("./transactionPrice.js");
const {isEligible, calculateVoucherBenefit, normalizeVoucherCode, canReserveBudget} = require("./voucherEngine.js");

const db = admin.firestore();
const REGION = "asia-southeast2";
const DIGIFLAZZ_URL = "https://api.digiflazz.com/v1/transaction";
const DIGIFLAZZ_USERNAME = defineSecret("DIGIFLAZZ_USERNAME");
const DIGIFLAZZ_API_KEY = defineSecret("DIGIFLAZZ_API_KEY");
const DIGIFLAZZ_WEBHOOK_SECRET = defineSecret("DIGIFLAZZ_WEBHOOK_SECRET");

function text(value) {
  return typeof value === "string" ? value.trim() : "";
}

function integer(value) {
  const n = Number(value);
  return Number.isSafeInteger(n) ? n : null;
}

function md5(value) {
  return crypto.createHash("md5").update(value, "utf8").digest("hex");
}

function normalizeStatus(value) {
  const status = text(value).toLowerCase();
  if (status === "sukses" || status === "success") return "SUCCESS";
  if (status === "gagal" || status === "failed" || status === "failure") {
    return "FAILED";
  }
  return "PROCESSING";
}

function normalizeRc(value) {
  return text(value);
}

function isAccountDisabled(userData) {
  const data = userData || {};
  const status = text(data.status || data.accountStatus).toLowerCase();
  return data.disabled === true ||
    data.isDisabled === true ||
    data.isBlocked === true ||
    data.isActive === false ||
    ["disabled", "inactive", "blocked", "banned", "suspended", "nonaktif",
      "non-aktif", "non aktif", "tidak aktif", "dinonaktifkan", "diblokir"].includes(status);
}

async function getProduct(sku) {
  const direct = await db.collection("products").doc(sku).get();
  if (direct.exists) return direct;

  const query = await db.collection("products")
      .where("buyer_sku_code", "==", sku).limit(1).get();
  if (!query.empty) return query.docs[0];

  return null;
}

async function debit(requestRef, uid, amount, sku, customerNo) {
  const userRef = db.collection("users").doc(uid);
  const ledgerRef = db.collection("balance_ledger").doc();
  const mutasiRef = db.collection("mutasi_saldo").doc();

  return db.runTransaction(async (tx) => {
    const requestSnap = await tx.get(requestRef);
    if (!requestSnap.exists) throw new Error("TRANSACTION_NOT_FOUND");
    const requestData = requestSnap.data() || {};

    if (requestData.balanceDebited === true) {
      return {debited: false, saldoAkhir: integer(requestData.saldoAkhir) ?? 0};
    }

    const userSnap = await tx.get(userRef);
    if (!userSnap.exists) throw new Error("USER_NOT_FOUND");
    const userData = userSnap.data() || {};
    if (userData.role !== "user" || isAccountDisabled(userData)) {
      throw new Error("ACCOUNT_DISABLED");
    }
    const saldoAwal = integer(userData.balance);
    if (saldoAwal === null || saldoAwal < 0) throw new Error("INVALID_BALANCE");
    if (saldoAwal < amount) throw new Error("INSUFFICIENT_BALANCE");

    const saldoAkhir = saldoAwal - amount;
    tx.update(userRef, {
      balance: saldoAkhir,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    tx.set(ledgerRef, {
      uid, type: "DEBIT", amount, before: saldoAwal, after: saldoAkhir,
      reason: `Pembelian ${sku} ke ${customerNo}`,
      source: "DIGIFLAZZ", transactionId: requestRef.id,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    tx.set(mutasiRef, {
      uid, tipe: "KELUAR", nominal: amount,
      saldoAwal, saldoAkhir,
      keterangan: `Pembelian ${sku} ke ${customerNo}`,
      sumber: "DIGIFLAZZ", transactionId: requestRef.id,
      waktu: admin.firestore.FieldValue.serverTimestamp(),
    });
    tx.update(requestRef, {
      balanceDebited: true,
      balanceRefunded: false,
      amount,
      saldoAwal,
      saldoAkhir,
      debitLedgerId: ledgerRef.id,
      debitMutasiId: mutasiRef.id,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });

    return {debited: true, saldoAkhir};
  });
}

async function refund(requestRef, reason) {
  const ledgerRef = db.collection("balance_ledger").doc();
  const mutasiRef = db.collection("mutasi_saldo").doc();

  return db.runTransaction(async (tx) => {
    const requestSnap = await tx.get(requestRef);
    if (!requestSnap.exists) throw new Error("TRANSACTION_NOT_FOUND");
    const data = requestSnap.data() || {};
    const currentStatus = text(data.status).toUpperCase();

    if (currentStatus === "SUCCESS" || data.balanceRefunded === true) {
      return {refunded: false};
    }
    if (data.balanceDebited !== true) return {refunded: false};

    const uid = text(data.uid);
    const amount = integer(data.amount);
    if (!uid || amount === null || amount <= 0) {
      throw new Error("INVALID_REFUND_DATA");
    }

    const userRef = db.collection("users").doc(uid);
    const userSnap = await tx.get(userRef);
    if (!userSnap.exists) throw new Error("USER_NOT_FOUND");
    const saldoAwal = integer((userSnap.data() || {}).balance);
    if (saldoAwal === null || saldoAwal < 0) throw new Error("INVALID_BALANCE");
    const saldoAkhir = saldoAwal + amount;
    if (!Number.isSafeInteger(saldoAkhir)) throw new Error("BALANCE_OVERFLOW");

    tx.update(userRef, {
      balance: saldoAkhir,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    tx.set(ledgerRef, {
      uid, type: "REFUND", amount, before: saldoAwal, after: saldoAkhir,
      reason: reason || "Refund transaksi Digiflazz",
      source: "DIGIFLAZZ_REFUND", transactionId: requestRef.id,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    tx.set(mutasiRef, {
      uid, tipe: "MASUK", nominal: amount,
      saldoAwal, saldoAkhir,
      keterangan: reason || "Refund transaksi Digiflazz",
      sumber: "DIGIFLAZZ_REFUND", transactionId: requestRef.id,
      waktu: admin.firestore.FieldValue.serverTimestamp(),
    });
    tx.update(requestRef, {
      balanceRefunded: true,
      refundAmount: amount,
      refundSaldoAwal: saldoAwal,
      refundSaldoAkhir: saldoAkhir,
      refundLedgerId: ledgerRef.id,
      refundMutasiId: mutasiRef.id,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });

    return {refunded: true, saldoAkhir};
  });
}

async function writeHistory(requestRef, status, providerData) {
  const snap = await requestRef.get();
  if (!snap.exists) return;
  const data = snap.data() || {};
  const historyRef = db.collection("transactions").doc(requestRef.id);

  await db.runTransaction(async (tx) => {
    const historySnap = await tx.get(historyRef);
    if (historySnap.exists) {
      tx.update(historyRef, {
        status,
        amount: integer(data.trustedPrice) ?? 0,
        sellingPrice: integer(data.trustedPrice) ?? 0,
        providerStatus: providerData.status || null,
        providerRc: providerData.rc || null,
        message: providerData.message || null,
        sn: providerData.sn || null,
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      return;
    }

    tx.set(historyRef, {
      transactionId: requestRef.id,
      requestId: requestRef.id,
      uid: data.uid,
      sku: data.buyer_sku_code || data.sku,
      buyer_sku_code: data.buyer_sku_code || data.sku,
      productName: data.productName || null,
      category: data.category || null,
      customerNo: data.customerNo || data.customer_no || null,
      amount: integer(data.trustedPrice) ?? 0,
      sellingPrice: integer(data.trustedPrice) ?? 0,
      status,
      providerRefId: data.providerRefId || null,
      providerStatus: providerData.status || null,
      providerRc: providerData.rc || null,
      message: providerData.message || null,
      sn: providerData.sn || null,
      createdAt: data.createdAt || admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  });
}

async function notify(uid, title, body, requestId, status) {
  await db.collection("notifications").add({
    uid, title, body, transactionId: requestId, status,
    read: false, createdAt: admin.firestore.FieldValue.serverTimestamp(),
  });
}

async function finalize(requestRef, status, providerData, refundReason) {
  const provider = providerData || {};
  let current = null;
  let shouldProcess = false;
  let needsRefund = false;

  await db.runTransaction(async (tx) => {
    current = null;
    shouldProcess = false;
    needsRefund = false;
    const snap = await tx.get(requestRef);
    if (!snap.exists) return;
    current = snap.data() || {};
    const currentStatus = text(current.status).toUpperCase();

    if (currentStatus === "SUCCESS") return;
    if (currentStatus === "FAILED" &&
        (current.balanceRefunded === true || current.balanceDebited !== true)) return;

    if (status === "SUCCESS") {
      // FAILED/REFUND_PENDING represents an already-decided failure and cannot
      // be overwritten by a delayed provider response.
      if (currentStatus === "FAILED" || currentStatus === "REFUND_PENDING") return;
      const voucherSettlement = await settleVoucherSuccess(tx, current, requestRef.id,
        admin.firestore.FieldValue.serverTimestamp());
      tx.update(requestRef, {
        status: "SUCCESS",
        voucherSettlementStatus: voucherSettlement.status,
        voucherCashbackCredited: voucherSettlement.cashback,
        providerStatus: provider.status || null,
        providerRc: normalizeRc(provider.rc),
        providerMessage: provider.message || null,
        providerSn: provider.sn || null,
        providerData: provider,
        completedAt: admin.firestore.FieldValue.serverTimestamp(),
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      });
      shouldProcess = true;
      return;
    }

    if (status !== "FAILED") return;
    if (currentStatus === "FAILED" && current.balanceRefunded === true) return;
    await settleVoucherFailure(tx, current, requestRef.id, admin.firestore.FieldValue.serverTimestamp());
    needsRefund = current.balanceDebited === true && current.balanceRefunded !== true;
    tx.update(requestRef, {
      status: needsRefund ? "REFUND_PENDING" : "FAILED",
      failureReason: provider.message || refundReason || "Transaksi gagal",
      providerStatus: provider.status || null,
      providerRc: normalizeRc(provider.rc),
      providerMessage: provider.message || null,
      providerSn: provider.sn || null,
      providerData: provider,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      ...(needsRefund ? {} : {completedAt: admin.firestore.FieldValue.serverTimestamp()}),
    });
    shouldProcess = true;
  });

  if (!shouldProcess || !current) return;

  if (status === "FAILED" && needsRefund) {
    try {
      await refund(requestRef, refundReason || provider.message || "Transaksi gagal");
    } catch (error) {
      await requestRef.set({
        status: "REFUND_PENDING",
        refundError: error.message,
        providerStatus: provider.status || null,
        providerRc: normalizeRc(provider.rc),
        providerMessage: provider.message || "Refund gagal diproses",
        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
      }, {merge: true});
      throw error;
    }
    await requestRef.update({
      status: "FAILED",
      balanceRefunded: true,
      completedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  }

  const finalStatus = status === "FAILED" ? "FAILED" : "SUCCESS";
  await releaseActivePurchaseLock(current, requestRef.id);
  await writeHistory(requestRef, finalStatus, provider);
  const title = finalStatus === "SUCCESS" ? "Transaksi berhasil" : "Transaksi gagal";
  const body = finalStatus === "SUCCESS"
    ? `Transaksi ${current.productName || current.buyer_sku_code || "PPOB"} berhasil.`
    : (needsRefund ? "Transaksi gagal. Saldo dikembalikan." : "Transaksi gagal.");
  await notify(current.uid, title, body, requestRef.id, finalStatus);
}

function activePurchaseLockRef(uid, sku, customerNo) {
  const key = crypto.createHash("sha256")
      .update(`${uid}\n${sku}\n${customerNo}`, "utf8").digest("hex");
  return db.collection("active_purchase_locks").doc(key);
}

async function acquireActivePurchaseLock(uid, sku, customerNo, requestId) {
  const lockRef = activePurchaseLockRef(uid, sku, customerNo);
  return db.runTransaction(async (tx) => {
    const lockSnap = await tx.get(lockRef);
    if (lockSnap.exists) {
      const activeId = text((lockSnap.data() || {}).requestId);
      if (activeId && activeId !== requestId) {
        const activeRef = db.collection("transaction_requests").doc(activeId);
        const activeSnap = await tx.get(activeRef);
        const active = activeSnap.exists ? activeSnap.data() || {} : {};
        const status = text(active.status).toUpperCase();
        const terminal = status === "SUCCESS" ||
          (status === "FAILED" && (active.balanceDebited !== true || active.balanceRefunded === true));
        if (!terminal) return false;
      }
    }
    tx.set(lockRef, {uid, sku, customerNo, requestId, updatedAt: admin.firestore.FieldValue.serverTimestamp()});
    return true;
  });
}

async function releaseActivePurchaseLock(data, requestId) {
  const uid = text(data.uid);
  const sku = text(data.buyer_sku_code || data.sku);
  const customerNo = text(data.customerNo || data.customer_no);
  if (!uid || !sku || !customerNo) return;
  const lockRef = activePurchaseLockRef(uid, sku, customerNo);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(lockRef);
    if (snap.exists && text((snap.data() || {}).requestId) === requestId) tx.delete(lockRef);
  });
}

async function sendToDigiflazz(requestData, refId) {
  const username = DIGIFLAZZ_USERNAME.value();
  const apiKey = DIGIFLAZZ_API_KEY.value();
  if (!username || !apiKey) throw new Error("Credential Digiflazz belum dikonfigurasi.");

  const sku = text(requestData.buyer_sku_code || requestData.sku);
  const customerNo = text(requestData.customerNo || requestData.customer_no);
  const body = {
    username,
    buyer_sku_code: sku,
    customer_no: customerNo,
    ref_id: refId,
    sign: md5(username + apiKey + refId),
  };

  const response = await fetch(DIGIFLAZZ_URL, {
    method: "POST",
    headers: {"Content-Type": "application/json"},
    body: JSON.stringify(body),
  });
  const json = await response.json();
  if (!response.ok) throw new Error(`HTTP Digiflazz ${response.status}`);
  return json.data || json;
}

async function consumePurchaseAuthorization(requestRef, data) {
  const token = text(data.pinAuthorizationId);
  if (!token || token.length !== 64) throw new Error("PIN_AUTHORIZATION_REQUIRED");
  const authRef = db.collection("pin_authorizations").doc(token);
  const uid = text(data.uid);
  const sku = text(data.buyer_sku_code || data.sku);
  const customerNo = text(data.customerNo || data.customer_no);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(authRef);
    if (!snap.exists) throw new Error("PIN_AUTHORIZATION_INVALID");
    const auth = snap.data() || {};
    const expiresAt = auth.expiresAt && typeof auth.expiresAt.toMillis === "function" ? auth.expiresAt.toMillis() : 0;
    if (auth.uid !== uid || auth.requestId !== requestRef.id || auth.sku !== sku ||
        auth.customerNo !== customerNo || auth.consumed === true || expiresAt < Date.now()) {
      throw new Error("PIN_AUTHORIZATION_INVALID");
    }
    tx.update(authRef, {consumed: true, consumedAt: admin.firestore.FieldValue.serverTimestamp()});
  });
}

async function reserveVoucherForRequest(requestRef, requestData, userData, productData, sku, trustedPrice) {
  const code = normalizeVoucherCode(requestData.voucherCode);
  const claimId = text(requestData.voucherClaimId);
  if (!claimId || claimId.length !== 64 || !/^[a-f0-9]{64}$/.test(claimId)) {
    throw new Error("VOUCHER_CLAIM_REQUIRED");
  }
  const claimRef = db.collection("voucher_claims").doc(claimId);
  const voucherRef = db.collection("vouchers").doc(code);
  const adminFee = integer(productData.adminFee) ?? 0;
  if (adminFee < 0 || adminFee > trustedPrice) throw new Error("INVALID_VOUCHER_ADMIN_FEE");
  const subtotal = trustedPrice - adminFee;
  return db.runTransaction(async (tx) => {
    const [claimSnap, voucherSnap, currentRequest] = await Promise.all([
      tx.get(claimRef), tx.get(voucherRef), tx.get(requestRef),
    ]);
    if (!claimSnap.exists || !voucherSnap.exists || !currentRequest.exists) {
      throw new Error("VOUCHER_CLAIM_NOT_FOUND");
    }
    const claim = claimSnap.data() || {};
    const voucher = voucherSnap.data() || {};
    if (claim.uid !== requestData.uid || claim.voucherCode !== code ||
        claim.status !== "CLAIMED") {
      throw new Error("VOUCHER_CLAIM_NOT_AVAILABLE");
    }
    const createdAt = userData.createdAt && typeof userData.createdAt.toMillis === "function"
      ? userData.createdAt.toMillis() : 0;
    const isNewUser = createdAt > 0 && Date.now() - createdAt <= 7 * 24 * 60 * 60 * 1000;
    let kycStatus = userData.kycStatus || userData.statusKyc || "";
    if (voucher.kycRequirement === "VERIFIED" || voucher.kycRequirement === "UNVERIFIED" || voucher.requireKyc === true) {
      const kycSnap = await tx.get(db.collection("kyc").doc(String(requestData.uid)));
      const kyc = kycSnap.exists ? (kycSnap.data() || {}) : {};
      kycStatus = kyc.status || kyc.kycStatus || kyc.verificationStatus || kycStatus || "BELUM";
    }
    const eligibility = isEligible(voucher, {
      subtotal,
      user: {
        ...userData,
        member: userData.member || userData.memberLevel || userData.level || "Silver",
        kycStatus,
        isNewUser,
      },
      product: {sku, category: String(productData.category || productData.type || ""), brand: String(productData.brand || "")},
    }, Date.now());
    if (!eligibility.eligible) throw new Error("VOUCHER_NOT_ELIGIBLE_" + eligibility.reason);
    const usedCount = integer(voucher.usedCount) ?? 0;
    const reservedCount = integer(voucher.reservedCount) ?? 0;
    if (usedCount + reservedCount >= voucher.totalQuota) {
      throw new Error("VOUCHER_NOT_ELIGIBLE_QUOTA_EXHAUSTED");
    }
    const benefit = calculateVoucherBenefit(voucher, {subtotal, adminFee});
    if (!Number.isSafeInteger(benefit.payable) || benefit.payable <= 0 ||
        !Number.isSafeInteger(benefit.totalBenefit) || benefit.totalBenefit < 0) {
      throw new Error("VOUCHER_INVALID_PAYABLE");
    }
    const reservedBudget = integer(voucher.reservedBudget) ?? 0;
    const alreadySpent = (integer(voucher.discountIssued) ?? 0) +
      (integer(voucher.cashbackIssued) ?? 0);
    if (!canReserveBudget({
      budget: integer(voucher.budget) ?? 0,
      spent: alreadySpent,
      reserved: reservedBudget,
      benefit: benefit.totalBenefit,
    })) {
      throw new Error("VOUCHER_BUDGET_EXHAUSTED");
    }
    const now = admin.firestore.FieldValue.serverTimestamp();
    tx.update(voucherRef, {
      reservedCount: reservedCount + 1,
      reservedBudget: reservedBudget + benefit.totalBenefit,
      updatedAt: now,
    });
    tx.update(claimRef, {
      status: "RESERVED",
      transactionId: requestRef.id,
      reservedAt: now,
      updatedAt: now,
    });
    tx.update(requestRef, {
      originalTrustedPrice: trustedPrice,
      trustedPrice: benefit.payable,
      amount: benefit.payable,
      sellingPrice: benefit.payable,
      voucherCode: code,
      voucherClaimId: claimId,
      voucherDiscount: benefit.discount,
      voucherCashback: benefit.cashback,
      voucherAdminFeeDiscount: benefit.adminFeeDiscount,
      voucherBudgetReservation: benefit.totalBenefit,
      voucherSettlementStatus: "RESERVED",
      updatedAt: now,
    });
    return {payable: benefit.payable, benefit, code, claimId};
  });
}

async function settleVoucherFailure(tx, current, requestId, now) {
  const claimId = text(current.voucherClaimId);
  if (!claimId) return;
  const claimRef = db.collection("voucher_claims").doc(claimId);
  const claimSnap = await tx.get(claimRef);
  if (!claimSnap.exists) return;
  const claim = claimSnap.data() || {};
  if (claim.status === "RESERVED" && claim.transactionId === requestId) {
    const voucherRef = db.collection("vouchers").doc(String(claim.voucherCode || current.voucherCode || ""));
    const voucherSnap = await tx.get(voucherRef);
    if (voucherSnap.exists) {
      const voucher = voucherSnap.data() || {};
      const reservedCount = integer(voucher.reservedCount) ?? 0;
      const reservedBudget = integer(voucher.reservedBudget) ?? 0;
      const budgetReservation = integer(current.voucherBudgetReservation) ?? 0;
      tx.update(voucherRef, {
        reservedCount: Math.max(0, reservedCount - 1),
        reservedBudget: Math.max(0, reservedBudget - budgetReservation),
        updatedAt: now,
      });
    }
    tx.update(claimRef, {
      status: "CLAIMED",
      transactionId: admin.firestore.FieldValue.delete(),
      releasedAt: now,
      updatedAt: now,
    });
  }
}

async function settleVoucherSuccess(tx, current, requestId, now) {
  const claimId = text(current.voucherClaimId);
  if (!claimId) return {status: "NOT_APPLICABLE", cashback: 0};
  const claimRef = db.collection("voucher_claims").doc(claimId);
  const code = text(current.voucherCode);
  const voucherRef = db.collection("vouchers").doc(code);
  const [claimSnap, voucherSnap] = await Promise.all([tx.get(claimRef), tx.get(voucherRef)]);
  if (!claimSnap.exists || !voucherSnap.exists) return {status: "MANUAL_REVIEW", cashback: 0};
  const claim = claimSnap.data() || {};
  const voucher = voucherSnap.data() || {};
  if (claim.status === "REDEEMED" && claim.transactionId === requestId) {
    return {status: "REDEEMED", cashback: integer(current.voucherCashback) ?? 0};
  }
  if (claim.status !== "RESERVED" || claim.transactionId !== requestId) {
    return {status: "MANUAL_REVIEW", cashback: 0};
  }
  const cashback = integer(current.voucherCashback) ?? 0;
  const usedCount = integer(voucher.usedCount) ?? 0;
  const reservedCount = integer(voucher.reservedCount) ?? 0;
  const nextUsedCount = usedCount + 1;
  const nextVoucherStatus = nextUsedCount >= (integer(voucher.totalQuota) ?? 0)
    ? "EXHAUSTED" : String(voucher.status || "ACTIVE");
  let userRef = null;
  let userSnap = null;
  let before = null;
  let after = null;
  if (cashback > 0) {
    userRef = db.collection("users").doc(String(current.uid || ""));
    userSnap = await tx.get(userRef);
    if (!userSnap.exists) return {status: "MANUAL_REVIEW", cashback: 0};
    before = integer((userSnap.data() || {}).balance);
    if (before === null || before < 0 || !Number.isSafeInteger(before + cashback)) {
      return {status: "MANUAL_REVIEW", cashback: 0};
    }
    after = before + cashback;
  }
  tx.update(claimRef, {
    status: "REDEEMED",
    redeemedAt: now,
    updatedAt: now,
  });
  const discountIssued = (integer(current.voucherDiscount) ?? 0) +
    (integer(current.voucherAdminFeeDiscount) ?? 0);
  tx.update(voucherRef, {
    usedCount: nextUsedCount,
    reservedCount: Math.max(0, reservedCount - 1),
    reservedBudget: Math.max(0, (integer(voucher.reservedBudget) ?? 0) -
      (integer(current.voucherBudgetReservation) ?? 0)),
    redeemedCount: (integer(voucher.redeemedCount) ?? 0) + 1,
    cashbackIssued: (integer(voucher.cashbackIssued) ?? 0) + cashback,
    discountIssued: (integer(voucher.discountIssued) ?? 0) + discountIssued,
    status: nextVoucherStatus,
    isActive: nextVoucherStatus === "ACTIVE",
    updatedAt: now,
  });
  if (userRef) {
    const ledgerRef = db.collection("balance_ledger").doc("voucher-cashback-" + requestId);
    const mutasiRef = db.collection("mutasi_saldo").doc("voucher-cashback-" + requestId);
    tx.update(userRef, {balance: after, updatedAt: now});
    tx.create(ledgerRef, {
      uid: current.uid, type: "CREDIT", amount: cashback, before, after,
      reason: "Cashback voucher " + code, source: "VOUCHER_CASHBACK",
      transactionId: requestId, createdAt: now,
    });
    tx.create(mutasiRef, {
      uid: current.uid, tipe: "MASUK", nominal: cashback, saldoAwal: before,
      saldoAkhir: after, keterangan: "Cashback voucher " + code,
      sumber: "VOUCHER_CASHBACK", transactionId: requestId, waktu: now,
    });
  }
  return {status: "REDEEMED", cashback};
}

async function processRequest(requestRef) {
  const snap = await requestRef.get();
  if (!snap.exists) return;
  const data = snap.data() || {};
  if (text(data.status).toUpperCase() !== "WAITING") return;

  const claimed = await db.runTransaction(async (tx) => {
    const current = await tx.get(requestRef);
    if (!current.exists || text(current.data().status).toUpperCase() !== "WAITING") return false;
    tx.update(requestRef, {
      status: "PROCESSING",
      processingStartedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    return true;
  });
  if (!claimed) return;

  const uid = text(data.uid);
  const sku = text(data.buyer_sku_code || data.sku);
  const customerNo = text(data.customerNo || data.customer_no);
  if (!uid || !sku || !customerNo) {
    await finalize(requestRef, "FAILED", {status: "Gagal", rc: "40", message: "Data transaksi tidak lengkap"}, "Data transaksi tidak lengkap");
    return;
  }

  const userSnap = await db.collection("users").doc(uid).get();
  if (!userSnap.exists || (userSnap.data() || {}).role !== "user" || isAccountDisabled(userSnap.data())) {
    await finalize(requestRef, "FAILED", {status: "Gagal", rc: "AUTH", message: "User tidak valid"}, "User tidak valid");
    return;
  }

  const product = await getProduct(sku);
  if (!product) {
    await finalize(requestRef, "FAILED", {status: "Gagal", rc: "PRODUCT", message: "Produk tidak ditemukan"}, "Produk tidak ditemukan");
    return;
  }
  const trusted = await trustedPrice(product, (userSnap.data() || {}).member || "Silver");
  if (trusted && trusted.reason === "BELOW_COST" && trusted.disableLossProducts === true) {
    await markBelowCostProduct(product);
  }
  const productData = trusted ? trusted.data : {};
  if (!trusted || trusted.price === null || productData.active !== true || productData.isTest === true || productData.providerAvailable === false) {
    await finalize(requestRef, "FAILED", {status: "Gagal", rc: "PRODUCT", message: "Produk tidak tersedia"}, "Produk tidak tersedia");
    return;
  }

  if (!expectedPriceMatches(data.expectedPrice, trusted.price)) {
    await finalize(requestRef, "FAILED", {
      status: "Gagal",
      rc: "PRICE_CHANGED",
      message: "Harga berubah, muat ulang",
    }, "Harga berubah, muat ulang");
    return;
  }

  let chargedPrice = trusted.price;
  if (text(data.voucherCode) || text(data.voucherClaimId)) {
    if (!text(data.voucherCode) || !text(data.voucherClaimId)) {
      await finalize(requestRef, "FAILED", {status: "Gagal", rc: "VOUCHER", message: "Klaim voucher tidak lengkap"}, "Klaim voucher tidak lengkap");
      return;
    }
    try {
      const reservation = await reserveVoucherForRequest(
        requestRef, {...data, uid, buyer_sku_code: sku}, userSnap.data() || {}, productData, sku, trusted.price,
      );
      chargedPrice = reservation.payable;
    } catch (voucherError) {
      await finalize(requestRef, "FAILED", {
        status: "Gagal", rc: "VOUCHER", message: "Voucher tidak berlaku atau tidak dapat digunakan",
      }, voucherError.message);
      return;
    }
  } else {
    await requestRef.update({
      trustedPrice: trusted.price,
      amount: trusted.price,
      sellingPrice: trusted.price,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  }
  await requestRef.update({
    productName: productData.name || productData.nama || data.productName || sku,
    serverValidatedAt: admin.firestore.FieldValue.serverTimestamp(),
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  try {
    await consumePurchaseAuthorization(requestRef, {...data, uid, buyer_sku_code: sku, customerNo});
  } catch (authError) {
    await db.runTransaction(async (tx) => {
      const latest = await tx.get(requestRef);
      if (!latest.exists) return;
      const now = admin.firestore.FieldValue.serverTimestamp();
      await settleVoucherFailure(tx, latest.data() || {}, requestRef.id, now);
      tx.update(requestRef, {
        status: "FAILED",
        providerStatus: "PIN_REQUIRED",
        providerMessage: "Otorisasi PIN tidak valid atau kedaluwarsa. Silakan ulangi pembelian.",
        completedAt: now,
        updatedAt: now,
      });
    });
    await writeHistory(requestRef, "FAILED", {status: "Gagal", rc: "PIN_REQUIRED", message: "Otorisasi PIN tidak valid."});
    return;
  }

  const lockAcquired = await acquireActivePurchaseLock(uid, sku, customerNo, requestRef.id);
  if (!lockAcquired) {
    await finalize(requestRef, "FAILED", {
      status: "Gagal", rc: "DUPLICATE_ACTIVE", message: "Transaksi dengan produk dan nomor tujuan ini masih diproses. Cek status sebelum mencoba lagi.",
    }, "Duplikasi transaksi saat transaksi sebelumnya masih aktif");
    return;
  }

  if (!text(DIGIFLAZZ_USERNAME.value()) || !text(DIGIFLAZZ_API_KEY.value())) {
    await finalize(requestRef, "FAILED", {
      status: "Gagal", rc: "CONFIG", message: "Kredensial provider belum dikonfigurasi.",
    }, "Provider belum dikonfigurasi");
    return;
  }

  const providerRefId = `dp-${Date.now()}-${requestRef.id.slice(0, 16)}`;
  await requestRef.update({
    providerRefId,
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  try {
    await debit(requestRef, uid, chargedPrice, sku, customerNo);
  } catch (error) {
    const message = error.message === "INSUFFICIENT_BALANCE"
      ? "Saldo tidak mencukupi"
      : "Transaksi tidak dapat diproses";
    // Baca status debit terbaru dan gunakan finalizer yang mengembalikan saldo
    // bila transaksi debit sebenarnya sudah commit sebelum error jaringan.
    await finalize(requestRef, "FAILED", {
      status: "Gagal", rc: "BALANCE", message,
    }, message);
    return;
  }

  try {
    await requestRef.update({
      providerSubmissionStartedAt: admin.firestore.FieldValue.serverTimestamp(),
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    const provider = await sendToDigiflazz({...data, buyer_sku_code: sku, customerNo}, providerRefId);
    const status = normalizeStatus(provider.status);
    await requestRef.update({
      providerStatus: provider.status || null,
      providerRc: normalizeRc(provider.rc),
      providerMessage: provider.message || null,
      providerSn: provider.sn || null,
      providerData: provider,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });

    if (status === "SUCCESS") {
      await finalize(requestRef, "SUCCESS", provider);
    } else if (status === "FAILED") {
      await finalize(requestRef, "FAILED", provider);
    }
  } catch (error) {
    await requestRef.update({
      status: "PROCESSING",
      providerStatus: "PENDING",
      providerMessage: "Menunggu status provider",
      providerError: error.message,
      updatedAt: admin.firestore.FieldValue.serverTimestamp(),
    });
  }
}

async function handleWebhook(req, res) {
  const rawBody = req.rawBody ? req.rawBody.toString("utf8") : JSON.stringify(req.body || {});
  const received = text(req.get("X-Hub-Signature"));
  const secret = DIGIFLAZZ_WEBHOOK_SECRET.value();
  if (!secret) return res.status(503).send("Webhook secret belum dikonfigurasi");

  const expected = crypto.createHmac("sha1", secret).update(rawBody, "utf8").digest("hex");
  const normalized = received.replace(/^sha1=/i, "").trim().toLowerCase();
  if (!normalized || normalized.length !== expected.length ||
      !crypto.timingSafeEqual(Buffer.from(expected), Buffer.from(normalized))) {
    return res.status(401).send("Invalid signature");
  }

  const payload = req.body && req.body.data ? req.body.data : req.body;
  const refId = text(payload && payload.ref_id);
  if (!refId) return res.status(400).send("Missing ref_id");

  const query = await db.collection("transaction_requests")
      .where("providerRefId", "==", refId).limit(1).get();
  if (query.empty) return res.status(404).send("Transaction not found");

  const requestRef = query.docs[0].ref;
  const status = normalizeStatus(payload.status);
  if (status === "PROCESSING") return res.status(200).send("OK");

  try {
    await finalize(requestRef, status, payload);
    return res.status(200).send("OK");
  } catch (error) {
    return res.status(500).send("Webhook processing failed");
  }
}

exports.processTransactionRequest = onDocumentCreated(
    {
      document: "transaction_requests/{requestId}",
      region: REGION,
      secrets: [DIGIFLAZZ_USERNAME, DIGIFLAZZ_API_KEY],
    },
    async (event) => {
      const requestRef = event.data && event.data.ref;
      if (!requestRef) return;
      try {
        await processRequest(requestRef);
      } catch (error) {
        // Jangan menimpa status refund yang gagal atau status terminal.
        // Jika saldo sudah dipotong dan hasil provider belum pasti, pertahankan
        // transaksi untuk rekonsiliasi; jangan menyatakan gagal/refund secara palsu.
        const latestSnap = await requestRef.get();
        if (!latestSnap.exists) return;
        const latest = latestSnap.data() || {};
        const status = text(latest.status).toUpperCase();

        if (status === "SUCCESS" || status === "FAILED" || status === "REFUND_PENDING") {
          return;
        }

        const balanceWasDebited = latest.balanceDebited === true &&
          latest.balanceRefunded !== true;
        const providerMayHaveReceived = Boolean(latest.providerSubmissionStartedAt);

        if (!providerMayHaveReceived) {
          try {
            await finalize(requestRef, "FAILED", {
              status: "Gagal", rc: "NOT_SENT",
              message: balanceWasDebited
                ? "Transaksi gagal sebelum dikirim ke provider; saldo dikembalikan."
                : "Transaksi gagal sebelum dikirim ke provider.",
            }, "Gagal sebelum pengiriman ke provider");
            return;
          } catch (refundError) {
            await requestRef.update({
              status: balanceWasDebited ? "REFUND_PENDING" : "FAILED",
              refundError: refundError.message,
              providerStatus: "NOT_SENT",
              updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
            return;
          }
        }

        await requestRef.update({
          status: balanceWasDebited ? "PROCESSING" : "FAILED",
          providerStatus: balanceWasDebited
            ? (latest.providerStatus || "PENDING")
            : "SYSTEM_ERROR",
          providerMessage: balanceWasDebited
            ? "Status transaksi sedang diverifikasi. Jangan lakukan pembayaran ulang."
            : "Terjadi kesalahan sistem. Silakan hubungi CS.",
          internalError: error.message,
          updatedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      }
    },
);

async function checkProviderStatus(requestData, refId) {
  const username = DIGIFLAZZ_USERNAME.value();
  const apiKey = DIGIFLAZZ_API_KEY.value();
  if (!username || !apiKey) throw new Error("Credential Digiflazz belum dikonfigurasi.");
  const body = {
    cmd: "status",
    username,
    buyer_sku_code: text(requestData.buyer_sku_code || requestData.sku),
    customer_no: text(requestData.customerNo || requestData.customer_no),
    ref_id: refId,
    sign: md5(username + apiKey + "status" + refId),
  };
  const response = await fetch(DIGIFLAZZ_URL, {
    method: "POST",
    headers: {"Content-Type": "application/json"},
    body: JSON.stringify(body),
  });
  const json = await response.json();
  if (!response.ok) throw new Error("HTTP Digiflazz status " + response.status);
  return json.data || json;
}

exports.reconcileDigiflazzTransactions = onSchedule(
    {
      schedule: "every 5 minutes",
      region: REGION,
      timeZone: "Asia/Jakarta",
      timeoutSeconds: 300,
      memory: "256MiB",
      secrets: [DIGIFLAZZ_USERNAME, DIGIFLAZZ_API_KEY],
    },
    async () => {
      // Buang token PIN sekali pakai yang sudah kedaluwarsa agar koleksi tidak tumbuh tanpa batas.
      const expiredAuthorizations = await db.collection("pin_authorizations")
          .where("expiresAt", "<", admin.firestore.Timestamp.fromMillis(Date.now()))
          .limit(200).get();
      if (!expiredAuthorizations.empty) {
        const cleanupBatch = db.batch();
        expiredAuthorizations.docs.forEach((authorization) => cleanupBatch.delete(authorization.ref));
        await cleanupBatch.commit();
      }

      const snap = await db.collection("transaction_requests")
          .where("status", "in", ["PROCESSING", "REFUND_PENDING"])
          .limit(100).get();
      const now = Date.now();
      for (const doc of snap.docs) {
        const data = doc.data() || {};
        const status = text(data.status).toUpperCase();
        try {
          if (status === "REFUND_PENDING") {
            await finalize(doc.ref, "FAILED", data.providerData || {
              status: data.providerStatus || "Gagal",
              rc: data.providerRc || "REFUND_RETRY",
              message: data.providerMessage || data.refundError || "Mencoba ulang pengembalian saldo",
            }, "Percobaan ulang refund otomatis");
            continue;
          }

          const submitted = data.providerSubmissionStartedAt &&
            typeof data.providerSubmissionStartedAt.toMillis === "function"
            ? data.providerSubmissionStartedAt.toMillis() : 0;
          if (!submitted) {
            const processingStarted = data.processingStartedAt &&
              typeof data.processingStartedAt.toMillis === "function"
              ? data.processingStartedAt.toMillis() : 0;
            if (processingStarted && now - processingStarted >= 5 * 60 * 1000) {
              // Tidak ada timestamp pengiriman provider: aman menyelesaikan request
              // yang macet sebelum submission; finalize melakukan refund bila sudah debit.
              await finalize(doc.ref, "FAILED", {
                status: "Gagal",
                rc: "NOT_SUBMITTED",
                message: "Request macet sebelum pengiriman ke provider; saldo diselesaikan otomatis.",
              }, "Request macet sebelum submission provider");
            }
            continue;
          }
          if (now - submitted < 5 * 60 * 1000) continue;
          if (!data.providerRefId) continue;

          const provider = await checkProviderStatus(data, text(data.providerRefId));
          const resultStatus = normalizeStatus(provider.status);
          if (resultStatus === "SUCCESS") {
            await finalize(doc.ref, "SUCCESS", provider);
          } else if (resultStatus === "FAILED") {
            await finalize(doc.ref, "FAILED", provider, provider.message || "Provider mengonfirmasi transaksi gagal");
          } else {
            await doc.ref.update({
              lastReconciledAt: admin.firestore.FieldValue.serverTimestamp(),
              providerStatus: provider.status || data.providerStatus || "PENDING",
              providerRc: normalizeRc(provider.rc) || data.providerRc || null,
              updatedAt: admin.firestore.FieldValue.serverTimestamp(),
            });
          }
        } catch (error) {
          loggerError("Rekonsiliasi transaksi gagal", {requestId: doc.id, message: error.message});
        }
      }
    },
);

function loggerError(message, details) {
  console.error(message, details);
}

exports.digiflazzWebhook = onRequest(
    {region: REGION, secrets: [DIGIFLAZZ_WEBHOOK_SECRET]},
    handleWebhook,
);
