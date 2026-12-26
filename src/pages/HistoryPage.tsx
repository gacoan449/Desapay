import React, { useMemo, useState } from 'react';
import { ArrowDownLeft, ArrowUpRight, Search } from 'lucide-react';
import { useApp } from '../context/AppContext';
import { formatDateTime, formatRupiah } from '../utils/format';
import { StatusBadge } from '../components/StatusBadge';

type HistoryTab = 'semua' | 'berhasil' | 'pending_gagal';

export const HistoryPage: React.FC = () => {
  const { state, currentUser } = useApp();
  const [tab, setTab] = useState<HistoryTab>('semua');
  const [query, setQuery] = useState('');

  const items = useMemo(() => {
    const q = query.trim().toLowerCase();
    return state.transactions.filter((t) => {
      if (t.userId !== currentUser.uid) return false;
      if (tab === 'berhasil' && t.status !== 'BERHASIL') return false;
      if (tab === 'pending_gagal' && t.status === 'BERHASIL') return false;
      if (!q) return true;
      return (
        t.title.toLowerCase().includes(q) ||
        t.id.toLowerCase().includes(q) ||
        t.target.toLowerCase().includes(q) ||
        t.reference.toLowerCase().includes(q)
      );
    });
  }, [state.transactions, currentUser.uid, tab, query]);

  return (
    <div className="pb-24 px-4 pt-5 space-y-4">
      <div>
        <h1 className="text-lg font-extrabold text-slate-900">Riwayat Transaksi</h1>
        <p className="text-xs text-slate-500 mt-0.5">
          Seluruh catatan top up, PPOB, penarikan, dan Belanjaku Anda.
        </p>
      </div>

      <div className="relative">
        <Search className="w-4 h-4 text-slate-400 absolute left-3.5 top-1/2 -translate-y-1/2" />
        <input
          type="text"
          value={query}
          onChange={(e) => setQuery(e.target.value)}
          placeholder="Cari layanan, nomor tujuan, atau ID transaksi..."
          className="w-full rounded-xl border border-slate-200 bg-white pl-10 pr-4 py-2.5 text-sm text-slate-900 focus:border-[#0A55D6] focus:outline-none"
        />
      </div>

      <div className="grid grid-cols-3 bg-slate-100 p-1 rounded-xl gap-1">
        {(
          [
            ['semua', 'Semua'],
            ['berhasil', 'Berhasil'],
            ['pending_gagal', 'Pending / Gagal'],
          ] as [HistoryTab, string][]
        ).map(([key, label]) => (
          <button
            key={key}
            type="button"
            onClick={() => setTab(key)}
            className={`py-2 px-2 text-xs font-semibold rounded-lg transition ${
              tab === key
                ? 'bg-white text-[#0A55D6] shadow-xs'
                : 'text-slate-600 hover:text-slate-900'
            }`}
          >
            {label}
          </button>
        ))}
      </div>

      <div className="space-y-2.5">
        {items.length === 0 ? (
          <div className="rounded-2xl bg-white border border-slate-200 p-8 text-center">
            <p className="text-sm font-semibold text-slate-700">Tidak ada transaksi ditemukan</p>
            <p className="text-xs text-slate-500 mt-1">
              Coba ubah kata kunci pencarian atau tab filter di atas.
            </p>
          </div>
        ) : (
          items.map((trx) => {
            const isCredit = trx.category === 'TOPUP';
            return (
              <div
                key={trx.id}
                className="rounded-2xl bg-white border border-slate-200 p-4 shadow-xs space-y-2.5"
              >
                <div className="flex items-start justify-between gap-3">
                  <div className="flex items-start gap-3 min-w-0">
                    <div
                      className={`w-9 h-9 rounded-xl flex items-center justify-center shrink-0 ${
                        isCredit
                          ? 'bg-emerald-50 text-emerald-600'
                          : 'bg-blue-50 text-[#0A55D6]'
                      }`}
                    >
                      {isCredit ? (
                        <ArrowDownLeft className="w-4 h-4" />
                      ) : (
                        <ArrowUpRight className="w-4 h-4" />
                      )}
                    </div>
                    <div className="min-w-0">
                      <p className="text-sm font-bold text-slate-900 truncate">{trx.title}</p>
                      <p className="text-xs text-slate-500 truncate mt-0.5">
                        Tujuan: {trx.target}
                      </p>
                    </div>
                  </div>
                  <StatusBadge status={trx.status} />
                </div>

                <div className="flex items-center justify-between pt-2 border-t border-slate-100 text-xs">
                  <div className="text-slate-500">
                    <p>{formatDateTime(trx.createdAt)}</p>
                    <p className="font-mono text-[11px] text-slate-400 mt-0.5">Ref: {trx.reference}</p>
                  </div>
                  <p
                    className={`text-sm font-extrabold tabular-nums ${
                      isCredit ? 'text-emerald-600' : 'text-slate-900'
                    }`}
                  >
                    {isCredit ? '+' : '-'}
                    {formatRupiah(trx.total)}
                  </p>
                </div>
                {trx.note && (
                  <p className="text-[11px] text-slate-600 bg-slate-50 rounded-lg px-3 py-1.5">
                    {trx.note}
                  </p>
                )}
              </div>
            );
          })
        )}
      </div>
    </div>
  );
};
