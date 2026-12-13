'use client';

import { useState } from 'react';
import Sheet from '@/components/Sheet';
import { saveBranch } from '@/lib/api';
import { errorText } from '@/lib/format';
import type { Branch } from '@/types/database';

/** Add a branch, or change one's name, receipt lines and tax details (v10). */
export default function BranchSheet({
  branch,
  main,
  onClose,
  onSaved,
  onError,
}: {
  branch: Branch | null;
  main: Branch | null;
  onClose: () => void;
  onSaved: (msg: string) => void;
  onError: (msg: string) => void;
}) {
  // a new branch usually files VAT the same way as the main branch
  const start = branch ?? main;
  const [f, setF] = useState({
    name: branch?.name ?? '',
    is_active: branch?.is_active ?? true,
    receipt_name: branch?.receipt_name ?? '',
    receipt_address: branch?.receipt_address ?? '',
    receipt_phone: branch?.receipt_phone ?? '',
    receipt_footer: branch?.receipt_footer ?? '',
    vat_registered: start?.vat_registered ?? false,
    vat_rate: String(start?.vat_rate ?? 7),
    tax_id: branch?.tax_id ?? '',
    branch_no: branch?.branch_no && branch.branch_no !== '00000' ? branch.branch_no : '',
    tax_invoice: branch?.tax_invoice ?? false,
  });
  const [busy, setBusy] = useState(false);

  const text = (key: 'name' | 'receipt_name' | 'receipt_address' | 'receipt_phone' | 'receipt_footer', label: string, max: number, hint = '') => (
    <label className="block text-sm text-slate-600">
      {label}
      <input
        className="field mt-1"
        value={f[key]}
        maxLength={max}
        placeholder={hint}
        onChange={(e) => setF({ ...f, [key]: e.target.value })}
      />
    </label>
  );
  const check = (key: 'is_active' | 'vat_registered' | 'tax_invoice', label: string, hint: string, disabled = false) => (
    <label className={`flex items-center justify-between gap-3 py-2.5 ${disabled ? 'opacity-50' : ''}`}>
      <span>
        <span className="block">{label}</span>
        <span className="block text-xs text-slate-500">{hint}</span>
      </span>
      <input
        type="checkbox"
        className="h-5 w-5 shrink-0 accent-brand"
        checked={f[key]}
        disabled={disabled}
        onChange={(e) => setF({ ...f, [key]: e.target.checked })}
      />
    </label>
  );

  const save = async () => {
    if (!f.name.trim()) return onError('กรุณาใส่ชื่อสาขา');
    const rate = Number(f.vat_rate);
    if (!f.vat_rate.trim() || !Number.isFinite(rate) || rate < 0 || rate > 30) return onError('อัตรา VAT ไม่ถูกต้อง');
    setBusy(true);
    try {
      await saveBranch({
        branch_id: branch?.branch_id ?? null,
        name: f.name.trim(),
        is_active: branch?.is_main ? true : f.is_active,
        receipt_name: f.receipt_name.trim(),
        receipt_address: f.receipt_address.trim(),
        receipt_phone: f.receipt_phone.trim(),
        receipt_footer: f.receipt_footer.trim(),
        vat_registered: f.vat_registered,
        vat_rate: rate,
        tax_id: f.tax_id.trim(),
        branch_no: f.branch_no.trim(),
        tax_invoice: f.vat_registered && f.tax_invoice,
      });
      onSaved(branch ? 'บันทึกสาขาแล้ว' : `เพิ่มสาขา ${f.name.trim()} แล้ว`);
    } catch (e) {
      onError(errorText(e));
      setBusy(false);
    }
  };

  return (
    <Sheet
      title={branch ? branch.name : 'เพิ่มสาขา'}
      onClose={onClose}
      footer={
        <button className="btn-primary w-full" disabled={busy} onClick={save}>
          {busy ? 'กำลังบันทึก…' : 'บันทึก'}
        </button>
      }
    >
      <div className="space-y-3">
        {text('name', 'ชื่อสาขา', 60, 'เช่น สาขาตลาด')}
        {branch &&
          !branch.is_main &&
          check('is_active', 'เปิดสาขานี้', 'ปิดแล้วพนักงานของสาขานี้เข้าแอพไม่ได้ ยอดเก่ายังดูได้ในสรุป')}

        <h3 className="group-label px-0 pt-2">ใบเสร็จของสาขานี้</h3>
        {text('receipt_name', 'ชื่อบนใบเสร็จ', 80, 'ไม่ใส่ = ใช้ชื่อร้าน')}
        {text('receipt_address', 'ที่อยู่', 200)}
        {text('receipt_phone', 'เบอร์โทร', 40)}
        {text('receipt_footer', 'ข้อความท้ายใบเสร็จ', 200, 'เช่น ขอบคุณที่อุดหนุน')}

        <h3 className="group-label px-0 pt-2">ภาษีของสาขานี้</h3>
        {check('vat_registered', 'สาขานี้จด VAT', 'ราคาขายรวม VAT แล้ว ระบบจะแยกภาษีให้ทุกบิล')}
        <label className="block text-sm text-slate-600">
          เลขประจำตัวผู้เสียภาษี 13 หลัก
          <input
            className="field mt-1"
            inputMode="numeric"
            value={f.tax_id}
            maxLength={17}
            onChange={(e) => setF({ ...f, tax_id: e.target.value.replace(/[^0-9-]/g, '') })}
          />
        </label>
        <div className="flex gap-3">
          <label className="block flex-1 text-sm text-slate-600">
            เลขสาขา (กรมสรรพากร)
            <input
              className="field mt-1"
              inputMode="numeric"
              value={f.branch_no}
              maxLength={5}
              placeholder="ว่าง = สำนักงานใหญ่"
              onChange={(e) => setF({ ...f, branch_no: e.target.value.replace(/\D/g, '') })}
            />
          </label>
          <label className="block w-28 text-sm text-slate-600">
            อัตรา VAT %
            <input
              className="field mt-1"
              inputMode="decimal"
              value={f.vat_rate}
              maxLength={5}
              onChange={(e) => setF({ ...f, vat_rate: e.target.value.replace(/[^0-9.]/g, '') })}
            />
          </label>
        </div>
        {check(
          'tax_invoice',
          'พิมพ์ใบกำกับภาษีอย่างย่อ',
          'เปิดเมื่อกรมสรรพากรอนุมัติเครื่อง POS ของสาขานี้แล้วเท่านั้น ถ้ายังไม่เปิด บิลจะพิมพ์เป็นใบเสร็จรับเงิน',
          !f.vat_registered
        )}
        {!branch && (
          <p className="text-xs text-slate-500">
            สินค้าทุกตัวจะขายที่สาขานี้ในราคาเดียวกับสาขาหลัก เปลี่ยนราคาได้ที่ &quot;ราคาแต่ละสาขา&quot;
          </p>
        )}
        <p className="text-xs text-slate-500">มือถือจะใช้ค่าใหม่หลังเปิดแอพครั้งถัดไป</p>
      </div>
    </Sheet>
  );
}
