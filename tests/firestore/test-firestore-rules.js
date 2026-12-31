"use strict";

const fs = require("node:fs");
const path = require("node:path");
const test = require("node:test");
const assert = require("node:assert/strict");
const {
  initializeTestEnvironment,
  assertSucceeds,
  assertFails,
} = require("@firebase/rules-unit-testing");
const {doc, setDoc, updateDoc, deleteDoc, getDoc, serverTimestamp} = require("firebase/firestore");
const {ref, uploadBytes} = require("firebase/storage");

const projectId = "demo-desapay-rules";
let env;

test.before(async () => {
  const rules = fs.readFileSync(
      path.join(__dirname, "../../firestore.rules"),
      "utf8",
  );
  env = await initializeTestEnvironment({
    projectId,
    firestore: {rules},
    storage: {rules: fs.readFileSync(path.join(__dirname, "../../storage.rules"), "utf8")},
  });
});


test("Marketing can write valid scheduled banners but cannot use foreign image hosts", async () => {
  const marketing = env.authenticatedContext("banner-marketing", {adminRole: "marketing", firebase: {sign_in_second_factor: "totp"}});
  const db = marketing.firestore();
  const valid = {
    id: "banner-valid",
    title: "Promo akhir pekan",
    subtitle: "Diskon pilihan",
    badge: "HEMAT",
    target: "screen:belanjaku",
    imageUrl: "https://sukqrxsolvukqunrurfw.supabase.co/storage/v1/object/public/home-banners/banner-marketing/banner-valid/123.webp",
    enabled: true,
    order: 1,
    updatedBy: "banner-marketing",
    updatedAt: serverTimestamp(),
    startAt: new Date("2026-12-20T00:00:00Z"),
    endAt: new Date("2026-12-27T23:59:59Z"),
  };
  await assertSucceeds(setDoc(doc(db, "banners/banner-valid"), valid));
  await assertFails(setDoc(doc(db, "banners/banner-foreign"), {
    ...valid,
    id: "banner-foreign",
    imageUrl: "https://example.com/banner.webp",
  }));
  await assertFails(setDoc(doc(db, "banners/banner-bad-window"), {
    ...valid,
    id: "banner-bad-window",
    startAt: new Date("2026-12-28T00:00:00Z"),
    endAt: new Date("2026-12-27T00:00:00Z"),
  }));
});

test("theme config requires Super Admin TOTP and valid HEX tokens", async () => {
  const superAdmin = env.authenticatedContext("theme-super-admin", {
    adminRole: "super_admin",
    firebase: {sign_in_second_factor: "totp"},
  });
  const marketing = env.authenticatedContext("theme-marketing", {adminRole: "marketing", firebase: {sign_in_second_factor: "totp"}});
  const valid = {
    enabled: true,
    live: {enabled: true, tokens: {
      primary: "#0756D8",
      background: "#FFFFFF",
      surface: "#F8FAFC",
      textMain: "#111827",
      success: "#16A34A",
      warning: "#D97706",
      danger: "#DC2626",
      radiusCard: 20,
    }},
    updatedBy: "theme-super-admin",
    updatedAt: serverTimestamp(),
  };
  await assertSucceeds(setDoc(doc(superAdmin.firestore(), "app_config/theme"), valid));
  await assertFails(setDoc(doc(marketing.firestore(), "app_config/theme"), valid));
  await assertFails(setDoc(doc(superAdmin.firestore(), "app_config/theme"), {
    ...valid,
    live: {enabled: true, tokens: {...valid.live.tokens, primary: "red"}},
  }));
});


test("F3 RBAC grants only role-scoped reads while writes remain server-only", async () => {
  await env.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), "pricing_rules/global"), {scope: "global"});
    await setDoc(doc(context.firestore(), "price_history/entry-1"), {sku: "SKU1"});
    await setDoc(doc(context.firestore(), "bank_mutations/bank-1"), {amount: 100});
    await setDoc(doc(context.firestore(), "devices/device-1"), {uid: "device-owner"});
    await setDoc(doc(context.firestore(), "vouchers/DRAFT-RBAC"), {isActive: false});
    await setDoc(doc(context.firestore(), "transactions/tx-cs"), {uid: "customer-1"});
  });
  const finance = env.authenticatedContext("rbac-finance", {adminRole: "finance", firebase: {sign_in_second_factor: "totp"}}).firestore();
  const marketing = env.authenticatedContext("rbac-marketing", {adminRole: "marketing", firebase: {sign_in_second_factor: "totp"}}).firestore();
  const cs = env.authenticatedContext("rbac-cs", {adminRole: "cs", firebase: {sign_in_second_factor: "totp"}}).firestore();
  const ops = env.authenticatedContext("rbac-ops", {adminRole: "ops", firebase: {sign_in_second_factor: "totp"}}).firestore();
  const user = env.authenticatedContext("rbac-user", {role: "user"}).firestore();

  await assertSucceeds(getDoc(doc(finance, "pricing_rules/global")));
  await assertSucceeds(getDoc(doc(finance, "price_history/entry-1")));
  await assertSucceeds(getDoc(doc(finance, "bank_mutations/bank-1")));
  await assertFails(getDoc(doc(finance, "devices/device-1")));

  await assertSucceeds(getDoc(doc(marketing, "vouchers/DRAFT-RBAC")));
  await assertFails(getDoc(doc(marketing, "bank_mutations/bank-1")));

  await assertSucceeds(getDoc(doc(cs, "transactions/tx-cs")));
  await assertFails(getDoc(doc(cs, "pricing_rules/global")));

  await assertSucceeds(getDoc(doc(ops, "devices/device-1")));
  await assertFails(getDoc(doc(ops, "bank_mutations/bank-1")));

  await assertFails(getDoc(doc(user, "pricing_rules/global")));
  await assertFails(getDoc(doc(user, "price_history/entry-1")));
  await assertFails(getDoc(doc(user, "vouchers/DRAFT-RBAC")));
  await assertFails(setDoc(doc(finance, "pricing_rules/client-write"), {value: 1}));
  await assertFails(setDoc(doc(marketing, "vouchers/client-write"), {isActive: true}));
});

test("TOTP admin can manage vouchers while users only read active vouchers", async () => {
  const admin = env.authenticatedContext("voucher-admin", {
    adminRole: "super_admin",
    firebase: {sign_in_second_factor: "totp"},
  }).firestore();
  const user = env.authenticatedContext("voucher-user", {role: "user"}).firestore();
  const voucher = {
    code: "SAFE10", title: "Diskon aman", description: "Promo untuk pengguna",
    discountType: "AMOUNT", value: 1000, maxDiscount: 5000, cashbackCap: 1000,
    minSubtotal: 0, budget: 0, startsAtMs: 0, endsAtMs: 0,
    totalQuota: 100, perUserQuota: 1, status: "ACTIVE", isActive: true,
    skus: [], categories: [], brands: [], memberLevels: [], kycRequirement: "ANY",
    requireKyc: false, newUsersOnly: false, daysOfWeek: [],
    claimedCount: 0, usedCount: 0, reservedCount: 0, reservedBudget: 0,
    redeemedCount: 0, cashbackIssued: 0, discountIssued: 0,
    createdAt: serverTimestamp(), createdBy: "voucher-admin",
    updatedAt: serverTimestamp(), updatedBy: "voucher-admin",
  };
  await assertSucceeds(setDoc(doc(admin, "vouchers/SAFE10"), voucher));
  await assertSucceeds(getDoc(doc(user, "vouchers/SAFE10")));
  await assertFails(setDoc(doc(user, "vouchers/USERWRITE"), voucher));
  await assertSucceeds(updateDoc(doc(admin, "vouchers/SAFE10"), {
    status: "PAUSED", isActive: false, updatedAt: serverTimestamp(), updatedBy: "voucher-admin",
  }));
});

test("published announcements are visible to users and inactive drafts remain private", async () => {
  const admin = env.authenticatedContext("announcement-admin", {
    adminRole: "super_admin",
    firebase: {sign_in_second_factor: "totp"},
  }).firestore();
  const user = env.authenticatedContext("announcement-user", {role: "user"}).firestore();
  await assertSucceeds(setDoc(doc(admin, "announcements/live"), {
    title: "Info DesaPay", message: "Layanan normal", active: true, createdAt: serverTimestamp(),
  }));
  await assertSucceeds(setDoc(doc(admin, "announcements/draft"), {
    title: "Draft", message: "Belum dipublikasikan", active: false, createdAt: serverTimestamp(),
  }));
  await assertSucceeds(getDoc(doc(user, "announcements/live")));
  await assertFails(getDoc(doc(user, "announcements/draft")));
});

test.after(async () => {
  if (env) await env.cleanup();
});

test("legacy users.role=admin cannot write admin collections", async () => {
  const legacy = env.authenticatedContext("legacy-admin", {role: "admin"});
  await assertFails(setDoc(
      doc(legacy.firestore(), "products/legacy-write"),
      {name: "blocked"},
  ));
});

test("custom Super Admin claim without MFA cannot write admin collections", async () => {
  const noMfa = env.authenticatedContext("admin-no-mfa", {
    adminRole: "super_admin",
  });
  await assertFails(setDoc(
      doc(noMfa.firestore(), "products/no-mfa"),
      {name: "blocked"},
  ));
});

test("SMS second factor is not accepted for Super Admin writes", async () => {
  const smsAdmin = env.authenticatedContext("admin-sms-factor", {
    adminRole: "super_admin",
    firebase: {sign_in_second_factor: "phone"},
  });
  await assertFails(setDoc(
      doc(smsAdmin.firestore(), "products/sms-factor-denied"),
      {name: "blocked"},
  ));
});

test("Super Admin with TOTP cannot directly write products or pricing rules", async () => {
  const admin = env.authenticatedContext("admin-mfa", {
    adminRole: "super_admin",
    firebase: {sign_in_second_factor: "totp"},
  });
  await assertFails(setDoc(
      doc(admin.firestore(), "products/direct-write-denied"),
      {name: "blocked"},
  ));
  await assertFails(setDoc(
      doc(admin.firestore(), "pricing_rules/direct-write-denied"),
      {scope: "global", mode: "fixed", value: 100},
  ));
});

test("Firestore profile creation and updates cannot write wallet balances", async () => {
  const user = env.authenticatedContext("wallet-profile-user", {role: "user"});
  const db = user.firestore();
  const profile = {
    uid: "wallet-profile-user",
    nama: "Pengguna",
    name: "Pengguna",
    displayName: "Pengguna",
    email: "wallet-profile@example.test",
    phone: "081234567890",
    poin: 0,
    member: "Silver",
    role: "user",
    fotoProfil: "",
    fotoKtp: "",
    fotoSelfie: "",
    photoUrl: "",
    ktpUrl: "",
    selfieUrl: "",
    kycStatus: "BELUM",
    status: "Aktif",
    createdAt: serverTimestamp(),
    updatedAt: serverTimestamp(),
  };

  const profileRef = doc(db, "users/wallet-profile-user");
  await assertSucceeds(setDoc(profileRef, profile));
  await assertFails(updateDoc(profileRef, {balance: 500000}));
  await assertFails(updateDoc(profileRef, {ledger_balance: 500000}));
  await assertFails(updateDoc(profileRef, {reserved_balance: 500000}));
  await assertFails(setDoc(doc(db, "users/wallet-profile-with-balance"), {
    ...profile,
    uid: "wallet-profile-with-balance",
    balance: 0,
  }));
});

test("Super Admin cannot directly change user balance or role", async () => {
  await env.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), "users/customer-1"), {
      uid: "customer-1",
      role: "user",
      balance: 1000,
      nama: "Pelanggan",
    });
  });
  const admin = env.authenticatedContext("admin-mfa", {
    adminRole: "super_admin",
    firebase: {sign_in_second_factor: "totp"},
  });
  const userRef = doc(admin.firestore(), "users/customer-1");
  await assertFails(updateDoc(userRef, {balance: 999999}));
  await assertFails(updateDoc(userRef, {role: "admin"}));
  await assertSucceeds(updateDoc(userRef, {nama: "Nama Baru"}));
});

test("ordinary signed-in user cannot read admin-only bank mutations", async () => {
  const user = env.authenticatedContext("ordinary-user", {role: "user"});
  await assertFails(getDoc(doc(user.firestore(), "bank_mutations/private")));
});

test("legacy role-only admin cannot upload Belanjaku product images", async () => {
  const legacy = env.authenticatedContext("legacy-storage-admin", {role: "admin"});
  const file = ref(legacy.storage(), "belanjaku/products/p1/blocked.png");
  await assert.rejects(uploadBytes(file, new Uint8Array([1, 2, 3]), {
    contentType: "image/png",
  }));
});

test("Super Admin without MFA cannot upload Belanjaku product images", async () => {
  const noMfa = env.authenticatedContext("storage-admin-no-mfa", {
    adminRole: "super_admin",
  });
  const file = ref(noMfa.storage(), "belanjaku/products/p1/no-mfa.png");
  await assert.rejects(uploadBytes(file, new Uint8Array([1, 2, 3]), {
    contentType: "image/png",
  }));
});

test("SMS second factor is not accepted for Super Admin Storage writes", async () => {
  const smsAdmin = env.authenticatedContext("storage-admin-sms-factor", {
    adminRole: "super_admin",
    firebase: {sign_in_second_factor: "phone"},
  });
  const file = ref(smsAdmin.storage(), "belanjaku/products/p1/sms-denied.png");
  await assert.rejects(uploadBytes(file, new Uint8Array([1, 2, 3]), {
    contentType: "image/png",
  }));
});

test("Super Admin with MFA can upload valid Belanjaku product images", async () => {
  const admin = env.authenticatedContext("storage-admin-mfa", {
    adminRole: "super_admin",
    firebase: {sign_in_second_factor: "totp"},
  });
  const file = ref(admin.storage(), "belanjaku/products/p1/allowed.png");
  await assertSucceeds(uploadBytes(file, new Uint8Array([1, 2, 3]), {
    contentType: "image/png",
  }));
});

test("Super Admin TOTP cannot create, update, or delete products/pricing rules", async () => {
  const admin = env.authenticatedContext("admin-mfa-write-matrix", {
    adminRole: "super_admin",
    firebase: {sign_in_second_factor: "totp"},
  });
  const firestore = admin.firestore();
  const productRef = doc(firestore, "products/no-direct-write");
  const ruleRef = doc(firestore, "pricing_rules/no-direct-write");
  await assertFails(setDoc(productRef, {name: "blocked"}));
  await assertFails(updateDoc(productRef, {name: "blocked"}));
  await assertFails(deleteDoc(productRef));
  await assertFails(setDoc(ruleRef, {mode: "fixed", value: 100}));
  await assertFails(updateDoc(ruleRef, {value: 200}));
  await assertFails(deleteDoc(ruleRef));
});


test("users can read active vouchers only and cannot write the catalog", async () => {
  await env.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), "vouchers/HEMAT10"), {
      title: "Voucher aktif", status: "ACTIVE", isActive: true,
    });
    await setDoc(doc(context.firestore(), "vouchers/DRAFT10"), {
      title: "Voucher draft", status: "DRAFT", isActive: false,
    });
  });
  const user = env.authenticatedContext("voucher-user", {role: "user"});
  const activeRef = doc(user.firestore(), "vouchers/HEMAT10");
  const draftRef = doc(user.firestore(), "vouchers/DRAFT10");
  await assertSucceeds(getDoc(activeRef));
  await assertFails(getDoc(draftRef));
  await assertFails(setDoc(activeRef, {title: "Voucher palsu"}));
  await assertFails(updateDoc(activeRef, {status: "PAUSED"}));
  await assertFails(deleteDoc(activeRef));
});

test("voucher claims are private to owner and never client-writable", async () => {
  await env.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), "voucher_claims/claim-private"), {
      uid: "voucher-owner", voucherCode: "HEMAT10", status: "CLAIMED",
    });
  });
  const owner = env.authenticatedContext("voucher-owner", {role: "user"});
  const other = env.authenticatedContext("voucher-other", {role: "user"});
  const ownerRef = doc(owner.firestore(), "voucher_claims/claim-private");
  await assertSucceeds(getDoc(ownerRef));
  await assertFails(getDoc(doc(other.firestore(), "voucher_claims/claim-private")));
  await assertFails(setDoc(doc(owner.firestore(), "voucher_claims/claim-new"), {
    uid: "voucher-owner", voucherCode: "HEMAT10", status: "CLAIMED",
  }));
  await assertFails(updateDoc(ownerRef, {status: "REDEEMED"}));
});


test("complaint tickets are owner-readable and only CS can read all tickets", async () => {
  const owner = env.authenticatedContext("complaint-owner", {role: "user"});
  const other = env.authenticatedContext("complaint-other", {role: "user"});
  const cs = env.authenticatedContext("complaint-cs", {adminRole: "cs", firebase: {sign_in_second_factor: "totp"}});
  const ticket = doc(owner.firestore(), "keluhan_pelanggan/ticket-owner");
  await assertSucceeds(setDoc(ticket, {
    uid: "complaint-owner",
    namaUser: "Pemilik",
    phoneUser: "-",
    pesan: "Transaksi saya gagal",
    kategori: "transaksi_gagal",
    status: "Pending",
    waktuMasuk: new Date(),
    attachmentPaths: [],
  }));
  await assertSucceeds(getDoc(ticket));
  await assertFails(getDoc(doc(other.firestore(), "keluhan_pelanggan/ticket-owner")));
  await assertSucceeds(getDoc(doc(cs.firestore(), "keluhan_pelanggan/ticket-owner")));
  await assertFails(updateDoc(ticket, {status: "Selesai"}));
});

test("internal CS notes are invisible to users and readable by CS only", async () => {
  await env.withSecurityRulesDisabled(async (context) => {
    await setDoc(doc(context.firestore(), "keluhan_pelanggan/private-ticket"), {
      uid: "private-owner", status: "Pending", pesan: "Keluhan",
    });
    await setDoc(doc(context.firestore(), "keluhan_pelanggan/private-ticket/catatan_internal/n1"), {
      note: "Jangan tampilkan ke pengguna",
    });
  });
  const owner = env.authenticatedContext("private-owner", {role: "user"});
  const cs = env.authenticatedContext("private-cs", {adminRole: "cs", firebase: {sign_in_second_factor: "totp"}});
  const note = doc(owner.firestore(), "keluhan_pelanggan/private-ticket/catatan_internal/n1");
  await assertFails(getDoc(note));
  await assertSucceeds(getDoc(doc(cs.firestore(), "keluhan_pelanggan/private-ticket/catatan_internal/n1")));
  await assertFails(setDoc(doc(cs.firestore(), "keluhan_pelanggan/private-ticket/catatan_internal/n2"), {note: "forbidden"}));
});

test("complaint attachments are owner-only and restricted to small images", async () => {
  const owner = env.authenticatedContext("attachment-owner", {role: "user"});
  const other = env.authenticatedContext("attachment-other", {role: "user"});
  const path = "complaint-attachments/attachment-owner/ticket-1/photo.jpg";
  const file = ref(owner.storage(), path);
  await assertSucceeds(uploadBytes(file, new Uint8Array([1, 2, 3]), {contentType: "image/jpeg"}));
  await assertFails(uploadBytes(ref(other.storage(), path), new Uint8Array([1, 2, 3]), {contentType: "image/jpeg"}));
  await assertFails(uploadBytes(
    ref(owner.storage(), "complaint-attachments/attachment-owner/ticket-1/document.pdf"),
    new Uint8Array([1, 2, 3]), {contentType: "application/pdf"},
  ));
});


test("complaint accepts opaque Supabase transaction references without Firestore lookup", async () => {
  const owner = env.authenticatedContext("tx-owner", {role: "user"});
  const db = owner.firestore();
  await assertSucceeds(setDoc(doc(db, "keluhan_pelanggan/supabase-linked-ticket"), {
    uid: "tx-owner", namaUser: "Owner", phoneUser: "-", pesan: "Keluhan",
    kategori: "transaksi_gagal", status: "Pending", waktuMasuk: new Date(),
    transactionId: "supabase-ppob-ref-001",
  }));
  await assertFails(setDoc(doc(db, "keluhan_pelanggan/invalid-linked-ticket"), {
    uid: "tx-owner", namaUser: "Owner", phoneUser: "-", pesan: "Keluhan",
    kategori: "transaksi_gagal", status: "Pending", waktuMasuk: new Date(),
    transactionId: {id: "not-a-string"},
  }));
});


test("Marketing can create and update valid home menus but cannot delete them", async () => {
  const marketing = env.authenticatedContext("menu-marketing", {adminRole: "marketing", firebase: {sign_in_second_factor: "totp"}});
  const menu = doc(marketing.firestore(), "home_menus/custom-menu");
  await assertSucceeds(setDoc(menu, {
    title: "Layanan Baru",
    iconKey: "grid",
    badgeColor: "#F1F5F9",
    iconColor: "#0A55D6",
    target: "ppob:Data",
    enabled: true,
    order: 25,
    updatedBy: "menu-marketing",
    updatedAt: serverTimestamp(),
  }));
  await assertSucceeds(updateDoc(menu, {title: "Layanan Internet", updatedBy: "menu-marketing", updatedAt: serverTimestamp()}));
  await assertFails(deleteDoc(menu));
});

test("ordinary users and Super Admin without TOTP cannot manage home menus", async () => {
  const user = env.authenticatedContext("menu-ordinary-user", {role: "user"});
  const noMfa = env.authenticatedContext("menu-admin-no-mfa", {
    adminRole: "super_admin",
  });
  const payload = {
    title: "Tidak Boleh",
    iconKey: "grid",
    badgeColor: "#F1F5F9",
    iconColor: "#0A55D6",
    target: "ppob:Data",
    enabled: true,
    order: 1,
    updatedBy: "menu-ordinary-user",
    updatedAt: serverTimestamp(),
  };
  await assertFails(setDoc(doc(user.firestore(), "home_menus/user-write"), payload));
  await assertFails(setDoc(doc(noMfa.firestore(), "home_menus/no-mfa-write"), payload));
});

test("home menu document ID cannot differ from its stored ID", async () => {
  const marketing = env.authenticatedContext("menu-marketing-id-check", {
    adminRole: "marketing",
    firebase: {sign_in_second_factor: "totp"},
  });
  await assertFails(setDoc(
    doc(marketing.firestore(), "home_menus/canonical-id"),
    {
      id: "different-id",
      title: "Menu",
      iconKey: "grid",
      badgeColor: "#F1F5F9",
      iconColor: "#0A55D6",
      target: "screen:belanjaku",
      enabled: true,
      order: 1,
      updatedBy: "menu-marketing-id-check",
      updatedAt: serverTimestamp(),
    },
  ));
});

test("home menu rules reject unsafe targets and non-HTTPS icon URLs", async () => {
  const marketing = env.authenticatedContext("menu-marketing-validation", {
    adminRole: "marketing",
    firebase: {sign_in_second_factor: "totp"},
  });
  const db = marketing.firestore();
  const base = {
    title: "Layanan",
    iconKey: "grid",
    badgeColor: "#F1F5F9",
    iconColor: "#0A55D6",
    target: "screen:unknown",
    enabled: true,
    order: 1,
    updatedBy: "menu-marketing-validation",
    updatedAt: serverTimestamp(),
  };
  await assertFails(setDoc(doc(db, "home_menus/unsafe-target"), base));
  await assertFails(setDoc(doc(db, "home_menus/unsafe-icon"), {
    ...base,
    target: "ppob:Data",
    imageUrl: "http://example.com/icon.png",
  }));
});


test("Super Admin with TOTP can create valid home menus", async () => {
  const superAdmin = env.authenticatedContext("menu-super-admin-totp", {
    adminRole: "super_admin",
    firebase: {sign_in_second_factor: "totp"},
  });
  await assertSucceeds(setDoc(
    doc(superAdmin.firestore(), "home_menus/super-admin-menu"),
    {
      title: "Menu Admin",
      iconKey: "grid",
      badgeColor: "#F1F5F9",
      iconColor: "#0A55D6",
      target: "screen:belanjaku",
      enabled: true,
      order: 26,
      updatedBy: "menu-super-admin-totp",
      updatedAt: serverTimestamp(),
    },
  ));
});
