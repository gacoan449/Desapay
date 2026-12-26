import React, { useState } from 'react';
import { ArrowDownLeft, ArrowUpRight, CheckCircle2, Copy, Landmark, Wallet } from 'lucide-react';
import { useApp } from '../context/AppContext';
import { formatDateTime, formatRupiah } from '../utils/format';
import { StatusBadge } from '../components/StatusBadge';
import { PinModal } from '../components/PinModal';

const TOPUP_PRESETS = [50000, 100000, 250000, 500000, 1000000];
const TOPUP_CHANNELS = [
  'Transfer Bank BRI (Manual)',
  'Transfer Bank BCA (Manual)',
  'QRIS DesaPay (Manual)',
];

export const WalletPage: React.FC = () => {
  const { state, currentUser, createTopup, confirmManualTopup, createWithdrawal, verifyPin, showToast } =
    useApp();
  const [mode, setMode] = useState<'topup' | 'tarik'>('topup');

  // Top up form state
  const [topupAmount, setTopupAmount] = useState('100000');
  const [topupChannel, setTopupChannel] = useState(TOPUP_CHANNELS[0]);

  // Withdrawal form state
  const [wdMethod, setWdMethod] = useState<'BANK' | 'E-WALLET'>('BANK');
  const [wdChannel, setWdChannel] = useState('BRI');
  const [wdNumber, setWdNumber] = useState('');
  const [wdName, setWdName] = useState(currentUser.name);
  const [wdAmount, setWdAmount] = useState('50000');
  const [wdError, setWdError] = useState('');
  const [pinOpen, setPinOpen] = useState(false);

  const userTopups = state.topups.filter((t) => t.userId === currentUser.uid);
  const userWithdrawals = state.withdrawals.filter((w) => w.userId === currentUser.uid);

  const handleCreateTopup = (e: React.FormEvent) => {
    e.preventDefault();
    const num = Number(topupAmount.replace(/\D/g, ''));
    if (!Number.isFinite(num) || num < 10000) {
      showToast('Minimal top up adalah Rp 10.000.', 'error');
      return;
    }
    createTopup(topupChannel, num);
  };

  const handlePrepareWithdraw = (e: React.FormEvent) => {
    e.preventDefault();
    setWdError('');
    const num = Number(wdAmount.replace(/\D/g, ''));
    if (!wdNumber.trim() || !wdName.trim()) {
      setWdError('Lengkapi nomor rekening/tujuan dan nama pemilik.');
      return;
    }
    if (!Number.isFinite(num) || num < 20000) {
      setWdError('Minimal penarikan adalah Rp 20.000.');
      return;
    }
    if (num > currentUser.balance) {
      setWdError('Saldo tidak mencukupi untuk nominal penarikan ini.');
      return;
    }
    setPinOpen(true);
  };

  const handleCopy = (text: string) => {
    navigator.clipboard?.writeText(text).catch(() => {});
    showToast(`Disalin: ${text}`, 'info');
  };

  return (
    <div className="pb-24 px-4 pt-5 space-y-4">
      <div>
        <h1 className="text-lg font-extrabold text-slate-900">Dompet &amp; Saldo</h1>
        <p className="text-xs text-slate-500 mt-0.5">
          Top up saldo mode manual dan ajukan penarikan ke bank atau e-wallet.
        </p>
      </div>

      {/* Balance banner */}
      <div className="rounded-2xl bg-gradient-to-br from-[#0A55D6] to-[#10243D] text-white p-5 shadow-sm">
        <div className="flex items-center gap-2 text-blue-100 text-xs font-medium">
          <Wallet className="w-4 h-4" />
          Saldo Aktif DesaPay
        </div>
        <p className="text-2xl font-extrabold mt-1 tabular-nums">{formatRupiah(currentUser.balance)}</p>
        <p className="text-[11px] text-blue-100/90 mt-2">
          Mode default: verifikasi transfer manual (pembayaran TriPay otomatis belum diaktifkan).
        </p>
      </div>

      {/* Mode Switch */}
      <div className="grid grid-cols-2 bg-slate-100 p-1 rounded-xl gap-1">
        <button
          type="button"
          onClick={() => setMode('topup')}
          className={`flex items-center justify-center gap-1.5 py-2.5 text-xs font-bold rounded-lg transition ${
            mode === 'topup' ? 'bg-white text-[#0A55D6] shadow-xs' : 'text-slate-600'
          }`}
        >
          <ArrowDownLeft className="w-4 h-4" />
          Top Up Saldo
        </button>
        <button
          type="button"
          onClick={() => setMode('tarik')}
          className={`flex items-center justify-center gap-1.5 py-2.5 text-xs font-bold rounded-lg transition ${
            mode === 'tarik' ? 'bg-white text-[#0A55D6] shadow-xs' : 'text-slate-600'
          }`}
        >
          <ArrowUpRight className="w-4 h-4" />
          Penarikan Saldo
        </button>
      </div>

      {mode === 'topup' ? (
        <div className="space-y-4">
          <form onSubmit={handleCreateTopup} className="rounded-2xl bg-white border border-slate-200 p-4 space-y-4 shadow-xs">
            <div>
              <label className="block text-xs font-bold text-slate-700 mb-2">Nominal Top Up</label>
              <input
                type="text"
                inputMode="numeric"
                value={topupAmount}
                onChange={(e) => setTopupAmount(e.target.value.replace(/\D/g, ''))}
                className="w-full rounded-xl border border-slate-200 bg-slate-50 px-3.5 py-2.5 text-base font-bold text-slate-900 tabular-nums focus:border-[#0A55D6] focus:bg-white focus:outline-none"
                placeholder="Minimal 10000"
              />
              <div className="grid grid-cols-3 sm:grid-cols-5 gap-2 mt-2.5">
                {TOPUP_PRESETS.map((preset) => (
                  <button
                    key={preset}
                    type="button"
                    onClick={() => setTopupAmount(String(preset))}
                    className={`rounded-lg border px-2 py-1.5 text-[11px] font-semibold transition ${
                      Number(topupAmount) === preset
                        ? 'border-[#0A55D6] bg-blue-50 text-[#0A55D6]'
                        : 'border-slate-200 bg-white text-slate-700 hover:bg-slate-50'
                    }`}
                  >
                    {formatRupiah(preset)}
                  </button>
                ))}
              </div>
            </div>

            <div>
              <label className="block text-xs font-bold text-slate-700 mb-2">Metode Transfer Manual</label>
              <div className="space-y-2">
                {TOPUP_CHANNELS.map((ch) => (
                  <label
                    key={ch}
                    className={`flex items-center gap-3 rounded-xl border p-3 cursor-pointer transition ${
                      topupChannel === ch ? 'border-[#0A55D6] bg-blue-50/60' : 'border-slate-200 hover:bg-slate-50'
                    }`}
                  >
                    <input
                      type="radio"
                      name="topupChannel"
                      checked={topupChannel === ch}
                      onChange={() => setTopupChannel(ch)}
                      className="accent-[#0A55D6]"
                    />
                    <Landmark className="w-4 h-4 text-[#0A55D6]" />
                    <span className="text-xs font-semibold text-slate-800">{ch}</span>
                  </label>
                ))}
              </div>
            </div>

            <button
              type="submit"
              className="w-full rounded-xl bg-[#0A55D6] py-3 text-sm font-bold text-white hover:bg-[#0844ad] transition"
            >
              Buat Invoice Top Up Manual
            </button>
          </form>

          {/* Top Up Invoices */}
          <div className="space-y-2.5">
            <h2 className="text-sm font-bold text-slate-900">Invoice Top Up Anda</h2>
            {userTopups.length === 0 ? (
              <p className="text-xs text-slate-500 bg-white border border-slate-200 rounded-2xl p-5 text-center">
                Belum ada invoice top up.
              </p>
            ) : (
              userTopups.map((inv) => (
                <div key={inv.id} className="rounded-2xl bg-white border border-slate-200 p-4 space-y-2.5 shadow-xs">
                  <div className="flex items-start justify-between gap-2">
                    <div>
                      <p className="text-xs font-bold text-slate-900">{inv.channelName}</p>
                      <p className="text-[11px] text-slate-500">{inv.id} · {formatDateTime(inv.createdAt)}</p>
                    </div>
                    <StatusBadge status={inv.status} />
                  </div>
                  <div className="rounded-xl bg-slate-50 border border-slate-200 p-3 flex items-center justify-between gap-2">
                    <div>
                      <p className="text-[11px] text-slate-500">Kode / No. Rekening</p>
                      <p className="text-xs font-mono font-bold text-slate-900">{inv.paymentCode}</p>
                    </div>
                    <button
                      type="button"
                      onClick={() => handleCopy(inv.paymentCode)}
                      className="p-2 rounded-lg text-[#0A55D6] hover:bg-blue-50"
                      aria-label="Salin nomor rekening"
                    >
                      <Copy className="w-4 h-4" />
                    </button>
                  </div>
                  <div className="flex items-center justify-between text-xs">
                    <span className="text-slate-600">Nominal transfer (termasuk kode unik)</span>
                    <span className="font-extrabold text-slate-900 tabular-nums">{formatRupiah(inv.total)}</span>
                  </div>
                  {inv.status === 'MENUNGGU_PEMBAYARAN' && (
                    <button
                      type="button"
                      onClick={() => confirmManualTopup(inv.id)}
                      className="w-full inline-flex items-center justify-center gap-1.5 rounded-xl bg-emerald-600 py-2 text-xs font-bold text-white hover:bg-emerald-700 transition"
                    >
                      <CheckCircle2 className="w-4 h-4" />
                      Simulasikan Konfirmasi Transfer
                    </button>
                  )}
                </div>
              ))
            )}
          </div>
        </div>
      ) : (
        <div className="space-y-4">
          <form onSubmit={handlePrepareWithdraw} className="rounded-2xl bg-white border border-slate-200 p-4 space-y-3.5 shadow-xs">
            <div className="grid grid-cols-2 gap-2">
              {(['BANK', 'E-WALLET'] as const).map((m) => (
                <button
                  key={m}
                  type="button"
                  onClick={() => {
                    setWdMethod(m);
                    setWdChannel(m === 'BANK' ? 'BRI' : 'DANA');
                  }}
                  className={`py-2.5 rounded-xl border text-xs font-bold transition ${
                    wdMethod === m
                      ? 'border-[#0A55D6] bg-blue-50 text-[#0A55D6]'
                      : 'border-slate-200 bg-white text-slate-700'
                  }`}
                >
                  {m === 'BANK' ? 'Transfer Bank (Fee Rp 2.500)' : 'E-Wallet (Fee Rp 1.000)'}
                </button>
              ))}
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
              <div>
                <label className="block text-xs font-bold text-slate-700 mb-1.5">
                  {wdMethod === 'BANK' ? 'Bank Tujuan' : 'E-Wallet Tujuan'}
                </label>
                <select
                  value={wdChannel}
                  onChange={(e) => setWdChannel(e.target.value)}
                  className="w-full rounded-xl border border-slate-200 bg-slate-50 px-3 py-2.5 text-sm font-medium text-slate-900 focus:border-[#0A55D6] focus:outline-none"
                >
                  {wdMethod === 'BANK' ? (
                    <>
                      <option value="BRI">BRI</option>
                      <option value="BCA">BCA</option>
                      <option value="BNI">BNI</option>
                      <option value="Mandiri">Mandiri</option>
                    </>
                  ) : (
                    <>
                      <option value="DANA">DANA</option>
                      <option value="GoPay">GoPay</option>
                      <option value="OVO">OVO</option>
                      <option value="ShopeePay">ShopeePay</option>
                    </>
                  )}
                </select>
              </div>
              <div>
                <label className="block text-xs font-bold text-slate-700 mb-1.5">
                  {wdMethod === 'BANK' ? 'Nomor Rekening' : 'Nomor HP E-Wallet'}
                </label>
                <input
                  type="text"
                  inputMode="numeric"
                  value={wdNumber}
                  onChange={(e) => setWdNumber(e.target.value.replace(/\D/g, ''))}
                  placeholder={wdMethod === 'BANK' ? 'Contoh: 008101045678' : 'Contoh: 081234567890'}
                  className="w-full rounded-xl border border-slate-200 bg-slate-50 px-3 py-2.5 text-sm text-slate-900 focus:border-[#0A55D6] focus:bg-white focus:outline-none"
                />
              </div>
            </div>

            <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
              <div>
                <label className="block text-xs font-bold text-slate-700 mb-1.5">Nama Pemilik</label>
                <input
                  type="text"
                  value={wdName}
                  onChange={(e) => setWdName(e.target.value)}
                  className="w-full rounded-xl border border-slate-200 bg-slate-50 px-3 py-2.5 text-sm text-slate-900 focus:border-[#0A55D6] focus:bg-white focus:outline-none"
                />
              </div>
              <div>
                <label className="block text-xs font-bold text-slate-700 mb-1.5">Nominal Penarikan</label>
                <input
                  type="text"
                  inputMode="numeric"
                  value={wdAmount}
                  onChange={(e) => setWdAmount(e.target.value.replace(/\D/g, ''))}
                  className="w-full rounded-xl border border-slate-200 bg-slate-50 px-3 py-2.5 text-sm font-bold text-slate-900 tabular-nums focus:border-[#0A55D6] focus:bg-white focus:outline-none"
                />
              </div>
            </div>

            {wdError && <p className="text-xs font-medium text-rose-600">{wdError}</p>}

            <button
              type="submit"
              className="w-full rounded-xl bg-[#0A55D6] py-3 text-sm font-bold text-white hover:bg-[#0844ad] transition"
            >
              Ajukan Penarikan (Verifikasi PIN)
            </button>
          </form>

          <div className="space-y-2.5">
            <h2 className="text-sm font-bold text-slate-900">Riwayat Penarikan</h2>
            {userWithdrawals.length === 0 ? (
              <p className="text-xs text-slate-500 bg-white border border-slate-200 rounded-2xl p-5 text-center">
                Belum ada riwayat penarikan.
              </p>
            ) : (
              userWithdrawals.map((wd) => (
                <div key={wd.id} className="rounded-2xl bg-white border border-slate-200 p-4 space-y-2 shadow-xs">
                  <div className="flex items-start justify-between gap-2">
                    <div>
                      <p className="text-xs font-bold text-slate-900">
                        {wd.channel} · {wd.accountNumber}
                      </p>
                      <p className="text-[11px] text-slate-500">
                        a.n. {wd.accountName} · {formatDateTime(wd.createdAt)}
                      </p>
                    </div>
                    <StatusBadge status={wd.status} />
                  </div>
                  <div className="flex items-center justify-between text-xs pt-2 border-t border-slate-100">
                    <span className="text-slate-500">Diterima bersih (fee {formatRupiah(wd.fee)})</span>
                    <span className="font-extrabold text-slate-900 tabular-nums">{formatRupiah(wd.netAmount)}</span>
                  </div>
                </div>
              ))
            )}
          </div>
        </div>
      )}

      <PinModal
        open={pinOpen}
        title="Konfirmasi Penarikan Saldo"
        subtitle={`Masukkan 6 digit PIN untuk menarik ${formatRupiah(Number(wdAmount || 0))} ke ${wdChannel}.`}
        onClose={() => setPinOpen(false)}
        onConfirm={(pin) => {
          if (!verifyPin(pin)) return 'PIN tidak sesuai. Gunakan 123456 pada simulasi lokal.';
          const res = createWithdrawal({
            method: wdMethod,
            channel: wdChannel,
            accountNumber: wdNumber,
            accountName: wdName,
            amount: Number(wdAmount),
          });
          if (!res.ok) return res.error ?? 'Penarikan gagal.';
          setWdNumber('');
          return true;
        }}
      />
    </div>
  );
};
