-- Shifts and the cash drawer.
:as_staff
select tests.eq((shift_open('{"client_id":"aaaaaaaa-0000-4000-8000-000000000001","opening_cash":500,"device_tag":"T1"}')->>'expected_cash')::numeric,
  500.00, 'new shift expects the opening cash');
select tests.eq((shift_open('{"client_id":"aaaaaaaa-0000-4000-8000-000000000001","opening_cash":999}')->>'opening_cash')::numeric,
  500.00, 'opening the same shift twice keeps the first');
select checkout_sale(format('{"items":[{"product_id":%s,"quantity":3}],"pay":"cash","shift_id":"aaaaaaaa-0000-4000-8000-000000000001","receipt_no":"T1-000010"}', :coke)::jsonb) is not null as ok \gset
select checkout_sale(format('{"items":[{"product_id":%s,"quantity":1}],"pay":"transfer","shift_id":"aaaaaaaa-0000-4000-8000-000000000001","receipt_no":"T1-000011"}', :coke)::jsonb) is not null as ok \gset
select (checkout_sale(format('{"items":[{"product_id":%s,"quantity":1}],"pay":"cash","shift_id":"aaaaaaaa-0000-4000-8000-000000000001","receipt_no":"T1-000012"}', :coke)::jsonb)->>'sale_id')::bigint as shift_void \gset
:as_owner
select void_sale(:shift_void) is not null as ok \gset
:as_staff
select shift_cash('{"client_id":"cccccccc-0000-4000-8000-000000000001","shift_id":"aaaaaaaa-0000-4000-8000-000000000001","kind":"in","amount":100}') is not null as ok \gset
select shift_cash('{"client_id":"cccccccc-0000-4000-8000-000000000001","shift_id":"aaaaaaaa-0000-4000-8000-000000000001","kind":"in","amount":100}') is not null as ok \gset
select shift_cash('{"client_id":"cccccccc-0000-4000-8000-000000000002","shift_id":"aaaaaaaa-0000-4000-8000-000000000001","kind":"out","amount":30}') is not null as ok \gset
select tests.eq((shift_close('{"shift_id":"aaaaaaaa-0000-4000-8000-000000000001","counted_cash":615}')->>'expected_cash')::numeric,
  621.00, 'expected cash = 500 + cash sales 51 (voided bill left out) + in 100 (once) - out 30');
select tests.eq((shift_close('{"shift_id":"aaaaaaaa-0000-4000-8000-000000000001","counted_cash":1}')->>'difference')::numeric,
  -6.00, 'closing again keeps the first count (short 6)');
select tests.throws($q$select shift_cash('{"client_id":"cccccccc-0000-4000-8000-000000000003","shift_id":"aaaaaaaa-0000-4000-8000-000000000001","kind":"in","amount":5}')$q$, '%กะนี้ปิดแล้ว%', 'no cash moves after closing');
:as_owner
select tests.eq(jsonb_array_length(shifts_of_day((now() at time zone 'Asia/Bangkok')::date)), 1, 'owner sees today''s shift');
