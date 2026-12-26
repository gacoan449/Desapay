import React, { useMemo, useState } from 'react';
import { CheckCircle2 } from 'lucide-react';
import { useApp } from '../context/AppContext';
import type { PpobProduct, UserModalRoute } from '../types/desapay';
import { formatRupiah } from '../utils/format';
import { PinModal } from '../components/PinModal';
import { MenuIcon } from '../components/MenuIcon';

interface PpobPageProps {
  category: string;
  onDone: () => void;
}

export const PpobPage: React.FC<PpobPageProps> = ({ category, onDone }) => {
  const { state, currentUser, purchasePpob, verifyPin } = useApp();
  const [target, setTarget] = useState('');
  const [selected, setSelected] = useState<PpobProduct | null>(null);
  const [pinOpen, setPinOpen] = useState(false);
  const [error, setError] = useState('');

  const products = useMemo(() => {
    const active = state.ppobProducts.filter((p) => p.active);
    const exact = active.filter((p) => p.category.toLowerCase() === category.toLowerCase());
    return exact.length > 0 ? exact : active;
  }, [state.ppobProducts, category]);

  const handleBuy = () => {
    setError('');
    if (!selected) {
      setError('Pilih nominal atau layanan terlebih dahulu.');
      return;
    }
    if (!target.trim()) {
      setError('Masukkan nomor HP, ID pelanggan, atau nomor meter.');
      return;
    }
    setPinOpen(true);
  };

  return (
    <div className="space-y-4">
      <div className="rounded-xl bg-blue-50 border border-blue-200 px-3.5 py-2.5 flex items-center justify-between text-xs">
        <span className="text-slate-600">Saldo DesaPay</span>
        <span className="font-extrabold text-[#0A55D6] tabular-nums">{formatRupiah(currentUser.balance)}</span>
      </div>

      <div>
        <label className="block text-xs font-bold text-slate-700 mb-1.5">
          Nomor Tujuan / ID Pelanggan
        </label>
        <input
          type="text"
          value={target}
          onChange={(e) => {
            setTarget(e.target.value);
            setError('');
          }}
          placeholder="Contoh: 081234567890 atau nomor meter PLN"
          className="w-full rounded-xl border border-slate-200 bg-slate-50 px-3.5 py-2.5 text-sm font-medium text-slate-900 focus:border-[#0A55D6] focus:bg-white focus:outline-none"
        />
      </div>

      <div className="space-y-2">
        <p className="text-xs font-bold text-slate-700">Pilih Produk {category}</p>
        <div className="grid grid-cols-1 sm:grid-cols-2 gap-2.5">
          {products.map((product) => {
            const isSelected = selected?.code === product.code;
            const total = product.sellPrice + product.adminFee;
            return (
              <button
                key={product.code}
                type="button"
                onClick={() => {
                  setSelected(product);
                  setError('');
                }}
                className={`text-left rounded-xl border p-3.5 transition ${
                  isSelected
                    ? 'border-[#0A55D6] bg-blue-50/70 ring-1 ring-[#0A55D6]'
                    : 'border-slate-200 bg-white hover:border-slate-300'
                }`}
              >
                <div className="flex items-start justify-between gap-2">
                  <div>
                    <p className="text-xs font-bold text-slate-900">{product.name}</p>
                    <p className="text-[11px] text-slate-500 mt-0.5">{product.description}</p>
                  </div>
                  {isSelected && <CheckCircle2 className="w-4 h-4 text-[#0A55D6] shrink-0" />}
                </div>
                <div className="flex items-center justify-between mt-2.5 pt-2 border-t border-slate-100">
                  <span className="text-[11px] font-medium text-slate-500">{product.provider}</span>
                  <span className="text-xs font-extrabold text-[#0A55D6] tabular-nums">
                    {formatRupiah(total)}
                  </span>
                </div>
              </button>
            );
          })}
        </div>
      </div>

      {error && <p className="text-xs font-medium text-rose-600">{error}</p>}

      <button
        type="button"
        onClick={handleBuy}
        className="w-full rounded-xl bg-[#0A55D6] py-3 text-sm font-bold text-white hover:bg-[#0844ad] transition"
      >
        {selected
          ? `Bayar ${formatRupiah(selected.sellPrice + selected.adminFee)}`
          : 'Lanjutkan Pembayaran'}
      </button>

      <PinModal
        open={pinOpen}
        title="Otorisasi Pembayaran PPOB"
        subtitle={
          selected
            ? `${selected.name} ke ${target} (${formatRupiah(selected.sellPrice + selected.adminFee)})`
            : undefined
        }
        onClose={() => setPinOpen(false)}
        onConfirm={(pin) => {
          if (!verifyPin(pin)) return 'PIN salah. Gunakan 123456 pada simulasi lokal.';
          if (!selected) return 'Produk belum dipilih.';
          const res = purchasePpob(selected, target);
          if (!res.ok) return res.error ?? 'Transaksi gagal.';
          onDone();
          return true;
        }}
      />
    </div>
  );
};

export const AllServicesGrid: React.FC<{ onSelect: (route: UserModalRoute) => void }> = ({ onSelect }) => {
  const { state } = useApp();
  const activeMenus = state.homeMenus.filter((m) => m.enabled && m.id !== 'semua').sort((a, b) => a.order - b.order);

  const openMenu = (target: string) => {
    if (target === 'screen:belanjaku') onSelect({ type: 'belanjaku' });
    else if (target === 'screen:pulsa') onSelect({ type: 'ppob', category: 'Pulsa', title: 'Pulsa Reguler' });
    else if (target.startsWith('ppob:')) {
      const cat = target.slice(5);
      onSelect({ type: 'ppob', category: cat, title: cat });
    }
  };

  return (
    <div className="grid grid-cols-4 gap-3">
      {activeMenus.map((menu) => (
        <button
          key={menu.id}
          type="button"
          onClick={() => openMenu(menu.target)}
          className="flex flex-col items-center gap-1.5 rounded-xl border border-slate-100 p-3 hover:border-[#0A55D6] hover:bg-blue-50/40 transition"
        >
          <div
            className="w-11 h-11 rounded-2xl flex items-center justify-center"
            style={{ backgroundColor: menu.badgeColor }}
          >
            <MenuIcon iconKey={menu.iconKey} className="w-5 h-5" color={menu.iconColor} />
          </div>
          <span className="text-[11px] font-semibold text-slate-700 text-center leading-tight">
            {menu.title}
          </span>
        </button>
      ))}
    </div>
  );
};
