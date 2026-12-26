import React, { useMemo, useState } from 'react';
import {
  ArrowDownLeft,
  ArrowUpRight,
  Bell,
  ChevronRight,
  Eye,
  EyeOff,
  Megaphone,
  Plus,
  ShoppingCart,
  Tag,
} from 'lucide-react';
import { useApp } from '../context/AppContext';
import type { UserModalRoute } from '../types/desapay';
import { formatDateTime, formatRupiah } from '../utils/format';
import { MenuIcon } from '../components/MenuIcon';
import { StatusBadge } from '../components/StatusBadge';

interface HomePageProps {
  onNavigateModal: (route: UserModalRoute) => void;
  onSwitchTab: (tab: 'beranda' | 'riwayat' | 'dompet' | 'profil') => void;
}

export const HomePage: React.FC<HomePageProps> = ({ onNavigateModal, onSwitchTab }) => {
  const { state, currentUser } = useApp();
  const [hideBalance, setHideBalance] = useState(false);
  const [bannerIndex, setBannerIndex] = useState(0);

  const activeBanners = useMemo(
    () => state.banners.filter((b) => b.enabled).sort((a, b) => a.order - b.order),
    [state.banners],
  );
  const activeMenus = useMemo(
    () => state.homeMenus.filter((m) => m.enabled).sort((a, b) => a.order - b.order),
    [state.homeMenus],
  );
  const visibleBlocks = useMemo(
    () => state.homeBlocks.filter((b) => b.enabled).sort((a, b) => a.order - b.order),
    [state.homeBlocks],
  );
  const unreadCount = state.notifications.filter((n) => !n.read).length;
  const cartCount = state.cart.reduce((sum, c) => sum + c.quantity, 0);
  const recentTrx = state.transactions.filter((t) => t.userId === currentUser.uid).slice(0, 4);
  const activeAnnouncement = state.announcements.find((a) => a.active);
  const activeVouchers = state.vouchers.filter((v) => v.active).slice(0, 2);

  const handleTarget = (target: string) => {
    if (target === 'screen:belanjaku') {
      onNavigateModal({ type: 'belanjaku' });
    } else if (target === 'screen:pulsa') {
      onNavigateModal({ type: 'ppob', category: 'Pulsa', title: 'Pulsa Reguler' });
    } else if (target === 'screen:semua_layanan') {
      onNavigateModal({ type: 'semua_layanan' });
    } else if (target.startsWith('ppob:')) {
      const cat = target.slice(5);
      onNavigateModal({ type: 'ppob', category: cat, title: cat });
    } else {
      onNavigateModal({ type: 'semua_layanan' });
    }
  };

  const safeBanner = activeBanners[bannerIndex % Math.max(1, activeBanners.length)];

  return (
    <div className="pb-24 space-y-5">
      {/* Header + Balance Hero */}
      <div className="bg-gradient-to-br from-[#0A55D6] via-[#0B5EE0] to-[#00A8E8] text-white rounded-b-3xl px-4 pt-5 pb-6 shadow-md">
        <div className="flex items-center justify-between mb-5">
          <div className="flex items-center gap-2.5">
            <img
              src="/assets/logo/logo.png"
              alt="Logo DesaPay"
              className="w-9 h-9 rounded-xl bg-white object-contain p-1 shadow-sm"
            />
            <div>
              <p className="text-[11px] text-blue-100 leading-tight">Halo, Selamat Datang</p>
              <h1 className="text-base font-bold leading-tight">{currentUser.name}</h1>
            </div>
          </div>
          <div className="flex items-center gap-2">
            <button
              type="button"
              onClick={() => onNavigateModal({ type: 'belanjaku_cart' })}
              className="relative p-2 rounded-xl bg-white/15 hover:bg-white/25 transition"
              aria-label="Keranjang Belanjaku"
            >
              <ShoppingCart className="w-5 h-5" />
              {cartCount > 0 && (
                <span className="absolute -top-1 -right-1 min-w-[18px] h-[18px] px-1 rounded-full bg-amber-400 text-slate-900 text-[10px] font-bold flex items-center justify-center">
                  {cartCount}
                </span>
              )}
            </button>
            <button
              type="button"
              onClick={() => onNavigateModal({ type: 'notifikasi' })}
              className="relative p-2 rounded-xl bg-white/15 hover:bg-white/25 transition"
              aria-label="Notifikasi"
            >
              <Bell className="w-5 h-5" />
              {unreadCount > 0 && (
                <span className="absolute -top-1 -right-1 min-w-[18px] h-[18px] px-1 rounded-full bg-rose-500 text-white text-[10px] font-bold flex items-center justify-center">
                  {unreadCount}
                </span>
              )}
            </button>
          </div>
        </div>

        {/* Balance Card */}
        <div className="rounded-2xl bg-white/15 backdrop-blur-md border border-white/20 p-4">
          <div className="flex items-center justify-between">
            <span className="text-xs font-medium text-blue-100">Saldo DesaPay</span>
            <button
              type="button"
              onClick={() => setHideBalance((prev) => !prev)}
              className="inline-flex items-center gap-1 text-xs text-blue-50 hover:text-white"
            >
              {hideBalance ? <Eye className="w-3.5 h-3.5" /> : <EyeOff className="w-3.5 h-3.5" />}
              {hideBalance ? 'Tampilkan' : 'Sembunyikan'}
            </button>
          </div>
          <p className="text-2xl font-extrabold tracking-tight mt-1 tabular-nums">
            {hideBalance ? 'Rp •••••••' : formatRupiah(currentUser.balance)}
          </p>
          <div className="grid grid-cols-3 gap-2 mt-4">
            <button
              type="button"
              onClick={() => onSwitchTab('dompet')}
              className="flex items-center justify-center gap-1.5 rounded-xl bg-white text-[#0A55D6] py-2 text-xs font-bold shadow-xs hover:bg-blue-50 transition"
            >
              <Plus className="w-4 h-4" />
              Top Up
            </button>
            <button
              type="button"
              onClick={() => onSwitchTab('dompet')}
              className="flex items-center justify-center gap-1.5 rounded-xl bg-white/20 text-white py-2 text-xs font-semibold hover:bg-white/30 transition"
            >
              <ArrowUpRight className="w-4 h-4" />
              Tarik Saldo
            </button>
            <button
              type="button"
              onClick={() => onNavigateModal({ type: 'belanjaku' })}
              className="flex items-center justify-center gap-1.5 rounded-xl bg-white/20 text-white py-2 text-xs font-semibold hover:bg-white/30 transition"
            >
              <ShoppingCart className="w-4 h-4" />
              Belanjaku
            </button>
          </div>
        </div>
      </div>

      {/* Modular Server-Driven Home Blocks (F2 Home Engine) */}
      <div className="px-4 space-y-5">
        {visibleBlocks.map((block) => {
          if (block.type === 'banner_carousel' && safeBanner) {
            return (
              <section key={block.id} className="space-y-2.5">
                <div
                  className="rounded-2xl p-5 text-white shadow-sm relative overflow-hidden"
                  style={{
                    backgroundImage: `linear-gradient(135deg, ${safeBanner.gradientFrom}, ${safeBanner.gradientTo})`,
                  }}
                >
                  <p className="text-[11px] font-semibold uppercase tracking-wider text-white/80">
                    Info &amp; Promo DesaPay
                  </p>
                  <h2 className="text-lg font-bold mt-1">{safeBanner.title}</h2>
                  <p className="text-xs text-white/90 mt-1 max-w-md leading-relaxed">
                    {safeBanner.subtitle}
                  </p>
                  <button
                    type="button"
                    onClick={() => handleTarget(safeBanner.target)}
                    className="mt-3 inline-flex items-center gap-1 rounded-xl bg-white px-3.5 py-2 text-xs font-bold text-slate-900 hover:bg-slate-100 transition"
                  >
                    {safeBanner.ctaLabel}
                    <ChevronRight className="w-3.5 h-3.5" />
                  </button>
                </div>
                {activeBanners.length > 1 && (
                  <div className="flex items-center justify-center gap-1.5">
                    {activeBanners.map((b, i) => (
                      <button
                        key={b.id}
                        type="button"
                        onClick={() => setBannerIndex(i)}
                        aria-label={`Banner ${i + 1}`}
                        className={`h-1.5 rounded-full transition-all ${
                          i === bannerIndex % activeBanners.length
                            ? 'w-6 bg-[#0A55D6]'
                            : 'w-2 bg-slate-300'
                        }`}
                      />
                    ))}
                  </div>
                )}
              </section>
            );
          }

          if (block.type === 'menu_grid') {
            return (
              <section key={block.id} className="bg-white rounded-2xl border border-slate-200 p-4 shadow-xs">
                <div className="flex items-center justify-between mb-3.5">
                  <h2 className="text-sm font-bold text-slate-900">{block.title}</h2>
                  <button
                    type="button"
                    onClick={() => onNavigateModal({ type: 'semua_layanan' })}
                    className="text-xs font-semibold text-[#0A55D6] hover:underline"
                  >
                    Lihat semua
                  </button>
                </div>
                <div className="grid grid-cols-5 gap-y-4 gap-x-1">
                  {activeMenus.slice(0, 10).map((menu) => (
                    <button
                      key={menu.id}
                      type="button"
                      onClick={() => handleTarget(menu.target)}
                      className="flex flex-col items-center gap-1.5 group"
                    >
                      <div
                        className="w-11 h-11 rounded-2xl flex items-center justify-center transition group-hover:scale-105 border border-black/5"
                        style={{ backgroundColor: menu.badgeColor }}
                      >
                        <MenuIcon iconKey={menu.iconKey} className="w-5 h-5" color={menu.iconColor} />
                      </div>
                      <span className="text-[11px] font-medium text-slate-700 text-center leading-tight line-clamp-2">
                        {menu.title}
                      </span>
                    </button>
                  ))}
                </div>
              </section>
            );
          }

          if (block.type === 'announcement' && activeAnnouncement) {
            return (
              <section
                key={block.id}
                className="rounded-2xl bg-blue-50 border border-blue-200 p-3.5 flex items-start gap-3"
              >
                <div className="w-8 h-8 rounded-xl bg-[#0A55D6] text-white flex items-center justify-center shrink-0">
                  <Megaphone className="w-4 h-4" />
                </div>
                <div>
                  <h3 className="text-xs font-bold text-slate-900">{activeAnnouncement.title}</h3>
                  <p className="text-xs text-slate-600 mt-0.5 leading-relaxed">
                    {activeAnnouncement.body}
                  </p>
                </div>
              </section>
            );
          }

          if (block.type === 'promo_cards' && activeVouchers.length > 0) {
            return (
              <section key={block.id} className="space-y-2.5">
                <div className="flex items-center justify-between">
                  <h2 className="text-sm font-bold text-slate-900">{block.title}</h2>
                  <button
                    type="button"
                    onClick={() => onNavigateModal({ type: 'belanjaku' })}
                    className="text-xs font-semibold text-[#0A55D6] hover:underline"
                  >
                    Belanja sekarang
                  </button>
                </div>
                <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
                  {activeVouchers.map((voucher) => (
                    <button
                      key={voucher.code}
                      type="button"
                      onClick={() => onNavigateModal({ type: 'belanjaku' })}
                      className="text-left rounded-2xl bg-white border border-slate-200 p-3.5 hover:border-[#0A55D6] transition shadow-xs"
                    >
                      <div className="flex items-center gap-2 text-[#0A55D6]">
                        <Tag className="w-4 h-4" />
                        <span className="text-xs font-extrabold tracking-wide">{voucher.code}</span>
                      </div>
                      <p className="text-xs font-bold text-slate-900 mt-1.5">{voucher.title}</p>
                      <p className="text-[11px] text-slate-500 mt-0.5">{voucher.description}</p>
                    </button>
                  ))}
                </div>
              </section>
            );
          }

          if (block.type === 'service_highlights') {
            return (
              <section key={block.id} className="bg-white rounded-2xl border border-slate-200 p-4 shadow-xs">
                <div className="flex items-center justify-between mb-3">
                  <h2 className="text-sm font-bold text-slate-900">Transaksi Terakhir</h2>
                  <button
                    type="button"
                    onClick={() => onSwitchTab('riwayat')}
                    className="text-xs font-semibold text-[#0A55D6] hover:underline"
                  >
                    Riwayat lengkap
                  </button>
                </div>
                {recentTrx.length === 0 ? (
                  <p className="text-xs text-slate-500 py-4 text-center">Belum ada transaksi.</p>
                ) : (
                  <div className="divide-y divide-slate-100">
                    {recentTrx.map((trx) => {
                      const isCredit = trx.category === 'TOPUP';
                      return (
                        <div key={trx.id} className="py-3 flex items-center justify-between gap-3">
                          <div className="flex items-center gap-3 min-w-0">
                            <div
                              className={`w-9 h-9 rounded-xl flex items-center justify-center shrink-0 ${
                                isCredit
                                  ? 'bg-emerald-50 text-emerald-600'
                                  : 'bg-slate-100 text-slate-700'
                              }`}
                            >
                              {isCredit ? (
                                <ArrowDownLeft className="w-4 h-4" />
                              ) : (
                                <ArrowUpRight className="w-4 h-4" />
                              )}
                            </div>
                            <div className="min-w-0">
                              <p className="text-xs font-semibold text-slate-900 truncate">
                                {trx.title}
                              </p>
                              <p className="text-[11px] text-slate-500 truncate">
                                {formatDateTime(trx.createdAt)}
                              </p>
                            </div>
                          </div>
                          <div className="text-right shrink-0">
                            <p
                              className={`text-xs font-bold tabular-nums ${
                                isCredit ? 'text-emerald-600' : 'text-slate-900'
                              }`}
                            >
                              {isCredit ? '+' : '-'}
                              {formatRupiah(trx.total)}
                            </p>
                            <div className="mt-1">
                              <StatusBadge status={trx.status} />
                            </div>
                          </div>
                        </div>
                      );
                    })}
                  </div>
                )}
              </section>
            );
          }

          return null;
        })}
      </div>
    </div>
  );
};
