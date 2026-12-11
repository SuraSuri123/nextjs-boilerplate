-- VAT: shop tax settings, VAT split on every bill, devices and machine
-- numbers, full tax invoices, the monthly output-tax report.
:as_owner
select save_product(null, 'สบู่ก้อน', 'ของใช้', 'item', 107, 80, 5, null, 100) as soap \gset
select save_product(null, 'ไข่ไก่ แผง', 'ของสด', 'item', 50, 40, 5, null, 100, true) as eggs \gset
select tests.eq((select vat_exempt from list_products() where product_id = :eggs), true, 'a product can be VAT exempt');
select tests.lives(format($q$select save_product(%s, 'ไข่ไก่ แผง', 'ของสด', 'item', 50, 40, 5, null)$q$, :eggs),
  'an older app saves a product without the VAT flag');
select tests.eq((select vat_exempt from list_products() where product_id = :eggs), true, 'saving without the flag keeps it');

-- before VAT is on, bills carry no VAT
:as_staff
select checkout_sale(format('{"items":[{"product_id":%s,"quantity":1}],"pay":"cash","receipt_no":"V1-000001"}', :soap)::jsonb)->>'sale_id' as pre_vat_sale \gset
:as_db
select tests.eq(vat_rate, null::numeric, 'bill sold before VAT has no VAT rate') from sales where sale_id = :pre_vat_sale;
select tests.eq(doc_kind, 'receipt', 'bill sold before VAT is a receipt') from sales where sale_id = :pre_vat_sale;

-- settings: owner only, checked
:as_staff
select tests.throws($q$select save_store_settings('{"name":"ร้านป้าแดง","vat_registered":true,"tax_id":"0105555123450"}')$q$,
  '%ไม่มีสิทธิ์%', 'staff cannot change tax settings');
select tests.throws('select device_list()', '%ไม่มีสิทธิ์%', 'staff cannot list devices');
select tests.throws($q$select save_device('V1', 'x', '123')$q$, '%ไม่มีสิทธิ์%', 'staff cannot set a machine number');
:as_owner
select tests.throws($q$select save_store_settings('{"name":"ร้านป้าแดง","vat_registered":true,"tax_id":"0105555123451"}')$q$,
  '%ไม่ถูกต้อง%', 'mistyped tax ID refused (check digit)');
select tests.throws($q$select save_store_settings('{"name":"ร้านป้าแดง","vat_registered":true,"tax_id":"12345"}')$q$,
  '%13 หลัก%', 'short tax ID refused');
select tests.throws($q$select save_store_settings('{"name":"ร้านป้าแดง","vat_registered":true}')$q$,
  '%เลขประจำตัวผู้เสียภาษี%', 'VAT on needs a tax ID');
select tests.throws($q$select save_store_settings('{"name":"ร้านป้าแดง","tax_invoice":true,"tax_id":"0105555123450"}')$q$,
  '%จด VAT%', 'tax invoice mode needs VAT on');
select tests.throws($q$select save_store_settings('{"name":"ร้านป้าแดง","vat_registered":true,"tax_id":"0105555123450","vat_rate":31}')$q$,
  '%อัตรา VAT%', 'VAT rate above 30 refused');
select tests.lives($q$select save_store_settings('{"name":"ร้านป้าแดง","receipt_footer":"ขอบคุณค่ะ","vat_registered":true,"tax_id":"0105-55512-3450","branch_no":"","vat_rate":7}')$q$,
  'owner turns VAT on');
select tests.eq(my_profile()->'receipt'->>'tax_id', '0105555123450', 'tax ID saved without dashes');
select tests.eq(my_profile()->'receipt'->>'branch_no', '00000', 'empty branch is head office');
select tests.lives($q$select save_store_settings('{"name":"ร้านป้าแดง","receipt_footer":"ขอบคุณค่ะ"}')$q$,
  'saving the receipt lines alone keeps the tax settings');
select tests.eq(my_profile()->'receipt'->>'vat_registered', 'true', 'VAT stays on');

-- VAT split: 107 soap + 50 eggs (exempt), discount 15.70 shared by value:
-- eggs carry 5.00 of it → exempt 45.00; 96.30 incl. VAT → VAT 6.30, base 90.00
:as_staff
select checkout_sale(format('{"items":[{"product_id":%s,"quantity":1},{"product_id":%s,"quantity":1}],"pay":"cash","discount":15.70,"receipt_no":"V1-000002"}', :soap, :eggs)::jsonb) as bill \gset
select tests.eq((:'bill'::jsonb->>'total_amount')::numeric, 141.30, 'VAT bill total');
select tests.eq((:'bill'::jsonb->>'exempt_amount')::numeric, 45.00, 'exempt part after its share of the discount');
select tests.eq((:'bill'::jsonb->>'vat_amount')::numeric, 6.30, 'VAT taken out of the price (7/107)');
select tests.eq((:'bill'::jsonb->>'vat_base')::numeric, 90.00, 'value before VAT');
select tests.eq((:'bill'::jsonb->>'vat_rate')::numeric, 7.00, 'bill keeps the rate it was sold at');
select tests.eq(:'bill'::jsonb->>'doc_kind', 'receipt', 'receipt while tax invoice mode is off');
select tests.eq((select count(*)::int from jsonb_array_elements(:'bill'::jsonb->'sale_items') e where (e->>'vat_exempt')::boolean), 1,
  'receipt marks the exempt line');
:as_db
select tests.eq((select count(*)::int from sales where vat_rate is not null and vat_base + vat_amount + exempt_amount <> total_amount), 0,
  'base + VAT + exempt = total on every VAT bill');

-- devices and machine numbers
:as_staff
select tests.eq(register_device('V2'), null::text, 'a new device registers itself');
select tests.throws($q$select register_device('bad tag')$q$, '%รหัสเครื่อง%', 'bad device tag refused');
:as_owner
select tests.eq((select count(*)::int from jsonb_array_elements(device_list()) e where e->>'tag' in ('V1', 'V2')), 2,
  'owner sees both devices');
select tests.lives($q$select save_store_settings('{"name":"ร้านป้าแดง","tax_invoice":true}')$q$, 'owner turns on tax invoice mode');
:as_staff
select tests.eq(checkout_sale(format('{"items":[{"product_id":%s,"quantity":1}],"pay":"cash","receipt_no":"V1-000003"}', :soap)::jsonb)->>'doc_kind',
  'receipt', 'a device without a machine number still prints a receipt');
:as_owner
select tests.lives($q$select save_device('V1', 'เครื่องหน้าร้าน', 'E0123456789')$q$, 'owner sets the machine number');
select tests.eq(my_profile()->'receipt'->'machines'->>'V1', 'E0123456789', 'phones learn their machine number');
:as_staff
select tests.eq(register_device('V1'), 'E0123456789', 'device gets its machine number back');
select checkout_sale(format('{"items":[{"product_id":%s,"quantity":2}],"pay":"transfer","receipt_no":"V1-000004"}', :soap)::jsonb) as abb \gset
select tests.eq(:'abb'::jsonb->>'doc_kind', 'abb_tax_invoice', 'with a machine number the bill is an abbreviated tax invoice');
select tests.eq(:'abb'::jsonb->>'pos_no', 'E0123456789', 'the bill keeps the machine number');
select tests.eq((:'abb'::jsonb->>'vat_amount')::numeric, 14.00, 'VAT on 214 is 14');
:as_owner
select tests.lives($q$select save_store_settings('{"name":"ร้านป้าแดง","tax_invoice":false}')$q$, 'owner turns tax invoice mode off');

-- full tax invoices
select (:'bill'::jsonb->>'sale_id')::bigint as vat_sale \gset
:as_staff
select tests.throws(format($q$select issue_tax_invoice(%s, '{"buyer_name":"บริษัท ก","buyer_address":"กรุงเทพ"}')$q$, :vat_sale),
  '%ไม่มีสิทธิ์%', 'staff cannot issue a full tax invoice');
:as_owner
select tests.throws(format($q$select issue_tax_invoice(%s, '{"buyer_name":"บริษัท ก","buyer_address":"กรุงเทพ"}')$q$, :pre_vat_sale),
  '%ก่อนเปิด VAT%', 'no tax invoice for a bill sold before VAT');
select tests.throws(format($q$select issue_tax_invoice(%s, '{"buyer_name":"บริษัท ก"}')$q$, :vat_sale),
  '%ที่อยู่%', 'buyer address needed');
select tests.throws(format($q$select issue_tax_invoice(%s, '{"buyer_name":"บริษัท ก","buyer_address":"กรุงเทพ","buyer_tax_id":"3109900123454"}')$q$, :vat_sale),
  '%ไม่ถูกต้อง%', 'mistyped buyer tax ID refused');
select (extract(year from now() at time zone 'Asia/Bangkok')::integer + 543)::text as th_year \gset
select tests.eq(issue_tax_invoice(:vat_sale, '{"buyer_name":"บริษัท ก จำกัด","buyer_address":"1 ถ.สุขุมวิท กรุงเทพ","buyer_tax_id":"3109900123453","buyer_branch":"1"}')->>'invoice_no',
  :'th_year' || '-00001', 'first full tax invoice of the year');
select tests.throws(format($q$select issue_tax_invoice(%s, '{"buyer_name":"บริษัท ก","buyer_address":"กรุงเทพ"}')$q$, :vat_sale),
  '%มีใบกำกับภาษีแล้ว%', 'one live invoice per bill');
select tests.eq((select receipt->'tax_invoice'->>'buyer_branch' from (select jsonb_array_elements(receipts_of_day((now() at time zone 'Asia/Bangkok')::date)) receipt) r
                 where (receipt->>'sale_id')::bigint = :vat_sale), '00001', 'receipt shows the invoice, branch padded');
select tests.throws(format('select void_sale(%s)', :vat_sale), '%ใบกำกับภาษี%', 'a bill with a live tax invoice cannot be voided');
:as_db
select invoice_id as first_invoice from tax_invoices where sale_id = :vat_sale \gset
:as_owner
select tests.lives(format('select cancel_tax_invoice(%s)', :first_invoice), 'owner cancels a wrong invoice');
select tests.throws(format('select cancel_tax_invoice(%s)', :first_invoice), '%ยกเลิกไปแล้ว%', 'cannot cancel twice');
select issue_tax_invoice(:vat_sale, '{"buyer_name":"บริษัท ก จำกัด","buyer_address":"1 ถ.สุขุมวิท กรุงเทพ"}') as reissued \gset
select tests.eq(:'reissued'::jsonb->>'invoice_no', :'th_year' || '-00002', 'reissued invoice gets the next number');
select tests.eq(:'reissued'::jsonb->>'replaces_no', :'th_year' || '-00001', 'reissued invoice names the one it replaces');

-- monthly output tax
select vat_report((now() at time zone 'Asia/Bangkok')::date) as rep \gset
select tests.eq((:'rep'::jsonb->'totals'->>'vat')::numeric, 6.30 + 7.00 + 14.00, 'month VAT = sum of VAT bills');
select tests.eq((:'rep'::jsonb->'totals'->>'exempt')::numeric, 45.00, 'month exempt sales');
select tests.ok((:'rep'::jsonb->>'no_vat_bills')::int >= 1, 'bills sold before VAT are counted apart');
select tests.eq(jsonb_array_length(:'rep'::jsonb->'invoices'), 2, 'report lists issued and cancelled invoices');
:as_staff
select tests.throws($q$select vat_report(current_date)$q$, '%ไม่มีสิทธิ์%', 'staff without reports cannot see the VAT report');
