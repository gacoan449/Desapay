import React, { useState } from 'react';
import { Bell, CheckCheck, ChevronRight, Megaphone, Tag } from 'lucide-react';
import { useApp } from '../context/AppContext';
import type { UserModalRoute } from '../types/desapay';
import { formatDateTime } from '../utils/format';

interface NotificationsPageProps {
  onNavigate?: (route: UserModalRoute) => void;
}

export const NotificationsPage: React.FC<NotificationsPageProps> = ({ onNavigate }) => {
  const { state, markNotificationRead, markAllNotificationsRead } = useApp();
  const [tab, setTab] = useState<'transaksi' | 'promo'>('transaksi');

  const items = state.notifications.filter((n) => n.tab === tab);
  const unreadPromoCount = state.notifications.filter((n) => n.tab === 'promo' && !n.read).length;

  return (
    <div className="space-y-4">
      <div className="flex items-center justify-between gap-2">
        <div className="grid grid-cols-2 bg-slate-100 p-1 rounded-xl gap-1 flex-1">
          <button
            type="button"
            onClick={() => setTab('transaksi')}
            className={`py-2 text-xs font-bold rounded-lg transition ${
              tab === 'transaksi' ? 'bg-white text-[#0A55D6] shadow-xs' : 'text-slate-600'
            }`}
          >
            Aktivitas Transaksi
          </button>
          <button
            type="button"
            onClick={() => setTab('promo')}
            className={`py-2 text-xs font-bold rounded-lg transition flex items-center justify-center gap-1.5 ${
              tab === 'promo' ? 'bg-white text-[#0A55D6] shadow-xs' : 'text-slate-600'
            }`}
          >
            <span>Promo &amp; Info</span>
            {unreadPromoCount > 0 && (
              <span className="min-w-[18px] h-[18px] px-1 rounded-full bg-amber-500 text-white text-[10px] font-bold flex items-center justify-center">
                {unreadPromoCount}
              </span>
            )}
          </button>
        </div>
        <button
          type="button"
          onClick={markAllNotificationsRead}
          className="inline-flex items-center gap-1 rounded-xl border border-slate-200 px-3 py-2 text-[11px] font-semibold text-slate-700 hover:bg-slate-50 shrink-0"
        >
          <CheckCheck className="w-3.5 h-3.5" />
          Tandai Dibaca
        </button>
      </div>

      {items.length === 0 ? (
        <div className="rounded-xl border border-slate-200 p-8 text-center text-xs text-slate-500">
          {tab === 'promo'
            ? 'Belum ada pengumuman, promo, atau voucher terbaru.'
            : 'Belum ada notifikasi aktivitas transaksi.'}
        </div>
      ) : (
        <div className="space-y-2.5">
          {items.map((n) => {
            const isVoucherOrPromo = n.category === 'voucher' || n.category === 'promo';
            const isAnnouncement = n.category === 'pengumuman';
            const Icon = isVoucherOrPromo ? Tag : isAnnouncement ? Megaphone : Bell;
            const badgeColor = isVoucherOrPromo
              ? 'bg-amber-500 text-white'
              : isAnnouncement
                ? 'bg-[#0A55D6] text-white'
                : 'bg-[#0A55D6] text-white';

            return (
              <button
                key={n.id}
                type="button"
                onClick={() => {
                  markNotificationRead(n.id);
                  if (n.routeTarget === 'screen:belanjaku' && onNavigate) {
                    onNavigate({ type: 'belanjaku' });
                  }
                }}
                className={`w-full text-left rounded-xl border p-3.5 transition ${
                  n.read
                    ? 'border-slate-200 bg-white hover:bg-slate-50'
                    : 'border-blue-200 bg-blue-50/70 hover:bg-blue-50'
                }`}
              >
                <div className="flex items-start gap-3">
                  <div
                    className={`w-9 h-9 rounded-xl flex items-center justify-center shrink-0 ${
                      n.read ? 'bg-slate-100 text-slate-500' : badgeColor
                    }`}
                  >
                    <Icon className="w-4 h-4" />
                  </div>
                  <div className="flex-1 min-w-0">
                    <div className="flex items-center justify-between gap-2">
                      <p className="text-xs font-bold text-slate-900">{n.title}</p>
                      {!n.read && <span className="w-2 h-2 rounded-full bg-[#0A55D6] shrink-0" />}
                    </div>
                    <p className="text-xs text-slate-600 mt-0.5 leading-relaxed">{n.body}</p>
                    <div className="flex items-center justify-between mt-1.5">
                      <p className="text-[11px] text-slate-400">{formatDateTime(n.createdAt)}</p>
                      {n.routeTarget === 'screen:belanjaku' && (
                        <span className="inline-flex items-center gap-0.5 text-[11px] font-bold text-[#0A55D6]">
                          Buka Belanjaku
                          <ChevronRight className="w-3.5 h-3.5" />
                        </span>
                      )}
                    </div>
                  </div>
                </div>
              </button>
            );
          })}
        </div>
      )}
    </div>
  );
};
