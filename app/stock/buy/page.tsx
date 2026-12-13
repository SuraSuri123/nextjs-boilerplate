'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import BatchReceive from '@/components/BatchReceive';
import StockTabs from '@/components/StockTabs';
import { useWarehouse } from '@/components/useWarehouse';
import { useToast } from '@/components/Toast';
import { cachedProducts, listProducts } from '@/lib/api';
import { UNIT_LABELS, baht, errorText, isLow, isOut, qty } from '@/lib/format';
import type { Product } from '@/types/database';

/** How much to buy: enough to reach twice the warning level. */
const suggest = (p: Product) => {
  const n = Math.max(p.low_stock_at * 2 - p.stock_quantity, 1);
  return p.unit === 'kg' ? Math.round(n * 10) / 10 : Math.ceil(n);
};

export default function BuyPage() {
  const wh = useWarehouse();
  const [products, setProducts] = useState<Product[]>([]);
  const [loading, setLoading] = useState(true);
  const [amounts, setAmounts] = useState<Record<number, string>>({});
  const [skip, setSkip] = useState<Set<number>>(new Set());
  const [receiving, setReceiving] = useState(false);
  const toast = useToast();
  const showToast = toast.show;

  const refresh = useCallback(async () => {
    try {
      setProducts(await listProducts());
    } catch (e) {
      showToast(`โหลดสินค้าไม่สำเร็จ: ${errorText(e)}`, 'error');
    } finally {
      setLoading(false);
    }
  }, [showToast]);

  useEffect(() => {
    const cached = cachedProducts();
    if (cached) {
      setProducts(cached);
      setLoading(false);
    }
    refresh();
  }, [refresh]);

  const list = useMemo(
    () =>
      products
        .filter((p) => isOut(p) || isLow(p))
        .sort((a, b) => a.category.localeCompare(b.category, 'th') || a.stock_quantity - b.stock_quantity),
    [products]
  );

  const amountOf = (p: Product) => {
    const v = amounts[p.product_id];
    return v === undefined ? suggest(p) : parseFloat(v) || 0;
  };
  const chosen = list.filter((p) => !skip.has(p.product_id) && amountOf(p) > 0);
  const cost = chosen.reduce((s, p) => s + amountOf(p) * p.cost_price, 0);

  const share = async () => {
    const text = [
      'รายการต้องซื้อ',
      ...chosen.map((p) => `- ${p.name} ${qty(amountOf(p))} ${UNIT_LABELS[p.unit]}`),
      `ทุนโดยประมาณ ${baht(cost)}`,
    ].join('\n');
    try {
      if (navigator.share) await navigator.share({ text });
      else {
        await navigator.clipboard.writeText(text);
        toast.show('คัดลอกรายการแล้ว');
      }
    } catch {
      // the person closed the share sheet
    }
  };

  return (
    <>
      <header className="sticky top-0 z-20 border-b border-line bg-white/95 backdrop-blur">
        <StockTabs badge={list.length} />
      </header>
      <main className="px-4 pb-40">
        <p className="py-3 text-sm text-slate-500">
          สินค้าที่หมดหรือเหลือถึงจุดเตือน แนะนำให้ซื้อพอถึง 2 เท่าของจุดเตือน แก้จำนวนได้
        </p>
        {loading ? (
          <div className="h-64 animate-pulse bg-slate-50" />
        ) : list.length === 0 ? (
          <p className="py-12 text-center text-slate-500">สต็อกพอทุกรายการ ยังไม่ต้องซื้อเพิ่ม</p>
        ) : (
          <ul className="rows -mx-4 divide-y divide-line">
            {list.map((p, i) => {
              const off = skip.has(p.product_id);
              return (
                <li key={p.product_id}>
                  {(i === 0 || list[i - 1].category !== p.category) && (
                    <p className="group-label">{p.category}</p>
                  )}
                  <div className={`flex items-center gap-3 px-4 py-2.5 ${off ? 'opacity-40' : ''}`}>
                    <button
                      onClick={() =>
                        setSkip((s) => {
                          const n = new Set(s);
                          if (n.has(p.product_id)) n.delete(p.product_id);
                          else n.add(p.product_id);
                          return n;
                        })
                      }
                      aria-label={off ? `เลือก ${p.name}` : `ไม่ซื้อ ${p.name}`}
                      className={`icon-btn -ml-2 ${off ? 'text-slate-300' : 'text-brand'}`}
                    >
                      <span aria-hidden className="text-2xl leading-none">{off ? '○' : '✓'}</span>
                    </button>
                    <div className="min-w-0 flex-1">
                      <p className={`truncate font-medium ${off ? 'line-through' : ''}`}>{p.name}</p>
                      <p className={`text-sm ${isOut(p) ? 'text-red-600' : 'text-amber-600'}`}>
                        {isOut(p) ? 'หมดแล้ว' : `เหลือ ${qty(p.stock_quantity)}`} · เตือนที่ {qty(p.low_stock_at)}
                      </p>
                    </div>
                    <input
                      inputMode="decimal"
                      type="number"
                      min="0"
                      disabled={off}
                      value={amounts[p.product_id] ?? String(suggest(p))}
                      onChange={(e) => setAmounts((a) => ({ ...a, [p.product_id]: e.target.value }))}
                      className="field w-20 py-1.5 text-right"
                      aria-label={`จำนวนที่จะซื้อ ${p.name}`}
                    />
                    <span className="w-8 text-sm text-slate-500">{UNIT_LABELS[p.unit]}</span>
                  </div>
                </li>
              );
            })}
          </ul>
        )}
      </main>

      {list.length > 0 && (
        <div className="fixed inset-x-0 bottom-[calc(4rem+env(safe-area-inset-bottom))] z-20 border-t border-line bg-white md:bottom-0 md:left-52">
          <div className="mx-auto max-w-xl space-y-2 px-4 py-3 md:max-w-3xl">
            <p className="text-sm text-slate-600">
              {chosen.length} รายการ · ทุนโดยประมาณ <span className="font-semibold text-ink">{baht(cost)}</span>
            </p>
            <div className="grid grid-cols-2 gap-2">
              <button disabled={chosen.length === 0} onClick={share} className="btn-ghost">
                ส่ง/คัดลอก
              </button>
              <button
                disabled={chosen.length === 0 || !wh.ready || (!!wh.to && !wh.source)}
                onClick={() => setReceiving(true)}
                className="btn-primary"
              >
                {wh.to ? `เติมจาก${wh.mainName}` : 'ซื้อมาแล้ว'}
              </button>
            </div>
          </div>
        </div>
      )}

      {receiving && (
        <BatchReceive
          products={products}
          transferTo={wh.to ?? undefined}
          source={wh.source ?? undefined}
          initial={chosen.map((p) => ({ product_id: p.product_id, quantity: amountOf(p) }))}
          onClose={() => setReceiving(false)}
          onDone={(m) => {
            setReceiving(false);
            setAmounts({});
            setSkip(new Set());
            toast.show(m);
            refresh();
          }}
          onError={(m) => toast.show(m, 'error')}
        />
      )}
      {toast.node}
    </>
  );
}
