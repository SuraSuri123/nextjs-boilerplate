-- Who is calling, the way PostgREST sets it up. Use :as_owner, :as_staff,
-- :as_anon, :as_service and :as_db (back to the test runner).
\set as_db 'reset role; reset request.jwt.claim.sub; reset request.jwt.claims; reset request.headers; reset request.method;'
\set as_owner 'reset role; set role authenticated; set request.jwt.claim.sub = ''00000000-0000-0000-0000-00000000000a''; set request.jwt.claims = ''{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}''; set request.headers = ''{"x-forwarded-for":"203.0.113.7"}''; set request.method = ''POST'';'
\set as_staff 'reset role; set role authenticated; set request.jwt.claim.sub = ''00000000-0000-0000-0000-00000000000b''; set request.jwt.claims = ''{"sub":"00000000-0000-0000-0000-00000000000b","role":"authenticated"}''; set request.headers = ''{"x-forwarded-for":"203.0.113.7"}''; set request.method = ''POST'';'
\set as_anon 'reset role; set role anon; reset request.jwt.claim.sub; reset request.jwt.claims; set request.headers = ''{"x-forwarded-for":"203.0.113.8"}''; set request.method = ''POST'';'
\set as_service 'reset role; set role service_role; reset request.jwt.claim.sub; set request.jwt.claims = ''{"role":"service_role"}''; set request.headers = ''{"x-forwarded-for":"203.0.113.9"}''; set request.method = ''POST'';'
select product_id as water from products where name = 'น้ำดื่ม 600 มล.' \gset
select product_id as coke from products where name = 'โค้ก 325 มล.' \gset
select product_id as coffee from products where name = 'กาแฟกระป๋อง' \gset
select product_id as rice from products where name = 'ข้าวหอมมะลิ' \gset
select branch_id as main from branches where store_id = 1 and is_main \gset
