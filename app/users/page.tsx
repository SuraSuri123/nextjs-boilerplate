'use client';

import { useCallback, useEffect, useState } from 'react';
import { useProfile } from '@/components/AuthGate';
import Sheet from '@/components/Sheet';
import { useToast } from '@/components/Toast';
import {
  createStaff,
  listBranches,
  listDevices,
  listStaff,
  myProfile,
  saveDevice,
  saveStoreSettings,
  setStaffActive,
  setStaffPin,
  signOut,
  updateStaff,
} from '@/lib/api';
import { dateTimeLabel, errorText } from '@/lib/format';
import type { Branch, PosDevice, ReceiptSettings, StaffMember, StaffPerms } from '@/types/database';

const PERM_LABELS: { key: keyof StaffPerms; label: string; hint: string }[] = [
  { key: 'can_receive', label: 'รับของเข้า', hint: 'เพิ่มสต็อกเมื่อของมาส่ง' },
  { key: 'can_view_history', label: 'ดูประวัติสต็อกและรายการต้องซื้อ', hint: '' },
  { key: 'can_adjust', label: 'ปรับสต็อก', hint: 'นับสต็อก ของเสีย ใช้เอง สูญหาย คืนผู้ขาย' },
  { key: 'can_edit_products', label: 'แก้สินค้า ราคา และรูป', hint: 'เห็นราคาทุนด้วย' },
  { key: 'can_view_reports', label: 'ดูรายงานยอดขายและกำไร', hint: 'และรับแจ้งเตือนสรุปยอด' },
  { key: 'can_void', label: 'คืนเงินบิลที่ขายแล้ว', hint: '' },
];

const DEFAULT_PERMS: StaffPerms = {
  can_void: false,
  can_receive: true,
  can_adjust: false,
  can_edit_products: false,
  can_view_history: true,
  can_view_reports: false,
};

const PIN = /^[0-9]{6,12}$/;
const USERNAME = /^[a-z0-9_]{3,30}$/;

export default function UsersPage() {
  const me = useProfile();
  const [people, setPeople] = useState<StaffMember[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [editing, setEditing] = useState<StaffMember | 'new' | null>(null);
  const [shop, setShop] = useState({ name: me.store_name, receipt: me.receipt });
  const [editingShop, setEditingShop] = useState(false);
  const [editingTax, setEditingTax] = useState(false);
  const [devices, setDevices] = useState<PosDevice[]>([]);
  const [editingDevice, setEditingDevice] = useState<PosDevice | null>(null);
  // v10: with more than one branch, each person and device shows where it is
  const [branches, setBranches] = useState<Branch[]>([]);
  const many = branches.filter((b) => b.is_active).length > 1;
  const toast = useToast();

  const reloadShop = async () => {
    const p = await myProfile(true);
    if (p) setShop({ name: p.store_name, receipt: p.receipt });
  };

  const refresh = useCallback(async () => {
    try {
      setPeople(await listStaff());
      // devices came with v8; an older database simply has none to show
      setDevices(await listDevices().catch(() => []));
      setBranches(await listBranches(true).catch(() => []));
      setError(null);
    } catch (e) {
      setError(errorText(e));
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    refresh();
  }, [refresh]);

  const staff = people.filter((p) => p.role === 'staff');

  return (
    <main>
      <header className="flex items-end justify-between px-4 pb-3 pt-5">
        <div>
          <h1 className="text-xl font-bold">ผู้ใช้</h1>
          <p className="text-sm text-slate-500">
            {me.store_name} · {me.display_name} (เจ้าของ)
          </p>
        </div>
        <button className="text-sm font-semibold text-brand" onClick={() => setEditing('new')}>
          เพิ่มพนักงาน
        </button>
      </header>

      {error && <p className="px-4 py-2 text-sm text-red-700">{error}</p>}
      {loading ? (
        <p className="px-4 py-6 text-slate-500">กำลังโหลด…</p>
      ) : staff.length === 0 ? (
        <p className="px-4 py-6 text-slate-500">ยังไม่มีพนักงาน กด &quot;เพิ่มพนักงาน&quot; เพื่อสร้างบัญชีให้ใช้แอพ</p>
      ) : (
        <ul className="rows divide-y divide-line">
          {staff.map((p) => (
            <li key={p.user_id}>
              <button className="flex w-full items-start justify-between px-4 py-3 text-left" onClick={() => setEditing(p)}>
                <div>
                  <div className={`font-semibold ${p.is_active ? '' : 'text-slate-400 line-through'}`}>
                    {p.display_name}
                  </div>
                  <div className="text-sm text-slate-500">
                    {many && p.branch_name && <span className="font-medium text-ink">{p.branch_name} · </span>}
                    {p.username}
                    {p.last_sign_in_at ? ` · เข้าใช้ล่าสุด ${dateTimeLabel(p.last_sign_in_at)}` : ' · ยังไม่เคยเข้าใช้'}
                  </div>
                  <div className="mt-1 text-xs text-slate-500">
                    {PERM_LABELS.filter((x) => p[x.key])
                      .map((x) => x.label)
                      .join(' · ') || 'ขายได้อย่างเดียว'}
                  </div>
                </div>
                {!p.is_active && <span className="text-xs font-semibold text-red-700">ปิดบัญชี</span>}
              </button>
            </li>
          ))}
        </ul>
      )}

      <section className="mt-8">
        <div className="flex items-end justify-between px-4">
          <h2 className="group-label px-0">ร้านและใบเสร็จ{many && ' · สาขาหลัก'}</h2>
          <button className="pb-1 text-sm font-semibold text-brand" onClick={() => setEditingShop(true)}>
            แก้ไข
          </button>
        </div>
        <div className="border-y border-line px-4 py-3 text-sm">
          <p className="font-semibold">{shop.receipt?.name ?? shop.name}</p>
          {shop.receipt?.address && <p className="text-slate-600">{shop.receipt.address}</p>}
          {shop.receipt?.phone && <p className="text-slate-600">โทร {shop.receipt.phone}</p>}
          {shop.receipt?.footer && <p className="mt-1 text-slate-500">ท้ายใบเสร็จ: {shop.receipt.footer}</p>}
          {!shop.receipt?.address && !shop.receipt?.phone && (
            <p className="text-slate-500">ยังไม่ได้ใส่ที่อยู่และเบอร์โทรบนใบเสร็จ</p>
          )}
        </div>
      </section>


      <section className="mt-8">
        <div className="flex items-end justify-between px-4">
          <h2 className="group-label px-0">ภาษีมูลค่าเพิ่ม (VAT){many && ' · สาขาหลัก'}</h2>
          <button className="pb-1 text-sm font-semibold text-brand" onClick={() => setEditingTax(true)}>
            แก้ไข
          </button>
        </div>
        <div className="border-y border-line px-4 py-3 text-sm">
          {shop.receipt?.vat_registered ? (
            <>
              <p className="font-semibold">จด VAT {shop.receipt.vat_rate ?? 7}% · ราคาขายรวม VAT แล้ว</p>
              <p className="text-slate-600">
                เลขประจำตัวผู้เสียภาษี {shop.receipt.tax_id} · {branchLabel(shop.receipt.branch_no)}
              </p>
              <p className="text-slate-600">
                พิมพ์เป็น: {shop.receipt.tax_invoice ? 'ใบกำกับภาษีอย่างย่อ (เครื่องที่มีเลขเครื่องแล้ว)' : 'ใบเสร็จรับเงิน'}
              </p>
            </>
          ) : (
            <p className="text-slate-500">ร้านยังไม่ได้ตั้งค่า VAT บิลจะไม่แยกภาษี</p>
          )}
        </div>
        {many && (
          <p className="px-4 pt-2 text-xs text-slate-500">
            ใบเสร็จและภาษีของสาขาอื่น ตั้งที่แท็บ &quot;สาขา&quot;
          </p>
        )}
      </section>

      <section className="mt-8">
        <h2 className="group-label">เครื่องที่ใช้ขาย</h2>
        {devices.length === 0 ? (
          <p className="border-y border-line px-4 py-3 text-sm text-slate-500">
            ยังไม่มีเครื่อง เครื่องจะขึ้นที่นี่เองหลังเปิดแอพหรือขายบิลแรก
          </p>
        ) : (
          <ul className="rows divide-y divide-line border-y border-line">
            {devices.map((d) => (
              <li key={d.tag}>
                <button
                  className="flex w-full items-start justify-between px-4 py-3 text-left"
                  onClick={() => setEditingDevice(d)}
                >
                  <div>
                    <div className="font-semibold">{d.name ?? `เครื่อง ${d.tag}`}</div>
                    <div className="text-sm text-slate-500">
                      {many && d.branch_name && <span className="font-medium text-ink">{d.branch_name} · </span>}
                      เลขบิลขึ้นต้น {d.tag} · ใช้ล่าสุด {dateTimeLabel(d.last_seen)}
                    </div>
                  </div>
                  <span className={`text-sm ${d.machine_no ? '' : 'text-slate-400'}`}>
                    {d.machine_no ? `POS# ${d.machine_no}` : 'ยังไม่มีเลขเครื่อง'}
                  </span>
                </button>
              </li>
            ))}
          </ul>
        )}
      </section>

      <section className="mt-8 px-4">
        <h2 className="group-label px-0">บัญชีของฉัน</h2>
        <button
          className="btn-ghost mt-2 w-full"
          onClick={async () => {
            await signOut();
            location.replace('/login');
          }}
        >
          ออกจากระบบ
        </button>
      </section>

      {editing && (
        <StaffSheet
          person={editing === 'new' ? null : editing}
          branches={branches.filter((b) => b.is_active)}
          onClose={() => setEditing(null)}
          onSaved={(msg) => {
            setEditing(null);
            toast.show(msg);
            refresh();
          }}
          onError={(msg) => toast.show(msg, 'error')}
        />
      )}
      {editingShop && (
        <ShopSheet
          name={shop.name}
          receipt={shop.receipt}
          onClose={() => setEditingShop(false)}
          onSaved={async () => {
            setEditingShop(false);
            toast.show('บันทึกข้อมูลร้านแล้ว');
            await reloadShop();
          }}
          onError={(msg) => toast.show(msg, 'error')}
        />
      )}
      {editingTax && (
        <TaxSheet
          name={shop.name}
          receipt={shop.receipt}
          onClose={() => setEditingTax(false)}
          onSaved={async () => {
            setEditingTax(false);
            toast.show('บันทึกการตั้งค่า VAT แล้ว');
            await reloadShop();
          }}
          onError={(msg) => toast.show(msg, 'error')}
        />
      )}
      {editingDevice && (
        <DeviceSheet
          device={editingDevice}
          onClose={() => setEditingDevice(null)}
          onSaved={async () => {
            setEditingDevice(null);
            toast.show('บันทึกเครื่องแล้ว');
            await refresh();
            await reloadShop();
          }}
          onError={(msg) => toast.show(msg, 'error')}
        />
      )}
      {toast.node}
    </main>
  );
}

/** Shop name and the lines printed on every receipt. Phones pick them up at their next sign-in or refresh. */
function ShopSheet({
  name,
  receipt,
  onClose,
  onSaved,
  onError,
}: {
  name: string;
  receipt?: ReceiptSettings;
  onClose: () => void;
  onSaved: () => void;
  onError: (msg: string) => void;
}) {
  const [f, setF] = useState({
    name,
    receipt_name: receipt && receipt.name !== name ? receipt.name : '',
    receipt_address: receipt?.address ?? '',
    receipt_phone: receipt?.phone ?? '',
    receipt_footer: receipt?.footer ?? '',
  });
  const [busy, setBusy] = useState(false);
  const field = (key: keyof typeof f, label: string, max: number, hint = '') => (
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
  const save = async () => {
    if (!f.name.trim()) return onError('กรุณาใส่ชื่อร้าน');
    setBusy(true);
    try {
      const clean = (v: string) => v.trim() || null;
      await saveStoreSettings({
        name: f.name.trim(),
        receipt_name: clean(f.receipt_name),
        receipt_address: clean(f.receipt_address),
        receipt_phone: clean(f.receipt_phone),
        receipt_footer: clean(f.receipt_footer),
      });
      onSaved();
    } catch (e) {
      onError(errorText(e));
      setBusy(false);
    }
  };
  return (
    <Sheet
      title="ร้านและใบเสร็จ"
      onClose={onClose}
      footer={
        <button className="btn-primary w-full" disabled={busy} onClick={save}>
          {busy ? 'กำลังบันทึก…' : 'บันทึก'}
        </button>
      }
    >
      <div className="space-y-3">
        {field('name', 'ชื่อร้าน', 80)}
        {field('receipt_name', 'ชื่อบนใบเสร็จ', 80, 'ไม่ใส่ = ใช้ชื่อร้าน')}
        {field('receipt_address', 'ที่อยู่', 200)}
        {field('receipt_phone', 'เบอร์โทร', 40)}
        {field('receipt_footer', 'ข้อความท้ายใบเสร็จ', 200, 'เช่น ขอบคุณที่อุดหนุน')}
        <p className="text-xs text-slate-500">มือถือจะใช้ข้อความใหม่หลังเปิดแอพครั้งถัดไป</p>
      </div>
    </Sheet>
  );
}

const branchLabel = (b?: string | null) => (!b || b === '00000' ? 'สำนักงานใหญ่' : `สาขาที่ ${b}`);

/** The shop's VAT details. The receipt lines are sent as they are, so they stay. */
function TaxSheet({
  name,
  receipt,
  onClose,
  onSaved,
  onError,
}: {
  name: string;
  receipt?: ReceiptSettings;
  onClose: () => void;
  onSaved: () => void;
  onError: (msg: string) => void;
}) {
  const [f, setF] = useState({
    vat_registered: receipt?.vat_registered ?? false,
    tax_id: receipt?.tax_id ?? '',
    branch_no: receipt?.branch_no && receipt.branch_no !== '00000' ? receipt.branch_no : '',
    vat_rate: String(receipt?.vat_rate ?? 7),
    tax_invoice: receipt?.tax_invoice ?? false,
  });
  const [busy, setBusy] = useState(false);
  const save = async () => {
    const rate = Number(f.vat_rate);
    if (!f.vat_rate.trim() || !Number.isFinite(rate) || rate <= 0 || rate > 30) return onError('อัตรา VAT ไม่ถูกต้อง');
    setBusy(true);
    try {
      await saveStoreSettings({
        name,
        receipt_name: receipt && receipt.name !== name ? receipt.name : null,
        receipt_address: receipt?.address ?? null,
        receipt_phone: receipt?.phone ?? null,
        receipt_footer: receipt?.footer ?? null,
        vat_registered: f.vat_registered,
        tax_id: f.tax_id.trim() || null,
        branch_no: f.branch_no.trim() || null,
        vat_rate: rate,
        tax_invoice: f.vat_registered && f.tax_invoice,
      });
      onSaved();
    } catch (e) {
      onError(errorText(e));
      setBusy(false);
    }
  };
  const check = (key: 'vat_registered' | 'tax_invoice', label: string, hint: string, disabled = false) => (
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
  return (
    <Sheet
      title="ภาษีมูลค่าเพิ่ม (VAT)"
      onClose={onClose}
      footer={
        <button className="btn-primary w-full" disabled={busy} onClick={save}>
          {busy ? 'กำลังบันทึก…' : 'บันทึก'}
        </button>
      }
    >
      <div className="space-y-3">
        {check('vat_registered', 'ร้านจด VAT', 'ราคาขายบนชั้นรวม VAT แล้ว ระบบจะแยกภาษีให้ทุกบิล')}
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
            เลขสาขา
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
          'เปิดเมื่อกรมสรรพากรอนุมัติเครื่อง POS แล้วเท่านั้น และใส่เลขเครื่องให้แต่ละเครื่องด้านล่าง ' +
            'ถ้ายังไม่เปิด บิลจะพิมพ์เป็นใบเสร็จรับเงิน',
          !f.vat_registered
        )}
        <p className="text-xs text-slate-500">มือถือจะใช้ค่าใหม่หลังเปิดแอพครั้งถัดไป</p>
      </div>
    </Sheet>
  );
}

/** A selling device: a name to tell it apart and its Revenue Department machine number. */
function DeviceSheet({
  device,
  onClose,
  onSaved,
  onError,
}: {
  device: PosDevice;
  onClose: () => void;
  onSaved: () => void;
  onError: (msg: string) => void;
}) {
  const [name, setName] = useState(device.name ?? '');
  const [machine, setMachine] = useState(device.machine_no ?? '');
  const [busy, setBusy] = useState(false);
  const save = async () => {
    setBusy(true);
    try {
      await saveDevice(device.tag, name.trim() || null, machine.trim() || null);
      onSaved();
    } catch (e) {
      onError(errorText(e));
      setBusy(false);
    }
  };
  return (
    <Sheet
      title={`เครื่อง ${device.tag}`}
      onClose={onClose}
      footer={
        <button className="btn-primary w-full" disabled={busy} onClick={save}>
          {busy ? 'กำลังบันทึก…' : 'บันทึก'}
        </button>
      }
    >
      <div className="space-y-3">
        <label className="block text-sm text-slate-600">
          ชื่อเครื่อง
          <input
            className="field mt-1"
            value={name}
            maxLength={40}
            placeholder="เช่น แท็บเล็ตหน้าร้าน"
            onChange={(e) => setName(e.target.value)}
          />
        </label>
        <label className="block text-sm text-slate-600">
          เลขทะเบียนเครื่อง POS (จากกรมสรรพากร)
          <input
            className="field mt-1"
            value={machine}
            maxLength={30}
            placeholder="ว่างไว้ถ้ายังไม่ได้รับ"
            onChange={(e) => setMachine(e.target.value)}
          />
        </label>
        <p className="text-xs text-slate-500">บิลที่เครื่องนี้ขายขึ้นต้นด้วย {device.tag}-</p>
      </div>
    </Sheet>
  );
}

function StaffSheet({
  person,
  branches,
  onClose,
  onSaved,
  onError,
}: {
  person: StaffMember | null;
  branches: Branch[];
  onClose: () => void;
  onSaved: (msg: string) => void;
  onError: (msg: string) => void;
}) {
  const [name, setName] = useState(person?.display_name ?? '');
  const [username, setUsername] = useState(person?.username ?? '');
  const [pin, setPin] = useState('');
  const [perms, setPerms] = useState<StaffPerms>(person ? pick(person) : DEFAULT_PERMS);
  const main = branches.find((b) => b.is_main);
  // a person at a branch that was closed since shows (and saves) the main branch
  const [branch, setBranch] = useState<number | undefined>(
    branches.some((b) => b.branch_id === person?.branch_id) ? person?.branch_id : main?.branch_id
  );
  const atMain = branches.length < 2 || branch === undefined || branch === main?.branch_id;
  const [busy, setBusy] = useState(false);

  async function run(job: () => Promise<string>) {
    setBusy(true);
    try {
      onSaved(await job());
    } catch (e) {
      onError(errorText(e));
      setBusy(false);
    }
  }

  const save = () =>
    run(async () => {
      if (!name.trim()) throw new Error('กรุณาใส่ชื่อ');
      if (!person) {
        if (!USERNAME.test(username)) throw new Error('ชื่อผู้ใช้: a-z 0-9 _ 3 ถึง 30 ตัว');
        if (!PIN.test(pin)) throw new Error('PIN ต้องเป็นตัวเลข 6 ถึง 12 หลัก');
        if (atMain || branch === undefined) {
          await createStaff({ username, display_name: name.trim(), pin, perms });
        } else {
          // Another branch: the account is made there with no extra rights,
          // then given its rights. Should the second step fail, the person can
          // only sell, never more.
          const off = Object.fromEntries(Object.keys(perms).map((k) => [k, false])) as unknown as StaffPerms;
          const made = await createStaff({ username, display_name: name.trim(), pin, perms: off, branch_id: branch });
          await updateStaff(made.user_id, { perms: { ...perms, branch_id: branch } });
        }
        return `เพิ่ม ${name.trim()} แล้ว`;
      }
      await updateStaff(person.user_id, {
        display_name: name.trim(),
        perms: branch !== undefined && branch !== person.branch_id ? { ...perms, branch_id: branch } : perms,
      });
      if (pin) {
        if (!PIN.test(pin)) throw new Error('PIN ต้องเป็นตัวเลข 6 ถึง 12 หลัก');
        await setStaffPin(person.user_id, pin);
      }
      return 'บันทึกแล้ว';
    });

  const toggleActive = () =>
    run(async () => {
      await setStaffActive(person!.user_id, !person!.is_active);
      return person!.is_active ? `ปิดบัญชี ${person!.display_name} แล้ว` : `เปิดบัญชี ${person!.display_name} แล้ว`;
    });

  return (
    <Sheet
      title={person ? person.display_name : 'เพิ่มพนักงาน'}
      onClose={onClose}
      footer={
        <button className="btn-primary w-full" disabled={busy} onClick={save}>
          {busy ? 'กำลังบันทึก…' : 'บันทึก'}
        </button>
      }
    >
      <div className="space-y-4 px-5 pb-4">
        <label className="block">
          <span className="text-sm font-medium">ชื่อที่แสดง</span>
          <input className="field mt-1" value={name} maxLength={60} onChange={(e) => setName(e.target.value)} />
        </label>
        <label className="block">
          <span className="text-sm font-medium">ชื่อผู้ใช้ (ใช้เข้าแอพ)</span>
          <input
            className="field mt-1 disabled:bg-slate-50 disabled:text-slate-500"
            value={username}
            disabled={!!person}
            autoCapitalize="none"
            spellCheck={false}
            maxLength={30}
            onChange={(e) => setUsername(e.target.value.toLowerCase().replace(/[^a-z0-9_]/g, ''))}
          />
        </label>
        <label className="block">
          <span className="text-sm font-medium">{person ? 'ตั้ง PIN ใหม่ (เว้นว่างถ้าไม่เปลี่ยน)' : 'PIN ตัวเลข 6 หลักขึ้นไป'}</span>
          <input
            className="field mt-1"
            inputMode="numeric"
            autoComplete="new-password"
            value={pin}
            maxLength={12}
            onChange={(e) => setPin(e.target.value.replace(/\D/g, ''))}
          />
        </label>

        {branches.length > 1 && (
          <label className="block">
            <span className="text-sm font-medium">สาขา</span>
            <select className="field mt-1" value={branch} onChange={(e) => setBranch(Number(e.target.value))}>
              {branches.map((b) => (
                <option key={b.branch_id} value={b.branch_id}>
                  {b.name}
                  {b.is_main ? ' (หลัก)' : ''}
                </option>
              ))}
            </select>
            {!atMain && (
              <span className="mt-1 block text-xs text-slate-500">
                พนักงานสาขาย่อยขายของและดูสต็อกได้เฉพาะสาขาตัวเอง รับเข้า ปรับสต็อก และแก้สินค้าไม่ได้
                แม้จะเปิดสิทธิ์ไว้ด้านล่าง
              </span>
            )}
          </label>
        )}

        <div>
          <div className="text-sm font-medium">สิทธิ์ในแอพ</div>
          <p className="text-xs text-slate-500">ทุกคนขายของและดูสต็อกได้</p>
          <ul className="rows mt-2 divide-y divide-line">
            {PERM_LABELS.map((x) => (
              <li key={x.key}>
                <label className="flex items-center justify-between gap-3 py-2.5">
                  <span>
                    <span className="block">{x.label}</span>
                    {x.hint && <span className="block text-xs text-slate-500">{x.hint}</span>}
                  </span>
                  <input
                    type="checkbox"
                    className="h-5 w-5 accent-brand"
                    checked={perms[x.key]}
                    onChange={(e) => setPerms({ ...perms, [x.key]: e.target.checked })}
                  />
                </label>
              </li>
            ))}
          </ul>
        </div>

        {person && (
          <button
            className={`w-full py-2 text-sm font-semibold ${person.is_active ? 'text-red-700' : 'text-brand'}`}
            disabled={busy}
            onClick={toggleActive}
          >
            {person.is_active ? 'ปิดบัญชีนี้ (เข้าแอพไม่ได้ทันที)' : 'เปิดบัญชีนี้อีกครั้ง'}
          </button>
        )}
      </div>
    </Sheet>
  );
}

function pick(p: StaffMember): StaffPerms {
  return {
    can_void: p.can_void,
    can_receive: p.can_receive,
    can_adjust: p.can_adjust,
    can_edit_products: p.can_edit_products,
    can_view_history: p.can_view_history,
    can_view_reports: p.can_view_reports,
  };
}
