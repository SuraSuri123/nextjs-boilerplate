-- Refunds (v9): some or all of a bill, money and stock back, reports and
-- the cash drawer follow; who may refund. Products: barcode, track stock, tile.
:as_owner
:as_db
update stores set vat_registered = false where store_id = 1;
:as_owner
select save_product(null, 'ถุงน้ำแข็ง', 'ทั่วไป', 'item', 10, 4, 0, 'ICE1', 0, null,
  '{"barcode":"8850000000017","track_stock":false,"mode":"color","color":"teal","shape":"circle"}') as ice \gset
:as_db
update branch_stock set stock_quantity = 100 where product_id = :water and branch_id = :main;
update branch_stock set stock_quantity = 50 where product_id = :rice and branch_id = :main;
select tests.eq((select barcode || '/' || track_stock || '/' || tile_mode || '/' || tile_color || '/' || tile_shape
                 from products where product_id = :ice), '8850000000017/false/color/teal/circle',
  'new product keeps barcode, track stock and tile');

-- product edits: keys left out keep what was there; "" clears
:as_owner
select save_product(:ice, 'ถุงน้ำแข็ง', 'ทั่วไป', 'item', 10, 4, 0, 'ICE1', 0, null, '{"shape":"hexagon"}') is not null;
:as_db
select tests.eq((select barcode || '/' || tile_color || '/' || tile_shape from products where product_id = :ice),
  '8850000000017/teal/hexagon', 'editing one tile key keeps the others');
:as_owner
select tests.throws(format($q$select save_product(null, 'น้ำแข็ง 2', 'ทั่วไป', 'item', 10, 4, 0, null, 0, null, '{"barcode":"8850000000017"}')$q$),
  '%บาร์โค้ด 8850000000017 ใช้กับสินค้าอื่นแล้ว%', 'a barcode belongs to one product');
select tests.throws($q$select save_product(null, 'x', 'ทั่วไป', 'item', 1, 0, 0, null, 0, null, '{"barcode":"12 34"}')$q$,
  '%บาร์โค้ดต้องเป็น%', 'odd barcode refused');
select tests.throws($q$select save_product(null, 'x', 'ทั่วไป', 'item', 1, 0, 0, null, 0, null, '{"color":"black"}')$q$,
  '%สีไม่ถูกต้อง%', 'unknown colour refused');
select tests.eq((select l.barcode from list_products() l where l.product_id = :ice), '8850000000017',
  'product list carries the barcode');
:as_staff
select tests.throws(format($q$select save_product(%s, 'x', 'ทั่วไป', 'item', 1, 0, 0, null, 0, null, '{"barcode":""}')$q$, :ice),
  '%บัญชีนี้ไม่มีสิทธิ์%', 'staff cannot edit products by default');

-- a product without stock tracking sells without touching stock
select checkout_sale(format('{"items":[{"product_id":%s,"quantity":3}],"pay":"cash","receipt_no":"R9-000001"}', :ice)::jsonb) is not null;
:as_db
select tests.eq((select stock_quantity from branch_stock where branch_id = :main and product_id = :ice), 0.000, 'untracked product stock stays');
select tests.eq((select count(*)::int from stock_movements where product_id = :ice), 0, 'untracked product leaves no movement');

-- a bill: 4 water (40) + 2 kg rice (84) = 124, discount 24 -> paid 100
:as_staff
select checkout_sale(format('{"items":[{"product_id":%s,"quantity":4},{"product_id":%s,"quantity":2}],"pay":"cash","discount":24,"receipt_no":"R9-000002","shift_id":null}', :water, :rice)::jsonb)->>'sale_id' as rsale \gset
:as_db
select sale_item_id as rwater from sale_items where sale_id = :rsale and product_id = :water \gset
select sale_item_id as rrice from sale_items where sale_id = :rsale and product_id = :rice \gset

-- staff without the right cannot refund
:as_staff
select tests.throws(format($q$select refund_sale('{"sale_id":%s}')$q$, :rsale), '%บัญชีนี้ไม่มีสิทธิ์%',
  'staff cannot refund by default');
:as_owner
select sum(revenue) as rev_before from income_summary(current_date - 1, current_date + 1, 'day') \gset
select tests.throws(format($q$select refund_sale('{"sale_id":%s,"items":[{"sale_item_id":%s,"quantity":5}]}')$q$, :rsale, :rwater),
  '%คืนได้อีกไม่เกิน%', 'cannot refund more than was sold');
select tests.throws(format($q$select refund_sale('{"sale_id":%s,"items":[{"sale_item_id":%s,"quantity":1.5}]}')$q$, :rsale, :rwater),
  '%จำนวนเต็ม%', 'items refund in whole numbers');
select tests.throws(format($q$select refund_sale('{"sale_id":%s,"items":[{"sale_item_id":%s,"quantity":1}]}')$q$, :rsale, :ice),
  '%ไม่พบรายการในบิลนี้%', 'a line from another bill is refused');

-- refund 1 water: 10 x 100/124 = 8.06
select tests.eq((refund_sale(format('{"sale_id":%s,"items":[{"sale_item_id":%s,"quantity":1}],"reason":"ขวดรั่ว","client_id":"99999999-9999-4999-8999-999999999991"}', :rsale, :rwater)::jsonb)->>'refunded_amount')::numeric,
  8.06, 'one water back = its share after the discount');
select tests.eq((refund_sale(format('{"sale_id":%s,"items":[{"sale_item_id":%s,"quantity":1}],"client_id":"99999999-9999-4999-8999-999999999991"}', :rsale, :rwater)::jsonb)->>'duplicate'),
  'true', 'same refund sent twice counts once');
:as_db
select tests.eq((select stock_quantity from branch_stock where branch_id = :main and product_id = :water), 97.000, 'refunded water back in stock');
select tests.eq((select count(*)::int from refunds where sale_id = :rsale), 1, 'one refund row');
:as_owner
select tests.eq((select sum(revenue) from income_summary(current_date - 1, current_date + 1, 'day')), :rev_before - 8.06,
  'refund leaves the income summary on its day');
select tests.eq((select sum(refunds) from income_summary(current_date - 1, current_date + 1, 'day')), 8.06,
  'income summary shows refunds');
select tests.lives($q$select * from income_summary(current_date, current_date, 'hour')$q$, 'hourly summary works');
select tests.throws(format('select void_sale(%s)', :rsale), '%คืนเงินไปบางส่วนแล้ว%', 'no void after a part refund');

-- the rest of the bill: total refunds add up exactly to what was paid
select tests.eq((refund_sale(format('{"sale_id":%s,"pay":"transfer"}', :rsale)::jsonb)->>'refunded_amount')::numeric,
  100.00, 'refunding the rest returns exactly the bill');
select tests.throws(format($q$select refund_sale('{"sale_id":%s}')$q$, :rsale), '%ไม่มีรายการที่จะคืน%',
  'nothing left to refund');
:as_db
select tests.eq((select stock_quantity from branch_stock where branch_id = :main and product_id = :rice), 50.000, 'rice all back');
select tests.eq((select sum(ri.amount) from refund_items ri join refunds r using (refund_id) where r.sale_id = :rsale), 100.00,
  'refund lines add up to the refunds');
select tests.eq((select sum(transfer_amount) from refunds where sale_id = :rsale), 91.94, 'second refund paid by transfer');
:as_owner
select tests.eq((select sum(quantity) from product_sales(current_date - 1, current_date + 1) where product_id = :rice), 0.000,
  'refunded rice leaves the product sales');
select tests.eq(jsonb_array_length((select x->'refunds' from jsonb_array_elements(sales_of_day((now() at time zone 'Asia/Bangkok')::date)) x
                                    where (x->>'sale_id')::bigint = :rsale)), 2, 'day list shows both refunds');

-- untracked product refunded: no stock change
select checkout_sale(format('{"items":[{"product_id":%s,"quantity":2}],"pay":"cash","receipt_no":"R9-000003"}', :ice)::jsonb)->>'sale_id' as icesale \gset
select refund_sale(format('{"sale_id":%s}', :icesale)::jsonb) is not null;
:as_db
select tests.eq((select stock_quantity from branch_stock where branch_id = :main and product_id = :ice), 0.000, 'untracked refund leaves stock');

-- cash refunds come out of the shift's drawer
:as_staff
select shift_open('{"client_id":"99999999-9999-4999-8999-99999999999a","opening_cash":500}') is not null;
select checkout_sale(format('{"items":[{"product_id":%s,"quantity":2}],"pay":"cash","receipt_no":"R9-000004","shift_id":"99999999-9999-4999-8999-99999999999a"}', :water)::jsonb)->>'sale_id' as shsale \gset
:as_owner
select refund_sale(format('{"sale_id":%s,"shift_id":"99999999-9999-4999-8999-99999999999a"}', :shsale)::jsonb) is not null;
:as_db
select tests.eq((private.shift_json((select shift_id from shifts where client_id = '99999999-9999-4999-8999-99999999999a'))->>'expected_cash')::numeric,
  500.00, 'cash refund taken out of the drawer');

-- a cash refund without a shift id (the website) still comes out of the open drawer
:as_staff
select checkout_sale(format('{"items":[{"product_id":%s,"quantity":1}],"pay":"cash","receipt_no":"R9-000005","shift_id":"99999999-9999-4999-8999-99999999999a"}', :water)::jsonb)->>'sale_id' as shsale2 \gset
:as_owner
select refund_sale(format('{"sale_id":%s}', :shsale2)::jsonb) is not null;
:as_db
select tests.eq((private.shift_json((select shift_id from shifts where client_id = '99999999-9999-4999-8999-99999999999a'))->>'expected_cash')::numeric,
  500.00, 'refund from the website comes out of the only open drawer');

-- VAT: 3 x 10 at 7% has VAT 1.96; refunded one line at a time nothing is left over
:as_db
update stores set vat_registered = true, vat_rate = 7 where store_id = 1;
:as_staff
select checkout_sale(format('{"items":[{"product_id":%s,"quantity":3}],"pay":"cash","receipt_no":"R9-000006"}', :water)::jsonb)->>'sale_id' as vsale \gset
:as_db
select sale_item_id as vline from sale_items where sale_id = :vsale \gset
select tests.eq((select vat_amount from sales where sale_id = :vsale), 1.96, 'VAT bill: 1.96 VAT');
:as_owner
select (vat_report((now() at time zone 'Asia/Bangkok')::date)->'totals'->>'vat')::numeric as vat_with \gset
select refund_sale(format('{"sale_id":%s,"items":[{"sale_item_id":%s,"quantity":1}]}', :vsale, :vline)::jsonb) is not null;
select tests.throws(format($q$select issue_tax_invoice(%s, '{"buyer_name":"บริษัท ก","buyer_address":"กรุงเทพ"}')$q$, :vsale),
  '%คืนเงินไปแล้ว%', 'no full tax invoice after a refund');
select refund_sale(format('{"sale_id":%s,"items":[{"sale_item_id":%s,"quantity":1}]}', :vsale, :vline)::jsonb) is not null;
select refund_sale(format('{"sale_id":%s,"items":[{"sale_item_id":%s,"quantity":1}]}', :vsale, :vline)::jsonb) is not null;
:as_db
select tests.eq((select sum(vat_amount) from refunds where sale_id = :vsale), 1.96, 'refunds in parts give back exactly the VAT');
select tests.eq((select sum(vat_base) from refunds where sale_id = :vsale), 28.04, 'and exactly the base');
:as_owner
select tests.eq((vat_report((now() at time zone 'Asia/Bangkok')::date)->'totals'->>'vat')::numeric, :vat_with - 1.96,
  'refunded bill leaves the VAT report');
:as_db
update stores set vat_registered = false where store_id = 1;

-- another shop cannot refund our bill
:as_other
select tests.throws(format($q$select refund_sale('{"sale_id":%s}')$q$, :shsale), '%ไม่พบรายการขาย%', 'another shop cannot refund our bill');
:as_anon
select tests.throws($q$select refund_sale('{"sale_id":1}')$q$, '%permission denied%', 'anon cannot refund');
:as_db
