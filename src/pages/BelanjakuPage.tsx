import React, { useMemo, useState } from 'react';
import { Minus, Package, Plus, ShoppingCart, Tag, Trash2 } from 'lucide-react';
import { useApp } from '../context/AppContext';
import type { UserModalRoute } from '../types/desapay';
import { formatDateTime, formatRupiah, orderStatusLabel } from '../utils/format';
import { StatusBadge } from '../components/StatusBadge';
import { PinModal } from '../components/PinModal';

export const BelanjakuStoreView: React.FC<{ onNavigate: (route: UserModalRoute) => void }> = ({
  onNavigate,
}) => {
  const { state, addToCart } = useApp();
  const [category, setCategory] = useState('Semua');

  const categories = useMemo(() => {
    const set = new Set(state.belanjakuProducts.filter((p) => p.active).map((p) => p.category));
    return ['Semua', ...Array.from(set)];
  }, [state.belanjakuProducts]);

  const products = useMemo(
    () =>
      state.belanjakuProducts.filter(
        (p) => p.active && (category === 'Semua' || p.category === category),
      ),
    [state.belanjakuProducts, category],
  );

  const cartCount = state.cart.reduce((s, c) => s + c.quantity, 0);

  return (
    <div className="space-y-4">
      <div className="rounded-2xl bg-gradient-to-r from-[#0A55D6] to-[#0095D9] text-white p-4 flex items-center justify-between gap-3">
        <div>
          <p className="text-[11px] font-semibold uppercase tracking-wide text-blue-100">
            Belanjaku DesaPay
          </p>
          <h3 className="text-base font-extrabold mt-0.5">Belanja kebutuhan desa, antar cepat</h3>
          <p className="text-xs text-blue-100 mt-1">Bisa bayar COD atau Saldo DesaPay.</p>
        </div>
        <button
          type="button"
          onClick={() => onNavigate({ type: 'belanjaku_cart' })}
          className="relative inline-flex items-center gap-1.5 rounded-xl bg-white text-[#0A55D6] px-3 py-2 text-xs font-bold shrink-0"
        >
          <ShoppingCart className="w-4 h-4" />
          Keranjang ({cartCount})
        </button>
      </div>

      {/* Category Filter */}
      <div className="flex gap-2 overflow-x-auto no-scrollbar pb-1">
        {categories.map((cat) => (
          <button
            key={cat}
            type="button"
            onClick={() => setCategory(cat)}
            className={`px-3 py-1.5 rounded-lg text-xs font-semibold shrink-0 border transition ${
              category === cat
                ? 'bg-[#0A55D6] text-white border-[#0A55D6]'
                : 'bg-white text-slate-700 border-slate-200 hover:bg-slate-50'
            }`}
          >
            {cat}
          </button>
        ))}
      </div>

      {/* Products */}
      <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
        {products.map((product) => (
          <div
            key={product.id}
            className="rounded-2xl bg-white border border-slate-200 overflow-hidden shadow-xs flex flex-col"
          >
            <div
              className="h-20 p-3 flex items-end justify-between text-white"
              style={{ backgroundColor: product.accentColor }}
            >
              <span className="text-[11px] font-semibold bg-black/20 px-2 py-0.5 rounded-md">
                {product.category}
              </span>
              <span className="text-[11px] font-semibold bg-white/20 px-2 py-0.5 rounded-md">
                Stok {product.stock}
              </span>
            </div>
            <div className="p-3.5 flex-1 flex flex-col justify-between gap-3">
              <div>
                <p className="text-sm font-bold text-slate-900">{product.name}</p>
                <p className="text-[11px] text-slate-500 mt-0.5">{product.seller} · per {product.unit}</p>
                <p className="text-xs text-slate-600 mt-1.5 line-clamp-2">{product.description}</p>
              </div>
              <div className="flex items-center justify-between gap-2 pt-2 border-t border-slate-100">
                <div>
                  <p className="text-sm font-extrabold text-[#0A55D6] tabular-nums">
                    {formatRupiah(product.price)}
                  </p>
                  {product.originalPrice && (
                    <p className="text-[11px] text-slate-400 line-through tabular-nums">
                      {formatRupiah(product.originalPrice)}
                    </p>
                  )}
                </div>
                <button
                  type="button"
                  onClick={() => addToCart(product.id, 1)}
                  className="inline-flex items-center gap-1 rounded-xl bg-[#0A55D6] px-3 py-2 text-xs font-bold text-white hover:bg-[#0844ad]"
                >
                  <Plus className="w-3.5 h-3.5" />
                  Tambah
                </button>
              </div>
            </div>
          </div>
        ))}
      </div>

      <button
        type="button"
        onClick={() => onNavigate({ type: 'belanjaku_orders' })}
        className="w-full inline-flex items-center justify-center gap-2 rounded-xl border border-slate-200 bg-white py-2.5 text-xs font-bold text-slate-700 hover:bg-slate-50"
      >
        <Package className="w-4 h-4" />
        Lihat Pesanan Belanjaku Saya
      </button>
    </div>
  );
};

export const BelanjakuCartView: React.FC<{ onNavigate: (route: UserModalRoute) => void }> = ({
  onNavigate,
}) => {
  const { state, updateCartQty, clearCart } = useApp();

  const detailed = state.cart
    .map((item) => {
      const product = state.belanjakuProducts.find((p) => p.id === item.productId);
      if (!product) return null;
      return { ...item, product };
    })
    .filter((x): x is NonNullable<typeof x> => x !== null);

  const subtotal = detailed.reduce((sum, item) => sum + item.product.price * item.quantity, 0);

  if (detailed.length === 0) {
    return (
      <div className="text-center py-10 space-y-3">
        <ShoppingCart className="w-10 h-10 text-slate-300 mx-auto" />
        <p className="text-sm font-bold text-slate-700">Keranjang masih kosong</p>
        <button
          type="button"
          onClick={() => onNavigate({ type: 'belanjaku' })}
          className="rounded-xl bg-[#0A55D6] px-4 py-2.5 text-xs font-bold text-white"
        >
          Mulai Belanja
        </button>
      </div>
    );
  }

  return (
    <div className="space-y-4">
      <div className="space-y-2.5">
        {detailed.map(({ product, quantity }) => (
          <div
            key={product.id}
            className="rounded-xl border border-slate-200 bg-white p-3.5 flex items-center justify-between gap-3"
          >
            <div className="min-w-0">
              <p className="text-xs font-bold text-slate-900 truncate">{product.name}</p>
              <p className="text-xs font-semibold text-[#0A55D6] tabular-nums mt-0.5">
                {formatRupiah(product.price)} / {product.unit}
              </p>
            </div>
            <div className="flex items-center gap-2 shrink-0">
              <button
                type="button"
                onClick={() => updateCartQty(product.id, quantity - 1)}
                className="w-7 h-7 rounded-lg border border-slate-200 flex items-center justify-center hover:bg-slate-100"
              >
                <Minus className="w-3.5 h-3.5" />
              </button>
              <span className="w-6 text-center text-xs font-bold tabular-nums">{quantity}</span>
              <button
                type="button"
                onClick={() => updateCartQty(product.id, Math.min(product.stock, quantity + 1))}
                className="w-7 h-7 rounded-lg border border-slate-200 flex items-center justify-center hover:bg-slate-100"
              >
                <Plus className="w-3.5 h-3.5" />
              </button>
              <button
                type="button"
                onClick={() => updateCartQty(product.id, 0)}
                className="p-1.5 rounded-lg text-rose-500 hover:bg-rose-50"
              >
                <Trash2 className="w-4 h-4" />
              </button>
            </div>
          </div>
        ))}
      </div>

      <div className="rounded-xl bg-slate-50 border border-slate-200 p-4 flex items-center justify-between">
        <span className="text-xs font-semibold text-slate-600">Subtotal ({detailed.length} produk)</span>
        <span className="text-base font-extrabold text-slate-900 tabular-nums">{formatRupiah(subtotal)}</span>
      </div>

      <div className="flex gap-2">
        <button
          type="button"
          onClick={clearCart}
          className="rounded-xl border border-slate-200 px-4 py-2.5 text-xs font-semibold text-slate-700 hover:bg-slate-50"
        >
          Kosongkan
        </button>
        <button
          type="button"
          onClick={() => onNavigate({ type: 'belanjaku_checkout' })}
          className="flex-1 rounded-xl bg-[#0A55D6] py-2.5 text-sm font-bold text-white hover:bg-[#0844ad]"
        >
          Lanjut Checkout
        </button>
      </div>
    </div>
  );
};

export const BelanjakuCheckoutView: React.FC<{ onDone: () => void }> = ({ onDone }) => {
  const { state, currentUser, placeBelanjakuOrder, verifyPin } = useApp();
  const activeAreas = state.deliveryAreas.filter((a) => a.enabled);
  const [areaId, setAreaId] = useState(activeAreas[0]?.id ?? '');
  const [address, setAddress] = useState(currentUser.address);
  const [paymentMethod, setPaymentMethod] = useState<'COD' | 'BALANCE'>('COD');
  const [voucherCode, setVoucherCode] = useState('');
  const [error, setError] = useState('');
  const [pinOpen, setPinOpen] = useState(false);

  const subtotal = state.cart.reduce((sum, c) => {
    const p = state.belanjakuProducts.find((pr) => pr.id === c.productId);
    return sum + (p ? p.price * c.quantity : 0);
  }, 0);
  const area = activeAreas.find((a) => a.id === areaId);
  const deliveryFee = area?.fee ?? 0;

  const voucherPreview = useMemo(() => {
    const code = voucherCode.trim().toUpperCase();
    if (!code) return 0;
    const v = state.vouchers.find((item) => item.code === code && item.active);
    if (!v || subtotal < v.minPurchase || v.usedCount >= v.quota) return 0;
    return v.discountType === 'FIXED'
      ? v.discountValue
      : Math.min(v.maxDiscount, Math.round((subtotal * v.discountValue) / 100));
  }, [voucherCode, state.vouchers, subtotal]);

  const total = Math.max(0, subtotal + deliveryFee - voucherPreview);

  const submitOrder = () => {
    setError('');
    const res = placeBelanjakuOrder({ areaId, address, paymentMethod, voucherCode });
    if (!res.ok) {
      setError(res.error ?? 'Pesanan gagal dibuat.');
      return res.error ?? 'Pesanan gagal dibuat.';
    }
    onDone();
    return true;
  };

  return (
    <div className="space-y-4">
      <div>
        <label className="block text-xs font-bold text-slate-700 mb-1.5">Wilayah Pengiriman</label>
        <select
          value={areaId}
          onChange={(e) => setAreaId(e.target.value)}
          className="w-full rounded-xl border border-slate-200 bg-slate-50 px-3 py-2.5 text-sm font-medium focus:border-[#0A55D6] focus:outline-none"
        >
          {activeAreas.map((a) => (
            <option key={a.id} value={a.id}>
              {a.name} — Ongkir {formatRupiah(a.fee)} ({a.estimatedMinutes})
            </option>
          ))}
        </select>
      </div>

      <div>
        <label className="block text-xs font-bold text-slate-700 mb-1.5">Alamat Lengkap</label>
        <textarea
          rows={2}
          value={address}
          onChange={(e) => setAddress(e.target.value)}
          className="w-full rounded-xl border border-slate-200 bg-slate-50 px-3.5 py-2.5 text-sm focus:border-[#0A55D6] focus:bg-white focus:outline-none"
        />
      </div>

      <div>
        <label className="block text-xs font-bold text-slate-700 mb-1.5">Voucher (opsional)</label>
        <div className="relative">
          <Tag className="w-4 h-4 text-slate-400 absolute left-3 top-1/2 -translate-y-1/2" />
          <input
            value={voucherCode}
            onChange={(e) => setVoucherCode(e.target.value.toUpperCase())}
            placeholder="Contoh: DESA10 atau HEMAT10"
            className="w-full rounded-xl border border-slate-200 bg-slate-50 pl-9 pr-3 py-2.5 text-sm font-semibold uppercase focus:border-[#0A55D6] focus:bg-white focus:outline-none"
          />
        </div>
      </div>

      <div>
        <label className="block text-xs font-bold text-slate-700 mb-1.5">Metode Pembayaran</label>
        <div className="grid grid-cols-2 gap-2">
          <button
            type="button"
            onClick={() => setPaymentMethod('COD')}
            className={`rounded-xl border p-3 text-left transition ${
              paymentMethod === 'COD' ? 'border-[#0A55D6] bg-blue-50/70' : 'border-slate-200'
            }`}
          >
            <p className="text-xs font-bold text-slate-900">COD (Bayar di Tempat)</p>
            <p className="text-[11px] text-slate-500 mt-0.5">Bayar tunai ke kurir desa</p>
          </button>
          <button
            type="button"
            onClick={() => setPaymentMethod('BALANCE')}
            className={`rounded-xl border p-3 text-left transition ${
              paymentMethod === 'BALANCE' ? 'border-[#0A55D6] bg-blue-50/70' : 'border-slate-200'
            }`}
          >
            <p className="text-xs font-bold text-slate-900">Saldo DesaPay</p>
            <p className="text-[11px] text-slate-500 mt-0.5 tabular-nums">
              {formatRupiah(currentUser.balance)}
            </p>
          </button>
        </div>
      </div>

      <div className="rounded-xl bg-slate-50 border border-slate-200 p-4 space-y-1.5 text-xs">
        <div className="flex justify-between"><span className="text-slate-600">Subtotal</span><span className="font-semibold tabular-nums">{formatRupiah(subtotal)}</span></div>
        <div className="flex justify-between"><span className="text-slate-600">Ongkos kirim</span><span className="font-semibold tabular-nums">{formatRupiah(deliveryFee)}</span></div>
        {voucherPreview > 0 && (
          <div className="flex justify-between text-emerald-700"><span>Diskon voucher</span><span className="font-semibold tabular-nums">-{formatRupiah(voucherPreview)}</span></div>
        )}
        <div className="flex justify-between pt-2 border-t border-slate-200 text-sm font-extrabold text-slate-900">
          <span>Total Bayar</span>
          <span className="tabular-nums text-[#0A55D6]">{formatRupiah(total)}</span>
        </div>
      </div>

      {error && <p className="text-xs font-medium text-rose-600">{error}</p>}

      <button
        type="button"
        onClick={() => {
          if (paymentMethod === 'BALANCE') setPinOpen(true);
          else submitOrder();
        }}
        className="w-full rounded-xl bg-[#0A55D6] py-3 text-sm font-bold text-white hover:bg-[#0844ad]"
      >
        {paymentMethod === 'BALANCE' ? `Bayar ${formatRupiah(total)} dengan PIN` : `Buat Pesanan COD (${formatRupiah(total)})`}
      </button>

      <PinModal
        open={pinOpen}
        title="Konfirmasi Bayar Saldo"
        subtitle={`Potong saldo sebesar ${formatRupiah(total)} untuk pesanan Belanjaku.`}
        onClose={() => setPinOpen(false)}
        onConfirm={(pin) => {
          if (!verifyPin(pin)) return 'PIN tidak sesuai. Gunakan 123456 pada simulasi lokal.';
          return submitOrder();
        }}
      />
    </div>
  );
};

export const BelanjakuOrdersView: React.FC = () => {
  const { state, currentUser } = useApp();
  const orders = state.orders.filter((o) => o.userId === currentUser.uid);

  if (orders.length === 0) {
    return (
      <div className="text-center py-8 text-xs text-slate-500">Belum ada pesanan Belanjaku.</div>
    );
  }

  return (
    <div className="space-y-3">
      {orders.map((order) => (
        <div key={order.id} className="rounded-xl border border-slate-200 bg-white p-4 space-y-2.5">
          <div className="flex items-start justify-between gap-2">
            <div>
              <p className="text-xs font-extrabold text-slate-900">{order.id}</p>
              <p className="text-[11px] text-slate-500">{formatDateTime(order.createdAt)}</p>
            </div>
            <StatusBadge status={order.status} />
          </div>
          <div className="text-xs text-slate-700 space-y-1">
            {order.items.map((item) => (
              <div key={item.productId} className="flex justify-between">
                <span>{item.quantity}x {item.name}</span>
                <span className="tabular-nums font-medium">{formatRupiah(item.price * item.quantity)}</span>
              </div>
            ))}
          </div>
          <div className="flex items-center justify-between pt-2 border-t border-slate-100 text-xs">
            <span className="text-slate-500">
              {orderStatusLabel(order.status)} · {order.paymentMethod}
            </span>
            <span className="font-extrabold text-[#0A55D6] tabular-nums">{formatRupiah(order.total)}</span>
          </div>
        </div>
      ))}
    </div>
  );
};
