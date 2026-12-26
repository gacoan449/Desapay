import React, { useMemo, useState } from 'react';
import {
  ArrowDown,
  ArrowUp,
  BadgeDollarSign,
  Download,
  FileText,
  Headphones,
  Image as ImageIcon,
  LayoutDashboard,
  LayoutGrid,
  Megaphone,
  Menu,
  Package,
  ReceiptText,
  ShieldCheck,
  Sparkles,
  Tag,
  Users,
  Wallet,
  X,
} from 'lucide-react';
import { useApp } from '../context/AppContext';
import type { AdminSection, AiChatTone, PpobProduct, UserRole, VoucherItem } from '../types/desapay';
import {
  buildSafeCsv,
  downloadCsvFile,
  formatDateTime,
  formatRupiah,
  roleLabel,
} from '../utils/format';
import { StatusBadge } from '../components/StatusBadge';

const ADMIN_ROLES: Exclude<UserRole, 'user' | 'courier'>[] = [
  'super_admin',
  'finance',
  'cs',
  'marketing',
  'ops',
];

const NAV_ITEMS: { id: AdminSection; label: string; icon: React.ComponentType<{ className?: string }>; roles: UserRole[] }[] = [
  { id: 'ringkasan', label: 'Ringkasan', icon: LayoutDashboard, roles: ADMIN_ROLES },
  { id: 'pricing', label: 'Pricing PPOB (F4)', icon: BadgeDollarSign, roles: ['super_admin', 'finance', 'ops'] },
  { id: 'transaksi', label: 'Transaksi', icon: ReceiptText, roles: ['super_admin', 'finance', 'cs', 'ops'] },
  { id: 'penarikan', label: 'Penarikan Saldo', icon: Wallet, roles: ['super_admin', 'finance'] },
  { id: 'pengguna', label: 'Pengguna & KYC', icon: Users, roles: ['super_admin', 'cs', 'ops'] },
  { id: 'keluhan', label: 'Keluhan Pelanggan', icon: Headphones, roles: ['super_admin', 'cs'] },
  { id: 'belanjaku', label: 'Belanjaku & Kurir', icon: Package, roles: ['super_admin', 'ops'] },
  { id: 'voucher', label: 'Voucher Promo', icon: Tag, roles: ['super_admin', 'marketing'] },
  { id: 'banner', label: 'Banner Beranda', icon: ImageIcon, roles: ['super_admin', 'marketing'] },
  { id: 'menu', label: 'Menu & Blok (F2)', icon: LayoutGrid, roles: ['super_admin', 'marketing', 'ops'] },
  { id: 'pengumuman', label: 'Pengumuman', icon: Megaphone, roles: ['super_admin', 'marketing', 'cs'] },
  { id: 'sahabat_ai', label: 'Sahabat DesaPay AI', icon: Sparkles, roles: ['super_admin', 'ops', 'cs'] },
  { id: 'audit', label: 'Audit Log', icon: FileText, roles: ['super_admin', 'finance', 'ops'] },
  { id: 'peran', label: 'Peran Admin', icon: ShieldCheck, roles: ['super_admin'] },
];

export const AdminPage: React.FC = () => {
  const {
    state,
    setAdminRole,
    updatePpobPrice,
    updateWithdrawalStatus,
    replyComplaint,
    updateUserRoleOrKyc,
    toggleBanner,
    addBanner,
    toggleHomeMenu,
    toggleHomeBlock,
    moveHomeBlock,
    saveVoucher,
    toggleAnnouncement,
    addAnnouncement,
    assignCourierToOrder,
    updateAiChatConfig,
    updateAiPackage,
    resetAiQuotaToday,
    showToast,
  } = useApp();

  const [section, setSection] = useState<AdminSection>('ringkasan');
  const [sidebarOpen, setSidebarOpen] = useState(false);

  const visibleNav = useMemo(
    () => NAV_ITEMS.filter((item) => item.roles.includes(state.activeAdminRole)),
    [state.activeAdminRole],
  );

  const activeSection = visibleNav.some((n) => n.id === section) ? section : 'ringkasan';

  // Local editor states
  const [editingPrice, setEditingPrice] = useState<PpobProduct | null>(null);
  const [priceSell, setPriceSell] = useState('');
  const [priceFee, setPriceFee] = useState('');
  const [priceActive, setPriceActive] = useState(true);

  const [replyDrafts, setReplyDrafts] = useState<Record<string, string>>({});

  const [bannerTitle, setBannerTitle] = useState('');
  const [bannerSubtitle, setBannerSubtitle] = useState('');
  const [bannerCta, setBannerCta] = useState('Lihat Promo');

  const [annTitle, setAnnTitle] = useState('');
  const [annBody, setAnnBody] = useState('');
  const [annType, setAnnType] = useState<'INFO' | 'PROMO' | 'PERINGATAN'>('INFO');
  const [annSendInbox, setAnnSendInbox] = useState(true);
  const [annSendPush, setAnnSendPush] = useState(true);
  const [voucherSendInbox, setVoucherSendInbox] = useState(true);
  const [voucherSendPush, setVoucherSendPush] = useState(false);

  const [voucherForm, setVoucherForm] = useState<VoucherItem>({
    code: '',
    title: '',
    description: '',
    discountType: 'FIXED',
    discountValue: 5000,
    minPurchase: 50000,
    maxDiscount: 5000,
    quota: 50,
    usedCount: 0,
    active: true,
  });
  const [voucherIsNew, setVoucherIsNew] = useState(true);
  const [voucherError, setVoucherError] = useState('');

  // KPIs
  const totalVolume = state.transactions
    .filter((t) => t.status === 'BERHASIL')
    .reduce((sum, t) => sum + t.total, 0);
  const pendingWithdrawals = state.withdrawals.filter((w) => w.status === 'PENDING').length;
  const openComplaints = state.complaints.filter((c) => c.status !== 'SELESAI').length;
  const totalUserBalance = state.users
    .filter((u) => u.role === 'user')
    .reduce((sum, u) => sum + u.balance, 0);

  const exportAuditCsv = () => {
    const csv = buildSafeCsv(
      ['ID', 'Waktu', 'Aktor', 'Peran', 'Aksi', 'Target', 'Detail'],
      state.auditLogs.map((a) => [
        a.id,
        a.createdAt,
        a.actor,
        a.role,
        a.action,
        a.target,
        a.detail,
      ]),
    );
    downloadCsvFile('desapay-audit-log.csv', csv);
    showToast('Audit log CSV diunduh.', 'success');
  };

  return (
    <div className="min-h-screen bg-[#F5F7FB] flex">
      {/* Sidebar */}
      <aside
        className={`fixed inset-y-0 left-0 z-40 w-64 bg-[#10243D] text-slate-100 flex flex-col transition-transform lg:static lg:translate-x-0 ${
          sidebarOpen ? 'translate-x-0' : '-translate-x-full'
        }`}
      >
        <div className="px-5 py-4 border-b border-white/10 flex items-center justify-between">
          <div className="flex items-center gap-2.5">
            <img
              src="/assets/logo/logo.png"
              alt="DesaPay"
              className="w-8 h-8 rounded-lg bg-white object-contain p-0.5"
            />
            <div>
              <p className="text-sm font-extrabold leading-tight">DesaPay Admin</p>
              <p className="text-[10px] text-slate-400">Command Center</p>
            </div>
          </div>
          <button
            type="button"
            onClick={() => setSidebarOpen(false)}
            className="lg:hidden p-1 text-slate-400 hover:text-white"
          >
            <X className="w-5 h-5" />
          </button>
        </div>

        <div className="px-4 py-3 border-b border-white/10">
          <label className="block text-[10px] uppercase tracking-wider text-slate-400 mb-1.5">
            Simulasi Peran Admin
          </label>
          <select
            value={state.activeAdminRole}
            onChange={(e) => setAdminRole(e.target.value as Exclude<UserRole, 'user' | 'courier'>)}
            className="w-full rounded-lg bg-white/10 border border-white/15 px-2.5 py-1.5 text-xs font-semibold text-white focus:outline-none"
          >
            {ADMIN_ROLES.map((r) => (
              <option key={r} value={r} className="text-slate-900">
                {roleLabel(r)}
              </option>
            ))}
          </select>
        </div>

        <nav className="flex-1 overflow-y-auto px-3 py-3 space-y-1">
          {visibleNav.map((item) => {
            const Icon = item.icon;
            const active = activeSection === item.id;
            return (
              <button
                key={item.id}
                type="button"
                onClick={() => {
                  setSection(item.id);
                  setSidebarOpen(false);
                }}
                className={`w-full flex items-center gap-2.5 px-3 py-2 rounded-lg text-xs font-semibold transition ${
                  active
                    ? 'bg-[#125BC3] text-white'
                    : 'text-slate-300 hover:bg-white/10 hover:text-white'
                }`}
              >
                <Icon className="w-4 h-4 shrink-0" />
                <span>{item.label}</span>
              </button>
            );
          })}
        </nav>
      </aside>

      {sidebarOpen && (
        <div
          className="fixed inset-0 z-30 bg-black/40 lg:hidden"
          onClick={() => setSidebarOpen(false)}
        />
      )}

      {/* Main Content */}
      <div className="flex-1 min-w-0 flex flex-col">
        <header className="bg-white border-b border-slate-200 px-4 lg:px-6 py-3.5 flex items-center justify-between gap-3">
          <div className="flex items-center gap-3">
            <button
              type="button"
              onClick={() => setSidebarOpen(true)}
              className="lg:hidden p-2 rounded-lg border border-slate-200 text-slate-700"
              aria-label="Buka menu"
            >
              <Menu className="w-4 h-4" />
            </button>
            <div>
              <h1 className="text-base font-extrabold text-slate-900">
                {NAV_ITEMS.find((n) => n.id === activeSection)?.label}
              </h1>
              <p className="text-xs text-slate-500">
                Masuk sebagai {roleLabel(state.activeAdminRole)} · Mode simulasi lokal
              </p>
            </div>
          </div>
          <span className="hidden sm:inline-flex text-[11px] font-semibold text-amber-800 bg-amber-50 border border-amber-200 px-2.5 py-1 rounded-md">
            MFA TOTP wajib di produksi ({['super_admin', 'finance', 'ops', 'marketing'].includes(state.activeAdminRole) ? 'role ini' : 'opsional'})
          </span>
        </header>

        <main className="p-4 lg:p-6 space-y-5 flex-1">
          {activeSection === 'ringkasan' && (
            <div className="space-y-5">
              <div className="grid grid-cols-1 sm:grid-cols-2 xl:grid-cols-4 gap-4">
                <KpiCard label="Volume Transaksi Berhasil" value={formatRupiah(totalVolume)} accent="text-[#125BC3]" />
                <KpiCard label="Total Saldo Pengguna" value={formatRupiah(totalUserBalance)} accent="text-emerald-600" />
                <KpiCard label="Penarikan Pending" value={String(pendingWithdrawals)} accent="text-amber-600" />
                <KpiCard label="Keluhan Belum Selesai" value={String(openComplaints)} accent="text-rose-600" />
              </div>

              <div className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs">
                <h2 className="text-sm font-extrabold text-slate-900 mb-3">Transaksi Terbaru</h2>
                <div className="overflow-x-auto">
                  <table className="w-full text-xs text-left">
                    <thead className="text-slate-500 border-b border-slate-200">
                      <tr>
                        <th className="py-2 pr-3">ID</th>
                        <th className="py-2 pr-3">Pengguna</th>
                        <th className="py-2 pr-3">Layanan</th>
                        <th className="py-2 pr-3">Total</th>
                        <th className="py-2">Status</th>
                      </tr>
                    </thead>
                    <tbody className="divide-y divide-slate-100">
                      {state.transactions.slice(0, 6).map((t) => (
                        <tr key={t.id}>
                          <td className="py-2.5 pr-3 font-mono text-[11px]">{t.id}</td>
                          <td className="py-2.5 pr-3 font-medium text-slate-800">{t.userName}</td>
                          <td className="py-2.5 pr-3">{t.title}</td>
                          <td className="py-2.5 pr-3 font-bold tabular-nums">{formatRupiah(t.total)}</td>
                          <td className="py-2.5"><StatusBadge status={t.status} /></td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              </div>
            </div>
          )}

          {activeSection === 'pricing' && (
            <div className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs space-y-4">
              <div>
                <h2 className="text-sm font-extrabold text-slate-900">Pricing Engine PPOB (F4)</h2>
                <p className="text-xs text-slate-500">Atur harga jual, biaya admin, margin, dan status produk.</p>
              </div>
              <div className="overflow-x-auto">
                <table className="w-full text-xs text-left">
                  <thead className="text-slate-500 border-b border-slate-200">
                    <tr>
                      <th className="py-2 pr-3">Kode</th>
                      <th className="py-2 pr-3">Produk</th>
                      <th className="py-2 pr-3">Kategori</th>
                      <th className="py-2 pr-3">Modal</th>
                      <th className="py-2 pr-3">Harga Jual</th>
                      <th className="py-2 pr-3">Admin</th>
                      <th className="py-2 pr-3">Margin</th>
                      <th className="py-2 pr-3">Status</th>
                      <th className="py-2">Aksi</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-slate-100">
                    {state.ppobProducts.map((p) => (
                      <tr key={p.code}>
                        <td className="py-2.5 pr-3 font-mono font-bold">{p.code}</td>
                        <td className="py-2.5 pr-3 font-medium text-slate-900">{p.name}</td>
                        <td className="py-2.5 pr-3 text-slate-600">{p.category}</td>
                        <td className="py-2.5 pr-3 tabular-nums">{formatRupiah(p.basePrice)}</td>
                        <td className="py-2.5 pr-3 tabular-nums font-bold">{formatRupiah(p.sellPrice)}</td>
                        <td className="py-2.5 pr-3 tabular-nums">{formatRupiah(p.adminFee)}</td>
                        <td className="py-2.5 pr-3 text-emerald-700 font-semibold">{p.marginPercent}%</td>
                        <td className="py-2.5 pr-3"><StatusBadge status={p.active ? 'AKTIF' : 'DITOLAK'} /></td>
                        <td className="py-2.5">
                          <button
                            type="button"
                            onClick={() => {
                              setEditingPrice(p);
                              setPriceSell(String(p.sellPrice));
                              setPriceFee(String(p.adminFee));
                              setPriceActive(p.active);
                            }}
                            className="text-[#125BC3] font-bold hover:underline"
                          >
                            Edit
                          </button>
                        </td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>

              {editingPrice && (
                <div className="rounded-xl border border-blue-200 bg-blue-50/70 p-4 space-y-3">
                  <p className="text-xs font-extrabold text-slate-900">
                    Edit Harga: {editingPrice.code} — {editingPrice.name}
                  </p>
                  <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
                    <input
                      type="number"
                      value={priceSell}
                      onChange={(e) => setPriceSell(e.target.value)}
                      placeholder="Harga Jual"
                      className="rounded-lg border border-slate-200 bg-white px-3 py-2 text-xs"
                    />
                    <input
                      type="number"
                      value={priceFee}
                      onChange={(e) => setPriceFee(e.target.value)}
                      placeholder="Biaya Admin"
                      className="rounded-lg border border-slate-200 bg-white px-3 py-2 text-xs"
                    />
                    <label className="flex items-center gap-2 text-xs font-semibold text-slate-700">
                      <input
                        type="checkbox"
                        checked={priceActive}
                        onChange={(e) => setPriceActive(e.target.checked)}
                      />
                      Produk aktif
                    </label>
                  </div>
                  <div className="flex gap-2">
                    <button
                      type="button"
                      onClick={() => {
                        updatePpobPrice(editingPrice.code, Number(priceSell), Number(priceFee), priceActive);
                        setEditingPrice(null);
                      }}
                      className="rounded-lg bg-[#125BC3] px-4 py-2 text-xs font-bold text-white"
                    >
                      Simpan
                    </button>
                    <button
                      type="button"
                      onClick={() => setEditingPrice(null)}
                      className="rounded-lg border border-slate-200 bg-white px-4 py-2 text-xs font-semibold"
                    >
                      Batal
                    </button>
                  </div>
                </div>
              )}
            </div>
          )}

          {activeSection === 'transaksi' && (
            <div className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs overflow-x-auto">
              <table className="w-full text-xs text-left">
                <thead className="text-slate-500 border-b border-slate-200">
                  <tr>
                    <th className="py-2 pr-3">Waktu</th>
                    <th className="py-2 pr-3">ID</th>
                    <th className="py-2 pr-3">Pengguna</th>
                    <th className="py-2 pr-3">Produk</th>
                    <th className="py-2 pr-3">Tujuan</th>
                    <th className="py-2 pr-3">Total</th>
                    <th className="py-2">Status</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-slate-100">
                  {state.transactions.map((t) => (
                    <tr key={t.id}>
                      <td className="py-2.5 pr-3 whitespace-nowrap text-slate-500">{formatDateTime(t.createdAt)}</td>
                      <td className="py-2.5 pr-3 font-mono">{t.id}</td>
                      <td className="py-2.5 pr-3 font-medium">{t.userName}</td>
                      <td className="py-2.5 pr-3">{t.title}</td>
                      <td className="py-2.5 pr-3 text-slate-600">{t.target}</td>
                      <td className="py-2.5 pr-3 font-bold tabular-nums">{formatRupiah(t.total)}</td>
                      <td className="py-2.5"><StatusBadge status={t.status} /></td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}

          {activeSection === 'penarikan' && (
            <div className="space-y-3">
              {state.withdrawals.map((wd) => (
                <div key={wd.id} className="bg-white rounded-2xl border border-slate-200 p-4 shadow-xs flex flex-col sm:flex-row sm:items-center justify-between gap-3">
                  <div>
                    <div className="flex items-center gap-2 flex-wrap">
                      <p className="text-sm font-extrabold text-slate-900">{wd.id} — {wd.userName}</p>
                      <StatusBadge status={wd.status} />
                    </div>
                    <p className="text-xs text-slate-600 mt-1">
                      {wd.method} {wd.channel} · {wd.accountNumber} a.n. {wd.accountName}
                    </p>
                    <p className="text-xs text-slate-500 mt-0.5 tabular-nums">
                      Bruto {formatRupiah(wd.amount)} · Fee {formatRupiah(wd.fee)} · Bersih <strong>{formatRupiah(wd.netAmount)}</strong>
                    </p>
                  </div>
                  {wd.status === 'PENDING' && (
                    <div className="flex gap-2 shrink-0">
                      <button
                        type="button"
                        onClick={() => updateWithdrawalStatus(wd.id, 'COMPLETED', 'Transfer manual selesai.')}
                        className="rounded-lg bg-emerald-600 px-3 py-2 text-xs font-bold text-white hover:bg-emerald-700"
                      >
                        Selesaikan
                      </button>
                      <button
                        type="button"
                        onClick={() => updateWithdrawalStatus(wd.id, 'REJECTED', 'Data tujuan perlu diperiksa ulang. Saldo dikembalikan.')}
                        className="rounded-lg bg-rose-600 px-3 py-2 text-xs font-bold text-white hover:bg-rose-700"
                      >
                        Tolak &amp; Refund
                      </button>
                    </div>
                  )}
                </div>
              ))}
            </div>
          )}

          {activeSection === 'pengguna' && (
            <div className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs overflow-x-auto">
              <table className="w-full text-xs text-left">
                <thead className="text-slate-500 border-b border-slate-200">
                  <tr>
                    <th className="py-2 pr-3">Nama</th>
                    <th className="py-2 pr-3">Kontak</th>
                    <th className="py-2 pr-3">Peran</th>
                    <th className="py-2 pr-3">Saldo</th>
                    <th className="py-2 pr-3">KYC</th>
                    <th className="py-2">Aksi KYC</th>
                  </tr>
                </thead>
                <tbody className="divide-y divide-slate-100">
                  {state.users.map((u) => (
                    <tr key={u.uid}>
                      <td className="py-2.5 pr-3 font-bold text-slate-900">{u.name}</td>
                      <td className="py-2.5 pr-3 text-slate-600">{u.email}<br />{u.phone}</td>
                      <td className="py-2.5 pr-3">{roleLabel(u.role)}</td>
                      <td className="py-2.5 pr-3 font-bold tabular-nums">{formatRupiah(u.balance)}</td>
                      <td className="py-2.5 pr-3"><StatusBadge status={u.kycStatus} /></td>
                      <td className="py-2.5">
                        {u.kycStatus === 'MENUNGGU' && (
                          <div className="flex gap-2">
                            <button
                              type="button"
                              onClick={() => updateUserRoleOrKyc(u.uid, { kycStatus: 'TERVERIFIKASI' })}
                              className="text-emerald-700 font-bold hover:underline"
                            >
                              Verifikasi
                            </button>
                            <button
                              type="button"
                              onClick={() => updateUserRoleOrKyc(u.uid, { kycStatus: 'DITOLAK' })}
                              className="text-rose-600 font-bold hover:underline"
                            >
                              Tolak
                            </button>
                          </div>
                        )}
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}

          {activeSection === 'keluhan' && (
            <div className="space-y-3">
              {state.complaints.map((c) => (
                <div key={c.id} className="bg-white rounded-2xl border border-slate-200 p-4 space-y-2.5 shadow-xs">
                  <div className="flex items-start justify-between gap-2">
                    <div>
                      <p className="text-sm font-bold text-slate-900">{c.subject}</p>
                      <p className="text-xs text-slate-500">{c.id} · {c.userName} · {formatDateTime(c.createdAt)}</p>
                    </div>
                    <StatusBadge status={c.status} />
                  </div>
                  <p className="text-xs text-slate-700">{c.message}</p>
                  {c.reply && (
                    <p className="text-xs text-emerald-800 bg-emerald-50 border border-emerald-200 rounded-lg p-2.5">
                      <strong>Balasan:</strong> {c.reply}
                    </p>
                  )}
                  <div className="flex gap-2">
                    <input
                      value={replyDrafts[c.id] ?? ''}
                      onChange={(e) => setReplyDrafts((prev) => ({ ...prev, [c.id]: e.target.value }))}
                      placeholder="Tulis balasan untuk pelanggan..."
                      className="flex-1 rounded-lg border border-slate-200 bg-slate-50 px-3 py-2 text-xs"
                    />
                    <button
                      type="button"
                      onClick={() => {
                        const text = (replyDrafts[c.id] ?? '').trim();
                        if (!text) return;
                        replyComplaint(c.id, text, 'SELESAI');
                        setReplyDrafts((prev) => ({ ...prev, [c.id]: '' }));
                      }}
                      className="rounded-lg bg-[#125BC3] px-3.5 py-2 text-xs font-bold text-white"
                    >
                      Balas &amp; Selesai
                    </button>
                  </div>
                </div>
              ))}
            </div>
          )}

          {activeSection === 'belanjaku' && (
            <div className="space-y-4">
              <div className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs space-y-3">
                <h2 className="text-sm font-extrabold text-slate-900">Pesanan Belanjaku</h2>
                {state.orders.map((o) => (
                  <div key={o.id} className="rounded-xl border border-slate-200 p-3.5 flex flex-col sm:flex-row sm:items-center justify-between gap-2 text-xs">
                    <div>
                      <p className="font-bold text-slate-900">{o.id} — {o.customerName} ({o.paymentMethod})</p>
                      <p className="text-slate-500">{o.areaName} · Kurir: {o.courierName ?? 'Belum ada'}</p>
                    </div>
                    <div className="flex items-center gap-2">
                      <span className="font-extrabold text-[#125BC3] tabular-nums">{formatRupiah(o.total)}</span>
                      <StatusBadge status={o.status} />
                      {o.status === 'MENUNGGU' && (
                        <button
                          type="button"
                          onClick={() => assignCourierToOrder(o.id)}
                          className="rounded-lg bg-[#125BC3] px-2.5 py-1 text-[11px] font-bold text-white"
                        >
                          Tugaskan Kurir
                        </button>
                      )}
                    </div>
                  </div>
                ))}
              </div>
            </div>
          )}

          {activeSection === 'voucher' && (
            <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
              <form
                onSubmit={(e) => {
                  e.preventDefault();
                  setVoucherError('');
                  const res = saveVoucher(voucherForm, voucherIsNew, {
                    publishToInbox: voucherSendInbox,
                    sendPush: voucherSendInbox && voucherSendPush,
                  });
                  if (!res.ok) {
                    setVoucherError(res.error ?? 'Gagal menyimpan voucher.');
                    return;
                  }
                  setVoucherIsNew(true);
                  setVoucherSendInbox(true);
                  setVoucherSendPush(false);
                  setVoucherForm({
                    code: '',
                    title: '',
                    description: '',
                    discountType: 'FIXED',
                    discountValue: 5000,
                    minPurchase: 50000,
                    maxDiscount: 5000,
                    quota: 50,
                    usedCount: 0,
                    active: true,
                  });
                }}
                className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs space-y-3"
              >
                <h2 className="text-sm font-extrabold text-slate-900">
                  {voucherIsNew ? 'Tambah Voucher Baru' : `Edit Voucher ${voucherForm.code}`}
                </h2>
                <p className="text-[11px] text-slate-500">
                  Dilengkapi validasi anti-duplikat kode &amp; menjaga nilai usedCount saat mengedit voucher lama.
                </p>
                <input
                  value={voucherForm.code}
                  disabled={!voucherIsNew}
                  onChange={(e) => setVoucherForm((p) => ({ ...p, code: e.target.value.toUpperCase() }))}
                  placeholder="KODE (mis. DESA20)"
                  className="w-full rounded-lg border border-slate-200 px-3 py-2 text-xs uppercase disabled:bg-slate-100"
                />
                <input
                  value={voucherForm.title}
                  onChange={(e) => setVoucherForm((p) => ({ ...p, title: e.target.value }))}
                  placeholder="Judul voucher"
                  className="w-full rounded-lg border border-slate-200 px-3 py-2 text-xs"
                />
                <input
                  value={voucherForm.description}
                  onChange={(e) => setVoucherForm((p) => ({ ...p, description: e.target.value }))}
                  placeholder="Deskripsi singkat"
                  className="w-full rounded-lg border border-slate-200 px-3 py-2 text-xs"
                />
                <div className="grid grid-cols-2 gap-2">
                  <input
                    type="number"
                    value={voucherForm.discountValue}
                    onChange={(e) => setVoucherForm((p) => ({ ...p, discountValue: Number(e.target.value) }))}
                    placeholder="Nilai diskon"
                    className="rounded-lg border border-slate-200 px-3 py-2 text-xs"
                  />
                  <input
                    type="number"
                    value={voucherForm.quota}
                    onChange={(e) => setVoucherForm((p) => ({ ...p, quota: Number(e.target.value) }))}
                    placeholder="Kuota"
                    className="rounded-lg border border-slate-200 px-3 py-2 text-xs"
                  />
                </div>
                <div className="space-y-1.5 rounded-lg bg-slate-50 border border-slate-200 p-2.5 text-xs">
                  <label className="flex items-center gap-2 font-semibold text-slate-700">
                    <input
                      type="checkbox"
                      checked={voucherSendInbox}
                      onChange={(e) => {
                        setVoucherSendInbox(e.target.checked);
                        if (!e.target.checked) setVoucherSendPush(false);
                      }}
                    />
                    Tampilkan di Inbox Notifikasi (tab Promo &amp; Info)
                  </label>
                  <label className="flex items-center gap-2 font-medium text-slate-600 pl-5">
                    <input
                      type="checkbox"
                      disabled={!voucherSendInbox}
                      checked={voucherSendPush}
                      onChange={(e) => setVoucherSendPush(e.target.checked)}
                    />
                    Kirim push notification FCM ke HP pengguna
                  </label>
                </div>
                {voucherError && <p className="text-xs font-semibold text-rose-600">{voucherError}</p>}
                <div className="flex gap-2">
                  <button type="submit" className="rounded-lg bg-[#125BC3] px-4 py-2 text-xs font-bold text-white">
                    Simpan Voucher
                  </button>
                  {!voucherIsNew && (
                    <button
                      type="button"
                      onClick={() => {
                        setVoucherIsNew(true);
                        setVoucherSendInbox(true);
                        setVoucherSendPush(false);
                      }}
                      className="rounded-lg border border-slate-200 px-4 py-2 text-xs font-semibold"
                    >
                      Batal Edit
                    </button>
                  )}
                </div>
              </form>

              <div className="space-y-3">
                {state.vouchers.map((v) => (
                  <div key={v.code} className="bg-white rounded-2xl border border-slate-200 p-4 shadow-xs flex items-start justify-between gap-3">
                    <div>
                      <p className="text-sm font-extrabold text-[#125BC3]">{v.code}</p>
                      <p className="text-xs font-bold text-slate-900 mt-0.5">{v.title}</p>
                      <p className="text-xs text-slate-500 mt-0.5">
                        Terpakai {v.usedCount} / {v.quota} · Min {formatRupiah(v.minPurchase)}
                      </p>
                    </div>
                    <button
                      type="button"
                      onClick={() => {
                        setVoucherForm(v);
                        setVoucherIsNew(false);
                        setVoucherSendInbox(false);
                        setVoucherSendPush(false);
                        setVoucherError('');
                      }}
                      className="text-xs font-bold text-[#125BC3] hover:underline"
                    >
                      Edit
                    </button>
                  </div>
                ))}
              </div>
            </div>
          )}

          {activeSection === 'banner' && (
            <div className="space-y-4">
              <form
                onSubmit={(e) => {
                  e.preventDefault();
                  if (!bannerTitle.trim()) return;
                  addBanner({
                    title: bannerTitle.trim(),
                    subtitle: bannerSubtitle.trim() || 'Promo terbaru dari DesaPay.',
                    ctaLabel: bannerCta.trim() || 'Buka',
                    target: 'screen:belanjaku',
                    gradientFrom: '#0A55D6',
                    gradientTo: '#00C4FF',
                    enabled: true,
                  });
                  setBannerTitle('');
                  setBannerSubtitle('');
                }}
                className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs grid grid-cols-1 sm:grid-cols-3 gap-3"
              >
                <input
                  value={bannerTitle}
                  onChange={(e) => setBannerTitle(e.target.value)}
                  placeholder="Judul banner baru"
                  className="rounded-lg border border-slate-200 px-3 py-2 text-xs"
                />
                <input
                  value={bannerSubtitle}
                  onChange={(e) => setBannerSubtitle(e.target.value)}
                  placeholder="Deskripsi singkat"
                  className="rounded-lg border border-slate-200 px-3 py-2 text-xs"
                />
                <button type="submit" className="rounded-lg bg-[#125BC3] px-4 py-2 text-xs font-bold text-white">
                  Tambah Banner
                </button>
              </form>

              <div className="grid grid-cols-1 md:grid-cols-2 gap-3">
                {state.banners.map((b) => (
                  <div key={b.id} className="bg-white rounded-2xl border border-slate-200 p-4 flex items-center justify-between gap-3">
                    <div>
                      <p className="text-sm font-bold text-slate-900">{b.title}</p>
                      <p className="text-xs text-slate-500 mt-0.5">{b.subtitle}</p>
                    </div>
                    <button
                      type="button"
                      onClick={() => toggleBanner(b.id)}
                      className={`px-3 py-1.5 rounded-lg text-xs font-bold ${
                        b.enabled ? 'bg-emerald-50 text-emerald-700' : 'bg-slate-100 text-slate-600'
                      }`}
                    >
                      {b.enabled ? 'Aktif' : 'Nonaktif'}
                    </button>
                  </div>
                ))}
              </div>
            </div>
          )}

          {activeSection === 'menu' && (
            <div className="grid grid-cols-1 lg:grid-cols-2 gap-4">
              <div className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs space-y-2.5">
                <h2 className="text-sm font-extrabold text-slate-900">Urutan Blok Beranda (F2)</h2>
                {[...state.homeBlocks].sort((a, b) => a.order - b.order).map((block) => (
                  <div key={block.id} className="flex items-center justify-between rounded-xl border border-slate-200 px-3 py-2.5 text-xs">
                    <span className="font-bold text-slate-800">{block.title}</span>
                    <div className="flex items-center gap-1.5">
                      <button type="button" onClick={() => moveHomeBlock(block.id, 'up')} className="p-1 rounded hover:bg-slate-100">
                        <ArrowUp className="w-3.5 h-3.5" />
                      </button>
                      <button type="button" onClick={() => moveHomeBlock(block.id, 'down')} className="p-1 rounded hover:bg-slate-100">
                        <ArrowDown className="w-3.5 h-3.5" />
                      </button>
                      <button
                        type="button"
                        onClick={() => toggleHomeBlock(block.id)}
                        className={`px-2 py-1 rounded text-[11px] font-bold ${
                          block.enabled ? 'bg-emerald-50 text-emerald-700' : 'bg-slate-100 text-slate-500'
                        }`}
                      >
                        {block.enabled ? 'Tampil' : 'Sembunyi'}
                      </button>
                    </div>
                  </div>
                ))}
              </div>

              <div className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs space-y-2 max-h-96 overflow-y-auto">
                <h2 className="text-sm font-extrabold text-slate-900">Ikon Menu Beranda ({state.homeMenus.length})</h2>
                {state.homeMenus.map((m) => (
                  <div key={m.id} className="flex items-center justify-between rounded-lg border border-slate-100 px-3 py-2 text-xs">
                    <span className="font-semibold text-slate-800">{m.title}</span>
                    <button
                      type="button"
                      onClick={() => toggleHomeMenu(m.id)}
                      className={`px-2 py-0.5 rounded text-[11px] font-bold ${
                        m.enabled ? 'bg-emerald-50 text-emerald-700' : 'bg-slate-100 text-slate-500'
                      }`}
                    >
                      {m.enabled ? 'Aktif' : 'Off'}
                    </button>
                  </div>
                ))}
              </div>
            </div>
          )}

          {activeSection === 'pengumuman' && (
            <div className="space-y-4">
              <form
                onSubmit={(e) => {
                  e.preventDefault();
                  if (!annTitle.trim() || !annBody.trim()) return;
                  addAnnouncement(
                    { title: annTitle.trim(), body: annBody.trim(), type: annType, active: true },
                    { publishToInbox: annSendInbox, sendPush: annSendInbox && annSendPush },
                  );
                  setAnnTitle('');
                  setAnnBody('');
                }}
                className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs space-y-3"
              >
                <div className="flex items-center justify-between gap-2">
                  <h2 className="text-sm font-extrabold text-slate-900">Terbitkan Pengumuman / Info Promo</h2>
                  <select
                    value={annType}
                    onChange={(e) => setAnnType(e.target.value as 'INFO' | 'PROMO' | 'PERINGATAN')}
                    className="rounded-lg border border-slate-200 bg-slate-50 px-2.5 py-1.5 text-xs font-semibold"
                  >
                    <option value="INFO">Info Umum</option>
                    <option value="PROMO">Promo Belanjaku</option>
                    <option value="PERINGATAN">Peringatan</option>
                  </select>
                </div>
                <input
                  value={annTitle}
                  onChange={(e) => setAnnTitle(e.target.value)}
                  placeholder="Judul pengumuman"
                  className="w-full rounded-lg border border-slate-200 px-3 py-2 text-xs"
                />
                <textarea
                  rows={2}
                  value={annBody}
                  onChange={(e) => setAnnBody(e.target.value)}
                  placeholder="Isi pengumuman untuk pengguna..."
                  className="w-full rounded-lg border border-slate-200 px-3 py-2 text-xs"
                />
                <div className="space-y-1.5 rounded-lg bg-slate-50 border border-slate-200 p-3 text-xs">
                  <label className="flex items-center gap-2 font-semibold text-slate-700">
                    <input
                      type="checkbox"
                      checked={annSendInbox}
                      onChange={(e) => {
                        setAnnSendInbox(e.target.checked);
                        if (!e.target.checked) setAnnSendPush(false);
                      }}
                    />
                    Teruskan ke Inbox Notifikasi pengguna (tab Promo &amp; Info)
                  </label>
                  <label className="flex items-center gap-2 font-medium text-slate-600 pl-5">
                    <input
                      type="checkbox"
                      disabled={!annSendInbox}
                      checked={annSendPush}
                      onChange={(e) => setAnnSendPush(e.target.checked)}
                    />
                    Kirim push notification FCM ke seluruh perangkat aktif
                  </label>
                </div>
                <button type="submit" className="rounded-lg bg-[#125BC3] px-4 py-2 text-xs font-bold text-white">
                  Terbitkan Pengumuman
                </button>
              </form>

              {state.notificationDeliveries.length > 0 && (
                <div className="bg-white rounded-2xl border border-slate-200 p-4 shadow-xs space-y-2">
                  <h3 className="text-xs font-extrabold uppercase tracking-wide text-slate-500">
                    Riwayat Pengiriman Notifikasi
                  </h3>
                  {state.notificationDeliveries.slice(0, 5).map((d) => (
                    <div key={d.id} className="flex items-center justify-between gap-2 text-xs border-t border-slate-100 pt-2 first:border-t-0 first:pt-0">
                      <div className="min-w-0">
                        <p className="font-bold text-slate-800 truncate">{d.title}</p>
                        <p className="text-[11px] text-slate-500">{formatDateTime(d.createdAt)}</p>
                      </div>
                      <span className="shrink-0 text-[11px] font-semibold px-2 py-0.5 rounded-md bg-emerald-50 text-emerald-700 border border-emerald-200">
                        {d.pushRequested ? `Inbox + Push (${d.sentCount} perangkat)` : 'Hanya Inbox In-App'}
                      </span>
                    </div>
                  ))}
                </div>
              )}

              {state.announcements.map((a) => (
                <div key={a.id} className="bg-white rounded-2xl border border-slate-200 p-4 flex items-center justify-between gap-3">
                  <div>
                    <p className="text-sm font-bold text-slate-900">{a.title}</p>
                    <p className="text-xs text-slate-600 mt-0.5">{a.body}</p>
                  </div>
                  <button
                    type="button"
                    onClick={() => toggleAnnouncement(a.id)}
                    className={`px-3 py-1 rounded-lg text-xs font-bold ${
                      a.active ? 'bg-emerald-50 text-emerald-700' : 'bg-slate-100 text-slate-600'
                    }`}
                  >
                    {a.active ? 'Aktif' : 'Arsip'}
                  </button>
                </div>
              ))}
            </div>
          )}

          {activeSection === 'sahabat_ai' && (
            <div className="space-y-4">
              <div className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs space-y-5">
                <div className="flex flex-col sm:flex-row sm:items-center justify-between gap-3 pb-4 border-b border-slate-100">
                  <div>
                    <h2 className="text-sm font-extrabold text-slate-900">Kontrol Sahabat DesaPay AI</h2>
                    <p className="text-xs text-slate-500 mt-0.5">
                      Atur status fitur, kuota harian per akun, dan batas token agar biaya Gemini API tetap hemat.
                    </p>
                  </div>
                  <button
                    type="button"
                    onClick={() => updateAiChatConfig({ enabled: !state.aiChatConfig.enabled })}
                    className={`px-4 py-2 rounded-xl text-xs font-bold transition shrink-0 ${
                      state.aiChatConfig.enabled
                        ? 'bg-emerald-50 text-emerald-700 border border-emerald-200 hover:bg-emerald-100'
                        : 'bg-rose-50 text-rose-700 border border-rose-200 hover:bg-rose-100'
                    }`}
                  >
                    {state.aiChatConfig.enabled ? 'Aktif (Klik Nonaktifkan)' : 'Nonaktif (Klik Aktifkan)'}
                  </button>
                </div>

                <div className="grid grid-cols-1 sm:grid-cols-3 gap-3">
                  <div className="rounded-xl bg-slate-50 border border-slate-200 p-3.5">
                    <p className="text-[11px] font-medium text-slate-500">Pemakaian Pratinjau Hari Ini</p>
                    <p className="text-lg font-extrabold text-slate-900 tabular-nums mt-1">
                      {state.aiQuotaUsed} / {state.aiChatConfig.dailyLimit}
                    </p>
                  </div>
                  <div className="rounded-xl bg-slate-50 border border-slate-200 p-3.5">
                    <p className="text-[11px] font-medium text-slate-500">Model Utama (Produksi)</p>
                    <p className="text-sm font-bold text-[#125BC3] mt-1.5 font-mono">
                      gemini-2.5-flash-lite
                    </p>
                  </div>
                  <div className="rounded-xl bg-slate-50 border border-slate-200 p-3.5">
                    <p className="text-[11px] font-medium text-slate-500">Reset Kuota</p>
                    <p className="text-sm font-bold text-slate-900 mt-1.5">
                      Otomatis 00:00 WIB
                    </p>
                  </div>
                </div>

                <div className="grid grid-cols-1 sm:grid-cols-2 gap-4 text-xs">
                  <label className="space-y-1.5">
                    <span className="font-bold text-slate-700">Kuota pesan gratis per user / hari</span>
                    <input
                      type="number"
                      min={1}
                      max={200}
                      value={state.aiChatConfig.dailyLimit}
                      onChange={(e) =>
                        updateAiChatConfig({
                          dailyLimit: Math.max(1, Math.min(200, Number(e.target.value) || 20)),
                        })
                      }
                      className="w-full rounded-xl border border-slate-200 bg-slate-50 px-3 py-2 font-semibold tabular-nums"
                    />
                  </label>
                  <label className="space-y-1.5">
                    <span className="font-bold text-slate-700">Batas konteks riwayat (maks pesan)</span>
                    <input
                      type="number"
                      min={2}
                      max={12}
                      value={state.aiChatConfig.maxContextMessages}
                      onChange={(e) =>
                        updateAiChatConfig({
                          maxContextMessages: Math.max(2, Math.min(12, Number(e.target.value) || 6)),
                        })
                      }
                      className="w-full rounded-xl border border-slate-200 bg-slate-50 px-3 py-2 font-semibold tabular-nums"
                    />
                  </label>
                  <label className="space-y-1.5">
                    <span className="font-bold text-slate-700">Batas token balasan (maxOutputTokens)</span>
                    <input
                      type="number"
                      min={64}
                      max={400}
                      value={state.aiChatConfig.maxOutputTokens}
                      onChange={(e) =>
                        updateAiChatConfig({
                          maxOutputTokens: Math.max(64, Math.min(400, Number(e.target.value) || 180)),
                        })
                      }
                      className="w-full rounded-xl border border-slate-200 bg-slate-50 px-3 py-2 font-semibold tabular-nums"
                    />
                  </label>
                  <label className="space-y-1.5">
                    <span className="font-bold text-slate-700">Gaya bahasa default</span>
                    <select
                      value={state.aiChatConfig.defaultTone}
                      onChange={(e) =>
                        updateAiChatConfig({ defaultTone: e.target.value as AiChatTone })
                      }
                      className="w-full rounded-xl border border-slate-200 bg-slate-50 px-3 py-2 font-semibold"
                    >
                      <option value="santai">Santai &amp; hangat</option>
                      <option value="seimbang">Seimbang &amp; rapi</option>
                      <option value="solutif">Solutif &amp; ringkas</option>
                    </select>
                  </label>
                </div>

                <label className="block space-y-1.5 text-xs">
                  <span className="font-bold text-slate-700">Pesan saat fitur dinonaktifkan</span>
                  <textarea
                    rows={2}
                    value={state.aiChatConfig.maintenanceMessage}
                    onChange={(e) => updateAiChatConfig({ maintenanceMessage: e.target.value })}
                    className="w-full rounded-xl border border-slate-200 bg-slate-50 px-3 py-2"
                  />
                </label>

                <div className="flex flex-wrap items-center justify-between gap-2 pt-2 border-t border-slate-100">
                  <p className="text-[11px] text-slate-500">
                    Kunci API di produksi wajib disimpan sebagai secret Supabase (<code>GEMINI_API_KEY</code>).
                  </p>
                  <button
                    type="button"
                    onClick={resetAiQuotaToday}
                    className="px-3.5 py-2 rounded-xl border border-slate-200 bg-white text-xs font-bold text-slate-700 hover:bg-slate-50 transition"
                  >
                    Reset Kuota Pratinjau Hari Ini
                  </button>
                </div>
              </div>

              <div className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs space-y-3">
                <div>
                  <h3 className="text-sm font-extrabold text-slate-900">Paket Chat Ekstra (Prabayar Saldo)</h3>
                  <p className="text-xs text-slate-500 mt-0.5">
                    Atur harga dan jumlah chat tambahan. Kuota ekstra tidak hangus saat reset 00:00 WIB.
                  </p>
                </div>
                <div className="grid grid-cols-1 md:grid-cols-3 gap-3">
                  {state.aiPackages.map((pkg) => (
                    <div key={pkg.id} className="rounded-xl border border-slate-200 bg-slate-50/70 p-3.5 space-y-2.5 text-xs">
                      <div className="flex items-center justify-between gap-2">
                        <p className="font-extrabold text-slate-900">Paket {pkg.name}</p>
                        <button
                          type="button"
                          onClick={() => updateAiPackage(pkg.id, { active: !pkg.active })}
                          className={`px-2 py-0.5 rounded-md text-[11px] font-bold ${
                            pkg.active ? 'bg-emerald-50 text-emerald-700 border border-emerald-200' : 'bg-slate-200 text-slate-600'
                          }`}
                        >
                          {pkg.active ? 'Aktif' : 'Off'}
                        </button>
                      </div>
                      <label className="block space-y-1">
                        <span className="text-[11px] font-medium text-slate-500">Harga (Rp)</span>
                        <input
                          type="number"
                          min={500}
                          step={500}
                          value={pkg.priceIdr}
                          onChange={(e) =>
                            updateAiPackage(pkg.id, { priceIdr: Math.max(500, Number(e.target.value) || 500) })
                          }
                          className="w-full rounded-lg border border-slate-200 bg-white px-2.5 py-1.5 font-semibold tabular-nums"
                        />
                      </label>
                      <label className="block space-y-1">
                        <span className="text-[11px] font-medium text-slate-500">Isi Kuota (chat)</span>
                        <input
                          type="number"
                          min={5}
                          step={5}
                          value={pkg.extraChats}
                          onChange={(e) =>
                            updateAiPackage(pkg.id, { extraChats: Math.max(5, Number(e.target.value) || 5) })
                          }
                          className="w-full rounded-lg border border-slate-200 bg-white px-2.5 py-1.5 font-semibold tabular-nums"
                        />
                      </label>
                      <p className="text-[11px] text-slate-500 tabular-nums">
                        Estimasi: ~Rp {Math.round(pkg.priceIdr / Math.max(pkg.extraChats, 1))}/chat
                      </p>
                    </div>
                  ))}
                </div>
              </div>
            </div>
          )}

          {activeSection === 'audit' && (
            <div className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs space-y-4">
              <div className="flex items-center justify-between gap-2">
                <h2 className="text-sm font-extrabold text-slate-900">Audit Log Operasional</h2>
                <button
                  type="button"
                  onClick={exportAuditCsv}
                  className="inline-flex items-center gap-1.5 rounded-lg bg-[#125BC3] px-3 py-2 text-xs font-bold text-white"
                >
                  <Download className="w-3.5 h-3.5" />
                  Export CSV Aman
                </button>
              </div>
              <div className="overflow-x-auto">
                <table className="w-full text-xs text-left">
                  <thead className="text-slate-500 border-b border-slate-200">
                    <tr>
                      <th className="py-2 pr-3">Waktu</th>
                      <th className="py-2 pr-3">Aktor</th>
                      <th className="py-2 pr-3">Aksi</th>
                      <th className="py-2 pr-3">Target</th>
                      <th className="py-2">Detail</th>
                    </tr>
                  </thead>
                  <tbody className="divide-y divide-slate-100">
                    {state.auditLogs.map((a) => (
                      <tr key={a.id}>
                        <td className="py-2.5 pr-3 whitespace-nowrap text-slate-500">{formatDateTime(a.createdAt)}</td>
                        <td className="py-2.5 pr-3 font-medium">{a.actor} ({roleLabel(a.role)})</td>
                        <td className="py-2.5 pr-3 font-mono font-bold text-[#125BC3]">{a.action}</td>
                        <td className="py-2.5 pr-3 font-mono">{a.target}</td>
                        <td className="py-2.5 text-slate-600">{a.detail}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            </div>
          )}

          {activeSection === 'peran' && (
            <div className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs space-y-3">
              <h2 className="text-sm font-extrabold text-slate-900">Kelola Peran Pengguna &amp; Admin</h2>
              {state.users.map((u) => (
                <div key={u.uid} className="flex flex-col sm:flex-row sm:items-center justify-between gap-2 rounded-xl border border-slate-200 p-3 text-xs">
                  <div>
                    <p className="font-bold text-slate-900">{u.name}</p>
                    <p className="text-slate-500">{u.email}</p>
                  </div>
                  <select
                    value={u.role}
                    onChange={(e) => updateUserRoleOrKyc(u.uid, { role: e.target.value as UserRole })}
                    className="rounded-lg border border-slate-200 bg-slate-50 px-3 py-1.5 text-xs font-semibold"
                  >
                    <option value="user">Pengguna</option>
                    <option value="courier">Kurir</option>
                    <option value="super_admin">Super Admin</option>
                    <option value="finance">Finance</option>
                    <option value="cs">Customer Service</option>
                    <option value="marketing">Marketing</option>
                    <option value="ops">Operasional</option>
                  </select>
                </div>
              ))}
            </div>
          )}
        </main>
      </div>
    </div>
  );
};

const KpiCard: React.FC<{ label: string; value: string; accent: string }> = ({ label, value, accent }) => (
  <div className="bg-white rounded-2xl border border-slate-200 p-5 shadow-xs">
    <p className="text-xs font-medium text-slate-500">{label}</p>
    <p className={`text-xl font-extrabold mt-1.5 tabular-nums ${accent}`}>{value}</p>
  </div>
);
