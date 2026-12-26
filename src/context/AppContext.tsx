import React, { createContext, useContext, useEffect, useMemo, useState } from 'react';
import {
  SEED_ANNOUNCEMENTS,
  SEED_AUDIT_LOGS,
  SEED_BANNERS,
  SEED_BELANJAKU_PRODUCTS,
  SEED_COMPLAINTS,
  SEED_DELIVERY_AREAS,
  SEED_HOME_BLOCKS,
  SEED_HOME_MENUS,
  SEED_NOTIFICATIONS,
  SEED_ORDERS,
  SEED_PPOB_PRODUCTS,
  SEED_TOPUPS,
  SEED_TRANSACTIONS,
  SEED_USERS,
  SEED_VOUCHERS,
  SEED_WITHDRAWALS,
} from '../data/seed';
import type {
  ActiveSurface,
  AiChatActionTarget,
  AiChatConfig,
  AiChatMessage,
  AiChatPackage,
  AiChatThread,
  AiChatTone,
  AnnouncementItem,
  AppUser,
  AuditLogItem,
  BelanjakuOrder,
  BelanjakuOrderStatus,
  BelanjakuProduct,
  CartItem,
  ComplaintItem,
  DeliveryArea,
  HomeBanner,
  HomeBlock,
  HomeMenuItem,
  NotificationDelivery,
  NotificationItem,
  PpobProduct,
  TopupRequest,
  TransactionRecord,
  UserRole,
  VoucherItem,
  WithdrawalRequest,
} from '../types/desapay';
import { normalizePhoneID } from '../utils/format';

const STORAGE_KEY = 'desapay_web_state_v1';

interface PersistedState {
  users: AppUser[];
  activeUserId: string;
  activeAdminRole: Exclude<UserRole, 'user' | 'courier'>;
  homeMenus: HomeMenuItem[];
  banners: HomeBanner[];
  homeBlocks: HomeBlock[];
  ppobProducts: PpobProduct[];
  transactions: TransactionRecord[];
  withdrawals: WithdrawalRequest[];
  topups: TopupRequest[];
  notifications: NotificationItem[];
  notificationDeliveries: NotificationDelivery[];
  complaints: ComplaintItem[];
  deliveryAreas: DeliveryArea[];
  belanjakuProducts: BelanjakuProduct[];
  vouchers: VoucherItem[];
  orders: BelanjakuOrder[];
  announcements: AnnouncementItem[];
  auditLogs: AuditLogItem[];
  cart: CartItem[];
  aiChatConfig: AiChatConfig;
  aiQuotaDate: string;
  aiQuotaUsed: number;
  aiBonusBalance: number;
  aiPackages: AiChatPackage[];
  aiChatThreads: AiChatThread[];
  activeAiThreadId: string | null;
}

function getJakartaDateString(): string {
  return new Date(Date.now() + 7 * 3600 * 1000).toISOString().slice(0, 10);
}

const DEFAULT_AI_CHAT_CONFIG: AiChatConfig = {
  enabled: true,
  dailyLimit: 20,
  maxContextMessages: 6,
  maxOutputTokens: 180,
  defaultTone: 'santai',
  maintenanceMessage:
    'Sahabat DesaPay sedang istirahat sebentar untuk perawatan. Silakan coba lagi nanti ya.',
};

const DEFAULT_AI_PACKAGES: AiChatPackage[] = [
  {
    id: 'ai-pack-hemat',
    name: 'Hemat',
    priceIdr: 1000,
    extraChats: 30,
    tagline: 'Pas buat lanjut curhat santai',
    active: true,
  },
  {
    id: 'ai-pack-santai',
    name: 'Santai',
    priceIdr: 2500,
    extraChats: 100,
    tagline: 'Paling dipilih · tidak hangus harian',
    active: true,
  },
  {
    id: 'ai-pack-puas',
    name: 'Puas',
    priceIdr: 5000,
    extraChats: 250,
    tagline: 'Paling hemat per percakapan',
    active: true,
  },
];

function loadInitialState(): PersistedState {
  const fallback: PersistedState = {
    users: SEED_USERS,
    activeUserId: 'usr-budi',
    activeAdminRole: 'super_admin',
    homeMenus: SEED_HOME_MENUS,
    banners: SEED_BANNERS,
    homeBlocks: SEED_HOME_BLOCKS,
    ppobProducts: SEED_PPOB_PRODUCTS,
    transactions: SEED_TRANSACTIONS,
    withdrawals: SEED_WITHDRAWALS,
    topups: SEED_TOPUPS,
    notifications: SEED_NOTIFICATIONS,
    notificationDeliveries: [],
    complaints: SEED_COMPLAINTS,
    deliveryAreas: SEED_DELIVERY_AREAS,
    belanjakuProducts: SEED_BELANJAKU_PRODUCTS,
    vouchers: SEED_VOUCHERS,
    orders: SEED_ORDERS,
    announcements: SEED_ANNOUNCEMENTS,
    auditLogs: SEED_AUDIT_LOGS,
    cart: [],
    aiChatConfig: DEFAULT_AI_CHAT_CONFIG,
    aiQuotaDate: getJakartaDateString(),
    aiQuotaUsed: 0,
    aiBonusBalance: 0,
    aiPackages: DEFAULT_AI_PACKAGES,
    aiChatThreads: [],
    activeAiThreadId: null,
  };
  try {
    const raw = window.localStorage.getItem(STORAGE_KEY);
    if (!raw) return fallback;
    const parsed = JSON.parse(raw) as Partial<PersistedState>;
    const today = getJakartaDateString();
    const isSameDay = parsed.aiQuotaDate === today;
    return {
      ...fallback,
      ...parsed,
      aiChatConfig: { ...DEFAULT_AI_CHAT_CONFIG, ...(parsed.aiChatConfig ?? {}) },
      aiQuotaDate: today,
      aiQuotaUsed: isSameDay ? Number(parsed.aiQuotaUsed ?? 0) : 0,
      aiBonusBalance: Math.max(0, Number(parsed.aiBonusBalance ?? 0)),
      aiPackages:
        Array.isArray(parsed.aiPackages) && parsed.aiPackages.length > 0
          ? parsed.aiPackages
          : DEFAULT_AI_PACKAGES,
      aiChatThreads: Array.isArray(parsed.aiChatThreads) ? parsed.aiChatThreads : [],
      activeAiThreadId: parsed.activeAiThreadId ?? null,
    };
  } catch {
    return fallback;
  }
}

export interface ToastMessage {
  id: string;
  text: string;
  tone: 'success' | 'error' | 'info';
}

interface AppContextValue {
  state: PersistedState;
  currentUser: AppUser;
  courierUser: AppUser;
  surface: ActiveSurface;
  setSurface: (surface: ActiveSurface) => void;
  setAdminRole: (role: Exclude<UserRole, 'user' | 'courier'>) => void;
  toast: ToastMessage | null;
  foregroundPush: NotificationItem | null;
  dismissForegroundPush: () => void;
  showToast: (text: string, tone?: 'success' | 'error' | 'info') => void;
  dismissToast: () => void;
  // User actions
  updateProfile: (patch: { name: string; phone: string; address: string }) => void;
  updatePin: (oldPin: string, newPin: string) => { ok: boolean; error?: string };
  verifyPin: (pin: string) => boolean;
  createTopup: (channelName: string, amount: number) => TopupRequest;
  confirmManualTopup: (topupId: string) => void;
  createWithdrawal: (input: {
    method: 'BANK' | 'E-WALLET';
    channel: string;
    accountNumber: string;
    accountName: string;
    amount: number;
  }) => { ok: boolean; error?: string };
  purchasePpob: (product: PpobProduct, target: string) => { ok: boolean; error?: string; trx?: TransactionRecord };
  markNotificationRead: (id: string) => void;
  markAllNotificationsRead: () => void;
  submitComplaint: (subject: string, message: string) => void;
  // Cart & Belanjaku
  addToCart: (productId: string, qty?: number) => void;
  updateCartQty: (productId: string, qty: number) => void;
  clearCart: () => void;
  placeBelanjakuOrder: (input: {
    areaId: string;
    address: string;
    paymentMethod: 'COD' | 'BALANCE';
    voucherCode?: string;
  }) => { ok: boolean; error?: string; order?: BelanjakuOrder };
  // Courier actions
  advanceOrderStatus: (orderId: string, nextStatus: BelanjakuOrderStatus, confirmCod?: boolean) => void;
  // Admin actions
  updatePpobPrice: (code: string, sellPrice: number, adminFee: number, active: boolean) => void;
  updateWithdrawalStatus: (id: string, status: WithdrawalRequest['status'], note?: string) => void;
  replyComplaint: (id: string, reply: string, status: ComplaintItem['status']) => void;
  updateUserRoleOrKyc: (uid: string, patch: Partial<Pick<AppUser, 'role' | 'kycStatus' | 'active'>>) => void;
  toggleBanner: (id: string) => void;
  addBanner: (banner: Omit<HomeBanner, 'id' | 'order'>) => void;
  toggleHomeMenu: (id: string) => void;
  toggleHomeBlock: (id: string) => void;
  moveHomeBlock: (id: string, direction: 'up' | 'down') => void;
  saveVoucher: (
    voucher: VoucherItem,
    isNew: boolean,
    options?: { publishToInbox?: boolean; sendPush?: boolean },
  ) => { ok: boolean; error?: string };
  toggleAnnouncement: (id: string) => void;
  addAnnouncement: (
    input: Omit<AnnouncementItem, 'id' | 'createdAt'>,
    options?: { publishToInbox?: boolean; sendPush?: boolean },
  ) => void;
  publishNotification: (input: {
    category: 'promo' | 'pengumuman' | 'voucher';
    title: string;
    body: string;
    routeTarget?: string;
    sendPush?: boolean;
    idempotencyKey?: string;
  }) => { duplicate: boolean; sentCount: number };
  updateBelanjakuProduct: (id: string, patch: Partial<BelanjakuProduct>) => void;
  assignCourierToOrder: (orderId: string) => void;
  // Sahabat DesaPay AI preview actions
  updateAiChatConfig: (patch: Partial<AiChatConfig>) => void;
  updateAiPackage: (id: string, patch: Partial<AiChatPackage>) => void;
  purchaseAiPackage: (packageId: string) => { ok: boolean; error?: string };
  resetAiQuotaToday: () => void;
  createAiThread: () => string;
  selectAiThread: (threadId: string | null) => void;
  deleteAiThread: (threadId: string) => void;
  togglePinAiThread: (threadId: string) => void;
  appendAiTurn: (input: {
    threadId?: string | null;
    userText: string;
    assistantText: string;
    tone: AiChatTone;
    action?: { label: string; target: AiChatActionTarget };
    saveHistory?: boolean;
  }) => { ok: boolean; threadId?: string; reason?: 'disabled' | 'quota' };
  setAiMessageFeedback: (threadId: string, messageId: string, feedback: 'up' | 'down' | null) => void;
  resetDemoData: () => void;
}

const AppContext = createContext<AppContextValue | null>(null);

export const AppProvider: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const [state, setState] = useState<PersistedState>(loadInitialState);
  const [surface, setSurface] = useState<ActiveSurface>('user');
  const [toast, setToast] = useState<ToastMessage | null>(null);
  const [foregroundPush, setForegroundPush] = useState<NotificationItem | null>(null);

  useEffect(() => {
    try {
      window.localStorage.setItem(STORAGE_KEY, JSON.stringify(state));
    } catch {
      // Ignore quota errors in restricted iframe environments
    }
  }, [state]);

  useEffect(() => {
    if (!toast) return;
    const timer = window.setTimeout(() => setToast(null), 3200);
    return () => window.clearTimeout(timer);
  }, [toast]);

  useEffect(() => {
    if (!foregroundPush) return;
    const timer = window.setTimeout(() => setForegroundPush(null), 5500);
    return () => window.clearTimeout(timer);
  }, [foregroundPush]);

  const showToast = (text: string, tone: 'success' | 'error' | 'info' = 'info') => {
    setToast({ id: String(Date.now()), text, tone });
  };

  const currentUser = useMemo(
    () => state.users.find((u) => u.uid === state.activeUserId) ?? state.users[0],
    [state.users, state.activeUserId],
  );

  const courierUser = useMemo(
    () => state.users.find((u) => u.role === 'courier') ?? state.users[0],
    [state.users],
  );

  const appendAudit = (prev: PersistedState, action: string, target: string, detail: string): AuditLogItem[] => {
    const actorUser = prev.users.find((u) => u.role === prev.activeAdminRole) ?? prev.users[0];
    const log: AuditLogItem = {
      id: `aud-${Date.now()}`,
      actor: actorUser.name,
      role: prev.activeAdminRole,
      action,
      target,
      detail,
      createdAt: new Date().toISOString(),
    };
    return [log, ...prev.auditLogs];
  };

  const value: AppContextValue = {
    state,
    currentUser,
    courierUser,
    surface,
    setSurface,
    setAdminRole: (role) => setState((prev) => ({ ...prev, activeAdminRole: role })),
    toast,
    foregroundPush,
    dismissForegroundPush: () => setForegroundPush(null),
    showToast,
    dismissToast: () => setToast(null),

    updateProfile: (patch) => {
      const normalized = normalizePhoneID(patch.phone);
      setState((prev) => ({
        ...prev,
        users: prev.users.map((u) =>
          u.uid === prev.activeUserId
            ? { ...u, name: patch.name.trim() || u.name, phone: normalized || u.phone, address: patch.address.trim() }
            : u,
        ),
      }));
      showToast('Profil berhasil diperbarui.', 'success');
    },

    updatePin: (oldPin, newPin) => {
      if (oldPin !== currentUser.pin) {
        return { ok: false, error: 'PIN lama tidak sesuai.' };
      }
      if (!/^\d{6}$/.test(newPin)) {
        return { ok: false, error: 'PIN baru harus 6 digit angka.' };
      }
      setState((prev) => ({
        ...prev,
        users: prev.users.map((u) =>
          u.uid === prev.activeUserId ? { ...u, pin: newPin, pinConfigured: true } : u,
        ),
      }));
      showToast('PIN transaksi berhasil diubah.', 'success');
      return { ok: true };
    },

    verifyPin: (pin) => pin === currentUser.pin,

    createTopup: (channelName, amount) => {
      const uniqueCode = 100 + Math.floor(Math.random() * 899);
      const topup: TopupRequest = {
        id: `TOP-${Date.now().toString().slice(-6)}`,
        userId: currentUser.uid,
        method: 'MANUAL',
        channelName,
        amount,
        fee: 0,
        total: amount + uniqueCode,
        paymentCode: channelName.includes('BCA')
          ? '0142-01-998811-2'
          : channelName.includes('QRIS')
            ? 'DESAPAY-QRIS-MANUAL'
            : '0081-01-002345-50-7',
        status: 'MENUNGGU_PEMBAYARAN',
        createdAt: new Date().toISOString(),
        expiresAt: new Date(Date.now() + 24 * 3600 * 1000).toISOString(),
      };
      setState((prev) => ({
        ...prev,
        topups: [topup, ...prev.topups],
        notifications: [
          {
            id: `ntf-${Date.now()}`,
            tab: 'transaksi',
            title: 'Invoice Top Up Dibuat',
            body: `Silakan transfer Rp ${topup.total.toLocaleString('id-ID')} ke ${channelName}.`,
            read: false,
            createdAt: new Date().toISOString(),
          },
          ...prev.notifications,
        ],
      }));
      showToast('Invoice top up manual dibuat.', 'info');
      return topup;
    },

    confirmManualTopup: (topupId) => {
      setState((prev) => {
        const target = prev.topups.find((t) => t.id === topupId);
        if (!target || target.status !== 'MENUNGGU_PEMBAYARAN') return prev;
        const trx: TransactionRecord = {
          id: `TRX-${Date.now().toString().slice(-8)}`,
          userId: target.userId,
          userName: currentUser.name,
          title: `Top Up Saldo (${target.channelName})`,
          category: 'TOPUP',
          target: target.paymentCode,
          amount: target.amount,
          adminFee: target.fee,
          total: target.amount,
          status: 'BERHASIL',
          reference: `MAN-${target.id}`,
          note: 'Konfirmasi simulasi lokal.',
          createdAt: new Date().toISOString(),
        };
        return {
          ...prev,
          topups: prev.topups.map((t) => (t.id === topupId ? { ...t, status: 'BERHASIL' } : t)),
          users: prev.users.map((u) =>
            u.uid === target.userId ? { ...u, balance: u.balance + target.amount } : u,
          ),
          transactions: [trx, ...prev.transactions],
          notifications: [
            {
              id: `ntf-${Date.now()}`,
              tab: 'transaksi',
              title: 'Top Up Saldo Berhasil',
              body: `Saldo sebesar Rp ${target.amount.toLocaleString('id-ID')} telah ditambahkan.`,
              read: false,
              createdAt: new Date().toISOString(),
            },
            ...prev.notifications,
          ],
        };
      });
      showToast('Top up berhasil dikonfirmasi (simulasi lokal).', 'success');
    },

    createWithdrawal: (input) => {
      if (input.amount < 20000) {
        return { ok: false, error: 'Minimal penarikan adalah Rp 20.000.' };
      }
      const fee = input.method === 'BANK' ? 2500 : 1000;
      const totalDebit = input.amount;
      if (currentUser.balance < totalDebit) {
        return { ok: false, error: 'Saldo tidak mencukupi untuk penarikan ini.' };
      }
      const wd: WithdrawalRequest = {
        id: `WD-${Date.now().toString().slice(-6)}`,
        userId: currentUser.uid,
        userName: currentUser.name,
        method: input.method,
        channel: input.channel,
        accountNumber: input.accountNumber.trim(),
        accountName: input.accountName.trim(),
        amount: input.amount,
        fee,
        netAmount: input.amount - fee,
        status: 'PENDING',
        createdAt: new Date().toISOString(),
      };
      const trx: TransactionRecord = {
        id: `TRX-WD-${Date.now().toString().slice(-6)}`,
        userId: currentUser.uid,
        userName: currentUser.name,
        title: `Penarikan Saldo ke ${input.channel}`,
        category: 'PENARIKAN',
        target: `${input.channel} · ${input.accountNumber.trim()}`,
        amount: input.amount,
        adminFee: fee,
        total: input.amount,
        status: 'PENDING',
        reference: wd.id,
        note: 'Dana ditahan sementara menunggu proses Finance.',
        createdAt: new Date().toISOString(),
      };
      setState((prev) => ({
        ...prev,
        users: prev.users.map((u) =>
          u.uid === prev.activeUserId ? { ...u, balance: u.balance - totalDebit } : u,
        ),
        withdrawals: [wd, ...prev.withdrawals],
        transactions: [trx, ...prev.transactions],
        notifications: [
          {
            id: `ntf-${Date.now()}`,
            tab: 'transaksi',
            title: 'Pengajuan Penarikan Diproses',
            body: `Penarikan Rp ${input.amount.toLocaleString('id-ID')} ke ${input.channel} menunggu verifikasi.`,
            read: false,
            createdAt: new Date().toISOString(),
          },
          ...prev.notifications,
        ],
      }));
      showToast('Pengajuan penarikan dikirim.', 'success');
      return { ok: true };
    },

    purchasePpob: (product, target) => {
      const cleanTarget = target.trim();
      if (!cleanTarget) {
        return { ok: false, error: 'Masukkan nomor tujuan atau ID pelanggan.' };
      }
      const total = product.sellPrice + product.adminFee;
      if (currentUser.balance < total) {
        return { ok: false, error: 'Saldo DesaPay tidak mencukupi. Silakan Top Up terlebih dahulu.' };
      }
      const trx: TransactionRecord = {
        id: `TRX-${Date.now().toString().slice(-8)}`,
        userId: currentUser.uid,
        userName: currentUser.name,
        title: product.name,
        category: 'PPOB',
        target: cleanTarget,
        amount: product.sellPrice,
        adminFee: product.adminFee,
        total,
        status: 'BERHASIL',
        reference: `SN-${Math.floor(10000000 + Math.random() * 89999999)}`,
        note: 'Transaksi simulasi lokal berhasil diproses.',
        createdAt: new Date().toISOString(),
      };
      setState((prev) => ({
        ...prev,
        users: prev.users.map((u) =>
          u.uid === prev.activeUserId ? { ...u, balance: u.balance - total } : u,
        ),
        transactions: [trx, ...prev.transactions],
        notifications: [
          {
            id: `ntf-${Date.now()}`,
            tab: 'transaksi',
            title: `${product.name} Berhasil`,
            body: `Tujuan ${cleanTarget}. Total Rp ${total.toLocaleString('id-ID')}.`,
            read: false,
            createdAt: new Date().toISOString(),
          },
          ...prev.notifications,
        ],
      }));
      showToast(`${product.name} berhasil!`, 'success');
      return { ok: true, trx };
    },

    markNotificationRead: (id) =>
      setState((prev) => ({
        ...prev,
        notifications: prev.notifications.map((n) => (n.id === id ? { ...n, read: true } : n)),
      })),

    markAllNotificationsRead: () => {
      setState((prev) => ({
        ...prev,
        notifications: prev.notifications.map((n) => ({ ...n, read: true })),
      }));
      showToast('Semua notifikasi ditandai dibaca.', 'info');
    },

    submitComplaint: (subject, message) => {
      const item: ComplaintItem = {
        id: `KLP-${Date.now().toString().slice(-6)}`,
        userId: currentUser.uid,
        userName: currentUser.name,
        subject: subject.trim(),
        message: message.trim(),
        status: 'BARU',
        createdAt: new Date().toISOString(),
      };
      setState((prev) => ({ ...prev, complaints: [item, ...prev.complaints] }));
      showToast('Keluhan terkirim ke tim CS DesaPay.', 'success');
    },

    addToCart: (productId, qty = 1) => {
      setState((prev) => {
        const product = prev.belanjakuProducts.find((p) => p.id === productId);
        if (!product || !product.active) return prev;
        const existing = prev.cart.find((c) => c.productId === productId);
        if (existing) {
          return {
            ...prev,
            cart: prev.cart.map((c) =>
              c.productId === productId
                ? { ...c, quantity: Math.min(product.stock, c.quantity + qty) }
                : c,
            ),
          };
        }
        return { ...prev, cart: [...prev.cart, { productId, quantity: Math.min(product.stock, qty) }] };
      });
      showToast('Produk ditambahkan ke keranjang.', 'success');
    },

    updateCartQty: (productId, qty) => {
      setState((prev) => ({
        ...prev,
        cart:
          qty <= 0
            ? prev.cart.filter((c) => c.productId !== productId)
            : prev.cart.map((c) => (c.productId === productId ? { ...c, quantity: qty } : c)),
      }));
    },

    clearCart: () => setState((prev) => ({ ...prev, cart: [] })),

    placeBelanjakuOrder: (input) => {
      if (state.cart.length === 0) {
        return { ok: false, error: 'Keranjang belanja masih kosong.' };
      }
      const area = state.deliveryAreas.find((a) => a.id === input.areaId && a.enabled);
      if (!area) {
        return { ok: false, error: 'Pilih wilayah pengiriman yang aktif.' };
      }
      if (!input.address.trim()) {
        return { ok: false, error: 'Masukkan alamat lengkap pengiriman.' };
      }
      const items = state.cart
        .map((c) => {
          const p = state.belanjakuProducts.find((pr) => pr.id === c.productId);
          if (!p) return null;
          return { productId: p.id, name: p.name, price: p.price, quantity: c.quantity, unit: p.unit };
        })
        .filter((x): x is NonNullable<typeof x> => x !== null);
      const subtotal = items.reduce((sum, i) => sum + i.price * i.quantity, 0);
      let discount = 0;
      let appliedCode: string | undefined;
      if (input.voucherCode?.trim()) {
        const code = input.voucherCode.trim().toUpperCase();
        const voucher = state.vouchers.find((v) => v.code === code && v.active);
        if (!voucher) {
          return { ok: false, error: 'Kode voucher tidak ditemukan atau tidak aktif.' };
        }
        if (voucher.usedCount >= voucher.quota) {
          return { ok: false, error: 'Kuota voucher sudah habis.' };
        }
        if (subtotal < voucher.minPurchase) {
          return { ok: false, error: `Minimal belanja Rp ${voucher.minPurchase.toLocaleString('id-ID')} untuk voucher ini.` };
        }
        discount =
          voucher.discountType === 'FIXED'
            ? voucher.discountValue
            : Math.min(voucher.maxDiscount, Math.round((subtotal * voucher.discountValue) / 100));
        appliedCode = voucher.code;
      }
      const total = Math.max(0, subtotal + area.fee - discount);
      if (input.paymentMethod === 'BALANCE' && currentUser.balance < total) {
        return { ok: false, error: 'Saldo DesaPay tidak mencukupi. Gunakan metode COD atau Top Up.' };
      }

      const order: BelanjakuOrder = {
        id: `BLJ-${Date.now().toString().slice(-6)}`,
        userId: currentUser.uid,
        customerName: currentUser.name,
        customerPhone: currentUser.phone,
        areaId: area.id,
        areaName: area.name,
        address: input.address.trim(),
        items,
        subtotal,
        deliveryFee: area.fee,
        discount,
        voucherCode: appliedCode,
        total,
        paymentMethod: input.paymentMethod,
        codCollected: false,
        status: 'ASSIGNED',
        courierId: courierUser.uid,
        courierName: courierUser.name,
        createdAt: new Date().toISOString(),
      };

      setState((prev) => ({
        ...prev,
        cart: [],
        orders: [order, ...prev.orders],
        vouchers: appliedCode
          ? prev.vouchers.map((v) => (v.code === appliedCode ? { ...v, usedCount: v.usedCount + 1 } : v))
          : prev.vouchers,
        users:
          input.paymentMethod === 'BALANCE'
            ? prev.users.map((u) => (u.uid === prev.activeUserId ? { ...u, balance: u.balance - total } : u))
            : prev.users,
        transactions: [
          {
            id: `TRX-${order.id}`,
            userId: currentUser.uid,
            userName: currentUser.name,
            title: `Pesanan Belanjaku (${items.length} item)`,
            category: 'BELANJAKU',
            target: `${area.name} · ${input.paymentMethod}`,
            amount: subtotal,
            adminFee: area.fee,
            total,
            status: input.paymentMethod === 'BALANCE' ? 'BERHASIL' : 'PENDING',
            reference: order.id,
            createdAt: order.createdAt,
          },
          ...prev.transactions,
        ],
        notifications: [
          {
            id: `ntf-${Date.now()}`,
            tab: 'transaksi',
            title: `Pesanan ${order.id} Dibuat`,
            body: `Pesanan diteruskan ke kurir ${courierUser.name} (${input.paymentMethod}).`,
            read: false,
            createdAt: new Date().toISOString(),
          },
          ...prev.notifications,
        ],
      }));
      showToast(`Pesanan ${order.id} berhasil dibuat!`, 'success');
      return { ok: true, order };
    },

    advanceOrderStatus: (orderId, nextStatus, confirmCod = false) => {
      setState((prev) => ({
        ...prev,
        orders: prev.orders.map((o) =>
          o.id === orderId
            ? { ...o, status: nextStatus, codCollected: confirmCod ? true : o.codCollected }
            : o,
        ),
        transactions:
          nextStatus === 'DELIVERED'
            ? prev.transactions.map((t) =>
                t.reference === orderId ? { ...t, status: 'BERHASIL' } : t,
              )
            : prev.transactions,
      }));
      showToast(`Status pesanan diperbarui ke ${nextStatus}.`, 'success');
    },

    updatePpobPrice: (code, sellPrice, adminFee, active) => {
      setState((prev) => ({
        ...prev,
        ppobProducts: prev.ppobProducts.map((p) => {
          if (p.code !== code) return p;
          const margin = p.basePrice > 0 ? Number((((sellPrice + adminFee - p.basePrice) / p.basePrice) * 100).toFixed(1)) : 0;
          return { ...p, sellPrice, adminFee, marginPercent: margin, active };
        }),
        auditLogs: appendAudit(
          prev,
          'UPDATE_PRICING',
          code,
          `Harga jual Rp ${sellPrice.toLocaleString('id-ID')}, biaya admin Rp ${adminFee.toLocaleString('id-ID')}, aktif: ${active ? 'ya' : 'tidak'}.`,
        ),
      }));
      showToast(`Harga produk ${code} diperbarui.`, 'success');
    },

    updateWithdrawalStatus: (id, status, note) => {
      setState((prev) => {
        const wd = prev.withdrawals.find((w) => w.id === id);
        if (!wd) return prev;
        const shouldRefund = status === 'REJECTED' && wd.status !== 'REJECTED';
        return {
          ...prev,
          withdrawals: prev.withdrawals.map((w) => (w.id === id ? { ...w, status, note: note ?? w.note } : w)),
          users: shouldRefund
            ? prev.users.map((u) => (u.uid === wd.userId ? { ...u, balance: u.balance + wd.amount } : u))
            : prev.users,
          transactions: prev.transactions.map((t) =>
            t.reference === id
              ? {
                  ...t,
                  status: status === 'COMPLETED' ? 'BERHASIL' : status === 'REJECTED' ? 'GAGAL' : 'PENDING',
                  note: note ?? t.note,
                }
              : t,
          ),
          auditLogs: appendAudit(prev, `WITHDRAWAL_${status}`, id, note ?? `Ubah status penarikan ke ${status}.`),
        };
      });
      showToast(`Status penarikan ${id} diubah ke ${status}.`, 'success');
    },

    replyComplaint: (id, reply, status) => {
      setState((prev) => ({
        ...prev,
        complaints: prev.complaints.map((c) => (c.id === id ? { ...c, reply, status } : c)),
        auditLogs: appendAudit(prev, 'REPLY_COMPLAINT', id, `Status ${status}: ${reply.slice(0, 60)}`),
      }));
      showToast('Balasan keluhan disimpan.', 'success');
    },

    updateUserRoleOrKyc: (uid, patch) => {
      setState((prev) => ({
        ...prev,
        users: prev.users.map((u) => (u.uid === uid ? { ...u, ...patch } : u)),
        auditLogs: appendAudit(prev, 'UPDATE_USER', uid, JSON.stringify(patch)),
      }));
      showToast('Data pengguna diperbarui.', 'success');
    },

    toggleBanner: (id) =>
      setState((prev) => ({
        ...prev,
        banners: prev.banners.map((b) => (b.id === id ? { ...b, enabled: !b.enabled } : b)),
        auditLogs: appendAudit(prev, 'TOGGLE_BANNER', id, 'Mengubah visibilitas banner beranda.'),
      })),

    addBanner: (banner) => {
      setState((prev) => {
        const next: HomeBanner = {
          ...banner,
          id: `bnr-${Date.now()}`,
          order: prev.banners.length,
        };
        return {
          ...prev,
          banners: [...prev.banners, next],
          auditLogs: appendAudit(prev, 'CREATE_BANNER', next.id, next.title),
        };
      });
      showToast('Banner baru ditambahkan.', 'success');
    },

    toggleHomeMenu: (id) =>
      setState((prev) => ({
        ...prev,
        homeMenus: prev.homeMenus.map((m) => (m.id === id ? { ...m, enabled: !m.enabled } : m)),
        auditLogs: appendAudit(prev, 'TOGGLE_MENU', id, 'Mengubah visibilitas menu beranda.'),
      })),

    toggleHomeBlock: (id) =>
      setState((prev) => ({
        ...prev,
        homeBlocks: prev.homeBlocks.map((b) => (b.id === id ? { ...b, enabled: !b.enabled } : b)),
        auditLogs: appendAudit(prev, 'TOGGLE_HOME_BLOCK', id, 'Mengubah status blok beranda.'),
      })),

    moveHomeBlock: (id, direction) =>
      setState((prev) => {
        const sorted = [...prev.homeBlocks].sort((a, b) => a.order - b.order);
        const idx = sorted.findIndex((b) => b.id === id);
        if (idx === -1) return prev;
        const swapIdx = direction === 'up' ? idx - 1 : idx + 1;
        if (swapIdx < 0 || swapIdx >= sorted.length) return prev;
        const tmp = sorted[idx];
        sorted[idx] = sorted[swapIdx];
        sorted[swapIdx] = tmp;
        const reordered = sorted.map((item, i) => ({ ...item, order: i }));
        return {
          ...prev,
          homeBlocks: reordered,
          auditLogs: appendAudit(prev, 'REORDER_HOME_BLOCK', id, `Dipindah ${direction}.`),
        };
      }),

    saveVoucher: (voucher, isNew, options) => {
      const normalizedCode = voucher.code.trim().toUpperCase();
      if (!normalizedCode) {
        return { ok: false, error: 'Kode voucher wajib diisi.' };
      }
      // Atomic duplicate guard matching PR #34 fix (never overwrite usedCount on edit)
      if (isNew && state.vouchers.some((v) => v.code === normalizedCode)) {
        return { ok: false, error: 'Kode voucher sudah digunakan. Gunakan kode lain.' };
      }
      const shouldPublish = Boolean(options?.publishToInbox);
      const sendPush = Boolean(options?.sendPush);
      const notifItem: NotificationItem = {
        id: `ntf-vch-${Date.now()}`,
        tab: 'promo',
        category: 'voucher',
        title: `Voucher ${normalizedCode}: ${voucher.title}`,
        body: voucher.description || `Gunakan kode ${normalizedCode} di Belanjaku.`,
        routeTarget: 'screen:belanjaku',
        idempotencyKey: `voucher:${normalizedCode}:${isNew ? 'new' : Date.now()}`,
        read: false,
        createdAt: new Date().toISOString(),
      };
      const simulatedDeviceCount = state.users.filter((u) => u.active).length;

      setState((prev) => {
        const nextVouchers = isNew
          ? [{ ...voucher, code: normalizedCode, usedCount: 0 }, ...prev.vouchers]
          : prev.vouchers.map((v) =>
              v.code === normalizedCode ? { ...voucher, code: normalizedCode, usedCount: v.usedCount } : v,
            );
        const alreadyExists = prev.notifications.some(
          (n) => n.idempotencyKey && n.idempotencyKey === notifItem.idempotencyKey,
        );
        return {
          ...prev,
          vouchers: nextVouchers,
          notifications:
            shouldPublish && !alreadyExists ? [notifItem, ...prev.notifications] : prev.notifications,
          notificationDeliveries:
            shouldPublish && !alreadyExists
              ? [
                  {
                    id: `dlv-${Date.now()}`,
                    notificationId: notifItem.id,
                    title: notifItem.title,
                    category: 'voucher',
                    pushRequested: sendPush,
                    sentCount: sendPush ? simulatedDeviceCount : 0,
                    failedCount: 0,
                    prunedTokens: 0,
                    createdAt: notifItem.createdAt,
                  },
                  ...prev.notificationDeliveries,
                ]
              : prev.notificationDeliveries,
          auditLogs: appendAudit(
            prev,
            isNew ? 'CREATE_VOUCHER' : 'UPDATE_VOUCHER',
            normalizedCode,
            `${voucher.title}${shouldPublish ? ` (inbox${sendPush ? ' + push' : ''})` : ''}`,
          ),
        };
      });
      if (shouldPublish && sendPush) {
        setForegroundPush(notifItem);
      }
      showToast(
        isNew
          ? `Voucher ${normalizedCode} dibuat${shouldPublish ? ' & dikirim ke notifikasi' : ''}.`
          : `Voucher ${normalizedCode} diperbarui.`,
        'success',
      );
      return { ok: true };
    },

    toggleAnnouncement: (id) =>
      setState((prev) => ({
        ...prev,
        announcements: prev.announcements.map((a) => (a.id === id ? { ...a, active: !a.active } : a)),
      })),

    addAnnouncement: (input, options) => {
      const shouldPublish = options?.publishToInbox ?? true;
      const sendPush = options?.sendPush ?? false;
      const now = new Date().toISOString();
      const notifItem: NotificationItem = {
        id: `ntf-ann-${Date.now()}`,
        tab: 'promo',
        category: input.type === 'PROMO' ? 'promo' : 'pengumuman',
        title: input.title,
        body: input.body,
        routeTarget: input.type === 'PROMO' ? 'screen:belanjaku' : '',
        idempotencyKey: `announcement:${Date.now()}`,
        read: false,
        createdAt: now,
      };
      const simulatedDeviceCount = state.users.filter((u) => u.active).length;

      setState((prev) => ({
        ...prev,
        announcements: [{ ...input, id: `ann-${Date.now()}`, createdAt: now }, ...prev.announcements],
        notifications: shouldPublish ? [notifItem, ...prev.notifications] : prev.notifications,
        notificationDeliveries: shouldPublish
          ? [
              {
                id: `dlv-${Date.now()}`,
                notificationId: notifItem.id,
                title: notifItem.title,
                category: input.type === 'PROMO' ? 'promo' : 'pengumuman',
                pushRequested: sendPush,
                sentCount: sendPush ? simulatedDeviceCount : 0,
                failedCount: 0,
                prunedTokens: 0,
                createdAt: now,
              },
              ...prev.notificationDeliveries,
            ]
          : prev.notificationDeliveries,
        auditLogs: appendAudit(
          prev,
          'CREATE_ANNOUNCEMENT',
          input.title,
          `${input.type}${shouldPublish ? ` (inbox${sendPush ? ' + push' : ''})` : ''}`,
        ),
      }));
      if (shouldPublish && sendPush) {
        setForegroundPush(notifItem);
      }
      showToast(
        shouldPublish
          ? `Pengumuman diterbitkan${sendPush ? ` & push dikirim (${simulatedDeviceCount} perangkat)` : ' ke inbox pengguna'}.`
          : 'Pengumuman baru diterbitkan.',
        'success',
      );
    },

    publishNotification: (input) => {
      const key = input.idempotencyKey?.trim() || `${input.category}:${input.title.trim().toLowerCase()}`;
      if (state.notifications.some((n) => n.idempotencyKey === key)) {
        showToast('Notifikasi yang sama sudah pernah dikirim (idempoten).', 'info');
        return { duplicate: true, sentCount: 0 };
      }
      const now = new Date().toISOString();
      const sendPush = Boolean(input.sendPush);
      const sentCount = sendPush ? state.users.filter((u) => u.active).length : 0;
      const notifItem: NotificationItem = {
        id: `ntf-${Date.now()}`,
        tab: 'promo',
        category: input.category,
        title: input.title.trim(),
        body: input.body.trim(),
        routeTarget: input.routeTarget,
        idempotencyKey: key,
        read: false,
        createdAt: now,
      };
      setState((prev) => ({
        ...prev,
        notifications: [notifItem, ...prev.notifications],
        notificationDeliveries: [
          {
            id: `dlv-${Date.now()}`,
            notificationId: notifItem.id,
            title: notifItem.title,
            category: input.category,
            pushRequested: sendPush,
            sentCount,
            failedCount: 0,
            prunedTokens: 0,
            createdAt: now,
          },
          ...prev.notificationDeliveries,
        ],
        auditLogs: appendAudit(
          prev,
          'PUBLISH_NOTIFICATION',
          input.category,
          `${notifItem.title} (push: ${sendPush ? sentCount : 0})`,
        ),
      }));
      if (sendPush) setForegroundPush(notifItem);
      showToast(`Broadcast dikirim ke inbox${sendPush ? ` & ${sentCount} perangkat` : ''}.`, 'success');
      return { duplicate: false, sentCount };
    },

    updateBelanjakuProduct: (id, patch) => {
      setState((prev) => ({
        ...prev,
        belanjakuProducts: prev.belanjakuProducts.map((p) => (p.id === id ? { ...p, ...patch } : p)),
        auditLogs: appendAudit(prev, 'UPDATE_PRODUCT', id, JSON.stringify(patch)),
      }));
      showToast('Produk Belanjaku diperbarui.', 'success');
    },

    assignCourierToOrder: (orderId) => {
      setState((prev) => ({
        ...prev,
        orders: prev.orders.map((o) =>
          o.id === orderId
            ? { ...o, status: 'ASSIGNED', courierId: courierUser.uid, courierName: courierUser.name }
            : o,
        ),
        auditLogs: appendAudit(prev, 'ASSIGN_COURIER', orderId, `Ditugaskan ke ${courierUser.name}.`),
      }));
      showToast(`Kurir ${courierUser.name} ditugaskan.`, 'success');
    },

    updateAiChatConfig: (patch) => {
      setState((prev) => ({
        ...prev,
        aiChatConfig: { ...prev.aiChatConfig, ...patch },
        auditLogs: appendAudit(prev, 'UPDATE_AI_CONFIG', 'sahabat_desapay', JSON.stringify(patch)),
      }));
      showToast('Pengaturan Sahabat DesaPay diperbarui.', 'success');
    },

    updateAiPackage: (id, patch) => {
      setState((prev) => ({
        ...prev,
        aiPackages: prev.aiPackages.map((pkg) => (pkg.id === id ? { ...pkg, ...patch } : pkg)),
        auditLogs: appendAudit(prev, 'UPDATE_AI_PACKAGE', id, JSON.stringify(patch)),
      }));
      showToast('Paket kuota chat diperbarui.', 'success');
    },

    purchaseAiPackage: (packageId) => {
      const pkg = state.aiPackages.find((p) => p.id === packageId && p.active);
      if (!pkg) {
        return { ok: false, error: 'Paket kuota tidak ditemukan atau sedang nonaktif.' };
      }
      if (currentUser.balance < pkg.priceIdr) {
        return { ok: false, error: 'Saldo DesaPay tidak mencukupi. Top Up dulu yuk.' };
      }
      const now = new Date().toISOString();
      const ref = `AIPK-${Date.now().toString().slice(-6)}`;
      const trx: TransactionRecord = {
        id: `TRX-${ref}`,
        userId: currentUser.uid,
        userName: currentUser.name,
        title: `Paket Chat AI ${pkg.name} (+${pkg.extraChats} chat)`,
        category: 'PPOB',
        target: 'Sahabat DesaPay',
        amount: pkg.priceIdr,
        adminFee: 0,
        total: pkg.priceIdr,
        status: 'BERHASIL',
        reference: ref,
        note: 'Kuota ekstra prabayar, tidak hangus harian.',
        createdAt: now,
      };
      setState((prev) => ({
        ...prev,
        users: prev.users.map((u) =>
          u.uid === prev.activeUserId ? { ...u, balance: u.balance - pkg.priceIdr } : u,
        ),
        aiBonusBalance: prev.aiBonusBalance + pkg.extraChats,
        transactions: [trx, ...prev.transactions],
        notifications: [
          {
            id: `ntf-ai-${Date.now()}`,
            tab: 'transaksi',
            title: `Paket Chat ${pkg.name} Aktif`,
            body: `+${pkg.extraChats} kuota ekstra Sahabat DesaPay berhasil ditambahkan (Rp ${pkg.priceIdr.toLocaleString('id-ID')}).`,
            read: false,
            createdAt: now,
          },
          ...prev.notifications,
        ],
      }));
      showToast(`+${pkg.extraChats} kuota chat ekstra berhasil ditambahkan!`, 'success');
      return { ok: true };
    },

    resetAiQuotaToday: () => {
      setState((prev) => ({
        ...prev,
        aiQuotaDate: getJakartaDateString(),
        aiQuotaUsed: 0,
        auditLogs: appendAudit(prev, 'RESET_AI_QUOTA', 'sahabat_desapay', 'Reset kuota preview harian ke 0.'),
      }));
      showToast('Kuota chat harian pratinjau direset.', 'info');
    },

    createAiThread: () => {
      const id = `ai-${Date.now()}`;
      setState((prev) => ({
        ...prev,
        activeAiThreadId: id,
      }));
      return id;
    },

    selectAiThread: (threadId) => {
      setState((prev) => ({ ...prev, activeAiThreadId: threadId }));
    },

    deleteAiThread: (threadId) => {
      setState((prev) => {
        const next = prev.aiChatThreads.filter((t) => t.id !== threadId);
        return {
          ...prev,
          aiChatThreads: next,
          activeAiThreadId: prev.activeAiThreadId === threadId ? (next[0]?.id ?? null) : prev.activeAiThreadId,
        };
      });
      showToast('Riwayat obrolan dihapus.', 'info');
    },

    togglePinAiThread: (threadId) => {
      setState((prev) => ({
        ...prev,
        aiChatThreads: prev.aiChatThreads.map((t) =>
          t.id === threadId ? { ...t, pinned: !t.pinned } : t,
        ),
      }));
    },

    appendAiTurn: ({ threadId, userText, assistantText, action, saveHistory = true }) => {
      const today = getJakartaDateString();
      const currentUsed = state.aiQuotaDate === today ? state.aiQuotaUsed : 0;
      const freeLeft = Math.max(state.aiChatConfig.dailyLimit - currentUsed, 0);
      if (!state.aiChatConfig.enabled) {
        return { ok: false, reason: 'disabled' };
      }
      if (freeLeft <= 0 && state.aiBonusBalance <= 0) {
        return { ok: false, reason: 'quota' };
      }
      const now = new Date().toISOString();
      const targetId = threadId || `ai-${Date.now()}`;
      const userMsg: AiChatMessage = {
        id: `m-u-${Date.now()}`,
        role: 'user',
        content: userText,
        createdAt: now,
        tokensEstimate: Math.max(1, Math.ceil(userText.length / 4)),
      };
      const botMsg: AiChatMessage = {
        id: `m-a-${Date.now() + 1}`,
        role: 'assistant',
        content: assistantText,
        createdAt: now,
        action,
        tokensEstimate: Math.max(1, Math.ceil(assistantText.length / 4)),
      };
      setState((prev) => {
        const freshUsed = prev.aiQuotaDate === today ? prev.aiQuotaUsed : 0;
        const canUseFree = freshUsed < prev.aiChatConfig.dailyLimit;
        const nextUsed = canUseFree ? freshUsed + 1 : freshUsed;
        const nextBonus = canUseFree ? prev.aiBonusBalance : Math.max(0, prev.aiBonusBalance - 1);

        if (!saveHistory) {
          return {
            ...prev,
            aiQuotaDate: today,
            aiQuotaUsed: nextUsed,
            aiBonusBalance: nextBonus,
          };
        }
        const exists = prev.aiChatThreads.some((t) => t.id === targetId);
        const updatedThreads = exists
          ? prev.aiChatThreads.map((t) =>
              t.id === targetId
                ? { ...t, updatedAt: now, messages: [...t.messages, userMsg, botMsg] }
                : t,
            )
          : [
              {
                id: targetId,
                title: userText.slice(0, 42) + (userText.length > 42 ? '...' : ''),
                updatedAt: now,
                messages: [userMsg, botMsg],
              },
              ...prev.aiChatThreads,
            ];
        return {
          ...prev,
          aiQuotaDate: today,
          aiQuotaUsed: nextUsed,
          aiBonusBalance: nextBonus,
          aiChatThreads: updatedThreads,
          activeAiThreadId: targetId,
        };
      });
      return { ok: true, threadId: targetId };
    },

    setAiMessageFeedback: (threadId, messageId, feedback) => {
      setState((prev) => ({
        ...prev,
        aiChatThreads: prev.aiChatThreads.map((t) =>
          t.id === threadId
            ? {
                ...t,
                messages: t.messages.map((m) => (m.id === messageId ? { ...m, feedback } : m)),
              }
            : t,
        ),
      }));
    },

    resetDemoData: () => {
      window.localStorage.removeItem(STORAGE_KEY);
      setState(loadInitialState());
      showToast('Data simulasi lokal dikembalikan ke awal.', 'info');
    },
  };

  return <AppContext.Provider value={value}>{children}</AppContext.Provider>;
};

export function useApp(): AppContextValue {
  const ctx = useContext(AppContext);
  if (!ctx) throw new Error('useApp harus digunakan di dalam AppProvider');
  return ctx;
}
