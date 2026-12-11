'use client';

import { useEffect, useState } from 'react';
import { vatReport } from '@/lib/api';
import { baht, dayLabel, errorText, fullDateLabel, monthLabel } from '@/lib/format';

/** YYYY-MM-DD in Thai time (an invoice made at 01:00 belongs to that Thai day). */
const thaiDay = (iso: string) => new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Bangkok' }).format(new Date(iso));
import type { VatReport as Report } from '@/types/database';

/** Output tax of one month, for the monthly VAT return (ภ.พ.30). */
export default function VatReport({ month }: { month: string }) {
  const [r, setR] = useState<Report | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let live = true;
    vatReport(`${month}-01`)
      .then((x) => live && (setR(x), setError(null)))
      .catch((e) => live && setError(errorText(e)));
    return () => {
      live = false;
    };
  }, [month]);

  if (error) return <p className="my-3 border-l-2 border-red-600 pl-3 text-sm text-red-700">โหลดไม่สำเร็จ: {error}</p>;
  if (!r) return <div className="mt-4 h-64 animate-pulse bg-slate-50" />;
  const t = r.totals;

  const download = () => {
    const cell = (v: string | number) => `"${String(v).replace(/"/g, '""')}"`;
    const lines = [
      ['วันที่', 'จำนวนบิล', 'ยอดขายรวม VAT', 'ยกเว้น VAT', 'มูลค่าที่ต้องเสียภาษี', 'ภาษีขาย'],
      ...r.days.map((d) => [d.day, d.bills, d.total, d.exempt, d.base, d.vat]),
      ['รวม', t.bills, t.total, t.exempt, t.base, t.vat],
      [],
      ['ใบกำกับภาษีเต็มรูป', 'วันที่', 'ผู้ซื้อ', 'เลขผู้เสียภาษีผู้ซื้อ', 'มูลค่า', 'ภาษี', 'สถานะ'],
      ...r.invoices.map((i) => [
        i.invoice_no,
        thaiDay(i.issued_at),
        i.buyer_name,
        i.buyer_tax_id ?? '',
        i.base,
        i.vat,
        i.cancelled ? 'ยกเลิก' : '',
      ]),
    ];
    const csv = '﻿' + lines.map((l) => l.map(cell).join(',')).join('\r\n');
    const a = document.createElement('a');
    a.href = URL.createObjectURL(new Blob([csv], { type: 'text/csv;charset=utf-8' }));
    a.download = `vat-${month}.csv`;
    a.click();
    URL.revokeObjectURL(a.href);
  };

  return (
    <>
      <section className="mb-5 pt-4">
        <p className="text-sm text-slate-500">ภาษีขาย {monthLabel(month)} · {t.bills} บิล</p>
        <p className="text-4xl font-bold tracking-tight tabular-nums">{baht(t.vat)}</p>
        <dl className="rows -mx-4 mt-3 divide-y divide-line text-sm">
          <Row label="ยอดขายรวม VAT" value={baht(t.total)} />
          <Row label="สินค้ายกเว้น VAT" value={baht(t.exempt)} />
          <Row label="มูลค่าที่ต้องเสียภาษี" value={baht(t.base)} />
          <Row label="ภาษีขาย" value={baht(t.vat)} />
        </dl>
        {r.no_vat_bills > 0 && (
          <p className="mt-2 text-sm text-slate-500">ไม่นับ {r.no_vat_bills} บิลที่ขายก่อนเปิด VAT</p>
        )}
        <button onClick={download} className="btn-ghost mt-3 w-full py-2 text-sm">
          ดาวน์โหลด CSV ให้นักบัญชี
        </button>
      </section>

      <h2 className="mb-1 font-semibold">แยกตามวัน</h2>
      {r.days.length === 0 ? (
        <p className="py-6 text-center text-slate-500">ไม่มีบิลที่คิด VAT ในเดือนนี้</p>
      ) : (
        <ul className="rows -mx-4 mb-5 divide-y divide-line text-sm">
          {[...r.days].reverse().map((d) => (
            <li key={d.day} className="flex items-baseline justify-between px-4 py-2">
              <span>
                <span className="font-medium">{dayLabel(d.day)}</span>
                <span className="ml-2 text-slate-500">{d.bills} บิล</span>
              </span>
              <span className="tabular-nums text-slate-600">
                มูลค่า {baht(d.base)} · <span className="font-semibold text-ink">VAT {baht(d.vat)}</span>
              </span>
            </li>
          ))}
        </ul>
      )}

      <h2 className="mb-1 font-semibold">ใบกำกับภาษีเต็มรูปที่ออกเดือนนี้</h2>
      {r.invoices.length === 0 ? (
        <p className="py-6 text-center text-slate-500">ยังไม่มี</p>
      ) : (
        <ul className="rows -mx-4 divide-y divide-line text-sm">
          {r.invoices.map((i) => (
            <li key={i.invoice_no} className={`px-4 py-2 ${i.cancelled ? 'text-slate-400' : ''}`}>
              <div className="flex items-baseline justify-between">
                <span className={`font-medium ${i.cancelled ? 'line-through' : ''}`}>
                  {i.invoice_no} · {i.buyer_name}
                </span>
                <span className="tabular-nums">{baht(i.total)}</span>
              </div>
              <p className="text-slate-500">
                {fullDateLabel(i.issued_at)} · บิล {i.receipt_no ?? `#${i.sale_id}`} · VAT {baht(i.vat)}
                {i.cancelled && <span className="ml-2 font-semibold text-red-600">ยกเลิกแล้ว</span>}
              </p>
            </li>
          ))}
        </ul>
      )}
    </>
  );
}

function Row({ label, value }: { label: string; value: string }) {
  return (
    <div className="flex justify-between px-4 py-2">
      <dt className="text-slate-600">{label}</dt>
      <dd className="font-semibold tabular-nums">{value}</dd>
    </div>
  );
}
