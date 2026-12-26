import React, { useEffect, useMemo, useRef, useState } from 'react';
import {
  ArrowLeft,
  ArrowRight,
  ArrowUp,
  Check,
  Copy,
  History,
  Pin,
  Plus,
  RotateCcw,
  Search,
  SlidersHorizontal,
  Sparkles,
  Square,
  ThumbsDown,
  ThumbsUp,
  Trash2,
  Wallet,
  X,
} from 'lucide-react';
import { useApp } from '../context/AppContext';
import { PinModal } from '../components/PinModal';
import { formatRupiah } from '../utils/format';
import type {
  AiChatActionTarget,
  AiChatMessage,
  AiChatPackage,
  AiChatTone,
  UserModalRoute,
  UserTab,
} from '../types/desapay';

interface SahabatAiPageProps {
  onBack: () => void;
  onSwitchTab: (tab: UserTab) => void;
  onNavigateModal: (route: UserModalRoute) => void;
}

const STARTER_TOPICS = [
  {
    title: 'Lagi capek kerja nih',
    subtitle: 'Curhat ringan biar lega',
    prompt: 'Lagi capek kerja nih, boleh curhat sebentar?',
  },
  {
    title: 'Ide masak hemat',
    subtitle: 'Menu rumahan ramah kantong',
    prompt: 'Kasih ide masak hemat hari ini pakai bahan sederhana dong',
  },
  {
    title: 'Cara isi saldo',
    subtitle: 'Panduan cepat top up',
    prompt: 'Gimana cara isi saldo DesaPay yang paling gampang?',
  },
  {
    title: 'Kasih semangat dong',
    subtitle: 'Pengingat hangat buat harimu',
    prompt: 'Kasih semangat singkat buat lanjut aktivitas hari ini dong!',
  },
];

const CONTEXT_PRESETS = [
  { count: 4, label: 'Hemat', desc: '4 pesan terakhir · paling irit kuota API' },
  { count: 6, label: 'Standar', desc: '6 pesan terakhir · pas buat ngobrol harian' },
  { count: 10, label: 'Panjang', desc: '10 pesan terakhir · konteks lebih utuh' },
];

const TONE_OPTIONS: { id: AiChatTone; label: string; desc: string }[] = [
  { id: 'santai', label: 'Santai', desc: 'Hangat & akrab' },
  { id: 'seimbang', label: 'Seimbang', desc: 'Ramah & rapi' },
  { id: 'solutif', label: 'Solutif', desc: 'Ringkas & taktis' },
];

function buildPreviewReply(
  prompt: string,
  tone: AiChatTone,
): { text: string; action?: { label: string; target: AiChatActionTarget } } {
  const lower = prompt.toLowerCase();

  if (/(top\s?up|isi\s?saldo|saldo|transfer|qris)/.test(lower)) {
    return {
      text:
        tone === 'solutif'
          ? 'Buka tab Dompet, pilih Top Up Saldo, tentukan nominal dan kanal manual (BCA/BRI/QRIS), lalu selesaikan transfer sesuai kode unik.'
          : 'Gampang kok! Buka tab Dompet, pilih Top Up Saldo, lalu pilih metode manual bank atau QRIS yang paling nyaman buatmu.',
      action: { label: 'Buka Dompet', target: 'wallet' },
    };
  }
  if (/(pulsa|kuota|data|pln|token|listrik|pdam|bpjs|ppob|e-?wallet)/.test(lower)) {
    return {
      text: 'Pulsa, paket data, token PLN, sampai tagihan bisa langsung diproses di Semua Layanan PPOB. Cek lagi nomor tujuan sebelum konfirmasi PIN ya.',
      action: { label: 'Buka Layanan PPOB', target: 'ppob' },
    };
  }
  if (/(masak|sayur|sembako|belanja|belanjaku|menu|makan|hemat)/.test(lower)) {
    return {
      text: 'Tumis kangkung + telur dadar atau sop bening tahu-wortel selalu juara—hemat, cepat, dan tetap enak. Kalau butuh sayur segar, tinggal pesan lewat Belanjaku.',
      action: { label: 'Buka Belanjaku', target: 'belanjaku' },
    };
  }
  if (/(keluhan|gagal|kendala|refund|komplain|bantuan|cs)/.test(lower)) {
    return {
      text: 'Tenang, kalau ada transaksi yang tertahan, kirim laporan langsung lewat menu Bantuan CS sambil cantumkan ID transaksinya agar cepat ditindaklanjuti.',
      action: { label: 'Hubungi CS DesaPay', target: 'cs' },
    };
  }
  if (/(capek|lelah|stres|penat|curhat|sedih|berat)/.test(lower)) {
    return {
      text: 'Kedengarannya harimu cukup padat ya. Tarik napas pelan sebentar, minum air hangat, dan nggak apa-apa banget kok buat jeda dulu—kamu sudah berusaha maksimal.',
    };
  }
  if (/(semangat|motivasi|bisa|lanjut)/.test(lower)) {
    return {
      text: 'Pelan-pelan nggak masalah, yang penting tetap jalan. Setiap langkah kecil hari ini tetap berarti banget—semangat terus ya!',
    };
  }
  return {
    text:
      tone === 'solutif'
        ? 'Siap bantu! Ceritakan singkat apa yang kamu butuhkan—entah ide harian, curhat ringan, atau panduan fitur DesaPay.'
        : 'Siap, aku dengerin kok! Mau lanjut cerita, cari ide buat hari ini, atau tanya seputar layanan DesaPay?',
  };
}

export const SahabatAiPage: React.FC<SahabatAiPageProps> = ({
  onBack,
  onSwitchTab,
  onNavigateModal,
}) => {
  const {
    state,
    currentUser,
    verifyPin,
    appendAiTurn,
    purchaseAiPackage,
    createAiThread,
    selectAiThread,
    deleteAiThread,
    togglePinAiThread,
    setAiMessageFeedback,
    showToast,
  } = useApp();

  const {
    aiChatConfig,
    aiQuotaUsed,
    aiBonusBalance,
    aiPackages,
    aiChatThreads,
    activeAiThreadId,
  } = state;

  const freeRemaining = Math.max(aiChatConfig.dailyLimit - aiQuotaUsed, 0);
  const totalRemaining = freeRemaining + aiBonusBalance;
  const firstName = currentUser.name.split(' ')[0] || 'Teman';

  const [input, setInput] = useState('');
  const [tone, setTone] = useState<AiChatTone>(aiChatConfig.defaultTone);
  const [contextWindow, setContextWindow] = useState(aiChatConfig.maxContextMessages);
  const [saveHistory, setSaveHistory] = useState(true);
  const [ephemeralMessages, setEphemeralMessages] = useState<AiChatMessage[]>([]);

  const [historyOpen, setHistoryOpen] = useState(false);
  const [settingsOpen, setSettingsOpen] = useState(false);
  const [packsOpen, setPacksOpen] = useState(false);
  const [pendingPack, setPendingPack] = useState<AiChatPackage | null>(null);
  const [threadQuery, setThreadQuery] = useState('');

  const [isGenerating, setIsGenerating] = useState(false);
  const [copiedId, setCopiedId] = useState<string | null>(null);
  const timerRef = useRef<number | null>(null);
  const endRef = useRef<HTMLDivElement | null>(null);
  const inputRef = useRef<HTMLTextAreaElement | null>(null);

  const activeThread = useMemo(
    () => aiChatThreads.find((t) => t.id === activeAiThreadId) ?? null,
    [aiChatThreads, activeAiThreadId],
  );

  const activePackages = useMemo(() => aiPackages.filter((p) => p.active), [aiPackages]);

  const messages = saveHistory ? (activeThread?.messages ?? []) : ephemeralMessages;
  const clampedContext = Math.min(contextWindow, aiChatConfig.maxContextMessages);

  const sortedThreads = useMemo(() => {
    const q = threadQuery.trim().toLowerCase();
    return [...aiChatThreads]
      .filter((t) => !q || t.title.toLowerCase().includes(q))
      .sort((a, b) => {
        if (Boolean(a.pinned) !== Boolean(b.pinned)) return a.pinned ? -1 : 1;
        return new Date(b.updatedAt).getTime() - new Date(a.updatedAt).getTime();
      });
  }, [aiChatThreads, threadQuery]);

  useEffect(() => {
    endRef.current?.scrollIntoView({ behavior: 'smooth' });
  }, [messages.length, isGenerating]);

  useEffect(() => {
    return () => {
      if (timerRef.current) window.clearTimeout(timerRef.current);
    };
  }, []);

  useEffect(() => {
    if (contextWindow > aiChatConfig.maxContextMessages) {
      setContextWindow(aiChatConfig.maxContextMessages);
    }
  }, [aiChatConfig.maxContextMessages, contextWindow]);

  useEffect(() => {
    const el = inputRef.current;
    if (!el) return;
    el.style.height = 'auto';
    el.style.height = `${Math.min(el.scrollHeight, 112)}px`;
  }, [input]);

  const estimatedActiveTokens = useMemo(() => {
    const recent = messages.slice(-clampedContext);
    return recent.reduce((sum, m) => sum + Math.max(1, Math.ceil(m.content.length / 4)), 0);
  }, [messages, clampedContext]);

  const handleAction = (target: AiChatActionTarget) => {
    if (target === 'wallet') onSwitchTab('dompet');
    else if (target === 'history') onSwitchTab('riwayat');
    else if (target === 'ppob') onNavigateModal({ type: 'semua_layanan' });
    else if (target === 'belanjaku') onNavigateModal({ type: 'belanjaku' });
    else if (target === 'cs') onNavigateModal({ type: 'bantuan_cs' });
  };

  const stopGeneration = () => {
    if (timerRef.current) {
      window.clearTimeout(timerRef.current);
      timerRef.current = null;
    }
    setIsGenerating(false);
  };

  const sendPrompt = (rawText: string) => {
    const clean = rawText.trim();
    if (!clean || isGenerating) return;
    if (!aiChatConfig.enabled) {
      showToast('Sahabat DesaPay sedang dinonaktifkan admin.', 'info');
      return;
    }
    if (totalRemaining <= 0) {
      setPacksOpen(true);
      return;
    }

    setInput('');
    setIsGenerating(true);

    if (!saveHistory) {
      setEphemeralMessages((prev) => [
        ...prev,
        {
          id: `tmp-u-${Date.now()}`,
          role: 'user',
          content: clean,
          createdAt: new Date().toISOString(),
        },
      ]);
    }

    timerRef.current = window.setTimeout(() => {
      const reply = buildPreviewReply(clean, tone);
      if (!saveHistory) {
        const res = appendAiTurn({
          userText: clean,
          assistantText: reply.text,
          tone,
          action: reply.action,
          saveHistory: false,
        });
        if (res.ok) {
          setEphemeralMessages((prev) => [
            ...prev,
            {
              id: `tmp-a-${Date.now()}`,
              role: 'assistant',
              content: reply.text,
              createdAt: new Date().toISOString(),
              action: reply.action,
              tokensEstimate: Math.max(1, Math.ceil(reply.text.length / 4)),
            },
          ]);
        }
      } else {
        appendAiTurn({
          threadId: activeThread?.id ?? null,
          userText: clean,
          assistantText: reply.text,
          tone,
          action: reply.action,
          saveHistory: true,
        });
      }
      setIsGenerating(false);
      timerRef.current = null;
    }, 550);
  };

  const handleCopy = async (msg: AiChatMessage) => {
    try {
      await navigator.clipboard.writeText(msg.content);
      setCopiedId(msg.id);
      window.setTimeout(() => setCopiedId(null), 1600);
    } catch {
      showToast('Teks siap disalin.', 'info');
    }
  };

  const handleRegenerate = () => {
    const lastUser = [...messages].reverse().find((m) => m.role === 'user');
    if (lastUser) sendPrompt(lastUser.content);
  };

  const handleNewChat = () => {
    stopGeneration();
    if (!saveHistory) setEphemeralMessages([]);
    else createAiThread();
    setHistoryOpen(false);
    inputRef.current?.focus();
  };

  const handleSelectPackage = (pkg: AiChatPackage) => {
    if (currentUser.balance < pkg.priceIdr) {
      showToast('Saldo tidak cukup. Silakan Top Up lewat tab Dompet.', 'error');
      return;
    }
    setPacksOpen(false);
    setPendingPack(pkg);
  };

  const toneLabel = TONE_OPTIONS.find((t) => t.id === tone)?.label ?? 'Santai';
  const freePct = Math.min(100, Math.round((freeRemaining / Math.max(aiChatConfig.dailyLimit, 1)) * 100));

  return (
    <div className="flex flex-col min-h-[calc(100vh-44px)] bg-[#F7F9FC] text-slate-900 relative">
      {/* Ultra-Clean Top AppBar */}
      <header className="sticky top-[44px] z-20 bg-white/90 backdrop-blur-md border-b border-slate-200/70 px-2.5 h-14 flex items-center justify-between gap-2">
        <div className="flex items-center gap-1.5 min-w-0">
          <button
            type="button"
            onClick={onBack}
            className="min-w-[40px] min-h-[40px] rounded-xl flex items-center justify-center text-slate-700 hover:bg-slate-100 transition shrink-0"
            aria-label="Kembali ke Beranda"
          >
            <ArrowLeft className="w-5 h-5" />
          </button>
          <div className="min-w-0 pl-0.5">
            <p className="text-[14px] font-bold tracking-tight text-slate-900 truncate leading-tight">
              Sahabat DesaPay
            </p>
            <p className="text-[11px] text-slate-500 truncate tabular-nums leading-tight mt-0.5">
              {aiChatConfig.enabled
                ? `${freeRemaining}/${aiChatConfig.dailyLimit} gratis${aiBonusBalance > 0 ? ` · ${aiBonusBalance} ekstra` : ''}`
                : 'Sedang perawatan'}
            </p>
          </div>
        </div>

        <div className="flex items-center gap-0.5 shrink-0">
          <button
            type="button"
            onClick={() => setHistoryOpen(true)}
            className="min-w-[40px] min-h-[40px] rounded-xl flex items-center justify-center text-slate-600 hover:bg-slate-100 transition"
            aria-label="Riwayat obrolan"
            title="Riwayat obrolan"
          >
            <History className="w-[18px] h-[18px]" />
          </button>
          <button
            type="button"
            onClick={() => setSettingsOpen(true)}
            className="min-w-[40px] min-h-[40px] rounded-xl flex items-center justify-center text-slate-600 hover:bg-slate-100 transition"
            aria-label="Gaya & hemat token"
            title="Gaya & hemat token"
          >
            <SlidersHorizontal className="w-[18px] h-[18px]" />
          </button>
          <button
            type="button"
            onClick={handleNewChat}
            className="min-w-[40px] min-h-[40px] rounded-xl flex items-center justify-center text-[#0A55D6] hover:bg-blue-50 transition"
            aria-label="Obrolan baru"
            title="Obrolan baru"
          >
            <Plus className="w-5 h-5" />
          </button>
        </div>
      </header>

      {/* Main Airy Chat Canvas */}
      <main className="flex-1 overflow-y-auto px-4 pt-5 pb-40">
        {!aiChatConfig.enabled ? (
          <div className="mt-14 max-w-sm mx-auto text-center space-y-3">
            <div className="w-12 h-12 mx-auto rounded-2xl bg-slate-200/70 text-slate-500 flex items-center justify-center">
              <Sparkles className="w-6 h-6" />
            </div>
            <h2 className="text-base font-bold text-slate-900">Fitur sedang istirahat</h2>
            <p className="text-xs text-slate-600 leading-relaxed">
              {aiChatConfig.maintenanceMessage}
            </p>
            <button
              type="button"
              onClick={onBack}
              className="mt-2 px-5 py-2.5 rounded-xl bg-[#0A55D6] text-white text-xs font-semibold hover:bg-[#0844B0] transition"
            >
              Kembali ke Beranda
            </button>
          </div>
        ) : messages.length === 0 && !isGenerating ? (
          <div className="flex flex-col justify-between min-h-[calc(100vh-235px)] gap-8">
            {/* Editorial Centered Welcome (Gemini / ChatGPT clarity) */}
            <div className="pt-4 space-y-3">
              <div className="w-11 h-11 rounded-2xl bg-gradient-to-br from-[#0A55D6] via-[#156EF5] to-[#00AEEC] text-white flex items-center justify-center shadow-[0_10px_24px_rgba(10,85,214,0.28)]">
                <Sparkles className="w-5 h-5" />
              </div>
              <div className="space-y-1">
                <p className="text-xs font-medium text-[#0A55D6]">
                  Halo, {firstName}
                </p>
                <h1 className="text-[26px] font-bold tracking-tight text-slate-900 leading-[1.18] text-balance">
                  Mau ngobrol atau tanya apa hari ini?
                </h1>
              </div>
              <p className="text-[13px] text-slate-500 leading-relaxed max-w-sm">
                Teman curhat ringan, cari ide hemat, dan panduan cepat layanan DesaPay.
              </p>
            </div>

            <div className="space-y-5">
              {/* Quiet Quota & Prepaid Add-on Strip */}
              <div className="rounded-2xl bg-white border border-slate-200/80 px-4 py-3.5 shadow-[0_1px_4px_rgba(15,23,42,0.03)] space-y-2.5">
                <div className="flex items-center justify-between gap-2">
                  <div className="min-w-0">
                    <p className="text-[12px] font-semibold text-slate-800 tabular-nums">
                      {freeRemaining} gratis hari ini
                      {aiBonusBalance > 0 ? ` · ${aiBonusBalance} ekstra` : ''}
                    </p>
                    <p className="text-[11px] text-slate-500">
                      Reset otomatis 00:00 WIB · Mode {toneLabel}
                    </p>
                  </div>
                  <button
                    type="button"
                    onClick={() => setPacksOpen(true)}
                    className="px-3 py-1.5 rounded-xl bg-blue-50 text-[#0A55D6] text-[11px] font-bold hover:bg-blue-100/80 transition whitespace-nowrap shrink-0"
                  >
                    + Tambah Kuota
                  </button>
                </div>
                <div className="h-1.5 rounded-full bg-slate-100 overflow-hidden">
                  <div
                    className="h-full rounded-full bg-gradient-to-r from-[#0A55D6] to-[#00AEEC] transition-all duration-200"
                    style={{ width: `${freePct}%` }}
                  />
                </div>
              </div>

              {/* Clean 2x2 Starter Prompt Grid */}
              <div className="grid grid-cols-2 gap-2.5">
                {STARTER_TOPICS.map((topic) => (
                  <button
                    key={topic.title}
                    type="button"
                    onClick={() => sendPrompt(topic.prompt)}
                    className="group text-left rounded-2xl bg-white border border-slate-200/80 p-3.5 hover:border-[#0A55D6]/40 hover:bg-blue-50/20 active:scale-[0.985] transition"
                  >
                    <p className="text-[12.5px] font-semibold text-slate-900 leading-snug group-hover:text-[#0A55D6] transition-colors">
                      {topic.title}
                    </p>
                    <p className="text-[11px] text-slate-500 mt-1 leading-snug">
                      {topic.subtitle}
                    </p>
                  </button>
                ))}
              </div>
            </div>
          </div>
        ) : (
          <div className="space-y-6">
            {messages.map((msg, idx) => {
              const isUser = msg.role === 'user';
              const isLastAssistant = !isUser && idx === messages.length - 1;

              if (isUser) {
                return (
                  <div key={msg.id} className="flex justify-end">
                    <div className="max-w-[82%] px-4 py-2.5 text-[13.5px] leading-relaxed bg-gradient-to-br from-[#0A55D6] to-[#1668EB] text-white rounded-2xl rounded-br-sm shadow-[0_4px_14px_rgba(10,85,214,0.18)]">
                      {msg.content}
                    </div>
                  </div>
                );
              }

              // Boxless Editorial AI Response (modern Gemini/ChatGPT feel)
              return (
                <div key={msg.id} className="flex items-start gap-3">
                  <div className="w-7 h-7 rounded-xl bg-gradient-to-br from-[#0A55D6] to-[#00A8E8] text-white flex items-center justify-center shrink-0 mt-0.5 shadow-xs">
                    <Sparkles className="w-3.5 h-3.5" />
                  </div>
                  <div className="flex-1 min-w-0 space-y-2.5">
                    <p className="text-[13.5px] leading-[1.62] text-slate-800 whitespace-pre-wrap">
                      {msg.content}
                    </p>

                    {msg.action && (
                      <button
                        type="button"
                        onClick={() => handleAction(msg.action!.target)}
                        className="inline-flex items-center gap-1.5 px-3.5 py-2 rounded-xl bg-white border border-slate-200 text-[#0A55D6] text-xs font-semibold hover:border-[#0A55D6]/50 hover:bg-blue-50/40 shadow-2xs transition"
                      >
                        {msg.action.label}
                        <ArrowRight className="w-3.5 h-3.5" />
                      </button>
                    )}

                    <div className="flex items-center gap-0.5 -ml-1.5 text-slate-400">
                      <button
                        type="button"
                        onClick={() => handleCopy(msg)}
                        className="p-1.5 rounded-lg hover:bg-slate-200/60 hover:text-slate-700 transition"
                        aria-label="Salin balasan"
                      >
                        {copiedId === msg.id ? (
                          <Check className="w-3.5 h-3.5 text-emerald-600" />
                        ) : (
                          <Copy className="w-3.5 h-3.5" />
                        )}
                      </button>
                      {saveHistory && activeThread && (
                        <>
                          <button
                            type="button"
                            onClick={() =>
                              setAiMessageFeedback(
                                activeThread.id,
                                msg.id,
                                msg.feedback === 'up' ? null : 'up',
                              )
                            }
                            className={`p-1.5 rounded-lg hover:bg-slate-200/60 transition ${
                              msg.feedback === 'up' ? 'text-[#0A55D6]' : 'hover:text-slate-700'
                            }`}
                            aria-label="Balasan membantu"
                          >
                            <ThumbsUp className="w-3.5 h-3.5" />
                          </button>
                          <button
                            type="button"
                            onClick={() =>
                              setAiMessageFeedback(
                                activeThread.id,
                                msg.id,
                                msg.feedback === 'down' ? null : 'down',
                              )
                            }
                            className={`p-1.5 rounded-lg hover:bg-slate-200/60 transition ${
                              msg.feedback === 'down' ? 'text-rose-600' : 'hover:text-slate-700'
                            }`}
                            aria-label="Balasan kurang pas"
                          >
                            <ThumbsDown className="w-3.5 h-3.5" />
                          </button>
                        </>
                      )}
                      {isLastAssistant && totalRemaining > 0 && !isGenerating && (
                        <button
                          type="button"
                          onClick={handleRegenerate}
                          className="inline-flex items-center gap-1 px-2 py-1 rounded-lg text-[11px] font-medium hover:bg-slate-200/60 hover:text-slate-700 transition"
                        >
                          <RotateCcw className="w-3 h-3" />
                          Ulangi
                        </button>
                      )}
                    </div>
                  </div>
                </div>
              );
            })}

            {isGenerating && (
              <div className="flex items-center gap-3">
                <div className="w-7 h-7 rounded-xl bg-gradient-to-br from-[#0A55D6] to-[#00A8E8] text-white flex items-center justify-center shrink-0">
                  <Sparkles className="w-3.5 h-3.5" />
                </div>
                <span className="text-xs text-slate-500">Sahabat DesaPay sedang menyusun balasan...</span>
              </div>
            )}

            {totalRemaining <= 0 && (
              <div className="rounded-2xl bg-white border border-amber-200 p-4 space-y-3 shadow-2xs">
                <div>
                  <p className="text-xs font-bold text-slate-900">
                    Kuota ngobrol gratis hari ini sudah habis
                  </p>
                  <p className="text-[11px] text-slate-600 mt-0.5 leading-relaxed">
                    Kamu bisa lanjut sekarang pakai paket prabayar mulai Rp 1.000 (tidak hangus harian), atau tunggu reset jam 00:00 WIB.
                  </p>
                </div>
                <div className="flex items-center gap-2">
                  <button
                    type="button"
                    onClick={() => setPacksOpen(true)}
                    className="px-4 py-2 rounded-xl bg-[#0A55D6] text-white text-xs font-semibold hover:bg-[#0844B0] transition"
                  >
                    Beli Kuota Chat
                  </button>
                  <button
                    type="button"
                    onClick={() => onSwitchTab('dompet')}
                    className="px-3.5 py-2 rounded-xl border border-slate-200 text-xs font-semibold text-slate-700 hover:bg-slate-50 transition"
                  >
                    Buka Dompet
                  </button>
                </div>
              </div>
            )}
          </div>
        )}
        <div ref={endRef} />
      </main>

      {/* Clean Floating Composer */}
      {aiChatConfig.enabled && (
        <div className="fixed bottom-0 left-1/2 -translate-x-1/2 w-full max-w-lg z-20 px-3 pb-3 pt-4 bg-gradient-to-t from-[#F7F9FC] via-[#F7F9FC]/95 to-transparent">
          <div className="flex items-center justify-between px-2 mb-1.5 text-[11px] text-slate-500">
            <button
              type="button"
              onClick={() => setSettingsOpen(true)}
              className="hover:text-[#0A55D6] transition tabular-nums whitespace-nowrap"
            >
              {toneLabel} · Konteks {clampedContext}{!saveHistory ? ' · Sementara' : ''}
            </button>
            <button
              type="button"
              onClick={() => setPacksOpen(true)}
              className="hover:text-[#0A55D6] transition tabular-nums whitespace-nowrap"
            >
              {input.length > 0 ? `${input.length}/600` : `~${estimatedActiveTokens} token · Tambah kuota`}
            </button>
          </div>
          <div className="flex items-end gap-2 rounded-3xl bg-white border border-slate-200/90 shadow-[0_8px_24px_rgba(15,23,42,0.07)] p-1.5 pl-4">
            <textarea
              ref={inputRef}
              rows={1}
              maxLength={600}
              value={input}
              disabled={totalRemaining <= 0}
              onChange={(e) => setInput(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === 'Enter' && !e.shiftKey) {
                  e.preventDefault();
                  sendPrompt(input);
                }
              }}
              placeholder={
                totalRemaining <= 0
                  ? 'Tambah kuota untuk lanjut ngobrol...'
                  : 'Tanya atau cerita apa saja...'
              }
              className="flex-1 resize-none py-2 text-[13.5px] leading-snug text-slate-900 placeholder:text-slate-400 bg-transparent focus:outline-none disabled:cursor-not-allowed"
            />
            {isGenerating ? (
              <button
                type="button"
                onClick={stopGeneration}
                className="w-10 h-10 rounded-full bg-slate-900 text-white flex items-center justify-center shrink-0 hover:bg-slate-800 active:scale-95 transition"
                aria-label="Hentikan balasan"
              >
                <Square className="w-3.5 h-3.5 fill-current" />
              </button>
            ) : totalRemaining <= 0 ? (
              <button
                type="button"
                onClick={() => setPacksOpen(true)}
                className="h-10 px-3.5 rounded-full bg-[#0A55D6] text-white text-xs font-semibold shrink-0 hover:bg-[#0844B0] transition"
              >
                Isi
              </button>
            ) : (
              <button
                type="button"
                onClick={() => sendPrompt(input)}
                disabled={!input.trim()}
                className="w-10 h-10 rounded-full bg-gradient-to-br from-[#0A55D6] to-[#009CE0] text-white flex items-center justify-center shrink-0 shadow-[0_4px_12px_rgba(10,85,214,0.28)] hover:brightness-105 active:scale-95 transition disabled:opacity-35 disabled:shadow-none"
                aria-label="Kirim pesan"
              >
                <ArrowUp className="w-5 h-5" />
              </button>
            )}
          </div>
          <p className="text-[10px] text-slate-400 text-center mt-1.5">
            Pratinjau lokal · Jangan bagikan PIN atau OTP di dalam chat.
          </p>
        </div>
      )}

      {/* Prepaid Quota Packages Bottom Sheet */}
      {packsOpen && (
        <div
          className="fixed inset-0 z-50 bg-slate-900/40 backdrop-blur-[2px] flex items-end justify-center"
          onClick={() => setPacksOpen(false)}
        >
          <div
            className="w-full max-w-lg rounded-t-3xl bg-white p-5 space-y-4 shadow-2xl"
            onClick={(e) => e.stopPropagation()}
          >
            <div className="w-10 h-1 rounded-full bg-slate-300 mx-auto -mt-1" />
            <div className="flex items-start justify-between gap-2">
              <div>
                <h2 className="text-base font-bold text-slate-900">Paket Kuota Chat Ekstra</h2>
                <p className="text-xs text-slate-500 mt-0.5">
                  Sekali bayar pakai saldo DesaPay, tanpa langganan dan tidak hangus harian.
                </p>
              </div>
              <button
                type="button"
                onClick={() => setPacksOpen(false)}
                className="p-2 rounded-xl text-slate-500 hover:bg-slate-100"
                aria-label="Tutup paket"
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            <div className="flex items-center justify-between rounded-xl bg-slate-50 border border-slate-200 px-3.5 py-2.5 text-xs">
              <span className="inline-flex items-center gap-2 text-slate-600 font-medium">
                <Wallet className="w-4 h-4 text-[#0A55D6]" />
                Saldo DesaPay
              </span>
              <span className="font-bold text-slate-900 tabular-nums">
                {formatRupiah(currentUser.balance)}
              </span>
            </div>

            <div className="space-y-2.5">
              {activePackages.map((pkg) => {
                const perChat = Math.round(pkg.priceIdr / Math.max(pkg.extraChats, 1));
                const affordable = currentUser.balance >= pkg.priceIdr;
                return (
                  <button
                    key={pkg.id}
                    type="button"
                    onClick={() => handleSelectPackage(pkg)}
                    className={`w-full flex items-center justify-between gap-3 rounded-2xl border p-3.5 text-left transition ${
                      affordable
                        ? 'border-slate-200 hover:border-[#0A55D6] hover:bg-blue-50/30 active:scale-[0.99]'
                        : 'border-slate-200 opacity-55'
                    }`}
                  >
                    <div className="min-w-0">
                      <p className="text-sm font-bold text-slate-900">
                        Paket {pkg.name} · +{pkg.extraChats} chat
                      </p>
                      <p className="text-[11px] text-slate-500 mt-0.5 tabular-nums">
                        {pkg.tagline} · ~Rp {perChat}/chat
                      </p>
                    </div>
                    <span className="text-sm font-extrabold text-[#0A55D6] tabular-nums whitespace-nowrap shrink-0">
                      {formatRupiah(pkg.priceIdr)}
                    </span>
                  </button>
                );
              })}
            </div>

            <p className="text-[11px] text-slate-500 text-center">
              Kuota gratis harian selalu dipakai duluan sebelum memotong kuota ekstra.
            </p>
          </div>
        </div>
      )}

      {/* PIN Confirmation for Prepaid Package */}
      <PinModal
        open={Boolean(pendingPack)}
        title={pendingPack ? `Beli Paket ${pendingPack.name}` : 'Konfirmasi PIN'}
        subtitle={
          pendingPack
            ? `Potong saldo ${formatRupiah(pendingPack.priceIdr)} untuk +${pendingPack.extraChats} chat ekstra (PIN simulasi: 123456).`
            : undefined
        }
        onClose={() => setPendingPack(null)}
        onConfirm={(pin) => {
          if (!verifyPin(pin)) return 'PIN transaksi tidak sesuai.';
          if (!pendingPack) return 'Paket tidak ditemukan.';
          const res = purchaseAiPackage(pendingPack.id);
          return res.ok ? true : (res.error || 'Pembelian gagal.');
        }}
      />

      {/* Context & Token Saver Bottom Sheet */}
      {settingsOpen && (
        <div
          className="fixed inset-0 z-50 bg-slate-900/40 backdrop-blur-[2px] flex items-end justify-center"
          onClick={() => setSettingsOpen(false)}
        >
          <div
            className="w-full max-w-lg rounded-t-3xl bg-white p-5 space-y-5 shadow-2xl"
            onClick={(e) => e.stopPropagation()}
          >
            <div className="w-10 h-1 rounded-full bg-slate-300 mx-auto -mt-1" />
            <div className="flex items-center justify-between">
              <div>
                <h2 className="text-base font-bold text-slate-900">Gaya &amp; Hemat Token</h2>
                <p className="text-xs text-slate-500 mt-0.5">
                  Atur panjang ingatan percakapan dan nada balasan.
                </p>
              </div>
              <button
                type="button"
                onClick={() => setSettingsOpen(false)}
                className="p-2 rounded-xl text-slate-500 hover:bg-slate-100"
                aria-label="Tutup pengaturan"
              >
                <X className="w-4 h-4" />
              </button>
            </div>

            <div className="space-y-2">
              <p className="text-xs font-semibold text-slate-700">Gaya bahasa</p>
              <div className="grid grid-cols-3 gap-2">
                {TONE_OPTIONS.map((opt) => (
                  <button
                    key={opt.id}
                    type="button"
                    onClick={() => setTone(opt.id)}
                    className={`rounded-xl border p-2.5 text-left transition ${
                      tone === opt.id
                        ? 'border-[#0A55D6] bg-blue-50 text-[#0A55D6]'
                        : 'border-slate-200 bg-white text-slate-700 hover:bg-slate-50'
                    }`}
                  >
                    <p className="text-xs font-bold">{opt.label}</p>
                    <p className="text-[11px] opacity-80 mt-0.5">{opt.desc}</p>
                  </button>
                ))}
              </div>
            </div>

            <div className="space-y-2">
              <p className="text-xs font-semibold text-slate-700 tabular-nums">
                Panjang konteks (batas admin: {aiChatConfig.maxContextMessages} pesan)
              </p>
              <div className="space-y-2">
                {CONTEXT_PRESETS.map((preset) => {
                  const locked = preset.count > aiChatConfig.maxContextMessages;
                  const active = clampedContext === preset.count;
                  return (
                    <button
                      key={preset.count}
                      type="button"
                      disabled={locked}
                      onClick={() => setContextWindow(preset.count)}
                      className={`w-full flex items-center justify-between rounded-xl border px-3.5 py-2.5 text-left transition ${
                        active
                          ? 'border-[#0A55D6] bg-blue-50'
                          : 'border-slate-200 hover:bg-slate-50'
                      } disabled:opacity-45`}
                    >
                      <div>
                        <p className="text-xs font-bold text-slate-900">{preset.label}</p>
                        <p className="text-[11px] text-slate-500">{preset.desc}</p>
                      </div>
                      <span className="text-xs font-semibold text-[#0A55D6] tabular-nums">
                        {locked ? 'Dibatasi' : active ? 'Aktif' : 'Pilih'}
                      </span>
                    </button>
                  );
                })}
              </div>
            </div>

            <div className="flex items-center justify-between rounded-xl bg-slate-50 border border-slate-200 px-3.5 py-3">
              <div>
                <p className="text-xs font-bold text-slate-900">Simpan riwayat obrolan</p>
                <p className="text-[11px] text-slate-500">
                  Matikan untuk mode sementara tanpa menyimpan di perangkat.
                </p>
              </div>
              <button
                type="button"
                role="switch"
                aria-checked={saveHistory}
                onClick={() => setSaveHistory((v) => !v)}
                className={`w-11 h-6 rounded-full transition-colors p-0.5 shrink-0 ${
                  saveHistory ? 'bg-[#0A55D6]' : 'bg-slate-300'
                }`}
              >
                <span
                  className={`block w-5 h-5 rounded-full bg-white shadow transition-transform ${
                    saveHistory ? 'translate-x-5' : 'translate-x-0'
                  }`}
                />
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Conversation History Bottom Sheet */}
      {historyOpen && (
        <div
          className="fixed inset-0 z-50 bg-slate-900/40 backdrop-blur-[2px] flex items-end justify-center"
          onClick={() => setHistoryOpen(false)}
        >
          <div
            className="w-full max-w-lg max-h-[75vh] rounded-t-3xl bg-white p-5 flex flex-col gap-3 shadow-2xl"
            onClick={(e) => e.stopPropagation()}
          >
            <div className="w-10 h-1 rounded-full bg-slate-300 mx-auto -mt-1" />
            <div className="flex items-center justify-between">
              <h2 className="text-base font-bold text-slate-900">Riwayat Obrolan</h2>
              <button
                type="button"
                onClick={handleNewChat}
                className="inline-flex items-center gap-1 px-3 py-1.5 rounded-xl bg-[#0A55D6] text-white text-xs font-semibold hover:bg-[#0844B0] transition"
              >
                <Plus className="w-3.5 h-3.5" />
                Baru
              </button>
            </div>

            <div className="relative">
              <Search className="w-4 h-4 text-slate-400 absolute left-3 top-1/2 -translate-y-1/2" />
              <input
                type="text"
                value={threadQuery}
                onChange={(e) => setThreadQuery(e.target.value)}
                placeholder="Cari obrolan..."
                className="w-full pl-9 pr-3 py-2 rounded-xl bg-slate-100 text-xs text-slate-900 placeholder:text-slate-400 focus:outline-none focus:ring-2 focus:ring-[#0A55D6]/30"
              />
            </div>

            <div className="flex-1 overflow-y-auto divide-y divide-slate-100">
              {sortedThreads.length === 0 ? (
                <p className="py-10 text-center text-xs text-slate-500">
                  Belum ada obrolan tersimpan.
                </p>
              ) : (
                sortedThreads.map((t) => (
                  <div
                    key={t.id}
                    className={`flex items-center gap-2 py-3 px-2 rounded-xl transition ${
                      t.id === activeThread?.id ? 'bg-blue-50/70' : 'hover:bg-slate-50'
                    }`}
                  >
                    <button
                      type="button"
                      onClick={() => {
                        setSaveHistory(true);
                        selectAiThread(t.id);
                        setHistoryOpen(false);
                      }}
                      className="flex-1 text-left min-w-0"
                    >
                      <p className="text-xs font-semibold text-slate-900 truncate">{t.title}</p>
                      <p className="text-[11px] text-slate-500 tabular-nums mt-0.5">
                        {t.messages.length} pesan ·{' '}
                        {new Date(t.updatedAt).toLocaleDateString('id-ID', {
                          day: '2-digit',
                          month: 'short',
                        })}
                      </p>
                    </button>
                    <button
                      type="button"
                      onClick={() => togglePinAiThread(t.id)}
                      className={`p-1.5 rounded-lg transition ${
                        t.pinned
                          ? 'text-[#0A55D6] bg-blue-100/70'
                          : 'text-slate-400 hover:bg-slate-200/70 hover:text-slate-700'
                      }`}
                      aria-label="Sematkan obrolan"
                    >
                      <Pin className="w-3.5 h-3.5" />
                    </button>
                    <button
                      type="button"
                      onClick={() => deleteAiThread(t.id)}
                      className="p-1.5 rounded-lg text-slate-400 hover:bg-rose-50 hover:text-rose-600 transition"
                      aria-label="Hapus obrolan"
                    >
                      <Trash2 className="w-3.5 h-3.5" />
                    </button>
                  </div>
                ))
              )}
            </div>
          </div>
        </div>
      )}
    </div>
  );
};
