import React, { useState } from 'react';
import { Lock, X } from 'lucide-react';

interface PinModalProps {
  open: boolean;
  title?: string;
  subtitle?: string;
  onClose: () => void;
  onConfirm: (pin: string) => boolean | string;
}

export const PinModal: React.FC<PinModalProps> = ({
  open,
  title = 'Konfirmasi PIN Transaksi',
  subtitle = 'Masukkan 6 digit PIN DesaPay Anda (simulasi default: 123456).',
  onClose,
  onConfirm,
}) => {
  const [pin, setPin] = useState('');
  const [error, setError] = useState('');

  if (!open) return null;

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!/^\d{6}$/.test(pin)) {
      setError('PIN harus terdiri dari 6 digit angka.');
      return;
    }
    const result = onConfirm(pin);
    if (result === true) {
      setPin('');
      setError('');
      onClose();
    } else {
      setError(typeof result === 'string' ? result : 'PIN salah. Coba lagi.');
    }
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-slate-900/50 p-4 backdrop-blur-xs">
      <div className="w-full max-w-sm rounded-2xl bg-white p-6 shadow-xl border border-slate-200">
        <div className="flex items-start justify-between gap-3 mb-4">
          <div className="flex items-center gap-3">
            <div className="w-10 h-10 rounded-xl bg-blue-50 text-[#0A55D6] flex items-center justify-center">
              <Lock className="w-5 h-5" />
            </div>
            <div>
              <h3 className="text-base font-bold text-slate-900">{title}</h3>
              <p className="text-xs text-slate-500 mt-0.5">{subtitle}</p>
            </div>
          </div>
          <button
            type="button"
            onClick={() => {
              setPin('');
              setError('');
              onClose();
            }}
            className="p-1.5 rounded-lg text-slate-400 hover:text-slate-700 hover:bg-slate-100"
            aria-label="Tutup"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        <form onSubmit={handleSubmit} className="space-y-4">
          <div>
            <input
              type="password"
              inputMode="numeric"
              maxLength={6}
              autoFocus
              value={pin}
              onChange={(e) => {
                setPin(e.target.value.replace(/\D/g, '').slice(0, 6));
                setError('');
              }}
              placeholder="••••••"
              className="w-full text-center tracking-[0.6em] text-xl font-bold rounded-xl border border-slate-200 bg-slate-50 px-4 py-3 text-slate-900 focus:border-[#0A55D6] focus:bg-white focus:outline-none"
            />
            {error && <p className="text-xs font-medium text-rose-600 mt-2">{error}</p>}
          </div>

          <div className="flex gap-2">
            <button
              type="button"
              onClick={() => {
                setPin('');
                setError('');
                onClose();
              }}
              className="flex-1 rounded-xl border border-slate-200 px-4 py-2.5 text-sm font-semibold text-slate-700 hover:bg-slate-50"
            >
              Batal
            </button>
            <button
              type="submit"
              className="flex-1 rounded-xl bg-[#0A55D6] px-4 py-2.5 text-sm font-semibold text-white hover:bg-[#0844ad]"
            >
              Konfirmasi
            </button>
          </div>
        </form>
      </div>
    </div>
  );
};
