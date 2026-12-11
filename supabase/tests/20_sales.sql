-- Selling: totals, payment split, stock, receipts, resends, offline bills.
:as_staff
select tests.eq((checkout_sale(format('{"items":[{"product_id":%s,"quantity":2},{"product_id":%s,"quantity":0.5}],"pay":"cash","cash_received":100,"receipt_no":"T1-000001","client_id":"11111111-1111-4111-8111-111111111111"}', :water, :rice)::jsonb)->>'total_amount')::numeric,
  41.00, 'cash bill total: 2 x 10 + 0.5 kg x 42');
select tests.eq(checkout_sale('{"items":[],"pay":"cash","client_id":"11111111-1111-4111-8111-111111111111"}')->>'duplicate', 'true',
  'resending the same bill is not counted twice');
select tests.eq((checkout_sale(format('{"items":[{"product_id":%s,"quantity":5}],"pay":"mixed","transfer":20,"discount":2,"receipt_no":"T1-000002"}', :water)::jsonb)->>'total_amount')::numeric,
  48.00, 'mixed bill: 50 - discount 2');
select tests.throws(format($q$select checkout_sale('{"items":[{"product_id":%s,"quantity":1}],"pay":"cash","receipt_no":"T1-000002"}')$q$, :water), '%', 'receipt number cannot repeat');
select tests.throws(format($q$select checkout_sale('{"items":[{"product_id":%s,"quantity":1}],"pay":"mixed","transfer":11}')$q$, :water), '%', 'transfer cannot exceed the bill online');
select tests.throws(format($q$select checkout_sale('{"items":[{"product_id":%s,"quantity":1}],"pay":"cash","cash_received":5}')$q$, :water), '%', 'cash received cannot be short online');
select tests.throws(format($q$select checkout_sale('{"items":[{"product_id":%s,"quantity":1}],"pay":"card"}')$q$, :water), '%', 'unknown payment refused');
select tests.throws(format($q$select checkout_sale('{"items":[{"product_id":%s,"quantity":-1}],"pay":"cash"}')$q$, :water), '%', 'negative quantity refused');
select tests.throws(format($q$select checkout_sale('{"items":[{"product_id":%s,"quantity":1}],"pay":"cash"}')$q$, :coffee), '%', 'sold-out item refused online');
:as_db
select tests.eq(stock_quantity, 41.000, 'water stock after selling 7') from products where product_id = :water;
select tests.eq(stock_quantity, 25.000, 'rice stock after selling 0.5 kg') from products where product_id = :rice;
select tests.eq((select sum(cash_amount) from sales), 69.00, 'cash part of all bills');
select tests.eq((select sum(transfer_amount) from sales), 20.00, 'transfer part of all bills');
select tests.eq((select count(*)::int from sales where cash_amount + transfer_amount <> total_amount), 0, 'cash + transfer = total on every bill');

-- offline: oversell and the phone's price are kept, marked for checking
:as_staff
select tests.eq((checkout_sale(format('{"items":[{"product_id":%s,"quantity":3,"unit_price":14}],"pay":"cash","offline":true,"sold_at":"%s","client_id":"22222222-2222-4222-8222-222222222222","receipt_no":"T1-000003"}', :coffee, now() - interval '2 hours')::jsonb)->>'total_amount')::numeric,
  42.00, 'offline bill keeps the phone price');
:as_db
select tests.eq(stock_quantity, -3.000, 'offline oversell takes stock below zero') from products where product_id = :coffee;
select tests.ok(check_note is not null and offline, 'offline oversell is marked for checking') from sales where receipt_no = 'T1-000003';
select tests.ok(sale_date < received_at, 'offline bill keeps the time it was sold') from sales where receipt_no = 'T1-000003';
:as_staff
select tests.throws(format($q$select checkout_sale('{"items":[{"product_id":%s,"quantity":1}],"pay":"cash","offline":true,"sold_at":"2020-01-01T00:00:00Z"}')$q$, :water), '%40%', 'bills older than 40 days refused');

-- void: owner only by default, stock comes back
:as_db
select sale_id as first_sale from sales where receipt_no = 'T1-000001' \gset
:as_staff
select tests.throws(format('select void_sale(%s)', :first_sale), '%', 'staff cannot void by default');
:as_owner
select tests.lives(format('select void_sale(%s)', :first_sale), 'owner can void');
:as_db
select tests.eq(stock_quantity, 43.000, 'void puts water back') from products where product_id = :water;
select tests.eq(stock_quantity, 25.500, 'void puts rice back') from products where product_id = :rice;
