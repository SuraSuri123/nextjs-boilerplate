-- Upgrade check (run.sh <old schema>): bills sold on the old version must
-- come through the new schema unchanged. Runs before and after the upgrade.
\if :{?after}
select count(*) = 1 and bool_and(total_amount = 20.00 and vat_rate is null and doc_kind = 'receipt'
                                 and vat_amount = 0 and status = 'completed') as old_bill_ok
from sales where receipt_no = 'UP-000001' \gset
select tile_mode = 'image' as photo_kept from products where name = 'น้ำดื่ม 600 มล.' \gset
\if :photo_kept
\echo 'upgrade: product photo still shown'
\else
\echo 'upgrade: product photo LOST from the sell screen'
select 1/0;
\endif
-- v10: stock, prices and costs moved to the main branch unchanged (only
-- checked when the old schema had no branches yet: from v10 on, products
-- no longer hold the live stock)
select coalesce((select pre_v10 from public.upgrade_marks), true) as pre_v10 \gset
\if :pre_v10
select count(*) = 0 as stock_kept from products p
left join branch_stock bs on bs.product_id = p.product_id
  and bs.branch_id = (select branch_id from branches where store_id = p.store_id and is_main)
where bs.product_id is null or (bs.stock_quantity, bs.price, bs.cost_price, bs.low_stock_at)
  is distinct from (p.stock_quantity, p.price, p.cost_price, p.low_stock_at) \gset
\else
select true as stock_kept \gset
\echo 'upgrade: old schema already had branches, stock move check skipped'
\endif
select count(*) = 0 as branch_set from sales where branch_id is null \gset
\if :stock_kept
\echo 'upgrade: stock and prices now at the main branch'
\else
\echo 'upgrade: stock or prices CHANGED moving to the main branch'
select 1/0;
\endif
\if :branch_set
\echo 'upgrade: old bills belong to the main branch'
\else
select 1/0;
\endif
\if :old_bill_ok
\echo 'upgrade: old bill unchanged'
\else
\echo 'upgrade: old bill CHANGED'
select 1/0;
\endif
\else
create table if not exists public.upgrade_marks as select to_regclass('public.branch_stock') is null as pre_v10;
update products set image_url = 'https://example.com/water.jpg' where name = 'น้ำดื่ม 600 มล.';
-- an old schema that already has tile_mode keeps the owner's choice: show the photo
select exists (select 1 from information_schema.columns
               where table_name = 'products' and column_name = 'tile_mode') as has_tile \gset
\if :has_tile
update products set tile_mode = 'image' where name = 'น้ำดื่ม 600 มล.';
\endif
select exists (select 1 from pg_proc where proname = 'checkout_sale') as has_checkout \gset
\if :has_checkout
select product_id as water from products where name = 'น้ำดื่ม 600 มล.' \gset
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
select checkout_sale(format('{"items":[{"product_id":%s,"quantity":2}],"pay":"cash","receipt_no":"UP-000001"}', :water)::jsonb) is not null;
reset role;
\else
\echo 'upgrade: old schema has no checkout_sale, bill check skipped'
\endif
\endif
