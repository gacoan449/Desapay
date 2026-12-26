import React from 'react';
import { CheckCircle2, LogOut, MapPin, PackageCheck, Phone, Truck } from 'lucide-react';
import { useApp } from '../context/AppContext';
import type { BelanjakuOrderStatus } from '../types/desapay';
import { formatDateTime, formatRupiah, orderStatusLabel } from '../utils/format';
import { StatusBadge } from '../components/StatusBadge';

const NEXT_STEP: Partial<Record<BelanjakuOrderStatus, { next: BelanjakuOrderStatus; label: string }>> = {
  ASSIGNED: { next: 'ACCEPTED', label: 'Terima Tugas' },
  ACCEPTED: { next: 'PICKED_UP', label: 'Tandai Diambil dari Toko' },
  PICKED_UP: { next: 'ON_DELIVERY', label: 'Mulai Pengantaran' },
  ON_DELIVERY: { next: 'DELIVERED', label: 'Selesaikan Pengantaran' },
};

export const CourierPage: React.FC = () => {
  const { state, courierUser, advanceOrderStatus, setSurface, showToast } = useApp();

  const orders = state.orders.filter(
    (o) => o.courierId === courierUser.uid || o.status === 'ASSIGNED',
  );
  const activeOrders = orders.filter((o) => o.status !== 'DELIVERED' && o.status !== 'DIBATALKAN');
  const completedOrders = orders.filter((o) => o.status === 'DELIVERED');

  return (
    <div className="min-h-screen bg-[#F8FAFC] pb-12">
      <header className="bg-[#10243D] text-white px-4 py-4 shadow-sm">
        <div className="max-w-3xl mx-auto flex items-center justify-between gap-3">
          <div className="flex items-center gap-3">
            <div className="w-10 h-10 rounded-xl bg-[#125BC3] flex items-center justify-center">
              <Truck className="w-5 h-5" />
            </div>
            <div>
              <h1 className="text-base font-extrabold">Portal Kurir DesaPay</h1>
              <p className="text-xs text-slate-300">{courierUser.name} · {courierUser.phone}</p>
            </div>
          </div>
          <button
            type="button"
            onClick={() => {
              showToast('Keluar dari sesi kurir.', 'info');
              setSurface('user');
            }}
            className="inline-flex items-center gap-1.5 rounded-xl bg-white/10 hover:bg-white/20 px-3 py-2 text-xs font-semibold transition"
          >
            <LogOut className="w-4 h-4" />
            Keluar
          </button>
        </div>
      </header>

      <main className="max-w-3xl mx-auto px-4 pt-5 space-y-5">
        <div className="grid grid-cols-2 gap-3">
          <div className="rounded-2xl bg-white border border-slate-200 p-4 shadow-xs">
            <p className="text-xs text-slate-500">Tugas Aktif</p>
            <p className="text-2xl font-extrabold text-[#0A55D6] mt-1 tabular-nums">{activeOrders.length}</p>
          </div>
          <div className="rounded-2xl bg-white border border-slate-200 p-4 shadow-xs">
            <p className="text-xs text-slate-500">Selesai Diantar</p>
            <p className="text-2xl font-extrabold text-emerald-600 mt-1 tabular-nums">{completedOrders.length}</p>
          </div>
        </div>

        <section className="space-y-3">
          <h2 className="text-sm font-extrabold text-slate-900">Antrian Pengantaran</h2>
          {activeOrders.length === 0 ? (
            <div className="rounded-2xl bg-white border border-slate-200 p-8 text-center">
              <PackageCheck className="w-9 h-9 text-emerald-500 mx-auto" />
              <p className="text-sm font-bold text-slate-700 mt-2">Semua pesanan selesai diantar</p>
              <p className="text-xs text-slate-500 mt-1">Tugas baru dari Belanjaku akan muncul di sini.</p>
            </div>
          ) : (
            activeOrders.map((order) => {
              const step = NEXT_STEP[order.status];
              const isCodFinal = order.status === 'ON_DELIVERY' && order.paymentMethod === 'COD';
              return (
                <div
                  key={order.id}
                  className="rounded-2xl bg-white border border-slate-200 p-4 space-y-3 shadow-xs"
                >
                  <div className="flex items-start justify-between gap-2">
                    <div>
                      <p className="text-sm font-extrabold text-slate-900">{order.id}</p>
                      <p className="text-xs text-slate-500">{formatDateTime(order.createdAt)}</p>
                    </div>
                    <StatusBadge status={order.status} />
                  </div>

                  <div className="rounded-xl bg-slate-50 border border-slate-200 p-3 space-y-1.5 text-xs">
                    <p className="font-bold text-slate-900">{order.customerName}</p>
                    <p className="flex items-center gap-1.5 text-slate-600">
                      <Phone className="w-3.5 h-3.5 text-slate-400" />
                      {order.customerPhone}
                    </p>
                    <p className="flex items-start gap-1.5 text-slate-600">
                      <MapPin className="w-3.5 h-3.5 text-slate-400 mt-0.5 shrink-0" />
                      <span>{order.areaName} — {order.address}</span>
                    </p>
                  </div>

                  <div className="space-y-1 text-xs">
                    {order.items.map((item) => (
                      <div key={item.productId} className="flex justify-between text-slate-700">
                        <span>{item.quantity}x {item.name}</span>
                        <span className="tabular-nums font-medium">{formatRupiah(item.price * item.quantity)}</span>
                      </div>
                    ))}
                  </div>

                  <div className="flex items-center justify-between pt-2 border-t border-slate-100 text-xs">
                    <span className="font-semibold text-slate-600">
                      {order.paymentMethod === 'COD' ? 'Tagih COD Tunai' : 'Sudah Dibayar (Saldo)'}
                    </span>
                    <span className="text-sm font-extrabold text-[#0A55D6] tabular-nums">
                      {formatRupiah(order.total)}
                    </span>
                  </div>

                  {step && (
                    <button
                      type="button"
                      onClick={() => advanceOrderStatus(order.id, step.next, isCodFinal)}
                      className={`w-full inline-flex items-center justify-center gap-1.5 rounded-xl py-2.5 text-xs font-bold text-white transition ${
                        isCodFinal
                          ? 'bg-emerald-600 hover:bg-emerald-700'
                          : 'bg-[#0A55D6] hover:bg-[#0844ad]'
                      }`}
                    >
                      <CheckCircle2 className="w-4 h-4" />
                      {isCodFinal
                        ? `Konfirmasi COD Diterima (${formatRupiah(order.total)}) & Selesai`
                        : step.label}
                    </button>
                  )}
                </div>
              );
            })
          )}
        </section>

        {completedOrders.length > 0 && (
          <section className="space-y-2.5">
            <h2 className="text-sm font-extrabold text-slate-900">Riwayat Selesai</h2>
            {completedOrders.map((order) => (
              <div
                key={order.id}
                className="rounded-xl bg-white border border-slate-200 p-3.5 flex items-center justify-between gap-3 text-xs"
              >
                <div>
                  <p className="font-bold text-slate-900">{order.id} · {order.customerName}</p>
                  <p className="text-slate-500">
                    {orderStatusLabel(order.status)} · {order.paymentMethod}
                    {order.codCollected ? ' (COD diterima)' : ''}
                  </p>
                </div>
                <span className="font-extrabold text-emerald-700 tabular-nums">{formatRupiah(order.total)}</span>
              </div>
            ))}
          </section>
        )}
      </main>
    </div>
  );
};
