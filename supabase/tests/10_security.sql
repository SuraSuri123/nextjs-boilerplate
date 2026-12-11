-- Locks: no table is reachable directly, anon reaches nothing, and every
-- role PostgREST runs as can pass the rate-limit hook.
:as_db
select tests.eq((select count(*)::int from pg_tables where schemaname = 'public' and not rowsecurity), 0,
  'every table has row level security on');
select tests.eq((select count(*)::int from information_schema.role_table_grants
                 where table_schema = 'public' and grantee in ('anon', 'authenticated')), 0,
  'anon and signed-in users have no direct table rights');
select tests.eq((select count(*)::int from information_schema.role_table_grants
                 where table_schema = 'public' and grantee = 'PUBLIC'), 0,
  'no table is open to everyone (PUBLIC)');
select tests.eq((select string_agg(p.proname, ', ') from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                 where n.nspname = 'public' and p.prosecdef
                   and aclcontains(coalesce(p.proacl, acldefault('f', p.proowner)),
                                   makeaclitem(0, p.proowner, 'EXECUTE', false))), null,
  'no security definer function is open to everyone (PUBLIC)');
select tests.eq((select string_agg(p.proname, ', ') from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                 where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')), null,
  'anon can run no public function');
select tests.ok(has_function_privilege(r, 'private.check_request()', 'execute'),
  'rate-limit hook runs for ' || r) from unnest(array['anon', 'authenticated', 'service_role']) r;

-- PostgREST runs stable functions in a read-only transaction, POST or not,
-- and runs the hook first (the bug behind "cannot execute INSERT in a
-- read-only transaction", 11 Dec).
:as_owner
begin read only;
select set_config('request.method', 'POST', true) is not null;
-- Stops the run here with the error if the hook breaks.
select private.check_request() \gset
commit;
select tests.ok(true, 'rate-limit hook works in a read-only request');
select tests.lives('select private.check_request()', 'rate-limit hook counts a normal request');
:as_db
select tests.ok((select hits from private.rate_hits where key = 'u:00000000-0000-0000-0000-00000000000a') >= 1,
  'rate-limit hook counts writes per user');
select tests.ok((select hits from private.rate_hits where key = 'ip:203.0.113.7') >= 1,
  'rate-limit hook counts writes per address');

-- The Edge Function adds staff with the service key through PostgREST:
-- hook first, then insert (the bug behind "adding staff fails", 11 Dec).
:as_service
select tests.lives('select private.check_request()', 'service key passes the rate-limit hook');
:as_db
insert into auth.users values ('00000000-0000-0000-0000-0000000000c1', 'new1@staff.local', null);
:as_service
select tests.lives($q$insert into staff (user_id, store_id, username, display_name, role)
  values ('00000000-0000-0000-0000-0000000000c1', 1, 'new1', 'ใหม่', 'staff')$q$, 'service key can add a staff row');
select tests.lives('select user_id from staff limit 1', 'service key can read staff');
:as_db
delete from staff where username = 'new1';
delete from auth.users where email = 'new1@staff.local';

-- anon and unknown users
:as_anon
select tests.throws('select my_profile()', '%permission denied%', 'anon cannot call my_profile');
select tests.throws('select * from products', '%permission denied%', 'anon cannot read products');
:as_db
set role authenticated; set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000ff';
select tests.throws('select list_products()', '%ไม่มีสิทธิ์%', 'signed-in stranger (not staff) is refused');
select tests.throws('select * from sales', '%permission denied%', 'signed-in users cannot read tables directly');

-- staff limits (default permissions)
:as_staff
select tests.eq(my_profile()->>'role', 'staff', 'staff profile says staff');
select tests.throws($q$select save_store_settings('{"name":"x"}')$q$, '%บัญชีนี้ไม่มีสิทธิ์ทำรายการนี้%', 'staff cannot change shop settings');
select tests.throws('select staff_list()', '%บัญชีนี้ไม่มีสิทธิ์ทำรายการนี้%', 'staff cannot list staff');
select tests.throws('select shifts_of_day(current_date)', '%บัญชีนี้ไม่มีสิทธิ์ทำรายการนี้%', 'staff cannot see shift report');
select tests.throws($q$select save_product(null, 'x', 'y', 'item', 1, 1)$q$, '%บัญชีนี้ไม่มีสิทธิ์ทำรายการนี้%', 'staff cannot add products by default');
:as_owner
select tests.eq(my_profile()->>'role', 'owner', 'owner profile says owner');
select tests.lives('select staff_list()', 'owner can list staff');
