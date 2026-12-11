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

set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
select shift_open('{"client_id":"aaaaaaaa-0000-4000-8000-0000000000d1","opening_cash":500,"device_tag":"DEMO"}') is not null;
select checkout_sale(bill) is not null from demo_bills order by n;
reset role;
