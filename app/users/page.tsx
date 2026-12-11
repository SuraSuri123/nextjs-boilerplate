'use client';

import { useCallback, useEffect, useState } from 'react';
import { useProfile } from '@/components/AuthGate';
import Sheet from '@/components/Sheet';
import { useToast } from '@/components/Toast';
import { createStaff, listStaff, setStaffActive, setStaffPin, signOut, updateStaff } from '@/lib/api';
import { dateTimeLabel, errorText } from '@/lib/format';
import type { StaffMember, StaffPerms } from '@/types/database';

const PERM_LABELS: { key: keyof StaffPerms; label: string; hint: string }[] = [
  { key: 'can_receive', label: 'รับของเข้า', hint: 'เพิ่มสต็อกเมื่อของมาส่ง' },
  { key: 'can_view_history', label: 'ดูประวัติสต็อกและรายการต้องซื้อ', hint: '' },
  { key: 'can_adjust', label: 'ปรับสต็อก', hint: 'นับสต็อก ของเสีย ใช้เอง สูญหาย คืนผู้ขาย' },
  { key: 'can_edit_products', label: 'แก้สินค้า ราคา และรูป', hint: 'เห็นราคาทุนด้วย' },
  { key: 'can_view_reports', label: 'ดูรายงานยอดขายและกำไร', hint: 'และรับแจ้งเตือนสรุปยอด' },
  { key: 'can_void', label: 'ยกเลิกบิลที่บันทึกแล้ว', hint: '' },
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
  const toast = useToast();

  const refresh = useCallback(async () => {
    try {
      setPeople(await listStaff());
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
          onClose={() => setEditing(null)}
          onSaved={(msg) => {
            setEditing(null);
            toast.show(msg);
            refresh();
          }}
          onError={(msg) => toast.show(msg, 'error')}
        />
      )}
      {toast.node}
    </main>
  );
}

function StaffSheet({
  person,
  onClose,
  onSaved,
  onError,
}: {
  person: StaffMember | null;
  onClose: () => void;
  onSaved: (msg: string) => void;
  onError: (msg: string) => void;
}) {
  const [name, setName] = useState(person?.display_name ?? '');
  const [username, setUsername] = useState(person?.username ?? '');
  const [pin, setPin] = useState('');
  const [perms, setPerms] = useState<StaffPerms>(person ? pick(person) : DEFAULT_PERMS);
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
        await createStaff({ username, display_name: name.trim(), pin, perms });
        return `เพิ่ม ${name.trim()} แล้ว`;
      }
      await updateStaff(person.user_id, { display_name: name.trim(), perms });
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
