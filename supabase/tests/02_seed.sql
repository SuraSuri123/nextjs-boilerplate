-- One shop: owner rene, staff som (default permissions), anon has nothing.
insert into auth.users values
  ('00000000-0000-0000-0000-00000000000a', 'rene@example.com', null),
  ('00000000-0000-0000-0000-00000000000b', 'som@staff.local', null)
on conflict do nothing;
insert into staff (user_id, store_id, username, display_name, role) values
  ('00000000-0000-0000-0000-00000000000a', 1, 'rene', 'Rene', 'owner'),
  ('00000000-0000-0000-0000-00000000000b', 1, 'som', 'สมชาย', 'staff')
on conflict do nothing;
update stores set name = 'ร้านป้าแดง', receipt_address = '12 ถ.มิตรภาพ', receipt_phone = '081-234-5678',
  receipt_footer = 'ขอบคุณค่ะ' where store_id = 1;
-- v10: receipt details live on the branch (also when seeding an older schema)
do $$
begin
  if to_regclass('public.branches') is not null then
    update branches set receipt_address = '12 ถ.มิตรภาพ', receipt_phone = '081-234-5678', receipt_footer = 'ขอบคุณค่ะ'
    where store_id = 1 and is_main;
  end if;
end $$;
insert into products (store_id, name, category, unit, price, cost_price, stock_quantity, low_stock_at)
select 1, v.* from (values
  ('น้ำดื่ม 600 มล.', 'เครื่องดื่ม', 'item', 10, 7, 48, 10),
  ('โค้ก 325 มล.', 'เครื่องดื่ม', 'item', 17, 13, 24, 6),
  ('กาแฟกระป๋อง', 'เครื่องดื่ม', 'item', 15, 11, 0, 5),
  ('ข้าวหอมมะลิ', 'ของแห้ง', 'kg', 42, 33, 25.5, 5)) as v
where not exists (select 1 from products);
