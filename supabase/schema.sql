-- =====================================================================
-- Stock & Sales — database schema for Supabase (PostgreSQL)
-- Run once in Supabase: SQL Editor → paste this file → Run.
--
-- Design:
--   * Money is numeric(12,2), quantities numeric(12,3): no float rounding.
--   * Every stock change goes through a function and is logged in
--     stock_movements, so stock can always be explained.
--   * Each sale stores the price AND cost at the moment of sale, so
--     daily/monthly profit stays correct after prices change.
--   * Days are counted in Thai time (Asia/Bangkok).
--   * No login: the public (anon) key may READ tables, but all WRITES go
--     through the functions below. A future Rust API or Flutter app can
--     call the same functions.
-- =====================================================================

create table if not exists products (
  product_id     bigint generated always as identity primary key,
  sku            text unique,
  name           text not null check (length(trim(name)) > 0),
  category       text not null default 'ทั่วไป',
  unit           text not null default 'item' check (unit in ('item', 'kg', 'pack')),
  price          numeric(12,2) not null check (price >= 0),
  cost_price     numeric(12,2) not null default 0 check (cost_price >= 0),
  stock_quantity numeric(12,3) not null default 0 check (stock_quantity >= 0),
  low_stock_at   numeric(12,3) not null default 5 check (low_stock_at >= 0),
  is_active      boolean not null default true,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);

create table if not exists sales (
  sale_id         bigint generated always as identity primary key,
  sale_date       timestamptz not null default now(),
  payment_method  text not null check (payment_method in ('cash', 'transfer')),
  subtotal        numeric(12,2) not null,
  discount_amount numeric(12,2) not null default 0 check (discount_amount >= 0),
  total_amount    numeric(12,2) not null check (total_amount >= 0),
  cost_amount     numeric(12,2) not null,
  status          text not null default 'completed' check (status in ('completed', 'voided')),
  voided_at       timestamptz
);
create index if not exists sales_date_idx on sales (sale_date);

create table if not exists sale_items (
  sale_item_id bigint generated always as identity primary key,
  sale_id      bigint not null references sales (sale_id) on delete cascade,
  product_id   bigint not null references products (product_id),
  product_name text not null,
  unit         text not null,
  quantity     numeric(12,3) not null check (quantity > 0),
  unit_price   numeric(12,2) not null,
  unit_cost    numeric(12,2) not null,
  subtotal     numeric(12,2) not null
);
create index if not exists sale_items_sale_idx on sale_items (sale_id);

create table if not exists stock_movements (
  movement_id bigint generated always as identity primary key,
  product_id  bigint not null references products (product_id),
  change      numeric(12,3) not null,
  reason      text not null,
  sale_id     bigint references sales (sale_id),
  note        text,
  created_at  timestamptz not null default now()
);
create index if not exists stock_movements_product_idx on stock_movements (product_id, created_at);
create index if not exists stock_movements_date_idx on stock_movements (created_at);

-- Added in v3 (safe to re-run on an existing database):
--   balance   = stock right after this change, so history reads like a ledger
--   unit_cost = cost per unit at that moment, so losses and receipts have a baht value
alter table stock_movements add column if not exists balance   numeric(12,3);
alter table stock_movements add column if not exists unit_cost numeric(12,2);
-- Reasons: sale/void (from sales), receive, adjust (stock count), create (first stock),
-- and stock taken out: waste (spoiled/expired), use (own use), lost, return (back to supplier).
alter table stock_movements drop constraint if exists stock_movements_reason_check;
alter table stock_movements add constraint stock_movements_reason_check
  check (reason in ('sale', 'void', 'receive', 'adjust', 'create', 'waste', 'use', 'lost', 'return'));

-- ---------------------------------------------------------------------
-- Access: read-only tables for the public key; writes via functions only
-- ---------------------------------------------------------------------
alter table products        enable row level security;
alter table sales           enable row level security;
alter table sale_items      enable row level security;
alter table stock_movements enable row level security;

drop policy if exists read_all on products;
drop policy if exists read_all on sales;
drop policy if exists read_all on sale_items;
drop policy if exists read_all on stock_movements;
create policy read_all on products        for select using (true);
create policy read_all on sales           for select using (true);
create policy read_all on sale_items      for select using (true);
create policy read_all on stock_movements for select using (true);

-- ---------------------------------------------------------------------
-- save_product: add (p_product_id null) or edit a product.
-- Stock is set only when adding; afterwards use receive_stock/adjust_stock.
-- ---------------------------------------------------------------------
create or replace function save_product(
  p_product_id   bigint,
  p_name         text,
  p_category     text,
  p_unit         text,
  p_price        numeric,
  p_cost_price   numeric,
  p_low_stock_at numeric default 5,
  p_sku          text default null,
  p_initial_stock numeric default 0
) returns bigint
language plpgsql security definer set search_path = public as $$
declare
  v_id bigint;
begin
  if p_product_id is null then
    insert into products (sku, name, category, unit, price, cost_price, low_stock_at, stock_quantity)
    values (nullif(trim(p_sku), ''), trim(p_name), coalesce(nullif(trim(p_category), ''), 'ทั่วไป'),
            p_unit, p_price, p_cost_price, coalesce(p_low_stock_at, 5), coalesce(p_initial_stock, 0))
    returning product_id into v_id;
    if coalesce(p_initial_stock, 0) <> 0 then
      insert into stock_movements (product_id, change, reason, balance, unit_cost)
      values (v_id, p_initial_stock, 'create', p_initial_stock, p_cost_price);
    end if;
  else
    update products set
      sku = nullif(trim(p_sku), ''),
      name = trim(p_name),
      category = coalesce(nullif(trim(p_category), ''), 'ทั่วไป'),
      unit = p_unit,
      price = p_price,
      cost_price = p_cost_price,
      low_stock_at = coalesce(p_low_stock_at, low_stock_at),
      updated_at = now()
    where product_id = p_product_id
    returning product_id into v_id;
    if v_id is null then
      raise exception 'ไม่พบสินค้า';
    end if;
  end if;
  return v_id;
end $$;

-- Hide a product (kept for sales history).
create or replace function archive_product(p_product_id bigint) returns void
language sql security definer set search_path = public as $$
  update products set is_active = false, updated_at = now() where product_id = p_product_id;
$$;

-- ---------------------------------------------------------------------
-- receive_stock: goods came in. Optionally updates the cost price.
-- ---------------------------------------------------------------------
create or replace function receive_stock(
  p_product_id bigint, p_quantity numeric, p_unit_cost numeric default null, p_note text default null
) returns numeric
language plpgsql security definer set search_path = public as $$
declare
  v_stock numeric;
begin
  if p_quantity is null or p_quantity <= 0 then
    raise exception 'จำนวนต้องมากกว่า 0';
  end if;
  update products set
    stock_quantity = stock_quantity + p_quantity,
    cost_price = coalesce(p_unit_cost, cost_price),
    updated_at = now()
  where product_id = p_product_id
  returning stock_quantity into v_stock;
  if v_stock is null then
    raise exception 'ไม่พบสินค้า';
  end if;
  insert into stock_movements (product_id, change, reason, note, balance, unit_cost)
  values (p_product_id, p_quantity, 'receive', nullif(trim(p_note), ''), v_stock,
          (select cost_price from products where product_id = p_product_id));
  return v_stock;
end $$;

-- ---------------------------------------------------------------------
-- adjust_stock: set stock to the counted amount (stock take / spoilage).
-- ---------------------------------------------------------------------
create or replace function adjust_stock(
  p_product_id bigint, p_counted numeric, p_note text default null
) returns numeric
language plpgsql security definer set search_path = public as $$
declare
  v_old  numeric;
  v_cost numeric;
begin
  if p_counted is null or p_counted < 0 then
    raise exception 'จำนวนต้องไม่ติดลบ';
  end if;
  select stock_quantity, cost_price into v_old, v_cost from products where product_id = p_product_id for update;
  if v_old is null then
    raise exception 'ไม่พบสินค้า';
  end if;
  if p_counted <> v_old then
    update products set stock_quantity = p_counted, updated_at = now() where product_id = p_product_id;
    insert into stock_movements (product_id, change, reason, note, balance, unit_cost)
    values (p_product_id, p_counted - v_old, 'adjust', nullif(trim(p_note), ''), p_counted, v_cost);
  end if;
  return p_counted;
end $$;

-- ---------------------------------------------------------------------
-- process_checkout: record one sale and take the stock out, all or nothing.
-- p_items: [{"product_id": 1, "quantity": 2}, ...]
-- Prices and costs are read from the database, never trusted from the phone.
-- ---------------------------------------------------------------------
create or replace function process_checkout(
  p_items jsonb, p_payment_method text, p_discount_amount numeric default 0
) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_sale_id  bigint;
  v_item     record;
  v_prod     products%rowtype;
  v_line     numeric;
  v_subtotal numeric := 0;
  v_cost     numeric := 0;
  v_discount numeric := round(coalesce(p_discount_amount, 0), 2);
begin
  if p_items is null or jsonb_array_length(p_items) = 0 then
    raise exception 'ไม่มีสินค้าในรายการขาย';
  end if;
  if v_discount < 0 then
    raise exception 'ส่วนลดต้องไม่ติดลบ';
  end if;

  insert into sales (payment_method, subtotal, discount_amount, total_amount, cost_amount)
  values (p_payment_method, 0, 0, 0, 0)
  returning sale_id into v_sale_id;

  -- Merge duplicate lines and lock rows in a fixed order (no deadlocks).
  for v_item in
    select (e->>'product_id')::bigint as product_id, sum((e->>'quantity')::numeric) as quantity
    from jsonb_array_elements(p_items) e
    group by 1
    order by 1
  loop
    if v_item.quantity is null or v_item.quantity <= 0 then
      raise exception 'จำนวนสินค้าไม่ถูกต้อง';
    end if;

    select * into v_prod from products where product_id = v_item.product_id for update;
    if not found or not v_prod.is_active then
      raise exception 'ไม่พบสินค้า (รหัส %)', v_item.product_id;
    end if;
    if v_prod.unit <> 'kg' and v_item.quantity <> trunc(v_item.quantity) then
      raise exception '% ต้องขายเป็นจำนวนเต็ม', v_prod.name;
    end if;
    if v_prod.stock_quantity < v_item.quantity then
      raise exception '% เหลือไม่พอ (เหลือ %)', v_prod.name, v_prod.stock_quantity;
    end if;

    v_line := round(v_prod.price * v_item.quantity, 2);
    v_subtotal := v_subtotal + v_line;
    v_cost := v_cost + round(v_prod.cost_price * v_item.quantity, 2);

    insert into sale_items (sale_id, product_id, product_name, unit, quantity, unit_price, unit_cost, subtotal)
    values (v_sale_id, v_prod.product_id, v_prod.name, v_prod.unit, v_item.quantity,
            v_prod.price, v_prod.cost_price, v_line);

    update products set stock_quantity = stock_quantity - v_item.quantity, updated_at = now()
    where product_id = v_prod.product_id;

    insert into stock_movements (product_id, change, reason, sale_id, balance, unit_cost)
    values (v_prod.product_id, -v_item.quantity, 'sale', v_sale_id,
            v_prod.stock_quantity - v_item.quantity, v_prod.cost_price);
  end loop;

  if v_discount > v_subtotal then
    raise exception 'ส่วนลดมากกว่ายอดขาย';
  end if;

  update sales set
    subtotal = v_subtotal,
    discount_amount = v_discount,
    total_amount = v_subtotal - v_discount,
    cost_amount = v_cost
  where sale_id = v_sale_id;

  return jsonb_build_object('sale_id', v_sale_id, 'total_amount', v_subtotal - v_discount);
end $$;

-- ---------------------------------------------------------------------
-- void_sale: cancel a sale entered by mistake and put the stock back.
-- ---------------------------------------------------------------------
create or replace function void_sale(p_sale_id bigint) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_status text;
  v_item   record;
  v_stock  numeric;
begin
  select status into v_status from sales where sale_id = p_sale_id for update;
  if v_status is null then
    raise exception 'ไม่พบรายการขาย';
  end if;
  if v_status = 'voided' then
    raise exception 'รายการนี้ถูกยกเลิกไปแล้ว';
  end if;

  for v_item in
    select product_id, sum(quantity) as quantity, max(unit_cost) as unit_cost from sale_items
    where sale_id = p_sale_id group by product_id order by product_id
  loop
    update products set stock_quantity = stock_quantity + v_item.quantity, updated_at = now()
    where product_id = v_item.product_id
    returning stock_quantity into v_stock;
    insert into stock_movements (product_id, change, reason, sale_id, balance, unit_cost)
    values (v_item.product_id, v_item.quantity, 'void', p_sale_id, v_stock, v_item.unit_cost);
  end loop;

  update sales set status = 'voided', voided_at = now() where sale_id = p_sale_id;
end $$;

-- ---------------------------------------------------------------------
-- income_summary: totals per Thai day or per month, completed sales only.
-- p_group: 'day' or 'month'. p_from / p_to are inclusive dates.
-- ---------------------------------------------------------------------
create or replace function income_summary(p_from date, p_to date, p_group text default 'day')
returns table (
  period   date,
  bills    integer,
  revenue  numeric,
  cost     numeric,
  profit   numeric,
  cash     numeric,
  transfer numeric
)
language sql stable security definer set search_path = public as $$
  select
    date_trunc(case when p_group = 'month' then 'month' else 'day' end,
               s.sale_date at time zone 'Asia/Bangkok')::date as period,
    count(*)::integer,
    sum(s.total_amount),
    sum(s.cost_amount),
    sum(s.total_amount - s.cost_amount),
    coalesce(sum(s.total_amount) filter (where s.payment_method = 'cash'), 0),
    coalesce(sum(s.total_amount) filter (where s.payment_method = 'transfer'), 0)
  from sales s
  where s.status = 'completed'
    and s.sale_date >= (p_from::timestamp at time zone 'Asia/Bangkok')
    and s.sale_date <  ((p_to + 1)::timestamp at time zone 'Asia/Bangkok')
  group by 1
  order by 1;
$$;

-- =====================================================================
-- v3: stock management
-- =====================================================================

-- restore_product: bring a hidden product back to the sell screen.
create or replace function restore_product(p_product_id bigint) returns void
language sql security definer set search_path = public as $$
  update products set is_active = true, updated_at = now() where product_id = p_product_id;
$$;

-- rename_category: move every product in one category to another name.
create or replace function rename_category(p_old text, p_new text) returns integer
language plpgsql security definer set search_path = public as $$
declare
  v_count integer;
begin
  if coalesce(trim(p_new), '') = '' then
    raise exception 'กรุณาใส่ชื่อหมวด';
  end if;
  update products set category = trim(p_new), updated_at = now() where category = p_old;
  get diagnostics v_count = row_count;
  return v_count;
end $$;

-- ---------------------------------------------------------------------
-- remove_stock: take stock out for a reason other than a sale.
-- p_reason: waste (spoiled/expired), use (own use), lost, return (to supplier).
-- ---------------------------------------------------------------------
create or replace function remove_stock(
  p_product_id bigint, p_quantity numeric, p_reason text, p_note text default null
) returns numeric
language plpgsql security definer set search_path = public as $$
declare
  v_prod products%rowtype;
begin
  if p_reason is null or p_reason not in ('waste', 'use', 'lost', 'return') then
    raise exception 'เหตุผลไม่ถูกต้อง';
  end if;
  if p_quantity is null or p_quantity <= 0 then
    raise exception 'จำนวนต้องมากกว่า 0';
  end if;
  select * into v_prod from products where product_id = p_product_id for update;
  if not found then
    raise exception 'ไม่พบสินค้า';
  end if;
  if v_prod.stock_quantity < p_quantity then
    raise exception '% เหลือไม่พอ (เหลือ %)', v_prod.name, v_prod.stock_quantity;
  end if;
  update products set stock_quantity = stock_quantity - p_quantity, updated_at = now()
  where product_id = p_product_id;
  insert into stock_movements (product_id, change, reason, note, balance, unit_cost)
  values (p_product_id, -p_quantity, p_reason, nullif(trim(p_note), ''),
          v_prod.stock_quantity - p_quantity, v_prod.cost_price);
  return v_prod.stock_quantity - p_quantity;
end $$;

-- ---------------------------------------------------------------------
-- receive_stock_batch: one delivery or shopping trip, many products,
-- all or nothing. p_items: [{"product_id": 1, "quantity": 12, "unit_cost": 8.5}, ...]
-- unit_cost is optional per line; when given it becomes the new cost price.
-- ---------------------------------------------------------------------
create or replace function receive_stock_batch(p_items jsonb, p_note text default null)
returns integer
language plpgsql security definer set search_path = public as $$
declare
  v_item  record;
  v_count integer := 0;
begin
  if p_items is null or jsonb_array_length(p_items) = 0 then
    raise exception 'ไม่มีรายการรับเข้า';
  end if;
  for v_item in
    select (e->>'product_id')::bigint as product_id,
           sum((e->>'quantity')::numeric) as quantity,
           max((e->>'unit_cost')::numeric) as unit_cost
    from jsonb_array_elements(p_items) e
    group by 1
    order by 1
  loop
    perform receive_stock(v_item.product_id, v_item.quantity, v_item.unit_cost, p_note);
    v_count := v_count + 1;
  end loop;
  return v_count;
end $$;

-- ---------------------------------------------------------------------
-- stock_report: per product, what came in and went out between two Thai
-- dates (inclusive), with opening and closing stock worked back from the
-- current stock and the movement log. Hidden products are included when
-- they moved in the period or still hold stock.
-- ---------------------------------------------------------------------
drop function if exists stock_report(date, date);
create function stock_report(p_from date, p_to date)
returns table (
  product_id   bigint,
  name         text,
  category     text,
  unit         text,
  is_active    boolean,
  cost_price   numeric,
  opening      numeric,
  received     numeric,
  received_value numeric,
  sold         numeric,
  removed      numeric,
  removed_value numeric,
  adjusted     numeric,
  closing      numeric
)
language sql stable security definer set search_path = public as $$
  with bounds as (
    select (p_from::timestamp at time zone 'Asia/Bangkok') as t0,
           ((p_to + 1)::timestamp at time zone 'Asia/Bangkok') as t1
  ),
  m as (
    select sm.product_id,
      coalesce(sum(sm.change) filter (where sm.created_at >= b.t1), 0) as after_end,
      coalesce(sum(sm.change) filter (where sm.created_at >= b.t0 and sm.created_at < b.t1), 0) as in_range,
      coalesce(sum(sm.change) filter (where sm.created_at >= b.t0 and sm.created_at < b.t1
                                        and sm.reason in ('receive', 'create')), 0) as received,
      coalesce(sum(sm.change * coalesce(sm.unit_cost, 0)) filter (where sm.created_at >= b.t0 and sm.created_at < b.t1
                                        and sm.reason in ('receive', 'create')), 0) as received_value,
      coalesce(-sum(sm.change) filter (where sm.created_at >= b.t0 and sm.created_at < b.t1
                                         and sm.reason in ('sale', 'void')), 0) as sold,
      coalesce(-sum(sm.change) filter (where sm.created_at >= b.t0 and sm.created_at < b.t1
                                         and sm.reason in ('waste', 'use', 'lost', 'return')), 0) as removed,
      coalesce(-sum(sm.change * coalesce(sm.unit_cost, 0)) filter (where sm.created_at >= b.t0 and sm.created_at < b.t1
                                         and sm.reason in ('waste', 'use', 'lost', 'return')), 0) as removed_value,
      coalesce(sum(sm.change) filter (where sm.created_at >= b.t0 and sm.created_at < b.t1
                                        and sm.reason = 'adjust'), 0) as adjusted
    from stock_movements sm cross join bounds b
    where sm.created_at >= b.t0
    group by sm.product_id
  )
  select p.product_id, p.name, p.category, p.unit, p.is_active, p.cost_price,
         p.stock_quantity - coalesce(m.after_end, 0) - coalesce(m.in_range, 0),
         coalesce(m.received, 0), round(coalesce(m.received_value, 0), 2), coalesce(m.sold, 0), coalesce(m.removed, 0),
         round(coalesce(m.removed_value, 0), 2), coalesce(m.adjusted, 0),
         p.stock_quantity - coalesce(m.after_end, 0)
  from products p
  left join m on m.product_id = p.product_id
  where p.is_active or m.product_id is not null or p.stock_quantity <> 0
  order by p.category, p.name;
$$;

-- =====================================================================
-- v4: product images
-- Photos live in Supabase Storage (public bucket "product-images"), already
-- shrunk on the phone to about 480px WebP/JPEG (~20-40 KB). The table keeps
-- only the public URL. Safe to re-run.
-- =====================================================================
alter table products add column if not exists image_url text;

create or replace function set_product_image(p_product_id bigint, p_image_url text) returns void
language plpgsql security definer set search_path = public as $$
begin
  update products set image_url = nullif(trim(p_image_url), ''), updated_at = now()
  where product_id = p_product_id;
  if not found then
    raise exception 'ไม่พบสินค้า';
  end if;
end $$;

-- Storage bucket and its rules (skipped on a plain PostgreSQL without Supabase Storage).
do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'storage') then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('product-images', 'product-images', true, 300000, array['image/webp', 'image/jpeg'])
    on conflict (id) do update set
      public = true,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

    -- No login: the public key may add and remove photos, only in this bucket.
    -- Anyone can view them (public bucket), so do not upload private pictures.
    execute 'drop policy if exists product_images_insert on storage.objects';
    execute 'drop policy if exists product_images_delete on storage.objects';
    execute 'drop policy if exists product_images_select on storage.objects';
    execute $p$create policy product_images_insert on storage.objects for insert to anon, authenticated
             with check (bucket_id = 'product-images')$p$;
    execute $p$create policy product_images_delete on storage.objects for delete to anon, authenticated
             using (bucket_id = 'product-images')$p$;
    execute $p$create policy product_images_select on storage.objects for select to anon, authenticated
             using (bucket_id = 'product-images')$p$;
  end if;
end $$;

-- ---------------------------------------------------------------------
-- product_sales: what each product sold between two Thai dates (inclusive),
-- completed sales only. A bill discount is shared over its lines by line
-- value, so the totals here add up to income_summary.
-- ---------------------------------------------------------------------
create or replace function product_sales(p_from date, p_to date)
returns table (
  product_id bigint,
  name       text,
  category   text,
  unit       text,
  quantity   numeric,
  bills      integer,
  revenue    numeric,
  cost       numeric,
  profit     numeric
)
language sql stable security definer set search_path = public as $$
  with lines as (
    select si.product_id, si.product_name, si.unit, si.quantity, s.sale_id,
           case when s.subtotal > 0 then si.subtotal * s.total_amount / s.subtotal else 0 end as revenue,
           si.unit_cost * si.quantity as cost
    from sale_items si
    join sales s on s.sale_id = si.sale_id
    where s.status = 'completed'
      and s.sale_date >= (p_from::timestamp at time zone 'Asia/Bangkok')
      and s.sale_date <  ((p_to + 1)::timestamp at time zone 'Asia/Bangkok')
  )
  select l.product_id,
         coalesce(max(p.name), max(l.product_name)),
         coalesce(max(p.category), ''),
         max(l.unit),
         sum(l.quantity),
         count(distinct l.sale_id)::integer,
         round(sum(l.revenue), 2),
         round(sum(l.cost), 2),
         round(sum(l.revenue), 2) - round(sum(l.cost), 2)
  from lines l
  left join products p on p.product_id = l.product_id
  group by l.product_id
  order by 7 desc;
$$;

-- Only the functions above may change data.
grant execute on function save_product(bigint, text, text, text, numeric, numeric, numeric, text, numeric) to anon, authenticated;
grant execute on function archive_product(bigint) to anon, authenticated;
grant execute on function receive_stock(bigint, numeric, numeric, text) to anon, authenticated;
grant execute on function adjust_stock(bigint, numeric, text) to anon, authenticated;
grant execute on function process_checkout(jsonb, text, numeric) to anon, authenticated;
grant execute on function void_sale(bigint) to anon, authenticated;
grant execute on function income_summary(date, date, text) to anon, authenticated;
grant execute on function restore_product(bigint) to anon, authenticated;
grant execute on function rename_category(text, text) to anon, authenticated;
grant execute on function remove_stock(bigint, numeric, text, text) to anon, authenticated;
grant execute on function receive_stock_batch(jsonb, text) to anon, authenticated;
grant execute on function stock_report(date, date) to anon, authenticated;
grant execute on function set_product_image(bigint, text) to anon, authenticated;
grant execute on function product_sales(date, date) to anon, authenticated;
