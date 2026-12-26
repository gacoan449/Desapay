import React, { useState } from 'react';
import {
  ArrowLeft,
  Bell,
  Clock,
  Home,
  LayoutDashboard,
  Smartphone,
  Sparkles,
  Truck,
  User,
  Wallet,
  X,
} from 'lucide-react';
import { AppProvider, useApp } from './context/AppContext';
import type { UserModalRoute, UserTab } from './types/desapay';
import { HomePage } from './pages/HomePage';
import { HistoryPage } from './pages/HistoryPage';
import { WalletPage } from './pages/WalletPage';
import {
  EditProfileModal,
  ProfilePage,
  SecurityPinModal,
  SupportComplaintModal,
} from './pages/ProfilePage';
import { AllServicesGrid, PpobPage } from './pages/PpobPage';
import { NotificationsPage } from './pages/NotificationsPage';
import {
  BelanjakuCartView,
  BelanjakuCheckoutView,
  BelanjakuOrdersView,
  BelanjakuStoreView,
} from './pages/BelanjakuPage';
import { CourierPage } from './pages/CourierPage';
import { AdminPage } from './pages/AdminPage';
import { SahabatAiPage } from './pages/SahabatAiPage';
import { Toast } from './components/Toast';

const DesaPayAppInner: React.FC = () => {
  const {
    state,
    surface,
    setSurface,
    foregroundPush,
    dismissForegroundPush,
    markNotificationRead,
  } = useApp();
  const [tab, setTab] = useState<UserTab>('beranda');
  const [modal, setModal] = useState<UserModalRoute>({ type: 'none' });

  const modalTitle =
    modal.type === 'ppob'
      ? modal.title ?? modal.category
      : modal.type === 'semua_layanan'
        ? 'Semua Layanan PPOB'
        : modal.type === 'notifikasi'
          ? 'Notifikasi'
          : modal.type === 'belanjaku'
            ? 'Belanjaku DesaPay'
            : modal.type === 'belanjaku_cart'
              ? 'Keranjang Belanja'
              : modal.type === 'belanjaku_checkout'
                ? 'Checkout Pesanan'
                : modal.type === 'belanjaku_orders'
                  ? 'Pesanan Belanjaku Saya'
                  : modal.type === 'bantuan_cs'
                    ? 'Bantuan CS & Keluhan'
                    : modal.type === 'edit_profil'
                      ? 'Edit Profil'
                      : modal.type === 'keamanan'
                        ? 'Keamanan & PIN'
                        : modal.type === 'tentang'
                          ? 'Tentang DesaPay'
                          : '';

  return (
    <div className="min-h-screen flex flex-col bg-[#F1F5F9]">
      {/* Persistent Surface Switcher Bar */}
      <div className="sticky top-0 z-30 bg-slate-900 text-white px-3 py-2 border-b border-slate-800">
        <div className="max-w-7xl mx-auto flex items-center justify-between gap-2">
          <div className="flex items-center gap-2 min-w-0">
            <img
              src="/assets/logo/logo.png"
              alt="DesaPay"
              className="w-6 h-6 rounded-md bg-white object-contain p-0.5 shrink-0"
            />
            <span className="text-xs font-bold tracking-tight truncate">
              DesaPay Preview
            </span>
            <span className="hidden sm:inline text-[10px] font-medium px-2 py-0.5 rounded bg-slate-800 text-slate-300">
              Mode simulasi lokal
            </span>
          </div>

          <div className="flex items-center gap-1 bg-slate-800 p-0.5 rounded-lg shrink-0">
            <button
              type="button"
              onClick={() => setSurface('user')}
              className={`inline-flex items-center gap-1 px-2.5 py-1 rounded-md text-[11px] font-semibold transition ${
                surface === 'user' ? 'bg-[#0A55D6] text-white' : 'text-slate-300 hover:text-white'
              }`}
            >
              <Smartphone className="w-3.5 h-3.5" />
              Pengguna
            </button>
            <button
              type="button"
              onClick={() => setSurface('courier')}
              className={`inline-flex items-center gap-1 px-2.5 py-1 rounded-md text-[11px] font-semibold transition ${
                surface === 'courier' ? 'bg-[#0A55D6] text-white' : 'text-slate-300 hover:text-white'
              }`}
            >
              <Truck className="w-3.5 h-3.5" />
              Kurir
            </button>
            <button
              type="button"
              onClick={() => setSurface('admin')}
              className={`inline-flex items-center gap-1 px-2.5 py-1 rounded-md text-[11px] font-semibold transition ${
                surface === 'admin' ? 'bg-[#125BC3] text-white' : 'text-slate-300 hover:text-white'
              }`}
            >
              <LayoutDashboard className="w-3.5 h-3.5" />
              Admin
            </button>
          </div>
        </div>
      </div>

      {/* Main Active Surface */}
      <div className="flex-1">
        {surface === 'admin' ? (
          <AdminPage />
        ) : surface === 'courier' ? (
          <CourierPage />
        ) : (
          <div className="max-w-lg mx-auto min-h-[calc(100vh-44px)] bg-[#F8FAFC] shadow-xl relative flex flex-col">
            {modal.type !== 'none' ? (
              <div className="flex-1 flex flex-col bg-white">
                <div className="sticky top-[44px] z-20 bg-white border-b border-slate-200 px-4 py-3 flex items-center gap-3">
                  <button
                    type="button"
                    onClick={() => {
                      if (modal.type === 'belanjaku_checkout') setModal({ type: 'belanjaku_cart' });
                      else if (modal.type === 'belanjaku_cart') setModal({ type: 'belanjaku' });
                      else setModal({ type: 'none' });
                    }}
                    className="p-1.5 rounded-lg text-slate-700 hover:bg-slate-100"
                    aria-label="Kembali"
                  >
                    <ArrowLeft className="w-5 h-5" />
                  </button>
                  <h2 className="text-sm font-extrabold text-slate-900">{modalTitle}</h2>
                </div>
                <div className="p-4 flex-1 overflow-y-auto">
                  {modal.type === 'ppob' && (
                    <PpobPage
                      category={modal.category}
                      onDone={() => {
                        setModal({ type: 'none' });
                        setTab('riwayat');
                      }}
                    />
                  )}
                  {modal.type === 'semua_layanan' && <AllServicesGrid onSelect={setModal} />}
                  {modal.type === 'notifikasi' && <NotificationsPage onNavigate={setModal} />}
                  {modal.type === 'belanjaku' && <BelanjakuStoreView onNavigate={setModal} />}
                  {modal.type === 'belanjaku_cart' && <BelanjakuCartView onNavigate={setModal} />}
                  {modal.type === 'belanjaku_checkout' && (
                    <BelanjakuCheckoutView onDone={() => setModal({ type: 'belanjaku_orders' })} />
                  )}
                  {modal.type === 'belanjaku_orders' && <BelanjakuOrdersView />}
                  {modal.type === 'edit_profil' && (
                    <EditProfileModal onClose={() => setModal({ type: 'none' })} />
                  )}
                  {modal.type === 'keamanan' && (
                    <SecurityPinModal onClose={() => setModal({ type: 'none' })} />
                  )}
                  {modal.type === 'bantuan_cs' && <SupportComplaintModal />}
                  {modal.type === 'tentang' && (
                    <div className="space-y-3 text-xs text-slate-700 leading-relaxed">
                      <div className="flex items-center gap-3 pb-3 border-b border-slate-100">
                        <img
                          src="/assets/logo/logo.png"
                          alt="DesaPay"
                          className="w-12 h-12 rounded-2xl border border-slate-200 p-1 object-contain"
                        />
                        <div>
                          <p className="text-base font-extrabold text-slate-900">DesaPay Web</p>
                          <p className="text-slate-500">Versi pratinjau React 1.0.0</p>
                        </div>
                      </div>
                      <p>
                        Aplikasi ini menampilkan alur utama DesaPay: Beranda modular (F2),
                        25 layanan PPOB, Dompet &amp; Penarikan mode manual, Belanjaku dengan
                        kurir lokal &amp; COD, serta Admin Command Center (F3/F4).
                      </p>
                      <p className="rounded-xl bg-slate-50 border border-slate-200 p-3 text-slate-600">
                        Seluruh transaksi di pratinjau ini berjalan dengan penyimpanan lokal
                        browser (<code>localStorage</code>) tanpa menyentuh saldo produksi atau
                        mengaktifkan pembayaran TriPay asli.
                      </p>
                    </div>
                  )}
                </div>
              </div>
            ) : tab === 'chat_ai' ? (
              <SahabatAiPage
                onBack={() => setTab('beranda')}
                onSwitchTab={setTab}
                onNavigateModal={setModal}
              />
            ) : (
              <>
                <div className="flex-1">
                  {tab === 'beranda' && (
                    <HomePage onNavigateModal={setModal} onSwitchTab={setTab} />
                  )}
                  {tab === 'riwayat' && <HistoryPage />}
                  {tab === 'dompet' && <WalletPage />}
                  {tab === 'profil' && <ProfilePage onNavigateModal={setModal} />}
                </div>

                {/* 5-Tab Symmetrical Bottom Navigation with Floating Glossy Center Chat AI */}
                <nav
                  aria-label="Navigasi utama"
                  className="fixed bottom-0 left-1/2 -translate-x-1/2 w-full max-w-lg bg-white/95 backdrop-blur-md border-t border-slate-200/90 px-1.5 pt-1.5 pb-2 grid grid-cols-5 items-end z-20 shadow-[0_-6px_22px_rgba(15,23,42,0.06)]"
                >
                  {(
                    [
                      ['beranda', 'Beranda', Home],
                      ['riwayat', 'Riwayat', Clock],
                    ] as [UserTab, string, React.ComponentType<{ className?: string }>][]
                  ).map(([id, label, Icon]) => {
                    const active = tab === id;
                    return (
                      <button
                        key={id}
                        type="button"
                        onClick={() => setTab(id)}
                        className={`flex flex-col items-center gap-1 py-1 min-h-[44px] rounded-xl transition ${
                          active ? 'text-[#0A55D6]' : 'text-slate-500 hover:text-slate-800'
                        }`}
                      >
                        <Icon className="w-5 h-5" />
                        <span className={`text-[10px] tracking-tight ${active ? 'font-bold' : 'font-medium'}`}>
                          {label}
                        </span>
                      </button>
                    );
                  })}

                  {/* Floating Center Glossy Corporate Fintech AI Button */}
                  <button
                    type="button"
                    onClick={() => setTab('chat_ai')}
                    className="flex flex-col items-center justify-end -mt-6 pb-1 min-h-[44px] group focus-visible:outline-none"
                    aria-label="Buka Sahabat DesaPay Chat AI"
                  >
                    <span
                      className={`relative w-[54px] h-[54px] rounded-full flex items-center justify-center ring-4 ring-white transition-transform duration-150 group-active:scale-95 group-hover:-translate-y-0.5 overflow-hidden ${
                        state.aiChatConfig.enabled
                          ? 'bg-gradient-to-br from-[#0A55D6] via-[#156EF5] to-[#00B4F0] text-white shadow-[0_10px_24px_rgba(10,85,214,0.42)]'
                          : 'bg-slate-300 text-slate-600 shadow-sm'
                      }`}
                    >
                      {state.aiChatConfig.enabled && (
                        <span className="absolute inset-x-1 top-1 h-4 rounded-full bg-gradient-to-b from-white/40 to-transparent pointer-events-none" />
                      )}
                      <Sparkles className="w-6 h-6 relative" />
                    </span>
                    <span
                      className={`text-[10px] mt-1 tracking-tight whitespace-nowrap ${
                        state.aiChatConfig.enabled ? 'font-bold text-[#0A55D6]' : 'font-medium text-slate-500'
                      }`}
                    >
                      Chat AI
                    </span>
                  </button>

                  {(
                    [
                      ['dompet', 'Dompet', Wallet],
                      ['profil', 'Profil', User],
                    ] as [UserTab, string, React.ComponentType<{ className?: string }>][]
                  ).map(([id, label, Icon]) => {
                    const active = tab === id;
                    return (
                      <button
                        key={id}
                        type="button"
                        onClick={() => setTab(id)}
                        className={`flex flex-col items-center gap-1 py-1 min-h-[44px] rounded-xl transition ${
                          active ? 'text-[#0A55D6]' : 'text-slate-500 hover:text-slate-800'
                        }`}
                      >
                        <Icon className="w-5 h-5" />
                        <span className={`text-[10px] tracking-tight ${active ? 'font-bold' : 'font-medium'}`}>
                          {label}
                        </span>
                      </button>
                    );
                  })}
                </nav>
              </>
            )}
          </div>
        )}
      </div>

      {foregroundPush && (
        <div className="fixed top-14 left-1/2 -translate-x-1/2 z-50 w-[calc(100%-24px)] max-w-md rounded-2xl bg-white border border-blue-200 shadow-xl p-3.5 flex items-start gap-3">
          <div className="w-9 h-9 rounded-xl bg-[#0A55D6] text-white flex items-center justify-center shrink-0">
            <Bell className="w-4 h-4" />
          </div>
          <button
            type="button"
            onClick={() => {
              markNotificationRead(foregroundPush.id);
              setSurface('user');
              if (foregroundPush.routeTarget === 'screen:belanjaku') {
                setModal({ type: 'belanjaku' });
              } else {
                setModal({ type: 'notifikasi' });
              }
              dismissForegroundPush();
            }}
            className="flex-1 text-left min-w-0"
          >
            <p className="text-[11px] font-bold uppercase tracking-wide text-[#0A55D6]">
              Push Notifikasi Baru
            </p>
            <p className="text-xs font-extrabold text-slate-900 truncate mt-0.5">{foregroundPush.title}</p>
            <p className="text-xs text-slate-600 line-clamp-2 mt-0.5">{foregroundPush.body}</p>
          </button>
          <button
            type="button"
            onClick={dismissForegroundPush}
            className="p-1 rounded-lg text-slate-400 hover:bg-slate-100 hover:text-slate-700"
            aria-label="Tutup push"
          >
            <X className="w-4 h-4" />
          </button>
        </div>
      )}

      <Toast />
    </div>
  );
};

export function App() {
  return (
    <AppProvider>
      <DesaPayAppInner />
    </AppProvider>
  );
}

export default App;
