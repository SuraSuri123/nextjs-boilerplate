
-- Stock in, counts and stock out, with the movement log and its balances.
:as_staff
select tests.eq(receive_stock(:coke, 6, 9.5, 'ส่งของ'), 30.000, 'staff may receive goods by default (24 + 6)');
select tests.throws(format('select adjust_stock(%s, 1, null)', :coke), '%บัญชีนี้ไม่มีสิทธิ์ทำรายการนี้%', 'staff cannot count stock by default');
select tests.throws(format($q$select remove_stock(%s, 1, 'waste', null)$q$, :coke), '%บัญชีนี้ไม่มีสิทธิ์ทำรายการนี้%', 'staff cannot write off stock by default');
select tests.eq(jsonb_array_length(product_moves(:coke, 10)), 1, 'staff sees the stock history by default');
select tests.eq(product_moves(:coke, 10)->0->>'unit_cost', null, 'staff does not see cost prices in the history');
:as_owner
select tests.eq(adjust_stock(:coke, 28, 'นับจริง'), 28.000, 'count sets the stock to what was counted');
select tests.eq(adjust_stock(:coke, 28, 'นับซ้ำ'), 28.000, 'counting the same number again changes nothing');
select tests.eq(remove_stock(:coke, 2, 'waste', 'กระป๋องบุบ'), 26.000, 'write-off takes stock out');
select tests.throws(format($q$select remove_stock(%s, 100, 'waste', null)$q$, :coke), '%เหลือไม่พอ%', 'cannot write off more than is in stock');
select tests.throws(format($q$select remove_stock(%s, 1, 'party', null)$q$, :coke), '%เหตุผลไม่ถูกต้อง%', 'unknown write-off reason refused');
select tests.throws(format('select receive_stock(%s, 0)', :coke), '%จำนวนต้องมากกว่า 0%', 'receiving zero refused');
select tests.throws('select receive_stock(999999, 1)', '%ไม่พบสินค้า%', 'unknown product refused');
select tests.eq((select string_agg(m->>'reason' || ':' || (m->>'change')::numeric || '=' || (m->>'balance')::numeric, ' ')
                 from jsonb_array_elements(list_moves((now() at time zone 'Asia/Bangkok')::date, (now() at time zone 'Asia/Bangkok')::date, :coke)) m),
  'waste:-2.000=26.000 adjust:-2.000=28.000 receive:6.000=30.000', 'movement log keeps each change and the balance after it');
:as_db
select tests.eq(cost_price, 9.50, 'receiving with a cost updates the cost price')
from branch_stock where product_id = :coke and branch_id = :main;
select tests.eq((select count(*)::int from branch_stock p
                 where p.stock_quantity <> coalesce((select m.balance from stock_movements m
                                                     where m.product_id = p.product_id and m.branch_id = p.branch_id
                                                     order by m.movement_id desc limit 1), p.stock_quantity)), 0,
  'every product''s stock at every branch matches the last balance in its log');
