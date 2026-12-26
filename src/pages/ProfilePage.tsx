import React, { useState } from 'react';
import {
  ChevronRight,
  Headphones,
  Info,
  KeyRound,
  RotateCcw,
  ShieldCheck,
  ShoppingBag,
  User,
} from 'lucide-react';
import { useApp } from '../context/AppContext';
import type { UserModalRoute } from '../types/desapay';
import { StatusBadge } from '../components/StatusBadge';
import { formatDateTime } from '../utils/format';

interface ProfilePageProps {
  onNavigateModal: (route: UserModalRoute) => void;
}

export const ProfilePage: React.FC<ProfilePageProps> = ({ onNavigateModal }) => {
  const { currentUser, resetDemoData } = useApp();

  return (
    <div className="pb-24 px-4 pt-5 space-y-4">
      <div className="rounded-2xl bg-white border border-slate-200 p-5 shadow-xs flex items-center gap-4">
        <div className="w-14 h-14 rounded-2xl bg-[#0A55D6] text-white flex items-center justify-center text-xl font-extrabold shrink-0">
          {currentUser.name.slice(0, 1).toUpperCase()}
        </div>
        <div className="min-w-0 flex-1">
          <div className="flex items-center gap-2 flex-wrap">
            <h1 className="text-base font-extrabold text-slate-900 truncate">{currentUser.name}</h1>
            <StatusBadge status={currentUser.kycStatus} />
          </div>
          <p className="text-xs text-slate-500 mt-0.5 truncate">{currentUser.email}</p>
          <p className="text-xs font-medium text-slate-700 mt-0.5">{currentUser.phone}</p>
        </div>
      </div>

      <div className="rounded-2xl bg-white border border-slate-200 divide-y divide-slate-100 shadow-xs overflow-hidden">
        <MenuRow
          icon={<User className="w-4 h-4 text-[#0A55D6]" />}
          title="Edit Profil"
          subtitle="Ubah nama, nomor WhatsApp, dan alamat pengiriman"
          onClick={() => onNavigateModal({ type: 'edit_profil' })}
        />
        <MenuRow
          icon={<KeyRound className="w-4 h-4 text-amber-600" />}
          title="Keamanan &amp; PIN Transaksi"
          subtitle={currentUser.pinConfigured ? 'PIN 6 digit aktif' : 'PIN belum diatur'}
          onClick={() => onNavigateModal({ type: 'keamanan' })}
        />
        <MenuRow
          icon={<ShoppingBag className="w-4 h-4 text-emerald-600" />}
          title="Pesanan Belanjaku Saya"
          subtitle="Pantau pengiriman dan riwayat belanja desa"
          onClick={() => onNavigateModal({ type: 'belanjaku_orders' })}
        />
        <MenuRow
          icon={<Headphones className="w-4 h-4 text-indigo-600" />}
          title="Bantuan CS &amp; Keluhan"
          subtitle="Kirim laporan transaksi atau cek balasan admin"
          onClick={() => onNavigateModal({ type: 'bantuan_cs' })}
        />
        <MenuRow
          icon={<Info className="w-4 h-4 text-slate-600" />}
          title="Tentang DesaPay"
          subtitle="Informasi versi dan arsitektur aplikasi"
          onClick={() => onNavigateModal({ type: 'tentang' })}
        />
      </div>

      <button
        type="button"
        onClick={resetDemoData}
        className="w-full flex items-center justify-center gap-2 rounded-2xl border border-slate-200 bg-white py-3 text-xs font-semibold text-slate-700 hover:bg-slate-50 transition"
      >
        <RotateCcw className="w-4 h-4" />
        Reset Data Simulasi Lokal
      </button>
    </div>
  );
};

const MenuRow: React.FC<{
  icon: React.ReactNode;
  title: string;
  subtitle: string;
  onClick: () => void;
}> = ({ icon, title, subtitle, onClick }) => (
  <button
    type="button"
    onClick={onClick}
    className="w-full px-4 py-3.5 flex items-center gap-3 text-left hover:bg-slate-50 transition"
  >
    <div className="w-9 h-9 rounded-xl bg-slate-100 flex items-center justify-center shrink-0">
      {icon}
    </div>
    <div className="flex-1 min-w-0">
      <p className="text-sm font-bold text-slate-900">{title}</p>
      <p className="text-xs text-slate-500 truncate">{subtitle}</p>
    </div>
    <ChevronRight className="w-4 h-4 text-slate-400 shrink-0" />
  </button>
);

export const EditProfileModal: React.FC<{ onClose: () => void }> = ({ onClose }) => {
  const { currentUser, updateProfile } = useApp();
  const [name, setName] = useState(currentUser.name);
  const [phone, setPhone] = useState(currentUser.phone);
  const [address, setAddress] = useState(currentUser.address);

  const handleSave = (e: React.FormEvent) => {
    e.preventDefault();
    updateProfile({ name, phone, address });
    onClose();
  };

  return (
    <form onSubmit={handleSave} className="space-y-4">
      <div>
        <label className="block text-xs font-bold text-slate-700 mb-1.5">Nama Lengkap</label>
        <input
          value={name}
          onChange={(e) => setName(e.target.value)}
          className="w-full rounded-xl border border-slate-200 bg-slate-50 px-3.5 py-2.5 text-sm focus:border-[#0A55D6] focus:bg-white focus:outline-none"
        />
      </div>
      <div>
        <label className="block text-xs font-bold text-slate-700 mb-1.5">
          Nomor WhatsApp (otomatis format +62)
        </label>
        <input
          value={phone}
          onChange={(e) => setPhone(e.target.value)}
          placeholder="081234567890"
          className="w-full rounded-xl border border-slate-200 bg-slate-50 px-3.5 py-2.5 text-sm focus:border-[#0A55D6] focus:bg-white focus:outline-none"
        />
      </div>
      <div>
        <label className="block text-xs font-bold text-slate-700 mb-1.5">Alamat Utama</label>
        <textarea
          rows={3}
          value={address}
          onChange={(e) => setAddress(e.target.value)}
          className="w-full rounded-xl border border-slate-200 bg-slate-50 px-3.5 py-2.5 text-sm focus:border-[#0A55D6] focus:bg-white focus:outline-none"
        />
      </div>
      <button
        type="submit"
        className="w-full rounded-xl bg-[#0A55D6] py-3 text-sm font-bold text-white hover:bg-[#0844ad]"
      >
        Simpan Perubahan
      </button>
    </form>
  );
};

export const SecurityPinModal: React.FC<{ onClose: () => void }> = ({ onClose }) => {
  const { updatePin } = useApp();
  const [oldPin, setOldPin] = useState('');
  const [newPin, setNewPin] = useState('');
  const [error, setError] = useState('');

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    const res = updatePin(oldPin, newPin);
    if (!res.ok) {
      setError(res.error ?? 'Gagal mengubah PIN.');
      return;
    }
    onClose();
  };

  return (
    <form onSubmit={handleSubmit} className="space-y-4">
      <div className="rounded-xl bg-blue-50 border border-blue-200 p-3 flex items-start gap-2.5 text-xs text-slate-700">
        <ShieldCheck className="w-4 h-4 text-[#0A55D6] shrink-0 mt-0.5" />
        <span>PIN default pada mode pratinjau lokal ini adalah <strong>123456</strong>.</span>
      </div>
      <div>
        <label className="block text-xs font-bold text-slate-700 mb-1.5">PIN Lama (6 digit)</label>
        <input
          type="password"
          inputMode="numeric"
          maxLength={6}
          value={oldPin}
          onChange={(e) => setOldPin(e.target.value.replace(/\D/g, '').slice(0, 6))}
          className="w-full rounded-xl border border-slate-200 bg-slate-50 px-3.5 py-2.5 text-sm tracking-widest focus:border-[#0A55D6] focus:bg-white focus:outline-none"
        />
      </div>
      <div>
        <label className="block text-xs font-bold text-slate-700 mb-1.5">PIN Baru (6 digit)</label>
        <input
          type="password"
          inputMode="numeric"
          maxLength={6}
          value={newPin}
          onChange={(e) => setNewPin(e.target.value.replace(/\D/g, '').slice(0, 6))}
          className="w-full rounded-xl border border-slate-200 bg-slate-50 px-3.5 py-2.5 text-sm tracking-widest focus:border-[#0A55D6] focus:bg-white focus:outline-none"
        />
      </div>
      {error && <p className="text-xs font-medium text-rose-600">{error}</p>}
      <button
        type="submit"
        className="w-full rounded-xl bg-[#0A55D6] py-3 text-sm font-bold text-white hover:bg-[#0844ad]"
      >
        Perbarui PIN
      </button>
    </form>
  );
};

export const SupportComplaintModal: React.FC = () => {
  const { state, currentUser, submitComplaint } = useApp();
  const [subject, setSubject] = useState('');
  const [message, setMessage] = useState('');
  const myComplaints = state.complaints.filter((c) => c.userId === currentUser.uid);

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    if (!subject.trim() || !message.trim()) return;
    submitComplaint(subject, message);
    setSubject('');
    setMessage('');
  };

  return (
    <div className="space-y-5">
      <form onSubmit={handleSubmit} className="space-y-3">
        <div>
          <label className="block text-xs font-bold text-slate-700 mb-1.5">Judul Keluhan</label>
          <input
            value={subject}
            onChange={(e) => setSubject(e.target.value)}
            placeholder="Contoh: Transaksi PLN pending"
            className="w-full rounded-xl border border-slate-200 bg-slate-50 px-3.5 py-2.5 text-sm focus:border-[#0A55D6] focus:bg-white focus:outline-none"
          />
        </div>
        <div>
          <label className="block text-xs font-bold text-slate-700 mb-1.5">Detail Pesan</label>
          <textarea
            rows={3}
            value={message}
            onChange={(e) => setMessage(e.target.value)}
            placeholder="Jelaskan kendala beserta ID transaksi jika ada..."
            className="w-full rounded-xl border border-slate-200 bg-slate-50 px-3.5 py-2.5 text-sm focus:border-[#0A55D6] focus:bg-white focus:outline-none"
          />
        </div>
        <button
          type="submit"
          className="w-full rounded-xl bg-[#0A55D6] py-2.5 text-sm font-bold text-white hover:bg-[#0844ad]"
        >
          Kirim Keluhan ke CS
        </button>
      </form>

      <div className="space-y-2.5">
        <h3 className="text-xs font-bold uppercase tracking-wider text-slate-500">
          Keluhan Anda ({myComplaints.length})
        </h3>
        {myComplaints.map((c) => (
          <div key={c.id} className="rounded-xl border border-slate-200 bg-slate-50 p-3.5 space-y-1.5">
            <div className="flex items-start justify-between gap-2">
              <p className="text-xs font-bold text-slate-900">{c.subject}</p>
              <StatusBadge status={c.status} />
            </div>
            <p className="text-xs text-slate-600">{c.message}</p>
            <p className="text-[11px] text-slate-400">{formatDateTime(c.createdAt)}</p>
            {c.reply && (
              <div className="rounded-lg bg-white border border-emerald-200 p-2.5 text-xs text-emerald-800 mt-2">
                <span className="font-bold">Balasan CS: </span>
                {c.reply}
              </div>
            )}
          </div>
        ))}
      </div>
    </div>
  );
};
