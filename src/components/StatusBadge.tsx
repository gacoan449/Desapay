import React from 'react';

interface StatusBadgeProps {
  status: string;
}

export const StatusBadge: React.FC<StatusBadgeProps> = ({ status }) => {
  const upper = status.toUpperCase();
  let classes = 'bg-slate-100 text-slate-700 border-slate-200';
  let label = status;

  if (
    ['BERHASIL', 'COMPLETED', 'TERVERIFIKASI', 'DELIVERED', 'SELESAI', 'AKTIF', 'APPROVED'].includes(upper)
  ) {
    classes = 'bg-emerald-50 text-emerald-700 border-emerald-200';
    label = upper === 'COMPLETED' ? 'Selesai' : upper === 'DELIVERED' ? 'Diantar' : upper === 'TERVERIFIKASI' ? 'Terverifikasi' : upper === 'SELESAI' ? 'Selesai' : upper === 'APPROVED' ? 'Disetujui' : 'Berhasil';
  } else if (
    ['PENDING', 'MENUNGGU', 'MENUNGGU_PEMBAYARAN', 'DIPROSES', 'ASSIGNED', 'ACCEPTED', 'PICKED_UP', 'ON_DELIVERY', 'BARU'].includes(upper)
  ) {
    classes = 'bg-amber-50 text-amber-700 border-amber-200';
    label =
      upper === 'MENUNGGU_PEMBAYARAN'
        ? 'Menunggu Bayar'
        : upper === 'ON_DELIVERY'
          ? 'Diantar'
          : upper === 'PICKED_UP'
            ? 'Diambil'
            : upper === 'ACCEPTED'
              ? 'Diterima'
              : upper === 'ASSIGNED'
                ? 'Ditugaskan'
                : upper === 'DIPROSES'
                  ? 'Diproses'
                  : upper === 'MENUNGGU'
                    ? 'Menunggu'
                    : upper === 'BARU'
                      ? 'Baru'
                      : 'Pending';
  } else if (['GAGAL', 'REJECTED', 'DITOLAK', 'DIBATALKAN', 'KEDALUWARSA'].includes(upper)) {
    classes = 'bg-rose-50 text-rose-700 border-rose-200';
    label =
      upper === 'REJECTED'
        ? 'Ditolak'
        : upper === 'DITOLAK'
          ? 'Ditolak'
          : upper === 'DIBATALKAN'
            ? 'Dibatalkan'
            : upper === 'KEDALUWARSA'
              ? 'Kedaluwarsa'
              : 'Gagal';
  }

  return (
    <span className={`inline-flex items-center px-2 py-0.5 text-[11px] font-semibold rounded-md border ${classes}`}>
      {label}
    </span>
  );
};
