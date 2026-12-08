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
  reason      text not null check (reason in ('sale', 'void', 'receive', 'adjust', 'create')),
  sale_id     bigint references sales (sale_id),
  note        text,
  created_at  timestamptz not null default now()
);
create index if not exists stock_movements_product_idx on stock_movements (product_id, created_at);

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
      insert into stock_movements (product_id, change, reason) values (v_id, p_initial_stock, 'create');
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
  insert into stock_movements (product_id, change, reason, note)
  values (p_product_id, p_quantity, 'receive', p_note);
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
  v_old numeric;
begin
  if p_counted is null or p_counted < 0 then
    raise exception 'จำนวนต้องไม่ติดลบ';
  end if;
  select stock_quantity into v_old from products where product_id = p_product_id for update;
  if v_old is null then
    raise exception 'ไม่พบสินค้า';
  end if;
  if p_counted <> v_old then
    update products set stock_quantity = p_counted, updated_at = now() where product_id = p_product_id;
    insert into stock_movements (product_id, change, reason, note)
    values (p_product_id, p_counted - v_old, 'adjust', p_note);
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

    insert into stock_movements (product_id, change, reason, sale_id)
    values (v_prod.product_id, -v_item.quantity, 'sale', v_sale_id);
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
begin
  select status into v_status from sales where sale_id = p_sale_id for update;
  if v_status is null then
    raise exception 'ไม่พบรายการขาย';
  end if;
  if v_status = 'voided' then
    raise exception 'รายการนี้ถูกยกเลิกไปแล้ว';
  end if;

  for v_item in
    select product_id, sum(quantity) as quantity from sale_items
    where sale_id = p_sale_id group by product_id order by product_id
  loop
    update products set stock_quantity = stock_quantity + v_item.quantity, updated_at = now()
    where product_id = v_item.product_id;
    insert into stock_movements (product_id, change, reason, sale_id)
    values (v_item.product_id, v_item.quantity, 'void', p_sale_id);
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

-- Only the functions above may change data.
grant execute on function save_product(bigint, text, text, text, numeric, numeric, numeric, text, numeric) to anon, authenticated;
grant execute on function archive_product(bigint) to anon, authenticated;
grant execute on function receive_stock(bigint, numeric, numeric, text) to anon, authenticated;
grant execute on function adjust_stock(bigint, numeric, text) to anon, authenticated;
grant execute on function process_checkout(jsonb, text, numeric) to anon, authenticated;
grant execute on function void_sale(bigint) to anon, authenticated;
grant execute on function income_summary(date, date, text) to anon, authenticated;
