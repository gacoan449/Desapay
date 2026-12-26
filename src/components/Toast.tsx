import React from 'react';
import { AlertCircle, CheckCircle2, Info, X } from 'lucide-react';
import { useApp } from '../context/AppContext';

export const Toast: React.FC = () => {
  const { toast, dismissToast } = useApp();
  if (!toast) return null;

  const styles =
    toast.tone === 'success'
      ? 'bg-emerald-600 text-white'
      : toast.tone === 'error'
        ? 'bg-rose-600 text-white'
        : 'bg-slate-900 text-white';

  const Icon =
    toast.tone === 'success' ? CheckCircle2 : toast.tone === 'error' ? AlertCircle : Info;

  return (
    <div className="fixed bottom-20 md:bottom-6 left-1/2 -translate-x-1/2 z-50 px-4 w-full max-w-sm">
      <div className={`flex items-center gap-2.5 rounded-xl px-4 py-3 shadow-lg text-sm font-medium ${styles}`}>
        <Icon className="w-4 h-4 shrink-0" />
        <span className="flex-1">{toast.text}</span>
        <button type="button" onClick={dismissToast} className="opacity-80 hover:opacity-100" aria-label="Tutup notifikasi">
          <X className="w-4 h-4" />
        </button>
      </div>
    </div>
  );
};
