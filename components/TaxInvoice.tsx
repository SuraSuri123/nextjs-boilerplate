'use client';

import { useEffect, useState } from 'react';
import { useProfile } from '@/components/AuthGate';
import Sheet from '@/components/Sheet';
import { issueTaxInvoice } from '@/lib/api';
import { UNIT_LABELS, baht, bahtText, dateTimeLabel, errorText, fullDateLabel, qty } from '@/lib/format';
import type { Sale, TaxInvoice } from '@/types/database';

const branchLabel = (b?: string | null) => (!b || b === '00000' ? 'สำนักงานใหญ่' : `สาขาที่ ${b}`);
const money = (n: number) => baht(n).replace('฿', '');

/** Asks for the buyer's details and makes a full tax invoice for one bill. */
export function IssueTaxInvoiceSheet({
  sale,
  onClose,
  onIssued,
  onError,
}: {
  sale: Sale;
  onClose: () => void;
  onIssued: (inv: TaxInvoice) => void;
  onError: (msg: string) => void;
}) {
  const [f, setF] = useState({ buyer_name: '', buyer_address: '', buyer_tax_id: '', buyer_branch: '' });
  const [busy, setBusy] = useState(false);
  const set = (k: keyof typeof f) => (e: React.ChangeEvent<HTMLInputElement | HTMLTextAreaElement>) =>
    setF({ ...f, [k]: e.target.value });
  const save = async () => {
    if (!f.buyer_name.trim() || !f.buyer_address.trim()) return onError('กรุณาใส่ชื่อและที่อยู่ผู้ซื้อ');
    setBusy(true);
    try {
      onIssued(
        await issueTaxInvoice(sale.sale_id, {
          buyer_name: f.buyer_name.trim(),
          buyer_address: f.buyer_address.trim(),
          buyer_tax_id: f.buyer_tax_id.trim() || null,
          buyer_branch: f.buyer_branch.trim() || null,
        })
      );
    } catch (e) {
      onError(errorText(e));
      setBusy(false);
    }
  };
  return (
    <Sheet
      title="ออกใบกำกับภาษีเต็มรูป"
      onClose={onClose}
      footer={
        <button className="btn-primary w-full" disabled={busy} onClick={save}>
          {busy ? 'กำลังออก…' : 'ออกใบกำกับภาษี'}
        </button>
      }
    >
      <div className="space-y-3">
        <p className="text-sm text-slate-500">
          บิล {sale.receipt_no ?? `#${sale.sale_id}`} · {dateTimeLabel(sale.sale_date)} · {baht(sale.total_amount)}
        </p>
        <label className="block text-sm text-slate-600">
          ชื่อผู้ซื้อ / บริษัท
          <input className="field mt-1" value={f.buyer_name} maxLength={120} onChange={set('buyer_name')} />
        </label>
        <label className="block text-sm text-slate-600">
          ที่อยู่
          <textarea className="field mt-1" rows={3} value={f.buyer_address} maxLength={300} onChange={set('buyer_address')} />
        </label>
        <div className="flex gap-3">
          <label className="block flex-1 text-sm text-slate-600">
            เลขประจำตัวผู้เสียภาษี
            <input
              className="field mt-1"
              inputMode="numeric"
              value={f.buyer_tax_id}
              maxLength={17}
              placeholder="ถ้ามี"
              onChange={(e) => setF({ ...f, buyer_tax_id: e.target.value.replace(/[^0-9-]/g, '') })}
            />
          </label>
          <label className="block w-28 text-sm text-slate-600">
            สาขา
            <input
              className="field mt-1"
              inputMode="numeric"
              value={f.buyer_branch}
              maxLength={5}
              placeholder="ว่าง = สนญ."
              onChange={(e) => setF({ ...f, buyer_branch: e.target.value.replace(/\D/g, '') })}
            />
          </label>
        </div>
        <p className="text-xs text-slate-500">ออกแล้วคืนเงินบิลนี้ไม่ได้ จนกว่าจะยกเลิกใบกำกับภาษีก่อน</p>
      </div>
    </Sheet>
  );
}

/** A full tax invoice laid out for A4/A5 paper. Only this part is printed. */
export function TaxInvoicePrint({
  sale,
  invoice,
  original,
  onClose,
}: {
  sale: Sale;
  invoice: TaxInvoice;
  /** First print right after issuing; reprints are copies (สำเนา). */
  original: boolean;
  onClose: () => void;
}) {
  const shop = useProfile().receipt;
  const [copy, setCopy] = useState(!original);
  // The seller as printed when the invoice was made (older rows: today's settings).
  const seller = {
    name: invoice.seller_name ?? shop?.name,
    address: invoice.seller_address ?? shop?.address,
    taxId: invoice.seller_tax_id ?? shop?.tax_id,
    branch: invoice.seller_branch ?? shop?.branch_no,
  };
  useEffect(() => {
    const prev = document.body.style.overflow;
    document.body.style.overflow = 'hidden';
    window.scrollTo(0, 0); // printing starts from the top of the page
    const onKey = (e: KeyboardEvent) => e.key === 'Escape' && onClose();
    window.addEventListener('keydown', onKey);
    return () => {
      document.body.style.overflow = prev;
      window.removeEventListener('keydown', onKey);
    };
  }, [onClose]);

  return (
    <div className="print-host fixed inset-0 z-50 overflow-y-auto bg-white">
      <div className="no-print sticky top-0 flex items-center justify-between border-b border-line bg-white px-4 py-2">
        <button onClick={onClose} className="py-2 text-slate-500">
          ปิด
        </button>
        <div className="flex items-center gap-4">
          <label className="flex items-center gap-2 text-sm">
            <input
              type="checkbox"
              className="h-5 w-5 accent-brand"
              checked={copy}
              onChange={(e) => setCopy(e.target.checked)}
            />
            สำเนา
          </label>
          <button onClick={() => window.print()} className="btn-primary py-2">
            พิมพ์
          </button>
        </div>
      </div>
      <article className="print-area mx-auto max-w-[190mm] px-6 py-8 text-sm leading-relaxed">
        <header className="flex items-start justify-between gap-6">
          <div>
            <p className="text-lg font-bold">{seller.name}</p>
            {seller.address && <p className="whitespace-pre-line">{seller.address}</p>}
            {shop?.phone && <p>โทร {shop.phone}</p>}
            <p>
              เลขประจำตัวผู้เสียภาษี {seller.taxId} · {branchLabel(seller.branch)}
            </p>
          </div>
          <div className="shrink-0 text-right">
            <p className="text-xl font-bold">ใบกำกับภาษี</p>
            <p className="text-xs">{copy ? 'สำเนา' : 'ต้นฉบับ'}</p>
            <p className="mt-2">เลขที่ {invoice.invoice_no}</p>
            <p>วันที่ {fullDateLabel(invoice.issued_at)}</p>
          </div>
        </header>

        <section className="mt-6 border-y border-ink py-3">
          <p>
            <span className="text-slate-600">ผู้ซื้อ </span>
            <span className="font-semibold">{invoice.buyer_name}</span>
          </p>
          <p className="whitespace-pre-line">{invoice.buyer_address}</p>
          {invoice.buyer_tax_id && (
            <p>
              เลขประจำตัวผู้เสียภาษี {invoice.buyer_tax_id} · {branchLabel(invoice.buyer_branch)}
            </p>
          )}
          <p className="mt-1 text-slate-600">
            {sale.doc_kind === 'abb_tax_invoice'
              ? `ออกแทนใบกำกับภาษีอย่างย่อเลขที่ ${sale.receipt_no}${sale.pos_no ? ` (POS# ${sale.pos_no})` : ''} ซึ่งยกเลิกแล้ว`
              : `อ้างอิงใบเสร็จเลขที่ ${sale.receipt_no ?? `#${sale.sale_id}`}`}{' '}
            วันที่ขาย {fullDateLabel(sale.sale_date)}
          </p>
          {invoice.replaces_no && (
            <p className="text-slate-600">
              ออกแทนใบกำกับภาษีฉบับเดิมเลขที่ {invoice.replaces_no} ซึ่งยกเลิกแล้ว
              {invoice.replaces_reason ? ` เนื่องจาก${invoice.replaces_reason}` : ''}
            </p>
          )}
        </section>

        <table className="mt-4 w-full border-collapse">
          <thead>
            <tr className="border-b border-ink text-left">
              <th className="py-1.5 font-semibold">รายการ</th>
              <th className="py-1.5 text-right font-semibold">จำนวน</th>
              <th className="py-1.5 text-right font-semibold">ราคาต่อหน่วย (รวม VAT)</th>
              <th className="py-1.5 text-right font-semibold">จำนวนเงิน (รวม VAT)</th>
            </tr>
          </thead>
          <tbody>
            {sale.sale_items.map((i) => (
              <tr key={i.sale_item_id} className="border-b border-line align-top">
                <td className="py-1.5 pr-2">
                  {i.product_name}
                  {i.vat_exempt && <span className="text-slate-600"> (ยกเว้น VAT)</span>}
                </td>
                <td className="py-1.5 text-right tabular-nums">
                  {qty(i.quantity)} {UNIT_LABELS[i.unit]}
                </td>
                <td className="py-1.5 text-right tabular-nums">{money(i.unit_price)}</td>
                <td className="py-1.5 text-right tabular-nums">{money(i.subtotal)}</td>
              </tr>
            ))}
          </tbody>
        </table>

        <dl className="ml-auto mt-3 w-full max-w-xs tabular-nums [&>div]:flex [&>div]:justify-between [&>div]:py-0.5">
          <div>
            <dt>รวมเป็นเงิน</dt>
            <dd>{money(sale.subtotal)}</dd>
          </div>
          {sale.discount_amount > 0 && (
            <div>
              <dt>ส่วนลด</dt>
              <dd>-{money(sale.discount_amount)}</dd>
            </div>
          )}
          {(sale.exempt_amount ?? 0) > 0 && (
            <div>
              <dt>มูลค่าสินค้ายกเว้น VAT</dt>
              <dd>{money(sale.exempt_amount ?? 0)}</dd>
            </div>
          )}
          <div>
            <dt>มูลค่าสินค้าที่ต้องเสียภาษี</dt>
            <dd>{money(sale.vat_base ?? 0)}</dd>
          </div>
          <div>
            <dt>ภาษีมูลค่าเพิ่ม {qty(sale.vat_rate ?? 7)}%</dt>
            <dd>{money(sale.vat_amount ?? 0)}</dd>
          </div>
          <div className="border-t border-ink font-bold">
            <dt>จำนวนเงินรวมทั้งสิ้น</dt>
            <dd>{money(sale.total_amount)}</dd>
          </div>
        </dl>
        <p className="mt-2 text-right">({bahtText(sale.total_amount)})</p>

        <footer className="mt-16 flex justify-end">
          <div className="w-56 border-t border-ink pt-1 text-center">ผู้รับเงิน / ผู้ออกใบกำกับภาษี</div>
        </footer>
      </article>
    </div>
  );
}
