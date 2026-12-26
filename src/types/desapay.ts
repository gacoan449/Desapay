export type UserRole =
  | 'user'
  | 'courier'
  | 'super_admin'
  | 'finance'
  | 'cs'
  | 'marketing'
  | 'ops';

export type TransactionStatus = 'BERHASIL' | 'PENDING' | 'GAGAL';

export type TransactionCategory =
  | 'TOPUP'
  | 'PENARIKAN'
  | 'PPOB'
  | 'BELANJAKU';

export type KycStatus = 'BELUM_VERIFIKASI' | 'MENUNGGU' | 'TERVERIFIKASI' | 'DITOLAK';

export interface AppUser {
  uid: string;
  name: string;
  email: string;
  phone: string;
  role: UserRole;
  balance: number;
  kycStatus: KycStatus;
  pinConfigured: boolean;
  pin: string; // Stored only in local browser preview state
  address: string;
  active: boolean;
  joinedAt: string;
}

export interface HomeMenuItem {
  id: string;
  title: string;
  iconKey: string;
  badgeColor: string;
  iconColor: string;
  target: string;
  order: number;
  enabled: boolean;
}

export interface HomeBanner {
  id: string;
  title: string;
  subtitle: string;
  ctaLabel: string;
  target: string;
  gradientFrom: string;
  gradientTo: string;
  enabled: boolean;
  order: number;
}

export interface HomeBlock {
  id: string;
  type: 'banner_carousel' | 'menu_grid' | 'announcement' | 'promo_cards' | 'service_highlights';
  title: string;
  enabled: boolean;
  order: number;
}

export interface PpobProduct {
  code: string;
  name: string;
  category: string;
  provider: string;
  basePrice: number;
  sellPrice: number;
  adminFee: number;
  marginPercent: number;
  description: string;
  active: boolean;
}

export interface TransactionRecord {
  id: string;
  userId: string;
  userName: string;
  title: string;
  category: TransactionCategory;
  target: string;
  amount: number;
  adminFee: number;
  total: number;
  status: TransactionStatus;
  reference: string;
  note?: string;
  createdAt: string;
}

export interface WithdrawalRequest {
  id: string;
  userId: string;
  userName: string;
  method: 'BANK' | 'E-WALLET';
  channel: string;
  accountNumber: string;
  accountName: string;
  amount: number;
  fee: number;
  netAmount: number;
  status: 'PENDING' | 'APPROVED' | 'COMPLETED' | 'REJECTED';
  createdAt: string;
  note?: string;
}

export interface TopupRequest {
  id: string;
  userId: string;
  method: string;
  channelName: string;
  amount: number;
  fee: number;
  total: number;
  paymentCode: string;
  status: 'MENUNGGU_PEMBAYARAN' | 'BERHASIL' | 'KEDALUWARSA';
  createdAt: string;
  expiresAt: string;
}

export interface NotificationItem {
  id: string;
  tab: 'transaksi' | 'promo';
  category?: 'transaksi' | 'promo' | 'pengumuman' | 'voucher';
  title: string;
  body: string;
  routeTarget?: string;
  idempotencyKey?: string;
  read: boolean;
  createdAt: string;
}

export interface NotificationDelivery {
  id: string;
  notificationId: string;
  title: string;
  category: 'promo' | 'pengumuman' | 'voucher' | 'transaksi';
  pushRequested: boolean;
  sentCount: number;
  failedCount: number;
  prunedTokens: number;
  createdAt: string;
}

export interface ComplaintItem {
  id: string;
  userId: string;
  userName: string;
  subject: string;
  message: string;
  status: 'BARU' | 'DIPROSES' | 'SELESAI';
  reply?: string;
  createdAt: string;
}

export interface DeliveryArea {
  id: string;
  name: string;
  village: string;
  fee: number;
  estimatedMinutes: string;
  enabled: boolean;
}

export interface BelanjakuProduct {
  id: string;
  name: string;
  category: string;
  price: number;
  originalPrice?: number;
  unit: string;
  stock: number;
  seller: string;
  description: string;
  accentColor: string;
  active: boolean;
  featured?: boolean;
}

export interface VoucherItem {
  code: string;
  title: string;
  description: string;
  discountType: 'FIXED' | 'PERCENT';
  discountValue: number;
  minPurchase: number;
  maxDiscount: number;
  quota: number;
  usedCount: number;
  active: boolean;
}

export interface CartItem {
  productId: string;
  quantity: number;
}

export type BelanjakuOrderStatus =
  | 'MENUNGGU'
  | 'DIPROSES'
  | 'ASSIGNED'
  | 'ACCEPTED'
  | 'PICKED_UP'
  | 'ON_DELIVERY'
  | 'DELIVERED'
  | 'DIBATALKAN';

export interface BelanjakuOrder {
  id: string;
  userId: string;
  customerName: string;
  customerPhone: string;
  areaId: string;
  areaName: string;
  address: string;
  items: { productId: string; name: string; price: number; quantity: number; unit: string }[];
  subtotal: number;
  deliveryFee: number;
  discount: number;
  voucherCode?: string;
  total: number;
  paymentMethod: 'COD' | 'BALANCE';
  codCollected: boolean;
  status: BelanjakuOrderStatus;
  courierId?: string;
  courierName?: string;
  createdAt: string;
}

export interface AnnouncementItem {
  id: string;
  title: string;
  body: string;
  type: 'INFO' | 'PROMO' | 'PERINGATAN';
  active: boolean;
  createdAt: string;
}

export interface AuditLogItem {
  id: string;
  actor: string;
  role: UserRole;
  action: string;
  target: string;
  detail: string;
  createdAt: string;
}

export type ActiveSurface = 'user' | 'courier' | 'admin';

export type UserTab = 'beranda' | 'riwayat' | 'chat_ai' | 'dompet' | 'profil';

export type AiChatTone = 'santai' | 'seimbang' | 'solutif';

export type AiChatActionTarget =
  | 'wallet'
  | 'ppob'
  | 'belanjaku'
  | 'cs'
  | 'history';

export interface AiChatConfig {
  enabled: boolean;
  dailyLimit: number;
  maxContextMessages: number;
  maxOutputTokens: number;
  defaultTone: AiChatTone;
  maintenanceMessage: string;
}

export interface AiChatMessage {
  id: string;
  role: 'user' | 'assistant';
  content: string;
  createdAt: string;
  feedback?: 'up' | 'down' | null;
  action?: {
    label: string;
    target: AiChatActionTarget;
  };
  tokensEstimate?: number;
}

export interface AiChatThread {
  id: string;
  title: string;
  updatedAt: string;
  pinned?: boolean;
  messages: AiChatMessage[];
}

export interface AiChatPackage {
  id: string;
  name: string;
  priceIdr: number;
  extraChats: number;
  tagline: string;
  active: boolean;
}

export type UserModalRoute =
  | { type: 'none' }
  | { type: 'ppob'; category: string; title?: string }
  | { type: 'semua_layanan' }
  | { type: 'notifikasi' }
  | { type: 'belanjaku' }
  | { type: 'belanjaku_cart' }
  | { type: 'belanjaku_checkout' }
  | { type: 'belanjaku_orders' }
  | { type: 'bantuan_cs' }
  | { type: 'edit_profil' }
  | { type: 'keamanan' }
  | { type: 'tentang' };

export type AdminSection =
  | 'ringkasan'
  | 'pricing'
  | 'transaksi'
  | 'pengguna'
  | 'penarikan'
  | 'pengumuman'
  | 'banner'
  | 'menu'
  | 'keluhan'
  | 'belanjaku'
  | 'voucher'
  | 'sahabat_ai'
  | 'audit'
  | 'peran';
