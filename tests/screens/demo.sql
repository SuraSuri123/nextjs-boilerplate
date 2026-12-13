-- A day of selling for the screenshots: run after schema.sql and
-- supabase/tests/02_seed.sql.
create temp table demo_bills as
select n, jsonb_build_object(
  'items', jsonb_build_array(jsonb_build_object('product_id', p.product_id, 'quantity', q)),
  'pay', pay, 'shift_id', 'aaaaaaaa-0000-4000-8000-0000000000d1', 'receipt_no', 'DEMO-' || lpad(n::text, 6, '0'),
  'transfer', case when pay = 'mixed' then 5 else 0 end) as bill
from (values (1, 'น้ำดื่ม 600 มล.', 3, 'cash'), (2, 'โค้ก 325 มล.', 2, 'transfer'), (3, 'ข้าวหอมมะลิ', 1.5, 'mixed'),
             (4, 'น้ำดื่ม 600 มล.', 6, 'cash')) as s(n, name, q, pay)
join products p on p.name = s.name;
grant select on demo_bills to authenticated;

-- v8: the shop is VAT registered (still printing receipts); rice is VAT exempt.
update branches set vat_registered = true, tax_id = '0105555123450' where store_id = 1 and is_main;
update products set vat_exempt = true where name = 'ข้าวหอมมะลิ';

set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
select shift_open('{"client_id":"aaaaaaaa-0000-4000-8000-0000000000d1","opening_cash":500,"device_tag":"DEMO"}') is not null;
select checkout_sale(bill) is not null from demo_bills order by n;
reset role;

-- The owner makes a full tax invoice for one bill.
select sale_id as demo_sale from sales where receipt_no = 'DEMO-000002' \gset
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select issue_tax_invoice(:demo_sale, '{"buyer_name":"บริษัท ตัวอย่าง จำกัด","buyer_address":"99 ถ.พหลโยธิน แขวงสามเสนใน เขตพญาไท กรุงเทพฯ 10400","buyer_tax_id":"0105555123450"}') is not null;
reset role;

-- v9: product buttons in colours and shapes; a bill with one line given back.
update products set tile_color = 'blue', tile_shape = 'circle' where name = 'น้ำดื่ม 600 มล.';
update products set tile_color = 'red' where name = 'โค้ก 325 มล.';
update products set tile_color = 'amber', tile_shape = 'hexagon', barcode = '8850999320014' where name = 'กาแฟกระป๋อง';
update products set barcode = '8851952350017' where name = 'น้ำดื่ม 600 มล.';
select s.sale_id as demo_refund, i.sale_item_id as demo_refund_line
from sales s join sale_items i using (sale_id) where s.receipt_no = 'DEMO-000004' \gset
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select refund_sale(format('{"sale_id":%s,"items":[{"sale_item_id":%s,"quantity":2}],"reason":"ขวดบุบ"}', :demo_refund,
  :demo_refund_line)::jsonb) is not null;
reset role;

-- v11: earlier bills for the overview chart: one or two a day for the last
-- two weeks, and a few earlier today, sold now and then moved back in time.
create temp table demo_past as
select k, (now() - make_interval(hours => h)) as at, jsonb_build_object(
  'items', jsonb_build_array(jsonb_build_object('product_id', p.product_id, 'quantity', 1 + (k * 7) % 4)),
  'pay', 'cash', 'receipt_no', 'HIST-' || lpad(k::text, 6, '0')) as bill
from (select k, case when k <= 3 then k * 2 else (k - 3) * 24 + (k % 3) * 3 end as h
      from generate_series(1, 16) k) s
join products p on p.name = case when s.k % 2 = 0 then 'โค้ก 325 มล.' else 'น้ำดื่ม 600 มล.' end;
grant select on demo_past to authenticated;
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
select checkout_sale(bill) is not null from demo_past order by k;
reset role;
update sales s set sale_date = d.at from demo_past d where s.receipt_no = d.bill->>'receipt_no';

-- v10: a second branch with its own tax ID, a dearer bottle of water, some
-- stock sent there from the main branch, and two bills sold there.
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select save_branch('{"name":"สาขาตลาด","receipt_address":"12 ตลาดสดเทศบาล","vat_registered":true,"tax_id":"0105555123450","branch_no":"00001"}') as demo_branch \gset
select save_branch_prices(format('[{"product_id":%s,"branch_id":%s,"price":12}]',
  (select product_id from list_products(true) where name = 'น้ำดื่ม 600 มล.'), :demo_branch)::jsonb) = 1;
-- v11: sent from the main branch, whose stock goes down by the same amount
select transfer_stock(:demo_branch, jsonb_agg(jsonb_build_object('product_id', product_id, 'quantity', least(12, floor(stock_quantity / 2)))), 'รอบเช้า') is not null
from list_products(true) where name in ('น้ำดื่ม 600 มล.', 'โค้ก 325 มล.');
select checkout_sale(jsonb_build_object('branch_id', :demo_branch, 'pay', 'cash', 'receipt_no', 'MKT-00000' || n,
  'items', jsonb_build_array(jsonb_build_object('product_id', p.product_id, 'quantity', n + 1)))) is not null
from generate_series(1, 2) n cross join list_products(true) p where p.name = 'น้ำดื่ม 600 มล.';
reset role;
