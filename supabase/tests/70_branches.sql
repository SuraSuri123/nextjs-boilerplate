-- v10 branches: a second branch with its own prices, stock, bills and tax
-- details. Its staff sell and see only their branch; the main branch runs
-- products, prices and stock for every branch.
:as_owner
select tests.eq(my_profile()->>'branch_name', 'สาขาหลัก', 'everything so far belongs to the main branch');
select tests.eq((my_profile()->>'sees_all_branches')::boolean, true, 'the owner sees every branch');
select tests.throws($q$select save_branch('{"name":"สาขาหลัก"}')$q$, '%มีสาขาชื่อ%', 'two branches cannot share a name');
select save_branch('{"name":"สาขาตลาด","receipt_address":"5 ตลาดเช้า"}') as b2 \gset
select tests.eq(jsonb_array_length(branch_list()), 2, 'the owner sees both branches');
:as_db
select tests.eq((select count(*)::int from branch_stock where branch_id = :b2),
  (select count(*)::int from branch_stock where branch_id = :main), 'a new branch gets every product (price and switch)');
select tests.eq((select sum(stock_quantity) from branch_stock where branch_id = :b2), 0::numeric, 'a new branch starts with no stock');
select tests.eq((select price from branch_stock where branch_id = :b2 and product_id = :water), 10.00,
  'a new branch starts at the main branch''s prices');
:as_owner
-- v11: a branch lists only what it carries; before anything is sent that is
-- only the products whose stock is not counted
select tests.eq((select count(*)::int from list_products(true, :b2) where track_stock), 0,
  'a new branch lists no counted goods until the main branch sends some');
select tests.eq((select count(*)::int from list_products(true, :b2) where not track_stock),
  (select count(*)::int from list_products(true) where not track_stock), 'products not counted are listed at every branch');
select tests.throws(format($q$select save_branch('{"branch_id": %s, "is_active": false}')$q$, :main),
  '%ปิดสาขาหลักไม่ได้%', 'the main branch cannot be switched off');

-- Nok works at the new branch, with every switch on.
:as_db
insert into auth.users values ('00000000-0000-0000-0000-00000000000d', 'nok@staff.local', null) on conflict do nothing;
insert into staff (user_id, store_id, username, display_name, role)
values ('00000000-0000-0000-0000-00000000000d', 1, 'nok', 'นก', 'staff') on conflict do nothing;
\set as_nok 'reset role; set role authenticated; set request.jwt.claim.sub = ''00000000-0000-0000-0000-00000000000d''; set request.jwt.claims = ''{"sub":"00000000-0000-0000-0000-00000000000d","role":"authenticated"}''; set request.headers = ''{"x-forwarded-for":"203.0.113.11"}''; set request.method = ''POST'';'
select tests.eq((select branch_id from staff where username = 'nok'), :main::bigint, 'staff added without a branch start at the main branch');
:as_owner
select tests.throws($q$select staff_update('00000000-0000-0000-0000-00000000000d', null, '{"branch_id": 999999}')$q$,
  '%ไม่พบสาขา%', 'staff cannot be moved to an unknown branch');
select staff_update('00000000-0000-0000-0000-00000000000d', null,
  jsonb_build_object('branch_id', :b2, 'can_void', true, 'can_receive', true, 'can_adjust', true,
                     'can_edit_products', true, 'can_view_reports', true, 'can_view_history', true));
select tests.eq((select s->>'branch_name' from jsonb_array_elements(staff_list()) s where s->>'username' = 'nok'),
  'สาขาตลาด', 'the staff list shows each person''s branch');

:as_nok
select tests.eq(my_profile()->>'branch_name', 'สาขาตลาด', 'branch staff sign in to their own branch');
select tests.eq(my_profile()->'receipt'->>'address', '5 ตลาดเช้า', 'their receipts carry their branch''s address');
select tests.eq((my_profile()->>'can_receive')::boolean or (my_profile()->>'can_adjust')::boolean
                or (my_profile()->>'can_edit_products')::boolean, false,
  'branch staff never get goods-in, stock counts or product editing');
select tests.eq((my_profile()->>'sees_all_branches')::boolean, false, 'branch staff do not see other branches');
select tests.eq(jsonb_array_length(branch_list()), 1, 'branch staff see only their own branch');
select tests.throws(format('select count(*) from list_products(true, %s)', :main), '%ไม่มีสิทธิ์ดูข้อมูลสาขานี้%',
  'branch staff cannot see the main branch''s stock');
select tests.throws('select price_table()', '%บัญชีนี้ไม่มีสิทธิ์ทำรายการนี้%', 'branch staff cannot see the price table');
select tests.throws(format('select receive_stock(%s, 5)', :water), '%บัญชีนี้ไม่มีสิทธิ์ทำรายการนี้%',
  'branch staff cannot receive goods');
select tests.throws(format('select adjust_stock(%s, 5)', :water), '%บัญชีนี้ไม่มีสิทธิ์ทำรายการนี้%',
  'branch staff cannot count stock');
select tests.throws(format($q$select save_branch_prices('[{"product_id": %s, "price": 1}]')$q$, :water),
  '%บัญชีนี้ไม่มีสิทธิ์ทำรายการนี้%', 'branch staff cannot change prices');
select tests.throws(format('select list_moves(current_date, current_date, null, null, 300, %s)', :main),
  '%ไม่มีสิทธิ์ดูข้อมูลสาขานี้%', 'branch staff cannot see the main branch''s stock history');
select tests.throws(format('select * from income_summary(current_date, current_date, %L, 0)', 'day'),
  '%ไม่มีสิทธิ์ดูข้อมูลสาขานี้%', 'branch staff cannot see all branches together');
select tests.throws('select branch_summary(current_date, current_date)', '%บัญชีนี้ไม่มีสิทธิ์ทำรายการนี้%',
  'branch staff cannot compare branches');

-- The main branch sets the branch's own price and sends it goods.
:as_owner
select tests.eq(save_branch_prices(format('[{"product_id": %s, "branch_id": %s, "price": 12}]', :water, :b2)::jsonb), 1,
  'the owner sets a price for one branch');
select tests.eq((select price from list_products() where product_id = :water), 10.00, 'the main branch keeps its price');
:as_db
select stock_quantity as main_water from branch_stock where branch_id = :main and product_id = :water \gset
:as_staff
select tests.eq(receive_stock(:water, 10, null, 'ส่งไปสาขาตลาด', :b2), 10.000, 'main-branch staff receive goods for another branch');

:as_nok
select tests.eq((select price || '/' || stock_quantity from list_products() where product_id = :water), '12.00/10.000',
  'branch staff see their own price and stock');
select checkout_sale(jsonb_build_object('items', jsonb_build_array(jsonb_build_object('product_id', :water, 'quantity', 2)),
  'pay', 'cash', 'receipt_no', 'NK1-000001', 'client_id', 'b0000000-0000-0000-0000-000000000001')) as nok_sale \gset
select tests.eq((:'nok_sale'::jsonb->>'total_amount')::numeric, 24.00, 'a branch sells at its own price');
select tests.eq(:'nok_sale'::jsonb->>'branch_name', 'สาขาตลาด', 'the bill belongs to the branch');
select tests.eq((select stock_quantity from list_products() where product_id = :water), 8.000, 'the sale takes the branch''s stock');
select tests.eq((select string_agg(r->>'receipt_no', ',') from jsonb_array_elements(receipts_of_day((now() at time zone 'Asia/Bangkok')::date)) r),
  'NK1-000001', 'branch staff see only their branch''s receipts');
select tests.eq((select sum(revenue) from income_summary((now() at time zone 'Asia/Bangkok')::date, (now() at time zone 'Asia/Bangkok')::date)),
  24.00, 'the branch''s sales summary counts only the branch');
:as_db
select tests.eq(stock_quantity, :main_water, 'a sale at another branch leaves the main branch''s stock alone')
from branch_stock where branch_id = :main and product_id = :water;
select sale_id as main_sale from sales where branch_id = :main and status = 'completed' order by sale_id limit 1 \gset
select sale_id as nok_sale_id from sales where receipt_no = 'NK1-000001' \gset
select sale_item_id as nok_line from sale_items where sale_id = :nok_sale_id \gset

:as_nok
select tests.throws(format($q$select refund_sale('{"sale_id": %s}')$q$, :main_sale), '%ไม่พบรายการขาย%',
  'branch staff cannot refund another branch''s bill');
select tests.throws(format('select void_sale(%s)', :main_sale), '%ไม่พบรายการขาย%',
  'branch staff cannot cancel another branch''s bill');
select tests.lives(format($q$select refund_sale('{"sale_id": %s, "items": [{"sale_item_id": %s, "quantity": 1}]}')$q$,
  :nok_sale_id, :nok_line), 'branch staff refund their own bill');
select tests.eq((select stock_quantity from list_products() where product_id = :water), 9.000, 'a refund goes back to the branch''s stock');
select tests.eq((select change || '=' || balance from jsonb_array_elements(list_moves(current_date - 1, current_date + 1, :water)) m,
                 lateral (select (m->>'change')::numeric as change, (m->>'balance')::numeric as balance) x limit 1),
  '1.000=9.000', 'the branch''s stock history shows its own balance');
select shift_open(jsonb_build_object('client_id', 'b0000000-0000-0000-0000-0000000000a1', 'opening_cash', 500)) is not null;

-- Products switched off at a branch, and new products.
:as_owner
select save_branch_prices(format('[{"product_id": %s, "branch_id": %s, "is_sold": false}]', :coke, :b2)::jsonb) = 1;
:as_nok
select tests.eq((select count(*)::int from list_products() where product_id = :coke), 0,
  'a product switched off at a branch is not on its sell screen');
select tests.throws(format($q$select checkout_sale('{"items":[{"product_id":%s,"quantity":1}],"pay":"cash"}')$q$, :coke),
  '%ไม่พบสินค้า%', 'a product switched off at a branch cannot be sold there online');
select tests.ok(checkout_sale(format($q${"items":[{"product_id":%s,"quantity":1,"unit_price":17}],"pay":"cash","offline":true,"client_id":"b0000000-0000-0000-0000-000000000002"}$q$, :coke)::jsonb)->>'check_note'
  like '%ปิดขายที่สาขานี้%', 'an offline bill for a switched-off product is kept, with a note');
:as_owner
select save_product(null, 'ไข่ไก่ แผง', 'ของสด', 'pack', 110, 95, 2, null, 4, true) as eggs \gset
:as_db
select tests.eq((select count(*)::int from branch_stock where branch_id = :b2 and product_id = :eggs), 1,
  'a new product is at every branch');
select tests.eq((select price || '/' || stock_quantity from branch_stock where branch_id = :b2 and product_id = :eggs), '110.00/0.000',
  'a new product starts at another branch with its price and no stock');
:as_owner
select tests.eq((select count(*)::int from list_products(true, :b2) where product_id = :eggs), 0,
  'a new product is not listed at another branch until it is sent there');
select tests.eq((select stock_quantity from list_products() where product_id = :eggs), 4.000, 'its first stock goes to the main branch');

-- Tax details per branch: the branch is its own taxpayer.
select save_branch(jsonb_build_object('branch_id', :b2, 'vat_registered', true, 'tax_id', '3109900123453', 'vat_rate', 7)) = :b2;
:as_nok
select tests.eq(my_profile()->'receipt'->>'tax_id', '3109900123453', 'branch receipts carry the branch''s tax ID');
select checkout_sale(jsonb_build_object('items', jsonb_build_array(jsonb_build_object('product_id', :water, 'quantity', 1)),
  'pay', 'cash', 'receipt_no', 'NK1-000002')) as nok_vat \gset
select tests.eq((:'nok_vat'::jsonb->>'vat_amount')::numeric, 0.79, 'a branch bill is split for VAT with the branch''s rate');
:as_owner
select tests.ok(issue_tax_invoice((:'nok_vat'::jsonb->>'sale_id')::bigint, '{"buyer_name":"บริษัท ค","buyer_address":"ลำปาง"}')->>'invoice_no'
  like '%-00001', 'full tax invoices are numbered per branch');
select tests.eq((select s->'tax_invoice'->>'seller_tax_id' from jsonb_array_elements(sales_of_day((now() at time zone 'Asia/Bangkok')::date, :b2)) s
                 where (s->>'sale_id')::bigint = (:'nok_vat'::jsonb->>'sale_id')::bigint), '3109900123453',
  'the invoice shows the branch as the seller');
select tests.eq((vat_report(current_date, :b2)->'totals'->>'bills')::int, 1, 'each branch has its own VAT report');
select tests.eq(vat_report(current_date, :b2)->'branch'->>'tax_id', '3109900123453', 'the VAT report names the branch''s tax ID');
:as_nok
select tests.throws(format('select vat_report(current_date, %s)', :main), '%ไม่มีสิทธิ์ดูข้อมูลสาขานี้%',
  'branch staff cannot see the main branch''s VAT report');

-- The owner sees each branch and all together.
:as_owner
select tests.eq((select sum(revenue) from income_summary((now() at time zone 'Asia/Bangkok')::date, (now() at time zone 'Asia/Bangkok')::date, 'day', :b2)),
  12.00 + 17.00 + 12.00, 'the owner sees one branch''s sales (24 sold - 12 refunded + 17 offline + 12)');
select tests.eq((select sum(revenue) from income_summary(current_date - 60, current_date + 1, 'day', 0)),
                (select sum(revenue) from income_summary(current_date - 60, current_date + 1, 'day'))
                + (select sum(revenue) from income_summary(current_date - 60, current_date + 1, 'day', :b2)),
  'all branches together add up');
select tests.eq((select sum((b->>'revenue')::numeric) from jsonb_array_elements(branch_summary(current_date - 60, current_date + 1)) b),
                (select sum(revenue) from income_summary(current_date - 60, current_date + 1, 'day', 0)),
  'the branch comparison adds up to all branches together');
select tests.eq(jsonb_array_length(shifts_of_day((now() at time zone 'Asia/Bangkok')::date, :b2)), 1, 'the owner sees a branch''s shifts');
select tests.eq((select closing from stock_report(current_date - 1, current_date + 1, :b2) where product_id = :water), 8.000,
  'the stock report of a branch ends at its stock');
select tests.eq((select sum(quantity) from product_sales(current_date - 1, current_date + 1, :b2) where product_id = :water), 2.000,
  'product sales of a branch (3 sold, 1 refunded)');

-- Branch staff cannot ask for the main branch in any read.
:as_nok
select tests.throws(format('select sales_of_day(current_date, %s)', :main), '%ไม่มีสิทธิ์ดูข้อมูลสาขานี้%',
  'branch staff cannot see the main branch''s bills');
select tests.throws(format('select receipts_of_day(current_date, %s)', :main), '%ไม่มีสิทธิ์ดูข้อมูลสาขานี้%',
  'branch staff cannot see the main branch''s receipts');
select tests.throws(format('select shifts_of_day(current_date, %s)', :main), '%ไม่มีสิทธิ์ดูข้อมูลสาขานี้%',
  'branch staff cannot see the main branch''s shifts');
select tests.throws(format('select count(*) from stock_report(current_date, current_date, %s)', :main),
  '%ไม่มีสิทธิ์ดูข้อมูลสาขานี้%', 'branch staff cannot see the main branch''s stock report');
select tests.throws(format('select count(*) from stock_report(current_date, current_date, 0)'),
  '%ไม่มีสิทธิ์ดูข้อมูลสาขานี้%', 'branch staff cannot see the stock of all branches');
select tests.throws(format('select product_moves(%s, 50, %s)', :water, :main), '%ไม่มีสิทธิ์ดูข้อมูลสาขานี้%',
  'branch staff cannot see a product''s history at the main branch');
select tests.throws(format('select count(*) from product_sales(current_date, current_date, %s)', :main),
  '%ไม่มีสิทธิ์ดูข้อมูลสาขานี้%', 'branch staff cannot see the main branch''s product sales');

-- Main-branch staff with the reports switch compare branches too.
:as_db
select can_view_reports as staff_reports from staff where user_id = '00000000-0000-0000-0000-00000000000b' \gset
update staff set can_view_reports = true where user_id = '00000000-0000-0000-0000-00000000000b';
:as_staff
select tests.eq(jsonb_array_length(branch_summary(current_date - 1, current_date + 1)), 2,
  'main-branch staff with reports compare the branches');
:as_db
update staff set can_view_reports = :'staff_reports' where user_id = '00000000-0000-0000-0000-00000000000b';

-- Stock value of all branches together: cost weighted by what each holds.
:as_db
select round(sum(stock_quantity * cost_price) / sum(stock_quantity), 2) as water_cost
from branch_stock where product_id = :water and stock_quantity > 0 \gset
:as_owner
select tests.eq((select cost_price from stock_report(current_date - 1, current_date + 1, 0) where product_id = :water),
  :water_cost, 'the cost of all branches'' stock is weighted by quantity');

-- Cash given back comes out of the right drawer.
:as_nok
select (checkout_sale(jsonb_build_object('items', jsonb_build_array(jsonb_build_object('product_id', :water, 'quantity', 2)),
  'pay', 'cash', 'receipt_no', 'NK1-000003'))->>'sale_id')::bigint as nok_cash \gset
:as_db
select sale_item_id as nok_cash_line from sale_items where sale_id = :nok_cash \gset
:as_nok
select tests.lives(format($q$select refund_sale('{"sale_id": %s, "items": [{"sale_item_id": %s, "quantity": 1}]}')$q$,
  :nok_cash, :nok_cash_line), 'branch staff refund in cash');
:as_owner
select tests.lives(format($q$select refund_sale('{"sale_id": %s}')$q$, :nok_cash), 'the owner refunds a branch bill');
:as_db
select tests.eq((select h.client_id::text from refunds r join shifts h on h.shift_id = r.shift_id
                 where r.sale_id = :nok_cash order by r.refund_id limit 1),
  'b0000000-0000-0000-0000-0000000000a1', 'a cashier''s cash refund comes out of their own drawer');
select tests.eq((select count(*)::int from refunds r join shifts h on h.shift_id = r.shift_id
                 where r.sale_id = :nok_cash and r.created_by = '00000000-0000-0000-0000-00000000000a'
                   and h.branch_id <> :main), 0,
  'the owner''s refund of a branch bill never comes out of that branch''s drawer');

-- Two branches of one taxpayer need different branch numbers.
:as_owner
select tests.throws($q$select save_branch('{"name":"สาขาสาม","vat_registered":true,"tax_id":"3109900123453"}')$q$,
  '%ใช้เลขสาขา 00000 ที่สาขาอื่นแล้ว%', 'a second branch of the same taxpayer needs its own branch number');

-- Nobody moves branch with a shift open.
select tests.throws(format($q$select staff_update('00000000-0000-0000-0000-00000000000d', null, '{"branch_id": %s}')$q$, :main),
  '%ยังเปิดกะอยู่%', 'staff with an open shift cannot be moved to another branch');

-- Another shop cannot reach our branch.
:as_other
select tests.throws(format('select count(*) from list_products(true, %s)', :b2), '%ไม่มีสิทธิ์ดูข้อมูลสาขานี้%',
  'another shop cannot see our branch');
select tests.throws(format('select receive_stock(%s, 1, null, null, %s)', :water, :b2), '%ไม่มีสิทธิ์ดูข้อมูลสาขานี้%',
  'another shop cannot put stock into our branch');

-- A branch switched off: its staff are locked out.
:as_owner
select save_branch(jsonb_build_object('branch_id', :b2, 'is_active', false)) = :b2;
:as_nok
select tests.eq(my_profile(), null, 'staff of a switched-off branch have no profile');
select tests.throws('select count(*) from list_products()', '%ไม่มีสิทธิ์ใช้งาน%', 'staff of a switched-off branch cannot sell');
:as_owner
select save_branch(jsonb_build_object('branch_id', :b2, 'is_active', true)) = :b2;

-- v11: the main branch is the store room. Sending goods to a branch takes
-- them out of the main branch's stock.
:as_db
select stock_quantity as tw_main from branch_stock where branch_id = :main and product_id = :water \gset
select stock_quantity as tw_b2 from branch_stock where branch_id = :b2 and product_id = :water \gset
select cost_price as tw_cost from branch_stock where branch_id = :main and product_id = :water \gset
:as_staff
select tests.eq(transfer_stock(:b2, format('[{"product_id": %s, "quantity": 3}, {"product_id": %s, "quantity": 2}]', :water, :water)::jsonb, 'รอบเช้า'), 1,
  'main-branch staff send goods to a branch (same product twice counts once)');
:as_db
select tests.eq((select stock_quantity from branch_stock where branch_id = :main and product_id = :water), :tw_main - 5,
  'goods sent leave the main branch');
select tests.eq((select stock_quantity from branch_stock where branch_id = :b2 and product_id = :water), :tw_b2 + 5,
  'goods sent arrive at the branch');
select tests.eq((select cost_price from branch_stock where branch_id = :b2 and product_id = :water), :tw_cost::numeric,
  'goods arrive at the main branch''s cost');
select tests.eq((select string_agg(reason || ':' || change || ':' || note, ',' order by movement_id) from stock_movements
                 where reason like 'transfer%'), 'transfer_out:-5.000:ส่งไป สาขาตลาด · รอบเช้า,transfer_in:5.000:รับจากสาขาหลัก · รอบเช้า',
  'both sides of the transfer are logged');
:as_owner
select tests.eq((select transferred from stock_report(current_date - 1, current_date + 1, :b2) where product_id = :water), 5.000,
  'the branch''s stock report shows goods that came from the main branch');
select tests.eq((select transferred from stock_report(current_date - 1, current_date + 1, 0) where product_id = :water), 0.000,
  'all branches together: transfers cancel out');
select tests.throws(format($q$select transfer_stock(%s, '[{"product_id": %s, "quantity": 100000}]')$q$, :b2, :water),
  '%เหลือไม่พอ%', 'cannot send more than the main branch holds');
select tests.throws(format($q$select transfer_stock(%s, '[{"product_id": %s, "quantity": 1}]')$q$, :main, :water),
  '%ไม่ใช่สาขาหลัก%', 'cannot send to the main branch itself');
select tests.throws(format($q$select transfer_stock(%s, '[{"product_id": %s, "quantity": 0}]')$q$, :b2, :water),
  '%', 'cannot send nothing');
select tests.throws(format($q$select transfer_stock(%s, '[]')$q$, :b2), '%ไม่มีรายการ%', 'cannot send an empty list');
select tests.eq((select count(*)::int from list_products(true, :b2) where product_id = :eggs), 0, 'eggs not sent yet');
:as_nok
select tests.eq((select count(*)::int from list_products() where product_id = :eggs), 0,
  'the branch''s own sell screen does not list goods never sent there');
:as_owner
select tests.eq(transfer_stock(:b2, format('[{"product_id": %s, "quantity": 1}]', :eggs)::jsonb), 1, 'send eggs');
:as_nok
select tests.eq((select count(*)::int from list_products() where product_id = :eggs), 1,
  'once sent, the branch''s own sell screen lists them');
:as_owner
select tests.eq((select count(*)::int from list_products(true, :b2) where product_id = :eggs), 1,
  'goods sent from the main branch show at the branch');
:as_db
update branch_stock set stock_quantity = 0 where branch_id = :b2 and product_id = :eggs;
:as_owner
select tests.eq((select count(*)::int from list_products(true, :b2) where product_id = :eggs), 1,
  'once sent, goods stay listed when they run out (shown as out of stock)');
:as_db
update branch_stock set stock_quantity = 1 where branch_id = :b2 and product_id = :eggs;
:as_owner
select count(*)::int as main_listed from list_products(true, :main) \gset
:as_db
select tests.eq(:main_listed,
  (select count(*)::int from branch_stock bs join products p using (product_id) where bs.branch_id = :main and bs.is_sold and p.is_active),
  'the main branch lists everything it sells');
:as_owner
select tests.ok((select (b->>'products')::int = (select count(*)::int from list_products(true, :b2) where track_stock)
                 from jsonb_array_elements(branch_summary(current_date, current_date)) b where (b->>'branch_id')::bigint = :b2),
  'a branch block counts only the goods the branch carries');
select tests.throws(format($q$select transfer_stock(%s, '[{"product_id": %s, "quantity": 5}, {"product_id": %s, "quantity": -3}]')$q$, :b2, :water, :water),
  '%มากกว่า 0%', 'a minus line is refused, not netted away');
select tests.throws(format($q$select transfer_stock(%s, '[{"product_id": %s, "quantity": 0.0004}]')$q$, :b2, :water),
  '%มากกว่า 0%', 'an amount that rounds to nothing is refused');
-- the same send twice (answer lost on a weak connection) moves goods once
:as_db
select stock_quantity as tw_main2 from branch_stock where branch_id = :main and product_id = :water \gset
:as_owner
select tests.eq(transfer_stock(:b2, format('[{"product_id": %s, "quantity": 1}]', :water)::jsonb, null,
  'c0000000-0000-0000-0000-000000000001'), 1, 'a send with an id goes through');
select tests.eq(transfer_stock(:b2, format('[{"product_id": %s, "quantity": 1}]', :water)::jsonb, null,
  'c0000000-0000-0000-0000-000000000001'), 1, 'the same send again answers the same');
:as_db
select tests.eq((select stock_quantity from branch_stock where branch_id = :main and product_id = :water), :tw_main2 - 1,
  'the same send again moves nothing twice');
-- a product switched off at the branch cannot be sent there (it would vanish from its screens)
update branch_stock set is_sold = false where branch_id = :b2 and product_id = :coke;
:as_owner
select tests.throws(format($q$select transfer_stock(%s, '[{"product_id": %s, "quantity": 1}]')$q$, :b2, :coke),
  '%ไม่ได้ขายที่%', 'cannot send what the branch does not sell');
:as_db
update branch_stock set is_sold = true where branch_id = :b2 and product_id = :coke;
update products set track_stock = false where product_id = :coffee;
:as_owner
select tests.throws(format($q$select transfer_stock(%s, '[{"product_id": %s, "quantity": 1}]')$q$, :b2, :coffee),
  '%ไม่ได้นับสต็อก%', 'cannot send a product whose stock is not counted');
:as_db
update products set track_stock = true where product_id = :coffee;
-- a closed branch gets nothing
:as_owner
select save_branch(jsonb_build_object('branch_id', :b2, 'is_active', false)) = :b2;
select tests.throws(format($q$select transfer_stock(%s, '[{"product_id": %s, "quantity": 1}]')$q$, :b2, :water),
  '%ปิดอยู่%', 'cannot send to a closed branch');
select save_branch(jsonb_build_object('branch_id', :b2, 'is_active', true)) = :b2;
-- main-branch staff without the goods-in switch cannot send
:as_db
update staff set can_receive = false where user_id = '00000000-0000-0000-0000-00000000000b';
:as_staff
select tests.throws(format($q$select transfer_stock(%s, '[{"product_id": %s, "quantity": 1}]')$q$, :b2, :water),
  '%บัญชีนี้ไม่มีสิทธิ์ทำรายการนี้%', 'main-branch staff without goods-in cannot send');
:as_db
update staff set can_receive = true where user_id = '00000000-0000-0000-0000-00000000000b';
:as_owner
select tests.ok((select (b->>'stock_value')::numeric >= 0 and (b->>'products')::int > 0
                 from jsonb_array_elements(branch_summary(current_date, current_date)) b where (b->>'branch_id')::bigint = :b2),
  'branch cards show what each branch holds');
:as_nok
select tests.throws(format($q$select transfer_stock(%s, '[{"product_id": %s, "quantity": 1}]')$q$, :b2, :water),
  '%บัญชีนี้ไม่มีสิทธิ์ทำรายการนี้%', 'branch staff cannot send goods, not even to themselves');
:as_other
select tests.throws(format($q$select transfer_stock(%s, '[{"product_id": %s, "quantity": 1}]')$q$, :b2, :water),
  '%ไม่พบสาขา%', 'another shop cannot send goods to our branch');
:as_anon
select tests.throws(format($q$select transfer_stock(%s, '[]')$q$, :b2), '%', 'nobody signed out can send goods');
:as_db
select tests.eq((select count(*)::int from branch_stock p
                 where p.stock_quantity <> coalesce((select m.balance from stock_movements m
                                                     where m.product_id = p.product_id and m.branch_id = p.branch_id
                                                     order by m.movement_id desc limit 1), p.stock_quantity)), 0,
  'after all that, every branch''s stock matches its log');
