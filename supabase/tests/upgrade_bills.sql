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
\if :old_bill_ok
\echo 'upgrade: old bill unchanged'
\else
\echo 'upgrade: old bill CHANGED'
select 1/0;
\endif
\else
update products set image_url = 'https://example.com/water.jpg' where name = 'น้ำดื่ม 600 มล.';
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
