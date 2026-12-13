-- =====================================================================
-- Stock & Sales — database schema for Supabase (PostgreSQL)
-- Supabase: SQL Editor → paste this whole file → Run. Safe to re-run:
-- that is how every update is applied.
--
-- Design:
--   * Money is numeric(12,2), quantities numeric(12,3): no float rounding.
--   * Every stock change goes through a function and is logged in
--     stock_movements, so stock can always be explained.
--   * Each sale stores the price AND cost at the moment of sale, so
--     daily/monthly profit stays correct after prices change.
--   * Days are counted in Thai time (Asia/Bangkok).
--   * v5: everyone signs in (Supabase Auth). Tables cannot be read or
--     written directly by the app or the website at all: every read and
--     every write is one of the functions below, and each function checks
--     who is calling, which shop they belong to and what they may do.
--   * v5: every row belongs to a shop (store_id), so one database can
--     serve several shops later without rebuilding.
--   * v6: receipts (number from the phone) and split cash/transfer payment.
--   * v7: bills kept on the phone while offline are sent later and always
--     accepted (check_note tells the owner what to look at); shifts with
--     cash drawer count.
--   * v8: VAT. Shelf prices include VAT; each bill keeps its VAT split.
--     Receipts, or abbreviated tax invoices once the Revenue Department has
--     approved the shop's POS (a switch in shop settings), and full tax
--     invoices on request.
--   * v9: refunds (some or all of a bill, money and stock back, counted on
--     the day of the refund) and products with barcode, "track stock" and
--     how the tile looks on the sell screen.
--   * v10: branches. Price and stock per branch (branch_stock); bills,
--     shifts, refunds, stock moves, devices and tax invoices belong to a
--     branch; each branch has its own receipt and tax details. Staff work
--     at one branch; the main branch runs products, prices and stock for
--     all. Calls take p_branch (null = the caller's own branch).
--   * v11: the main branch is also the warehouse. Other branches get goods
--     only from it (transfer_stock): what a branch receives leaves the
--     main branch's stock. branch_overview feeds the branch cards.
-- =====================================================================

create table if not exists products (
  product_id     bigint generated always as identity primary key,
  sku            text,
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
-- Reasons: sale/void/refund (from sales), receive, adjust (stock count), create (first stock),
-- and stock taken out: waste (spoiled/expired), use (own use), lost, return (back to supplier).
-- The list of allowed reasons is set once, further down (v11 added transfers).

-- Added in v4: product photo (public URL in Supabase Storage).
alter table products add column if not exists image_url text;

-- =====================================================================
-- v5: shops, people and permissions
-- =====================================================================

-- Internal helpers live in "private", which the API never exposes.
create schema if not exists private;

create table if not exists stores (
  store_id   bigint generated by default as identity primary key,
  name       text not null check (length(trim(name)) between 1 and 80),
  created_at timestamptz not null default now()
);
insert into stores (store_id, name) values (1, 'ร้านของฉัน') on conflict (store_id) do nothing;
select setval(pg_get_serial_sequence('stores', 'store_id'), greatest((select max(store_id) from stores), 1));

-- Every row belongs to a shop. Rows made before v5 belong to shop 1.
alter table products        add column if not exists store_id bigint not null default 1 references stores (store_id);
alter table sales           add column if not exists store_id bigint not null default 1 references stores (store_id);
alter table sale_items      add column if not exists store_id bigint not null default 1 references stores (store_id);
alter table stock_movements add column if not exists store_id bigint not null default 1 references stores (store_id);
alter table products        alter column store_id drop default;
alter table sales           alter column store_id drop default;
alter table sale_items      alter column store_id drop default;
alter table stock_movements alter column store_id drop default;
create index if not exists products_store_idx on products (store_id, name);
create index if not exists sales_store_date_idx on sales (store_id, sale_date);
create index if not exists stock_movements_store_date_idx on stock_movements (store_id, created_at);

-- A SKU is unique inside one shop, not across shops.
alter table products drop constraint if exists products_sku_key;
create unique index if not exists products_store_sku_key on products (store_id, sku) where sku is not null;

-- People who may use the system. Sign-in itself is Supabase Auth (auth.users);
-- this table says which shop they belong to and what they may do.
-- Staff sign in with a username + PIN; behind it is the email <username>@staff.local.
create table if not exists staff (
  user_id           uuid primary key references auth.users (id) on delete cascade,
  store_id          bigint not null references stores (store_id),
  username          text not null unique check (username ~ '^[a-z0-9_.@+-]{3,80}$'),
  display_name      text not null check (length(trim(display_name)) between 1 and 60),
  role              text not null default 'staff' check (role in ('owner', 'staff')),
  can_void          boolean not null default false, -- cancel a bill that is already saved
  can_receive       boolean not null default true,  -- goods in
  can_adjust        boolean not null default false, -- stock count, waste, own use, lost, return
  can_edit_products boolean not null default false, -- add/edit/hide products, prices, photos
  can_view_history  boolean not null default true,  -- stock history and buy list
  can_view_reports  boolean not null default false, -- sales, cost and profit
  is_active         boolean not null default true,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);
create index if not exists staff_store_idx on staff (store_id);

-- Who did it.
alter table sales           add column if not exists created_by uuid references auth.users (id) on delete set null;
alter table sales           add column if not exists voided_by  uuid references auth.users (id) on delete set null;
alter table stock_movements add column if not exists created_by uuid references auth.users (id) on delete set null;

-- =====================================================================
-- v6: receipts and split payment
-- =====================================================================

-- What the shop prints at the top and bottom of a receipt.
alter table stores add column if not exists receipt_name    text;
alter table stores add column if not exists receipt_address text;
alter table stores add column if not exists receipt_phone   text;
alter table stores add column if not exists receipt_footer  text;

-- A bill can be paid partly in cash and partly by transfer.
-- payment_method: cash, transfer, or mixed (both).
alter table sales add column if not exists cash_amount     numeric(12,2);
alter table sales add column if not exists transfer_amount numeric(12,2);
update sales set
  cash_amount     = case when payment_method = 'cash' then total_amount else 0 end,
  transfer_amount = case when payment_method = 'transfer' then total_amount else 0 end
where cash_amount is null or transfer_amount is null;
alter table sales alter column cash_amount set default 0;
alter table sales alter column cash_amount set not null;
alter table sales alter column transfer_amount set default 0;
alter table sales alter column transfer_amount set not null;
alter table sales drop constraint if exists sales_payment_method_check;
alter table sales add constraint sales_payment_method_check check (payment_method in ('cash', 'transfer', 'mixed'));
alter table sales drop constraint if exists sales_payment_split_check;
alter table sales add constraint sales_payment_split_check
  check (cash_amount >= 0 and transfer_amount >= 0 and cash_amount + transfer_amount = total_amount);

-- Money the customer handed over (for the change line on the receipt).
alter table sales add column if not exists cash_received numeric(12,2);

-- Receipt number from the phone: <phone tag>-<running number>, e.g. K7Q2-000123.
-- client_id: the phone's own id for the bill; sending it twice saves it once.
alter table sales add column if not exists receipt_no text;
alter table sales add column if not exists client_id  uuid;
create unique index if not exists sales_store_receipt_key on sales (store_id, receipt_no) where receipt_no is not null;
create unique index if not exists sales_client_key on sales (client_id) where client_id is not null;

-- =====================================================================
-- v7: selling without internet, and shifts (cash drawer)
-- =====================================================================

-- A shift belongs to one phone (one cash drawer). Opened with the float,
-- closed with the cash counted. client_id comes from the phone, so a shift
-- opened offline is saved once however often it is sent.
create table if not exists shifts (
  shift_id      bigint generated always as identity primary key,
  store_id      bigint not null references stores (store_id),
  client_id     uuid not null unique,
  device_tag    text,
  opened_by     uuid references auth.users (id) on delete set null,
  opened_at     timestamptz not null,
  opening_cash  numeric(12,2) not null check (opening_cash >= 0),
  closed_by     uuid references auth.users (id) on delete set null,
  closed_at     timestamptz,
  counted_cash  numeric(12,2) check (counted_cash >= 0),
  expected_cash numeric(12,2),
  note          text,
  created_at    timestamptz not null default now()
);
create index if not exists shifts_store_opened_idx on shifts (store_id, opened_at);

-- Cash put into or taken out of the drawer during a shift (not sales).
create table if not exists shift_cash_moves (
  move_id    bigint generated always as identity primary key,
  store_id   bigint not null references stores (store_id),
  shift_id   bigint not null references shifts (shift_id) on delete cascade,
  client_id  uuid not null unique,
  kind       text not null check (kind in ('in', 'out')),
  amount     numeric(12,2) not null check (amount > 0),
  note       text,
  moved_at   timestamptz not null,
  created_by uuid references auth.users (id) on delete set null
);
create index if not exists shift_cash_moves_shift_idx on shift_cash_moves (shift_id);

alter table shifts           enable row level security;
alter table shift_cash_moves enable row level security;

alter table sales add column if not exists shift_id    bigint references shifts (shift_id);
-- Sold while the phone had no internet: sale_date is the phone's time and
-- received_at is when the bill reached the database.
alter table sales add column if not exists offline     boolean not null default false;
alter table sales add column if not exists received_at timestamptz not null default now();
-- Something the owner should look at, e.g. "สต็อกไม่พอ" or "ราคาไม่ตรง".
alter table sales add column if not exists check_note  text;
create index if not exists sales_shift_idx on sales (shift_id);

-- An offline sale can take stock below zero (the goods were on the shelf but
-- the count was wrong). Everything else still refuses to go below zero.
alter table products drop constraint if exists products_stock_quantity_check;

-- =====================================================================
-- v8: VAT
-- =====================================================================

-- The shop's tax details. Prices on the shelf include VAT.
-- tax_invoice: print "ใบกำกับภาษีอย่างย่อ" instead of "ใบเสร็จรับเงิน".
-- Only once the Revenue Department has approved the shop's POS and given
-- each selling device a machine number (pos_devices.machine_no).
alter table stores add column if not exists vat_registered boolean not null default false;
alter table stores add column if not exists vat_rate       numeric(5,2) not null default 7;
alter table stores add column if not exists tax_id         text;
alter table stores add column if not exists branch_no      text not null default '00000';
alter table stores add column if not exists tax_invoice    boolean not null default false;
alter table stores drop constraint if exists stores_vat_rate_check;
alter table stores add constraint stores_vat_rate_check check (vat_rate >= 0 and vat_rate <= 30);
alter table stores drop constraint if exists stores_tax_id_check;
alter table stores add constraint stores_tax_id_check check (tax_id ~ '^[0-9]{13}$');
alter table stores drop constraint if exists stores_branch_no_check;
alter table stores add constraint stores_branch_no_check check (branch_no ~ '^[0-9]{5}$');

-- Phones and tablets that sell. tag is the first part of their receipt
-- numbers; machine_no is the number the Revenue Department gives each one.
create table if not exists pos_devices (
  store_id   bigint not null references stores (store_id),
  tag        text not null check (tag ~ '^[A-Z0-9]{2,8}$'),
  name       text check (length(name) <= 40),
  machine_no text check (length(machine_no) between 1 and 30),
  first_seen timestamptz not null default now(),
  last_seen  timestamptz not null default now(),
  primary key (store_id, tag)
);
alter table pos_devices enable row level security;

-- Goods sold without VAT (e.g. fresh vegetables, eggs, rice).
alter table products   add column if not exists vat_exempt boolean not null default false;
alter table sale_items add column if not exists vat_exempt boolean not null default false;

-- Each bill keeps its VAT split as it was sold:
--   total_amount = vat_base + vat_amount + exempt_amount.
-- vat_rate is null on bills sold while the shop was not VAT registered
-- (and on bills from before v8).
-- doc_kind: what was printed. pos_no: the device's machine number.
alter table sales add column if not exists vat_rate      numeric(5,2);
alter table sales add column if not exists vat_base      numeric(12,2) not null default 0;
alter table sales add column if not exists vat_amount    numeric(12,2) not null default 0;
alter table sales add column if not exists exempt_amount numeric(12,2) not null default 0;
alter table sales add column if not exists doc_kind      text not null default 'receipt';
alter table sales add column if not exists pos_no        text;
alter table sales drop constraint if exists sales_doc_kind_check;
alter table sales add constraint sales_doc_kind_check check (doc_kind in ('receipt', 'abb_tax_invoice'));
alter table sales drop constraint if exists sales_vat_split_check;
alter table sales add constraint sales_vat_split_check
  check (vat_rate is null or vat_base + vat_amount + exempt_amount = total_amount);

-- Full tax invoices, made for a customer who asks (name, address, tax ID).
-- Numbered per shop and year: <year>-<running>, e.g. 2569-00001 (Thai year).
-- A wrong one is cancelled and a new one made; the cancelled one stays.
create table if not exists tax_invoices (
  invoice_id    bigint generated always as identity primary key,
  store_id      bigint not null references stores (store_id),
  sale_id       bigint not null references sales (sale_id),
  invoice_no    text not null,
  buyer_name    text not null check (length(buyer_name) between 1 and 120),
  buyer_address text not null check (length(buyer_address) between 1 and 300),
  buyer_tax_id  text check (buyer_tax_id ~ '^[0-9]{13}$'),
  buyer_branch  text check (buyer_branch ~ '^[0-9]{5}$'),
  issued_at     timestamptz not null default now(),
  issued_by     uuid references auth.users (id) on delete set null,
  cancelled_at  timestamptz,
  cancelled_by  uuid references auth.users (id) on delete set null,
  replaces      bigint references tax_invoices (invoice_id),
  unique (store_id, invoice_no)
);
create unique index if not exists tax_invoices_live_key on tax_invoices (sale_id) where cancelled_at is null;
-- The seller as printed: a reprint shows the same details even after the
-- shop moves or changes branch.
alter table tax_invoices add column if not exists seller_name    text;
alter table tax_invoices add column if not exists seller_address text;
alter table tax_invoices add column if not exists seller_tax_id  text;
alter table tax_invoices add column if not exists seller_branch  text;
alter table tax_invoices add column if not exists cancel_reason  text;
-- One machine number belongs to one device.
create unique index if not exists pos_devices_machine_key on pos_devices (store_id, machine_no) where machine_no is not null;
alter table tax_invoices enable row level security;

-- ---------------------------------------------------------------------
-- v9: products with barcode, stock tracking switch and sell-screen tile;
-- refunds.
-- ---------------------------------------------------------------------
alter table products add column if not exists barcode     text;
-- false: sold without counting stock (e.g. ice, bags, services)
alter table products add column if not exists track_stock boolean not null default true;
-- Sell-screen tile: a colour and shape, or the photo. Products that already
-- had a photo keep showing it.
alter table products add column if not exists tile_mode   text;
update products set tile_mode = case when image_url is not null then 'image' else 'color' end where tile_mode is null;
alter table products alter column tile_mode set default 'color';
alter table products alter column tile_mode set not null;
alter table products add column if not exists tile_color  text;
alter table products add column if not exists tile_shape  text not null default 'square';
alter table products drop constraint if exists products_barcode_check;
alter table products add constraint products_barcode_check check (barcode ~ '^[0-9A-Za-z._-]{3,48}$');
alter table products drop constraint if exists products_tile_mode_check;
alter table products add constraint products_tile_mode_check check (tile_mode in ('color', 'image'));
alter table products drop constraint if exists products_tile_color_check;
alter table products add constraint products_tile_color_check
  check (tile_color in ('grey', 'red', 'orange', 'amber', 'green', 'teal', 'blue', 'violet'));
alter table products drop constraint if exists products_tile_shape_check;
alter table products add constraint products_tile_shape_check
  check (tile_shape in ('square', 'circle', 'diamond', 'hexagon'));
create unique index if not exists products_store_barcode_key on products (store_id, barcode) where barcode is not null;

-- A refund gives back some or all of one bill. It is counted on the day it
-- happens (money leaves the drawer that day); the bill itself stays as sold.
create table if not exists refunds (
  refund_id       bigint generated always as identity primary key,
  store_id        bigint not null references stores (store_id),
  sale_id         bigint not null references sales (sale_id),
  client_id       uuid unique,
  refunded_at     timestamptz not null default now(),
  created_by      uuid references auth.users (id) on delete set null,
  shift_id        bigint references shifts (shift_id),
  reason          text,
  amount          numeric(12,2) not null check (amount >= 0),
  cost_amount     numeric(12,2) not null default 0,
  cash_amount     numeric(12,2) not null default 0 check (cash_amount >= 0),
  transfer_amount numeric(12,2) not null default 0 check (transfer_amount >= 0),
  vat_base        numeric(12,2) not null default 0,
  vat_amount      numeric(12,2) not null default 0,
  exempt_amount   numeric(12,2) not null default 0,
  check (cash_amount + transfer_amount = amount)
);
create index if not exists refunds_sale_idx on refunds (sale_id);
create index if not exists refunds_store_date_idx on refunds (store_id, refunded_at);
create index if not exists refunds_shift_idx on refunds (shift_id);

create table if not exists refund_items (
  refund_item_id bigint generated always as identity primary key,
  store_id       bigint not null references stores (store_id),
  refund_id      bigint not null references refunds (refund_id) on delete cascade,
  sale_item_id   bigint not null references sale_items (sale_item_id),
  product_id     bigint not null references products (product_id),
  quantity       numeric(12,3) not null check (quantity > 0),
  amount         numeric(12,2) not null,
  unit_cost      numeric(12,2) not null default 0
);
create index if not exists refund_items_refund_idx on refund_items (refund_id);
create index if not exists refund_items_sale_item_idx on refund_items (sale_item_id);
alter table refunds      enable row level security;
alter table refund_items enable row level security;

alter table sales add column if not exists refunded_amount numeric(12,2) not null default 0;

-- =====================================================================
-- v10: branches
-- =====================================================================
-- A shop has one main branch (สาขาหลัก) and any number of other branches.
-- The main branch looks after products, prices and stock of every branch;
-- staff of another branch sell there and see only that branch.
-- Each branch has its own seller details for receipts and tax (it may be a
-- separate taxpayer), its own prices and its own stock.
-- Everything made before v10 belongs to the main branch.
create table if not exists branches (
  branch_id       bigint generated always as identity primary key,
  store_id        bigint not null references stores (store_id),
  name            text not null check (length(trim(name)) between 1 and 60),
  is_main         boolean not null default false,
  is_active       boolean not null default true,
  receipt_name    text,
  receipt_address text,
  receipt_phone   text,
  receipt_footer  text,
  vat_registered  boolean not null default false,
  vat_rate        numeric(5,2) not null default 7 check (vat_rate >= 0 and vat_rate <= 30),
  tax_id          text check (tax_id ~ '^[0-9]{13}$'),
  branch_no       text not null default '00000' check (branch_no ~ '^[0-9]{5}$'),
  tax_invoice     boolean not null default false,
  created_at      timestamptz not null default now(),
  updated_at      timestamptz not null default now(),
  check (is_active or not is_main)
);
create unique index if not exists branches_one_main on branches (store_id) where is_main;
create unique index if not exists branches_store_name_key on branches (store_id, lower(trim(name)));
create unique index if not exists branches_taxpayer_key on branches (store_id, tax_id, branch_no) where tax_id is not null;
alter table branches enable row level security;

-- The main branch takes over the shop's receipt and tax settings.
insert into branches (store_id, name, is_main, receipt_name, receipt_address, receipt_phone, receipt_footer,
                      vat_registered, vat_rate, tax_id, branch_no, tax_invoice)
select s.store_id, 'สาขาหลัก', true, s.receipt_name, s.receipt_address, s.receipt_phone, s.receipt_footer,
       s.vat_registered, s.vat_rate, s.tax_id, s.branch_no, s.tax_invoice
from stores s
where not exists (select 1 from branches b where b.store_id = s.store_id and b.is_main);

-- From v10 these stores columns are no longer read or written; the branch
-- has them. They are kept so nothing is lost.
comment on column stores.receipt_name is 'v10: moved to branches';
comment on column stores.tax_id is 'v10: moved to branches';

-- Price and stock of each product at each branch. Every product has a row
-- at every branch (made when either is added). is_sold false: not on that
-- branch's sell screen. Stock may go below zero only through offline bills.
create table if not exists branch_stock (
  branch_id      bigint not null references branches (branch_id),
  product_id     bigint not null references products (product_id),
  store_id       bigint not null references stores (store_id),
  price          numeric(12,2) not null check (price >= 0),
  cost_price     numeric(12,2) not null default 0 check (cost_price >= 0),
  stock_quantity numeric(12,3) not null default 0,
  low_stock_at   numeric(12,3) not null default 5 check (low_stock_at >= 0),
  is_sold        boolean not null default true,
  updated_at     timestamptz not null default now(),
  primary key (branch_id, product_id)
);
create index if not exists branch_stock_product_idx on branch_stock (product_id);
alter table branch_stock enable row level security;

-- Stock, prices and costs so far become the main branch's.
insert into branch_stock (branch_id, product_id, store_id, price, cost_price, stock_quantity, low_stock_at)
select b.branch_id, p.product_id, p.store_id, p.price, p.cost_price, p.stock_quantity, p.low_stock_at
from products p join branches b on b.store_id = p.store_id and b.is_main
on conflict (branch_id, product_id) do nothing;
-- Every product at every branch (a repair; normally nothing is missing):
-- the main branch's price, cost and switch, no stock.
insert into branch_stock (branch_id, product_id, store_id, price, cost_price, stock_quantity, low_stock_at, is_sold)
select b.branch_id, p.product_id, p.store_id, coalesce(m.price, p.price), coalesce(m.cost_price, p.cost_price), 0,
       coalesce(m.low_stock_at, p.low_stock_at), coalesce(m.is_sold, true)
from products p
join branches b on b.store_id = p.store_id
left join branches mb on mb.store_id = p.store_id and mb.is_main
left join branch_stock m on m.branch_id = mb.branch_id and m.product_id = p.product_id
on conflict (branch_id, product_id) do nothing;

-- From v10 products.price, cost_price, stock_quantity and low_stock_at are
-- only what the product was added with; the live values are in branch_stock.
comment on column products.stock_quantity is 'v10: per branch in branch_stock';
comment on column products.price is 'v10: starting price; per branch in branch_stock';

-- A product added to the shop gets a row at every branch: its price
-- everywhere, its first stock at the main branch.
create or replace function private.product_to_branches() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  -- one at a time with save_branch, so a branch made meanwhile is not missed
  perform pg_advisory_xact_lock(hashtext('branches'), new.store_id::int);
  insert into branch_stock (branch_id, product_id, store_id, price, cost_price, stock_quantity, low_stock_at)
  select b.branch_id, new.product_id, new.store_id, new.price, new.cost_price,
         case when b.is_main then new.stock_quantity else 0 end, new.low_stock_at
  from branches b where b.store_id = new.store_id
  on conflict (branch_id, product_id) do nothing;
  return new;
end $$;
drop trigger if exists product_to_branches on products;
create trigger product_to_branches after insert on products
  for each row execute function private.product_to_branches();

-- A new shop gets its main branch.
create or replace function private.store_main_branch() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into branches (store_id, name, is_main) values (new.store_id, 'สาขาหลัก', true);
  return new;
end $$;
drop trigger if exists store_main_branch on stores;
create trigger store_main_branch after insert on stores
  for each row execute function private.store_main_branch();

-- Which branch each person works at, and where each thing happened.
do $$
declare
  t text;
begin
  foreach t in array array['staff', 'sales', 'refunds', 'shifts', 'stock_movements', 'pos_devices', 'tax_invoices'] loop
    execute format('alter table %I add column if not exists branch_id bigint references branches (branch_id)', t);
    execute format('update %I x set branch_id = b.branch_id from branches b
                    where b.store_id = x.store_id and b.is_main and x.branch_id is null', t);
    execute format('alter table %I alter column branch_id set not null', t);
  end loop;
end $$;
create index if not exists staff_branch_idx on staff (branch_id);
create index if not exists sales_branch_date_idx on sales (branch_id, sale_date);
create index if not exists refunds_branch_date_idx on refunds (branch_id, refunded_at);
create index if not exists shifts_branch_opened_idx on shifts (branch_id, opened_at);
create index if not exists stock_movements_branch_idx on stock_movements (branch_id, product_id, created_at);

-- v11: goods sent from the main branch to another branch: one move out at
-- the main branch (transfer_out) and one in at the other (transfer_in),
-- each naming the other branch.
alter table stock_movements add column if not exists other_branch_id bigint references branches (branch_id);
alter table stock_movements drop constraint if exists stock_movements_reason_check;
alter table stock_movements add constraint stock_movements_reason_check
  check (reason in ('sale', 'void', 'refund', 'receive', 'adjust', 'create', 'waste', 'use', 'lost', 'return',
                    'transfer_in', 'transfer_out'));

-- One row per transfer, so the same transfer sent twice (a retry after a
-- slow answer) is saved once: client_id comes from the screen that sent it.
create table if not exists stock_transfers (
  transfer_id  bigint generated always as identity primary key,
  store_id     bigint not null references stores (store_id),
  client_id    uuid not null,
  from_branch  bigint not null references branches (branch_id),
  to_branch    bigint not null references branches (branch_id),
  items        integer not null,
  created_by   uuid references auth.users (id) on delete set null,
  created_at   timestamptz not null default now(),
  unique (store_id, client_id)
);
alter table stock_transfers enable row level security;

-- People added without a branch (the Edge Function "admin-users") start
-- at the main branch; the owner can move them.
create or replace function private.staff_default_branch() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.branch_id is null then
    select branch_id into new.branch_id from branches where store_id = new.store_id and is_main;
  elsif not exists (select 1 from branches where branch_id = new.branch_id and store_id = new.store_id) then
    raise exception 'ไม่พบสาขานี้';
  end if;
  return new;
end $$;
drop trigger if exists staff_default_branch on staff;
create trigger staff_default_branch before insert or update of branch_id on staff
  for each row execute function private.staff_default_branch();

-- Full tax invoices are numbered per branch (each may be its own taxpayer).
alter table tax_invoices drop constraint if exists tax_invoices_store_id_invoice_no_key;
create unique index if not exists tax_invoices_branch_no_key on tax_invoices (branch_id, invoice_no);

-- The signed-in caller, or an error when they are not an active member of a shop.
create or replace function private.me() returns staff
language plpgsql stable security definer set search_path = public as $$
declare
  v staff;
begin
  -- v10: a branch that is switched off cannot be used by its staff
  select s.* into v from staff s join branches b on b.branch_id = s.branch_id
  where s.user_id = auth.uid() and s.is_active and b.is_active;
  if not found then
    raise exception 'ไม่มีสิทธิ์ใช้งาน กรุณาเข้าสู่ระบบ' using errcode = '42501';
  end if;
  return v;
end $$;

-- v10: true when v works at the main branch (the owner always counts as main).
create or replace function private.at_main(v staff) returns boolean
language sql stable security definer set search_path = public as $$
  select v.role = 'owner' or exists (select 1 from branches b where b.branch_id = v.branch_id and b.is_main);
$$;

-- True when the caller may do p_perm. The owner may do everything.
-- v10: goods in, stock counts and products/prices are the main branch's
-- job; staff of other branches never get them, whatever their switches say.
create or replace function private.allowed(v staff, p_perm text) returns boolean
language sql stable security definer set search_path = public as $$
  select v.role = 'owner' or (case p_perm
    when 'sell'          then true
    when 'void'          then v.can_void
    when 'receive'       then v.can_receive
    when 'adjust'        then v.can_adjust
    when 'edit_products' then v.can_edit_products
    when 'history'       then v.can_view_history
    when 'reports'       then v.can_view_reports
    when 'owner'         then false
    else false
  end and (p_perm not in ('receive', 'adjust', 'edit_products') or private.at_main(v)));
$$;

-- The caller, after checking they may do p_perm.
create or replace function private.need(p_perm text) returns staff
language plpgsql stable security definer set search_path = public as $$
declare
  v staff := private.me();
begin
  if not private.allowed(v, p_perm) then
    raise exception 'บัญชีนี้ไม่มีสิทธิ์ทำรายการนี้' using errcode = '42501';
  end if;
  return v;
end $$;

-- v10: may v see and work on branch p_branch? Their own branch always;
-- the owner and main-branch staff every branch of their shop.
create or replace function private.sees_branch(v staff, p_branch bigint) returns boolean
language sql stable security definer set search_path = public as $$
  select p_branch = v.branch_id
      or (private.at_main(v) and exists (select 1 from branches b where b.branch_id = p_branch and b.store_id = v.store_id));
$$;

-- v10: the branch a call works on. Null: the caller's own. 0 (only where
-- p_all_ok): every branch, returned as null. Anything else must be a
-- branch the caller may see.
create or replace function private.branch_for(v staff, p_branch bigint, p_all_ok boolean default false)
returns bigint
language plpgsql stable security definer set search_path = public as $$
begin
  if p_branch is null then
    return v.branch_id;
  end if;
  if p_branch = 0 and p_all_ok and private.at_main(v) then
    return null;
  end if;
  if not private.sees_branch(v, p_branch) then
    raise exception 'ไม่มีสิทธิ์ดูข้อมูลสาขานี้' using errcode = '42501';
  end if;
  return p_branch;
end $$;

-- A branch id sent as text in a jsonb (null when left out).
create or replace function private.branch_key(p jsonb) returns bigint
language plpgsql immutable as $$
begin
  return nullif(p->>'branch_id', '')::bigint;
exception when others then
  raise exception 'รหัสสาขาไม่ถูกต้อง';
end $$;

-- For Storage rules: may the caller change photos of shop p_store?
create or replace function private.can_edit_photos(p_folder text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from staff s
    where s.user_id = auth.uid() and s.is_active
      and private.allowed(s, 'edit_products')
      and (p_folder = 's' || s.store_id
           -- photos saved before v5 (folder p<product id>) belong to shop 1
           or (s.store_id = 1 and p_folder ~ '^p[0-9]+$'))
  );
$$;

-- Text from the phone: trimmed, empty → null, refused when too long.
create or replace function private.clean(p_text text, p_max integer, p_label text) returns text
language plpgsql immutable as $$
begin
  if p_text is null or trim(p_text) = '' then
    return null;
  end if;
  if length(trim(p_text)) > p_max then
    raise exception '% ยาวเกิน % ตัวอักษร', p_label, p_max;
  end if;
  return trim(p_text);
end $$;

-- A quantity from the phone: positive (or zero when allowed) and not absurd.
create or replace function private.check_qty(p_qty numeric, p_allow_zero boolean default false) returns numeric
language plpgsql immutable as $$
begin
  if p_qty is null or p_qty < 0 or (p_qty = 0 and not p_allow_zero) then
    raise exception 'จำนวนต้องมากกว่า 0';
  end if;
  if p_qty > 1000000 then
    raise exception 'จำนวนมากเกินไป';
  end if;
  return round(p_qty, 3);
end $$;

create or replace function private.check_money(p_amount numeric, p_label text) returns numeric
language plpgsql immutable as $$
begin
  if p_amount is null or p_amount < 0 then
    raise exception '% ต้องไม่ติดลบ', p_label;
  end if;
  if p_amount > 10000000 then
    raise exception '% มากเกินไป', p_label;
  end if;
  return round(p_amount, 2);
end $$;

-- A 13-digit Thai tax ID (spaces and dashes are dropped), checked with its
-- check digit so a mistyped number is caught. Empty → null.
create or replace function private.tax_id(p_text text, p_label text) returns text
language plpgsql immutable as $$
declare
  v   text := regexp_replace(coalesce(p_text, ''), '[\s-]', '', 'g');
  sum integer := 0;
begin
  if v = '' then
    return null;
  end if;
  if v !~ '^[0-9]{13}$' then
    raise exception '% ต้องเป็นตัวเลข 13 หลัก', p_label;
  end if;
  for i in 1..12 loop
    sum := sum + substr(v, i, 1)::integer * (14 - i);
  end loop;
  if (11 - sum % 11) % 10 <> substr(v, 13, 1)::integer then
    raise exception '% ไม่ถูกต้อง กรุณาตรวจอีกครั้ง', p_label;
  end if;
  return v;
end $$;

-- A 5-digit branch number; empty → 00000 (head office).
create or replace function private.branch_no(p_text text, p_label text) returns text
language plpgsql immutable as $$
declare
  v text := trim(coalesce(p_text, ''));
begin
  if v = '' then
    return '00000';
  end if;
  if v !~ '^[0-9]{1,5}$' then
    raise exception '% ต้องเป็นตัวเลขไม่เกิน 5 หลัก', p_label;
  end if;
  return lpad(v, 5, '0');
end $$;

-- ---------------------------------------------------------------------
-- Rate limit: runs before every API request (PostgREST pre-request).
-- Counts requests per signed-in user and per IP address per minute.
-- GET requests are read-only and cannot be counted; the app and the
-- website only use POST (every call is a function).
-- ---------------------------------------------------------------------
create table if not exists private.rate_hits (
  key    text not null,
  minute timestamptz not null,
  hits   integer not null default 1,
  primary key (key, minute)
);

create or replace function private.check_request() returns void
language plpgsql security definer set search_path = public as $$
declare
  v_method text := current_setting('request.method', true);
  v_ip     text := nullif(trim(split_part(
                     coalesce(nullif(current_setting('request.headers', true), '')::json->>'x-forwarded-for', ''), ',', 1)), '');
  v_user   text := nullif(current_setting('request.jwt.claims', true), '')::json->>'sub';
  v_minute timestamptz := date_trunc('minute', now());
  v_hits   integer;
begin
  if v_method is null or v_method in ('GET', 'HEAD', 'OPTIONS') then
    return;
  end if;
  -- PostgREST runs calls to read-only (stable) functions in a read-only
  -- transaction, where nothing can be written: count only the writes.
  if current_setting('transaction_read_only') = 'on' then
    return;
  end if;
  if v_user is not null then
    insert into private.rate_hits as r (key, minute) values ('u:' || v_user, v_minute)
    on conflict (key, minute) do update set hits = r.hits + 1
    returning hits into v_hits;
    if v_hits > 240 then
      raise sqlstate 'PGRST' using
        message = json_build_object('message', 'ใช้งานถี่เกินไป กรุณารอสักครู่')::text,
        detail = json_build_object('status', 429)::text;
    end if;
  end if;
  if v_ip is not null then
    insert into private.rate_hits as r (key, minute) values ('ip:' || v_ip, v_minute)
    on conflict (key, minute) do update set hits = r.hits + 1
    returning hits into v_hits;
    if v_hits > 600 then
      raise sqlstate 'PGRST' using
        message = json_build_object('message', 'ใช้งานถี่เกินไป กรุณารอสักครู่')::text,
        detail = json_build_object('status', 429)::text;
    end if;
  end if;
  -- Housekeeping now and then: counts older than an hour are useless.
  if random() < 0.01 then
    delete from private.rate_hits where minute < now() - interval '1 hour';
  end if;
end $$;

-- ---------------------------------------------------------------------
-- Access: nobody reads or writes tables directly (RLS on, no policies,
-- no grants). Every read and write is a function further down.
-- ---------------------------------------------------------------------
alter table stores          enable row level security;
alter table staff           enable row level security;
alter table products        enable row level security;
alter table sales           enable row level security;
alter table sale_items      enable row level security;
alter table stock_movements enable row level security;
alter table private.rate_hits enable row level security;

drop policy if exists read_all on products;
drop policy if exists read_all on sales;
drop policy if exists read_all on sale_items;
drop policy if exists read_all on stock_movements;

do $$
declare
  r text;
begin
  foreach r in array array['anon', 'authenticated'] loop
    if exists (select 1 from pg_roles where rolname = r) then
      execute format('revoke all on stores, staff, products, sales, sale_items, stock_movements, shifts, shift_cash_moves, pos_devices, tax_invoices, refunds, refund_items, branches, branch_stock, stock_transfers from %I', r);
      execute format('revoke all on all sequences in schema public from %I', r);
      execute format('revoke all on schema private from %I', r);
    end if;
  end loop;
end $$;

-- =====================================================================
-- Sign-in and people
-- =====================================================================

-- my_profile: who am I, which shop, what may I do. Null when this
-- account is not (or no longer) a member of any shop.
create or replace function my_profile() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'user_id', s.user_id,
    'username', s.username,
    'display_name', s.display_name,
    'role', s.role,
    'store_id', s.store_id,
    'store_name', st.name,
    -- v10: the branch this person works at; its details are on the receipt
    'branch_id', b.branch_id,
    'branch_name', b.name,
    'branch_main', b.is_main,
    'sees_all_branches', private.at_main(s),
    'receipt', jsonb_build_object(
      'name', coalesce(b.receipt_name, st.name), 'address', b.receipt_address,
      'phone', b.receipt_phone, 'footer', b.receipt_footer,
      'vat_registered', b.vat_registered, 'vat_rate', b.vat_rate,
      'tax_id', b.tax_id, 'branch_no', b.branch_no, 'tax_invoice', b.tax_invoice,
      -- machine number of each selling device, by receipt tag
      'machines', coalesce((
        select jsonb_object_agg(d.tag, d.machine_no) from pos_devices d
        where d.store_id = st.store_id and d.machine_no is not null
      ), '{}'::jsonb)
    ),
    'can_void', private.allowed(s, 'void'),
    'can_receive', private.allowed(s, 'receive'),
    'can_adjust', private.allowed(s, 'adjust'),
    'can_edit_products', private.allowed(s, 'edit_products'),
    'can_view_history', private.allowed(s, 'history'),
    'can_view_reports', private.allowed(s, 'reports')
  )
  from staff s join stores st on st.store_id = s.store_id join branches b on b.branch_id = s.branch_id
  where s.user_id = auth.uid() and s.is_active and b.is_active;
$$;

-- claim_owner: the very first account to sign in becomes the owner of
-- shop 1. Works only while shop 1 has no owner, and only for an account
-- the owner made himself in the Supabase dashboard (sign-ups are off).
create or replace function claim_owner(p_display_name text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid   uuid := auth.uid();
  v_email text;
begin
  if v_uid is null then
    raise exception 'กรุณาเข้าสู่ระบบ' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtext('claim_owner'));
  if exists (select 1 from staff where store_id = 1 and role = 'owner') then
    raise exception 'ร้านนี้มีเจ้าของแล้ว' using errcode = '42501';
  end if;
  if exists (select 1 from staff where user_id = v_uid) then
    raise exception 'บัญชีนี้เป็นพนักงานอยู่แล้ว' using errcode = '42501';
  end if;
  select lower(email) into v_email from auth.users where id = v_uid;
  insert into staff (user_id, store_id, username, display_name, role)
  values (v_uid, 1, coalesce(v_email, v_uid::text),
          coalesce(private.clean(p_display_name, 60, 'ชื่อ'), 'เจ้าของร้าน'), 'owner');
  return my_profile();
end $$;

-- staff_list: everyone in the owner's shop (for the people page).
create or replace function staff_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_me staff := private.need('owner');
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'user_id', s.user_id, 'username', s.username, 'display_name', s.display_name, 'role', s.role,
      'can_void', s.can_void, 'can_receive', s.can_receive, 'can_adjust', s.can_adjust,
      'can_edit_products', s.can_edit_products, 'can_view_history', s.can_view_history,
      'can_view_reports', s.can_view_reports, 'is_active', s.is_active, 'created_at', s.created_at,
      'last_sign_in_at', u.last_sign_in_at, 'branch_id', s.branch_id, 'branch_name', b.name
    ) order by s.role, s.display_name)
    from staff s left join auth.users u on u.id = s.user_id join branches b on b.branch_id = s.branch_id
    where s.store_id = v_me.store_id
  ), '[]'::jsonb);
end $$;

-- staff_update: change a person's name, permissions or switch them off.
-- (Adding people and setting PINs needs the Auth admin, so it is done by
-- the Edge Function "admin-users", which then calls this.)
-- v10: p_perms may carry "branch_id" to move a person to another branch.
create or replace function staff_update(
  p_user_id uuid, p_display_name text default null, p_perms jsonb default null, p_is_active boolean default null
) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_me     staff := private.need('owner');
  v_branch bigint := private.branch_key(p_perms);
begin
  if p_user_id = v_me.user_id and p_is_active is false then
    raise exception 'ปิดบัญชีของตัวเองไม่ได้';
  end if;
  if v_branch is not null and not exists (
    select 1 from branches where branch_id = v_branch and store_id = v_me.store_id and is_active
  ) then
    raise exception 'ไม่พบสาขานี้';
  end if;
  -- the drawer and the bills of an open shift stay with its branch
  if v_branch is not null and exists (
    select 1 from shifts h join staff s on s.user_id = h.opened_by
    where h.opened_by = p_user_id and h.closed_at is null and h.branch_id <> v_branch and s.store_id = v_me.store_id
  ) then
    raise exception 'พนักงานคนนี้ยังเปิดกะอยู่ ให้ปิดกะในแอพก่อนแล้วค่อยย้ายสาขา';
  end if;
  update staff set
    branch_id         = coalesce(v_branch, branch_id),
    display_name      = coalesce(private.clean(p_display_name, 60, 'ชื่อ'), display_name),
    can_void          = coalesce((p_perms->>'can_void')::boolean, can_void),
    can_receive       = coalesce((p_perms->>'can_receive')::boolean, can_receive),
    can_adjust        = coalesce((p_perms->>'can_adjust')::boolean, can_adjust),
    can_edit_products = coalesce((p_perms->>'can_edit_products')::boolean, can_edit_products),
    can_view_history  = coalesce((p_perms->>'can_view_history')::boolean, can_view_history),
    can_view_reports  = coalesce((p_perms->>'can_view_reports')::boolean, can_view_reports),
    is_active         = coalesce(p_is_active, is_active),
    updated_at        = now()
  where user_id = p_user_id and store_id = v_me.store_id and role = 'staff';
  if not found and p_user_id <> v_me.user_id then
    raise exception 'ไม่พบพนักงาน';
  end if;
  -- The owner may rename himself, nothing else.
  if p_user_id = v_me.user_id then
    update staff set display_name = coalesce(private.clean(p_display_name, 60, 'ชื่อ'), display_name),
                     updated_at = now()
    where user_id = v_me.user_id;
  end if;
end $$;

-- v10: the receipt and tax details of one branch, from p. Keys left out of
-- p stay as they are; an empty text clears it.
create or replace function private.save_branch_details(p_branch bigint, p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare
  v branches;
begin
  update branches set
    receipt_name    = case when p ? 'receipt_name' then private.clean(p->>'receipt_name', 80, 'ชื่อบนใบเสร็จ') else receipt_name end,
    receipt_address = case when p ? 'receipt_address' then private.clean(p->>'receipt_address', 200, 'ที่อยู่') else receipt_address end,
    receipt_phone   = case when p ? 'receipt_phone' then private.clean(p->>'receipt_phone', 40, 'เบอร์โทร') else receipt_phone end,
    receipt_footer  = case when p ? 'receipt_footer' then private.clean(p->>'receipt_footer', 200, 'ข้อความท้ายใบเสร็จ') else receipt_footer end,
    updated_at      = now()
  where branch_id = p_branch
  returning * into v;

  if p ? 'tax_id' then
    v.tax_id := private.tax_id(p->>'tax_id', 'เลขประจำตัวผู้เสียภาษี');
  end if;
  if p ? 'branch_no' then
    v.branch_no := private.branch_no(p->>'branch_no', 'เลขสาขา');
  end if;
  if p ? 'vat_rate' then
    begin
      v.vat_rate := (p->>'vat_rate')::numeric;
    exception when others then
      raise exception 'อัตรา VAT ไม่ถูกต้อง';
    end;
    if v.vat_rate is null or v.vat_rate < 0 or v.vat_rate > 30 then
      raise exception 'อัตรา VAT ไม่ถูกต้อง';
    end if;
    v.vat_rate := round(v.vat_rate, 2);
  end if;
  if p ? 'vat_registered' then
    v.vat_registered := coalesce((p->>'vat_registered')::boolean, false);
  end if;
  if p ? 'tax_invoice' then
    v.tax_invoice := coalesce((p->>'tax_invoice')::boolean, false);
  end if;
  if v.vat_registered and v.tax_id is null then
    raise exception 'ร้านที่จด VAT ต้องใส่เลขประจำตัวผู้เสียภาษี';
  end if;
  if v.vat_registered and v.vat_rate <= 0 then
    raise exception 'ร้านที่จด VAT ต้องมีอัตรา VAT มากกว่า 0';
  end if;
  if v.tax_invoice and not v.vat_registered then
    raise exception 'ต้องเปิด "ร้านจด VAT" ก่อนพิมพ์ใบกำกับภาษีอย่างย่อ';
  end if;
  -- One taxpayer numbers its full tax invoices per branch number: two
  -- branches with the same tax ID need different branch numbers.
  if v.tax_id is not null and exists (
    select 1 from branches o
    where o.store_id = v.store_id and o.branch_id <> v.branch_id and o.tax_id = v.tax_id and o.branch_no = v.branch_no
  ) then
    raise exception 'เลขประจำตัวผู้เสียภาษีนี้ใช้เลขสาขา % ที่สาขาอื่นแล้ว ใส่เลขสาขาของกรมสรรพากรให้ต่างกัน', v.branch_no;
  end if;
  update branches set
    tax_id = v.tax_id, branch_no = v.branch_no, vat_rate = v.vat_rate,
    vat_registered = v.vat_registered, tax_invoice = v.tax_invoice
  where branch_id = p_branch;
end $$;

-- save_store_settings: the shop's name, and what the receipts of one
-- branch say and its tax details (owner only). v10: p.branch_id picks the
-- branch; left out, the owner's own (main) branch.
create or replace function save_store_settings(p jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_me     staff := private.need('owner');
  v_name   text := private.clean(p->>'name', 80, 'ชื่อร้าน');
  v_branch bigint := private.branch_for(v_me, private.branch_key(p));
begin
  if v_name is null then
    raise exception 'กรุณาใส่ชื่อร้าน';
  end if;
  update stores set name = v_name where store_id = v_me.store_id;
  perform private.save_branch_details(v_branch, p);
end $$;

-- branch_list: the shop's branches. Staff of a branch see only their own;
-- the owner sees everything, including tax details.
create or replace function branch_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_me    staff := private.me();
  v_owner boolean := v_me.role = 'owner';
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'branch_id', b.branch_id, 'name', b.name, 'is_main', b.is_main, 'is_active', b.is_active,
      'receipt_name', b.receipt_name, 'receipt_address', b.receipt_address,
      'receipt_phone', b.receipt_phone, 'receipt_footer', b.receipt_footer,
      'vat_registered', b.vat_registered, 'vat_rate', b.vat_rate,
      'tax_id', case when v_owner then b.tax_id end, 'branch_no', b.branch_no,
      'tax_invoice', b.tax_invoice,
      'staff', case when v_owner then (select count(*) from staff s where s.branch_id = b.branch_id and s.is_active) end
    ) order by not b.is_main, b.name)
    from branches b
    where b.store_id = v_me.store_id and private.sees_branch(v_me, b.branch_id)
  ), '[]'::jsonb);
end $$;

-- save_branch: add a branch (no branch_id) or change one (owner only).
-- p: {"branch_id", "name", "is_active", receipt and tax keys as in
-- save_store_settings}. A new branch starts with every product at the main
-- branch's price, cost and sold/not-sold switch, and no stock.
create or replace function save_branch(p jsonb) returns bigint
language plpgsql security definer set search_path = public as $$
declare
  v_me     staff := private.need('owner');
  v_id     bigint := private.branch_key(p);
  v_name   text := private.clean(p->>'name', 60, 'ชื่อสาขา');
  v_active boolean;
  v_main   boolean;
  v_con    text;
begin
  if jsonb_typeof(p) is distinct from 'object' then
    raise exception 'ข้อมูลสาขาไม่ถูกต้อง';
  end if;
  begin
    v_active := (p->>'is_active')::boolean;
  exception when others then
    raise exception 'ข้อมูลสาขาไม่ถูกต้อง';
  end;
  if v_id is null then
    if v_name is null then
      raise exception 'กรุณาใส่ชื่อสาขา';
    end if;
    -- one at a time with new products (private.product_to_branches)
    perform pg_advisory_xact_lock(hashtext('branches'), v_me.store_id::int);
    insert into branches (store_id, name, is_active)
    values (v_me.store_id, v_name, coalesce(v_active, true))
    returning branch_id into v_id;
    insert into branch_stock (branch_id, product_id, store_id, price, cost_price, stock_quantity, low_stock_at, is_sold)
    select v_id, bs.product_id, bs.store_id, bs.price, bs.cost_price, 0, bs.low_stock_at, bs.is_sold
    from branch_stock bs join branches m on m.branch_id = bs.branch_id and m.is_main
    where m.store_id = v_me.store_id;
  else
    select is_main into v_main from branches where branch_id = v_id and store_id = v_me.store_id for update;
    if not found then
      raise exception 'ไม่พบสาขานี้';
    end if;
    if v_main and v_active is false then
      raise exception 'ปิดสาขาหลักไม่ได้';
    end if;
    update branches set
      name = coalesce(v_name, name),
      is_active = coalesce(v_active, is_active),
      updated_at = now()
    where branch_id = v_id;
  end if;
  perform private.save_branch_details(v_id, p);
  return v_id;
exception
  when unique_violation then
    get stacked diagnostics v_con = constraint_name;
    if v_con = 'branches_store_name_key' then
      raise exception 'มีสาขาชื่อ % แล้ว', v_name;
    end if;
    raise;
end $$;

-- register_device: a phone says "I sell here" so the owner can give it a
-- name and its machine number. Returns its machine number (or null).
create or replace function register_device(p_tag text) returns text
language plpgsql security definer set search_path = public as $$
declare
  v_me  staff := private.need('sell');
  v_no  text;
begin
  if p_tag is null or p_tag !~ '^[A-Z0-9]{2,8}$' then
    raise exception 'รหัสเครื่องไม่ถูกต้อง';
  end if;
  -- v10: a device belongs to the branch of whoever sells on it last
  insert into pos_devices (store_id, tag, branch_id) values (v_me.store_id, p_tag, v_me.branch_id)
  on conflict (store_id, tag) do update set last_seen = now(), branch_id = excluded.branch_id
  returning machine_no into v_no;
  return v_no;
end $$;

-- device_list: the shop's selling devices (owner only).
create or replace function device_list() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_me staff := private.need('owner');
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'tag', d.tag, 'name', d.name, 'machine_no', d.machine_no,
      'first_seen', d.first_seen, 'last_seen', d.last_seen, 'branch_id', d.branch_id, 'branch_name', b.name
    ) order by d.first_seen)
    from pos_devices d join branches b on b.branch_id = d.branch_id where d.store_id = v_me.store_id
  ), '[]'::jsonb);
end $$;

-- save_device: the owner names a device and sets its machine number.
create or replace function save_device(p_tag text, p_name text, p_machine_no text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_me staff := private.need('owner');
begin
  update pos_devices set
    name       = private.clean(p_name, 40, 'ชื่อเครื่อง'),
    machine_no = private.clean(p_machine_no, 30, 'เลขเครื่อง')
  where store_id = v_me.store_id and tag = p_tag;
  if not found then
    raise exception 'ไม่พบเครื่องนี้';
  end if;
exception
  when unique_violation then
    raise exception 'เลขเครื่อง % ใช้กับเครื่องอื่นแล้ว', p_machine_no;
end $$;

-- =====================================================================
-- Products
-- =====================================================================

-- list_products: the products of one branch with that branch's price and
-- stock. Cost is hidden from people who may neither edit products nor see
-- reports. v10: p_branch null = the caller's branch; products switched off
-- for the branch (is_sold false) are left out of the active list.
drop function if exists list_products(boolean);
drop function if exists list_products(boolean, bigint);
create function list_products(p_active boolean default true, p_branch bigint default null)
returns table (
  product_id     bigint,
  sku            text,
  name           text,
  category       text,
  unit           text,
  price          numeric,
  cost_price     numeric,
  stock_quantity numeric,
  low_stock_at   numeric,
  image_url      text,
  is_active      boolean,
  created_at     timestamptz,
  updated_at     timestamptz,
  vat_exempt     boolean,
  barcode        text,
  track_stock    boolean,
  tile_mode      text,
  tile_color     text,
  tile_shape     text,
  branch_id      bigint,
  is_sold        boolean
)
language plpgsql stable security definer set search_path = public as $$
declare
  v_me       staff := private.need('sell');
  v_branch   bigint := private.branch_for(v_me, p_branch);
  v_see_cost boolean := private.allowed(v_me, 'edit_products') or private.allowed(v_me, 'reports');
begin
  if not p_active and not private.allowed(v_me, 'edit_products') then
    raise exception 'บัญชีนี้ไม่มีสิทธิ์ทำรายการนี้' using errcode = '42501';
  end if;
  return query
    select p.product_id, p.sku, p.name, p.category, p.unit, bs.price,
           case when v_see_cost then bs.cost_price else 0 end,
           bs.stock_quantity, bs.low_stock_at, p.image_url, p.is_active, p.created_at,
           greatest(p.updated_at, bs.updated_at),
           p.vat_exempt, p.barcode, p.track_stock, p.tile_mode, p.tile_color, p.tile_shape,
           bs.branch_id, bs.is_sold
    from products p
    join branch_stock bs on bs.product_id = p.product_id and bs.branch_id = v_branch
    where p.store_id = v_me.store_id and p.is_active = coalesce(p_active, true)
      and (not coalesce(p_active, true) or bs.is_sold)
    order by p.name;
end $$;

-- price_table: every product with its price, stock and switch at every
-- branch (owner, or main-branch staff who may edit products).
create or replace function price_table() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_me staff := private.need('edit_products');
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'product_id', p.product_id, 'name', p.name, 'category', p.category, 'unit', p.unit,
      'is_active', p.is_active, 'track_stock', p.track_stock,
      'branches', (select jsonb_agg(jsonb_build_object(
                     'branch_id', bs.branch_id, 'price', bs.price, 'cost_price', bs.cost_price,
                     'stock_quantity', bs.stock_quantity, 'low_stock_at', bs.low_stock_at, 'is_sold', bs.is_sold
                   ) order by not b.is_main, b.name)
                   from branch_stock bs join branches b on b.branch_id = bs.branch_id
                   where bs.product_id = p.product_id and b.is_active)
    ) order by p.category, p.name)
    from products p where p.store_id = v_me.store_id
  ), '[]'::jsonb);
end $$;

-- save_branch_prices: change the price, low-stock alert or sold switch of
-- products at branches, all or nothing. p_rows: [{"product_id", "branch_id",
-- "price", "low_stock_at", "is_sold"}, ...]; a key left out stays.
create or replace function save_branch_prices(p_rows jsonb) returns integer
language plpgsql security definer set search_path = public as $$
declare
  v_me    staff := private.need('edit_products');
  v_row   jsonb;
  v_count integer := 0;
begin
  if p_rows is null or jsonb_typeof(p_rows) <> 'array' or jsonb_array_length(p_rows) = 0 then
    raise exception 'ไม่มีรายการ';
  end if;
  if jsonb_array_length(p_rows) > 2000 then
    raise exception 'รายการมากเกินไป';
  end if;
  for v_row in select e from jsonb_array_elements(p_rows) e loop
    update branch_stock bs set
      price        = case when v_row ? 'price' then private.check_money((v_row->>'price')::numeric, 'ราคาขาย')
                          else bs.price end,
      low_stock_at = case when v_row ? 'low_stock_at' then private.check_qty((v_row->>'low_stock_at')::numeric, true)
                          else bs.low_stock_at end,
      is_sold      = coalesce((v_row->>'is_sold')::boolean, bs.is_sold),
      updated_at   = now()
    where bs.product_id = (v_row->>'product_id')::bigint
      and bs.branch_id = private.branch_for(v_me, private.branch_key(v_row))
      and bs.store_id = v_me.store_id;
    if not found then
      raise exception 'ไม่พบสินค้า (รหัส %)', v_row->>'product_id';
    end if;
    v_count := v_count + 1;
  end loop;
  return v_count;
end $$;

-- save_product: add (p_product_id null) or edit a product.
-- Stock is set only when adding; afterwards use receive_stock/adjust_stock.
-- p_vat_exempt null keeps what the product had (older apps do not send it).
-- v9: p_extra {"barcode", "track_stock", "mode", "color", "shape"}; a key
-- left out keeps what the product had, "barcode": "" or "color": "" clears it.
-- v10: price, cost, low-stock alert and first stock are for one branch:
-- p_extra "branch_id", or the caller's (main) branch. A new product starts
-- at every branch with this price and cost and no stock.
drop function if exists save_product(bigint, text, text, text, numeric, numeric, numeric, text, numeric);
drop function if exists save_product(bigint, text, text, text, numeric, numeric, numeric, text, numeric, boolean);
create or replace function save_product(
  p_product_id   bigint,
  p_name         text,
  p_category     text,
  p_unit         text,
  p_price        numeric,
  p_cost_price   numeric,
  p_low_stock_at numeric default 5,
  p_sku          text default null,
  p_initial_stock numeric default 0,
  p_vat_exempt   boolean default null,
  p_extra        jsonb default null
) returns bigint
language plpgsql security definer set search_path = public as $$
declare
  v_me    staff := private.need('edit_products');
  v_x     jsonb := coalesce(p_extra, '{}'::jsonb);
  v_bar   text := nullif(trim(v_x->>'barcode'), '');
  v_track boolean;
  v_mode  text := v_x->>'mode';
  v_color text := nullif(v_x->>'color', '');
  v_shape text := v_x->>'shape';
  v_old   products%rowtype;
  v_id    bigint;
  v_name  text := private.clean(p_name, 120, 'ชื่อสินค้า');
  v_cat   text := coalesce(private.clean(p_category, 60, 'หมวด'), 'ทั่วไป');
  v_sku   text := private.clean(p_sku, 60, 'รหัสสินค้า');
  v_price numeric := private.check_money(p_price, 'ราคาขาย');
  v_cost  numeric := private.check_money(coalesce(p_cost_price, 0), 'ราคาทุน');
  v_low   numeric := private.check_qty(coalesce(p_low_stock_at, 5), true);
  v_init  numeric := private.check_qty(coalesce(p_initial_stock, 0), true);
  v_branch bigint;
begin
  if jsonb_typeof(v_x) <> 'object' then
    raise exception 'ข้อมูลสินค้าไม่ถูกต้อง';
  end if;
  v_branch := private.branch_for(v_me, private.branch_key(v_x));
  if v_name is null then
    raise exception 'กรุณาใส่ชื่อสินค้า';
  end if;
  if p_unit is null or p_unit not in ('item', 'kg', 'pack') then
    raise exception 'หน่วยไม่ถูกต้อง';
  end if;
  if v_bar is not null and v_bar !~ '^[0-9A-Za-z._-]{3,48}$' then
    raise exception 'บาร์โค้ดต้องเป็นตัวเลขหรือตัวอักษรอังกฤษ 3-48 ตัว';
  end if;
  begin
    v_track := (v_x->>'track_stock')::boolean;
  exception when others then
    raise exception 'ข้อมูลสินค้าไม่ถูกต้อง';
  end;
  if v_mode is not null and v_mode not in ('color', 'image') then
    raise exception 'รูปแบบปุ่มสินค้าไม่ถูกต้อง';
  end if;
  if v_color is not null and v_color not in ('grey', 'red', 'orange', 'amber', 'green', 'teal', 'blue', 'violet') then
    raise exception 'สีไม่ถูกต้อง';
  end if;
  if v_shape is not null and v_shape not in ('square', 'circle', 'diamond', 'hexagon') then
    raise exception 'รูปทรงไม่ถูกต้อง';
  end if;
  if p_product_id is null then
    v_track := coalesce(v_track, true);
    if not v_track then
      v_init := 0;
    end if;
    insert into products (store_id, sku, name, category, unit, price, cost_price, low_stock_at, stock_quantity,
                          vat_exempt, barcode, track_stock, tile_mode, tile_color, tile_shape)
    values (v_me.store_id, v_sku, v_name, v_cat, p_unit, v_price, v_cost, v_low, 0,
            coalesce(p_vat_exempt, false), v_bar, v_track, coalesce(v_mode, 'color'), v_color,
            coalesce(v_shape, 'square'))
    returning product_id into v_id;
    -- (the trigger has made its row at every branch)
    if v_init <> 0 then
      update branch_stock set stock_quantity = v_init where branch_id = v_branch and product_id = v_id;
      insert into stock_movements (store_id, branch_id, product_id, change, reason, balance, unit_cost, created_by)
      values (v_me.store_id, v_branch, v_id, v_init, 'create', v_init, v_cost, v_me.user_id);
    end if;
  else
    select * into v_old from products where product_id = p_product_id and store_id = v_me.store_id for update;
    if not found then
      raise exception 'ไม่พบสินค้า';
    end if;
    update branch_stock set price = v_price, cost_price = v_cost, low_stock_at = v_low, updated_at = now()
    where branch_id = v_branch and product_id = p_product_id;
    update products set
      sku = v_sku, name = v_name, category = v_cat, unit = p_unit,
      vat_exempt = coalesce(p_vat_exempt, vat_exempt),
      barcode = case when v_x ? 'barcode' then v_bar else barcode end,
      track_stock = coalesce(v_track, track_stock),
      tile_mode = coalesce(v_mode, tile_mode),
      tile_color = case when v_x ? 'color' then v_color else tile_color end,
      tile_shape = coalesce(v_shape, tile_shape),
      updated_at = now()
    where product_id = p_product_id
    returning product_id into v_id;
  end if;
  return v_id;
exception
  when unique_violation then
    if v_bar is not null and exists (
      select 1 from products where store_id = v_me.store_id and barcode = v_bar
        and product_id is distinct from p_product_id
    ) then
      raise exception 'บาร์โค้ด % ใช้กับสินค้าอื่นแล้ว', v_bar;
    end if;
    raise exception 'รหัสสินค้า % มีอยู่แล้ว', v_sku;
end $$;

-- Hide a product (kept for sales history).
drop function if exists archive_product(bigint);
create function archive_product(p_product_id bigint) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_me staff := private.need('edit_products');
begin
  update products set is_active = false, updated_at = now()
  where product_id = p_product_id and store_id = v_me.store_id;
  if not found then
    raise exception 'ไม่พบสินค้า';
  end if;
end $$;

-- Bring a hidden product back to the sell screen.
drop function if exists restore_product(bigint);
create function restore_product(p_product_id bigint) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_me staff := private.need('edit_products');
begin
  update products set is_active = true, updated_at = now()
  where product_id = p_product_id and store_id = v_me.store_id;
  if not found then
    raise exception 'ไม่พบสินค้า';
  end if;
end $$;

-- Move every product in one category to another name.
create or replace function rename_category(p_old text, p_new text) returns integer
language plpgsql security definer set search_path = public as $$
declare
  v_me    staff := private.need('edit_products');
  v_new   text := private.clean(p_new, 60, 'หมวด');
  v_count integer;
begin
  if v_new is null then
    raise exception 'กรุณาใส่ชื่อหมวด';
  end if;
  update products set category = v_new, updated_at = now()
  where category = p_old and store_id = v_me.store_id;
  get diagnostics v_count = row_count;
  return v_count;
end $$;

-- Point a product at its photo. Only photos in this shop's folder of our
-- own bucket are accepted.
create or replace function set_product_image(p_product_id bigint, p_image_url text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_me  staff := private.need('edit_products');
  v_url text := private.clean(p_image_url, 500, 'ลิงก์รูป');
begin
  if v_url is not null and v_url !~ ('^https://[a-z0-9.-]+/storage/v1/object/public/product-images/s'
                                      || v_me.store_id || '/p' || p_product_id || '/[0-9]+\.(jpg|webp)$') then
    raise exception 'ลิงก์รูปไม่ถูกต้อง';
  end if;
  update products set image_url = v_url, updated_at = now()
  where product_id = p_product_id and store_id = v_me.store_id;
  if not found then
    raise exception 'ไม่พบสินค้า';
  end if;
end $$;

-- =====================================================================
-- Stock
-- =====================================================================

-- v10: every stock call works on one branch: p_branch, or the caller's.
-- Only the owner and main-branch staff do these (see private.allowed), for
-- any branch.

-- receive_stock: goods came in. Optionally updates the cost price.
drop function if exists receive_stock(bigint, numeric, numeric, text);
create or replace function receive_stock(
  p_product_id bigint, p_quantity numeric, p_unit_cost numeric default null, p_note text default null,
  p_branch bigint default null
) returns numeric
language plpgsql security definer set search_path = public as $$
declare
  v_me    staff := private.need('receive');
  v_branch bigint := private.branch_for(v_me, p_branch);
  v_qty   numeric := private.check_qty(p_quantity);
  v_cost  numeric := case when p_unit_cost is null then null else private.check_money(p_unit_cost, 'ราคาทุน') end;
  v_note  text := private.clean(p_note, 300, 'หมายเหตุ');
  v_stock numeric;
  v_new_cost numeric;
begin
  -- v11: other branches are stocked from the main branch (transfer_stock)
  if not exists (select 1 from branches b where b.branch_id = v_branch and b.is_main) then
    raise exception 'สาขาย่อยรับของจากสาขาหลักเท่านั้น ใช้ "เติมจากสาขาหลัก" บนเว็บหลังบ้าน';
  end if;
  update branch_stock set
    stock_quantity = stock_quantity + v_qty,
    cost_price = coalesce(v_cost, cost_price),
    updated_at = now()
  where product_id = p_product_id and branch_id = v_branch and store_id = v_me.store_id
  returning stock_quantity, cost_price into v_stock, v_new_cost;
  if v_stock is null then
    raise exception 'ไม่พบสินค้า';
  end if;
  insert into stock_movements (store_id, branch_id, product_id, change, reason, note, balance, unit_cost, created_by)
  values (v_me.store_id, v_branch, p_product_id, v_qty, 'receive', v_note, v_stock, v_new_cost, v_me.user_id);
  return v_stock;
end $$;

-- receive_stock_batch: one delivery or shopping trip, many products, all or
-- nothing. p_items: [{"product_id": 1, "quantity": 12, "unit_cost": 8.5}, ...]
drop function if exists receive_stock_batch(jsonb, text);
create or replace function receive_stock_batch(p_items jsonb, p_note text default null, p_branch bigint default null)
returns integer
language plpgsql security definer set search_path = public as $$
declare
  v_me    staff := private.need('receive');
  v_item  record;
  v_count integer := 0;
begin
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'ไม่มีรายการรับเข้า';
  end if;
  if jsonb_array_length(p_items) > 300 then
    raise exception 'รายการมากเกินไป';
  end if;
  for v_item in
    select (e->>'product_id')::bigint as product_id,
           sum((e->>'quantity')::numeric) as quantity,
           max((e->>'unit_cost')::numeric) as unit_cost
    from jsonb_array_elements(p_items) e
    group by 1
    order by 1
  loop
    perform receive_stock(v_item.product_id, v_item.quantity, v_item.unit_cost, p_note, p_branch);
    v_count := v_count + 1;
  end loop;
  return v_count;
end $$;

-- adjust_stock: set stock to the counted amount (stock take).
drop function if exists adjust_stock(bigint, numeric, text);
create or replace function adjust_stock(
  p_product_id bigint, p_counted numeric, p_note text default null, p_branch bigint default null
) returns numeric
language plpgsql security definer set search_path = public as $$
declare
  v_me      staff := private.need('adjust');
  v_branch  bigint := private.branch_for(v_me, p_branch);
  v_counted numeric := private.check_qty(p_counted, true);
  v_note    text := private.clean(p_note, 300, 'หมายเหตุ');
  v_old     numeric;
  v_cost    numeric;
begin
  select stock_quantity, cost_price into v_old, v_cost from branch_stock
  where product_id = p_product_id and branch_id = v_branch and store_id = v_me.store_id for update;
  if v_old is null then
    raise exception 'ไม่พบสินค้า';
  end if;
  if v_counted <> v_old then
    update branch_stock set stock_quantity = v_counted, updated_at = now()
    where product_id = p_product_id and branch_id = v_branch;
    insert into stock_movements (store_id, branch_id, product_id, change, reason, note, balance, unit_cost, created_by)
    values (v_me.store_id, v_branch, p_product_id, v_counted - v_old, 'adjust', v_note, v_counted, v_cost, v_me.user_id);
  end if;
  return v_counted;
end $$;

-- remove_stock: stock out for a reason other than a sale.
-- p_reason: waste (spoiled/expired), use (own use), lost, return (to supplier).
drop function if exists remove_stock(bigint, numeric, text, text);
create or replace function remove_stock(
  p_product_id bigint, p_quantity numeric, p_reason text, p_note text default null, p_branch bigint default null
) returns numeric
language plpgsql security definer set search_path = public as $$
declare
  v_me     staff := private.need('adjust');
  v_branch bigint := private.branch_for(v_me, p_branch);
  v_qty    numeric := private.check_qty(p_quantity);
  v_note   text := private.clean(p_note, 300, 'หมายเหตุ');
  v_stock  branch_stock%rowtype;
  v_name   text;
begin
  if p_reason is null or p_reason not in ('waste', 'use', 'lost', 'return') then
    raise exception 'เหตุผลไม่ถูกต้อง';
  end if;
  select * into v_stock from branch_stock
  where product_id = p_product_id and branch_id = v_branch and store_id = v_me.store_id for update;
  if not found then
    raise exception 'ไม่พบสินค้า';
  end if;
  if v_stock.stock_quantity < v_qty then
    select name into v_name from products where product_id = p_product_id;
    raise exception '% เหลือไม่พอ (เหลือ %)', v_name, v_stock.stock_quantity;
  end if;
  update branch_stock set stock_quantity = stock_quantity - v_qty, updated_at = now()
  where product_id = p_product_id and branch_id = v_branch;
  insert into stock_movements (store_id, branch_id, product_id, change, reason, note, balance, unit_cost, created_by)
  values (v_me.store_id, v_branch, p_product_id, -v_qty, p_reason, v_note, v_stock.stock_quantity - v_qty,
          v_stock.cost_price, v_me.user_id);
  return v_stock.stock_quantity - v_qty;
end $$;

-- transfer_stock (v11): send goods from the main branch to another branch.
-- The main branch's stock goes down by what the branch gets. All or nothing;
-- refused when the main branch has less than is sent. The branch's cost
-- becomes the average of what it had and what arrived (at the main
-- branch's cost). p_items: [{"product_id": 1, "quantity": 12}, ...]
drop function if exists transfer_stock(bigint, jsonb, text);
create or replace function transfer_stock(
  p_to_branch bigint, p_items jsonb, p_note text default null, p_client_id uuid default null
) returns integer
language plpgsql security definer set search_path = public as $$
declare
  v_me    staff := private.need('receive');
  v_to    branches;
  v_main  bigint;
  v_note  text := private.clean(p_note, 300, 'หมายเหตุ');
  v_item  record;
  v_src   branch_stock;
  v_dst   branch_stock;
  v_qty   numeric;
  v_have  numeric;
  v_cost  numeric;
  v_name  text;
  v_count integer := 0;
  v_done  integer;
begin
  if not private.at_main(v_me) then
    raise exception 'บัญชีนี้ไม่มีสิทธิ์ทำรายการนี้' using errcode = '42501';
  end if;
  -- sent before (a retry): nothing moves twice
  if p_client_id is not null then
    perform pg_advisory_xact_lock(hashtext('transfer'), hashtext(p_client_id::text));
    select t.items into v_done from stock_transfers t where t.store_id = v_me.store_id and t.client_id = p_client_id;
    if found then
      return v_done;
    end if;
  end if;
  select b.branch_id into v_main from branches b where b.store_id = v_me.store_id and b.is_main;
  select * into v_to from branches b where b.branch_id = p_to_branch and b.store_id = v_me.store_id;
  if not found then
    raise exception 'ไม่พบสาขา';
  end if;
  if v_to.is_main then
    raise exception 'เลือกสาขาที่จะส่งของไป (ไม่ใช่สาขาหลัก)';
  end if;
  if not v_to.is_active then
    raise exception 'สาขานี้ปิดอยู่';
  end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'ไม่มีรายการที่จะส่ง';
  end if;
  if jsonb_array_length(p_items) > 300 then
    raise exception 'รายการมากเกินไป';
  end if;
  -- one product at a time, always in the same order (no deadlocks)
  for v_item in
    select (e->>'product_id')::bigint as product_id, sum((e->>'quantity')::numeric) as quantity
    from jsonb_array_elements(p_items) e
    group by 1
    order by 1
  loop
    v_qty := private.check_qty(v_item.quantity);
    select * into v_src from branch_stock
    where branch_id = v_main and product_id = v_item.product_id and store_id = v_me.store_id for update;
    select * into v_dst from branch_stock
    where branch_id = v_to.branch_id and product_id = v_item.product_id for update;
    if v_src.product_id is null or v_dst.product_id is null then
      raise exception 'ไม่พบสินค้า';
    end if;
    if v_src.stock_quantity < v_qty then
      select name into v_name from products where product_id = v_item.product_id;
      raise exception 'สาขาหลักมี % ไม่พอ (เหลือ %)', v_name, v_src.stock_quantity;
    end if;
    v_have := greatest(v_dst.stock_quantity, 0);
    v_cost := round((v_have * v_dst.cost_price + v_qty * v_src.cost_price) / (v_have + v_qty), 2);
    update branch_stock set stock_quantity = stock_quantity - v_qty, updated_at = now()
    where branch_id = v_main and product_id = v_item.product_id;
    update branch_stock set stock_quantity = stock_quantity + v_qty, cost_price = v_cost, updated_at = now()
    where branch_id = v_to.branch_id and product_id = v_item.product_id;
    insert into stock_movements (store_id, branch_id, product_id, change, reason, note, balance, unit_cost, created_by,
                                 other_branch_id)
    values (v_me.store_id, v_main, v_item.product_id, -v_qty, 'transfer_out', v_note, v_src.stock_quantity - v_qty,
            v_src.cost_price, v_me.user_id, v_to.branch_id),
           (v_me.store_id, v_to.branch_id, v_item.product_id, v_qty, 'transfer_in', v_note, v_dst.stock_quantity + v_qty,
            v_src.cost_price, v_me.user_id, v_main);
    v_count := v_count + 1;
  end loop;
  if p_client_id is not null then
    insert into stock_transfers (store_id, client_id, from_branch, to_branch, items, created_by)
    values (v_me.store_id, p_client_id, v_main, v_to.branch_id, v_count, v_me.user_id);
  end if;
  return v_count;
end $$;

-- list_moves: stock movements of one branch (p_branch, or the caller's),
-- newest first. Thai days, inclusive.
drop function if exists list_moves(date, date, bigint, text[], integer);
create or replace function list_moves(
  p_from date, p_to date, p_product_id bigint default null, p_reasons text[] default null, p_limit integer default 300,
  p_branch bigint default null
) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_me     staff := private.need('history');
  v_branch bigint := private.branch_for(v_me, p_branch);
begin
  return coalesce((
    select jsonb_agg(to_jsonb(x) order by x.movement_id desc)
    from (
      select sm.movement_id, sm.product_id, sm.change, sm.reason, sm.sale_id, sm.note, sm.balance,
             case when private.allowed(v_me, 'reports') or private.allowed(v_me, 'edit_products')
                  then sm.unit_cost end as unit_cost,
             sm.created_at,
             jsonb_build_object('name', p.name, 'unit', p.unit) as products,
             st.display_name as created_by_name,
             ob.name as other_branch_name
      from stock_movements sm
      join products p on p.product_id = sm.product_id
      left join staff st on st.user_id = sm.created_by
      left join branches ob on ob.branch_id = sm.other_branch_id
      where sm.store_id = v_me.store_id and sm.branch_id = v_branch
        and sm.created_at >= (p_from::timestamp at time zone 'Asia/Bangkok')
        and sm.created_at <  ((p_to + 1)::timestamp at time zone 'Asia/Bangkok')
        and (p_product_id is null or sm.product_id = p_product_id)
        and (p_reasons is null or cardinality(p_reasons) = 0 or sm.reason = any (p_reasons))
      order by sm.movement_id desc
      limit least(greatest(coalesce(p_limit, 300), 1), 1000)
    ) x
  ), '[]'::jsonb);
end $$;

-- product_moves: last movements of one product at one branch, newest first.
drop function if exists product_moves(bigint, integer);
create or replace function product_moves(p_product_id bigint, p_limit integer default 50, p_branch bigint default null)
returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_me     staff := private.need('history');
  v_branch bigint := private.branch_for(v_me, p_branch);
begin
  return coalesce((
    select jsonb_agg(to_jsonb(x) order by x.movement_id desc)
    from (
      select sm.movement_id, sm.product_id, sm.change, sm.reason, sm.sale_id, sm.note, sm.balance,
             case when private.allowed(v_me, 'reports') or private.allowed(v_me, 'edit_products')
                  then sm.unit_cost end as unit_cost,
             sm.created_at, st.display_name as created_by_name, ob.name as other_branch_name
      from stock_movements sm
      left join staff st on st.user_id = sm.created_by
      left join branches ob on ob.branch_id = sm.other_branch_id
      where sm.store_id = v_me.store_id and sm.branch_id = v_branch and sm.product_id = p_product_id
      order by sm.movement_id desc
      limit least(greatest(coalesce(p_limit, 50), 1), 500)
    ) x
  ), '[]'::jsonb);
end $$;

-- =====================================================================
-- Selling
-- =====================================================================

-- The live full tax invoice of a bill, or null.
create or replace function private.tax_invoice_json(p_sale_id bigint) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'invoice_id', t.invoice_id, 'invoice_no', t.invoice_no, 'issued_at', t.issued_at,
    'buyer_name', t.buyer_name, 'buyer_address', t.buyer_address,
    'buyer_tax_id', t.buyer_tax_id, 'buyer_branch', t.buyer_branch,
    'seller_name', t.seller_name, 'seller_address', t.seller_address,
    'seller_tax_id', t.seller_tax_id, 'seller_branch', t.seller_branch,
    'replaces_no', (select r.invoice_no from tax_invoices r where r.invoice_id = t.replaces),
    'replaces_reason', (select r.cancel_reason from tax_invoices r where r.invoice_id = t.replaces)
  )
  from tax_invoices t where t.sale_id = p_sale_id and t.cancelled_at is null;
$$;

-- The refunds of one bill, oldest first.
create or replace function private.refunds_json(p_sale_id bigint) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'refund_id', r.refund_id, 'refunded_at', r.refunded_at, 'amount', r.amount,
    'cash_amount', r.cash_amount, 'transfer_amount', r.transfer_amount, 'reason', r.reason,
    'vat_amount', r.vat_amount, 'created_by_name', st.display_name,
    'items', (select coalesce(jsonb_agg(jsonb_build_object(
                'sale_item_id', ri.sale_item_id, 'product_id', ri.product_id,
                'quantity', ri.quantity, 'amount', ri.amount) order by ri.refund_item_id), '[]'::jsonb)
              from refund_items ri where ri.refund_id = r.refund_id)
  ) order by r.refunded_at, r.refund_id), '[]'::jsonb)
  from refunds r left join staff st on st.user_id = r.created_by
  where r.sale_id = p_sale_id;
$$;

-- One bill as the receipt shows it (no cost prices).
create or replace function private.receipt_json(p_sale_id bigint) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'sale_id', s.sale_id, 'sale_date', s.sale_date, 'receipt_no', s.receipt_no,
    'payment_method', s.payment_method, 'subtotal', s.subtotal, 'discount_amount', s.discount_amount,
    'total_amount', s.total_amount, 'cash_amount', s.cash_amount, 'transfer_amount', s.transfer_amount,
    'cash_received', s.cash_received, 'status', s.status, 'created_by_name', cb.display_name,
    'offline', s.offline, 'check_note', s.check_note,
    'vat_rate', s.vat_rate, 'vat_base', s.vat_base, 'vat_amount', s.vat_amount,
    'exempt_amount', s.exempt_amount, 'doc_kind', s.doc_kind, 'pos_no', s.pos_no,
    'refunded_amount', s.refunded_amount,
    'refunds', private.refunds_json(s.sale_id),
    'branch_id', s.branch_id, 'branch_name', (select b.name from branches b where b.branch_id = s.branch_id),
    -- only the number: buyers' tax IDs and addresses stay with the owner
    'tax_invoice', (select jsonb_build_object('invoice_no', t.invoice_no) from tax_invoices t
                    where t.sale_id = s.sale_id and t.cancelled_at is null),
    'sale_items', coalesce((
      select jsonb_agg(jsonb_build_object(
        'sale_item_id', i.sale_item_id, 'product_id', i.product_id, 'product_name', i.product_name,
        'unit', i.unit, 'quantity', i.quantity, 'unit_price', i.unit_price, 'subtotal', i.subtotal,
        'vat_exempt', i.vat_exempt
      ) order by i.sale_item_id)
      from sale_items i where i.sale_id = s.sale_id
    ), '[]'::jsonb)
  )
  from sales s left join staff cb on cb.user_id = s.created_by
  where s.sale_id = p_sale_id;
$$;

-- checkout_sale: record one sale and take the stock out, all or nothing.
-- p_sale: {
--   "items": [{"product_id": 1, "quantity": 2}, ...],
--   "discount": 0,
--   "pay": "cash" | "transfer" | "mixed",
--   "transfer": 50,          -- mixed only: the part paid by transfer
--   "cash_received": 100,    -- optional: money handed over, for the change line
--   "receipt_no": "K7Q2-000123", "client_id": "<uuid>",  -- optional, from the app
--   "shift_id": "<uuid of the shift on the phone>",       -- optional
--   "offline": true, "sold_at": "<phone time>"             -- a bill kept on the phone while offline
-- }
-- Offline bills are always accepted, because the goods have already left
-- the shop: the price on the phone is used and stock may go below zero.
-- Either is written in check_note for the owner.
-- Prices and costs are read from the database, never trusted from the phone.
-- The same client_id sent twice returns the first sale instead of a second one.
-- v10: sold at the seller's branch ("branch_id" lets the owner or main-branch
-- staff sell for another branch), at that branch's prices and stock and
-- with its VAT details.
create or replace function checkout_sale(p_sale jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me       staff := private.need('sell');
  v_items    jsonb := p_sale->'items';
  v_pay      text := p_sale->>'pay';
  v_client   uuid;
  v_receipt  text := nullif(trim(p_sale->>'receipt_no'), '');
  v_sale_id  bigint;
  v_item     record;
  v_prod     products%rowtype;
  v_bs       branch_stock%rowtype;
  v_bid      bigint;
  v_line     numeric;
  v_subtotal numeric := 0;
  v_cost     numeric := 0;
  v_discount numeric := private.check_money(coalesce((p_sale->>'discount')::numeric, 0), 'ส่วนลด');
  v_total    numeric;
  v_transfer numeric;
  v_received numeric := (p_sale->>'cash_received')::numeric;
  v_old      sales%rowtype;
  v_offline  boolean := coalesce((p_sale->>'offline')::boolean, false);
  v_sold_at  timestamptz := now();
  v_shift    bigint;
  v_price    numeric;
  v_notes    text[] := '{}';
  v_store    branches;
  v_machine  text;
  v_exsub    numeric := 0;
  v_exempt   numeric := 0;
  v_vat      numeric := 0;
  v_rate     numeric;
  v_shoprate numeric;
  v_ex_line  boolean;
  v_doc      text := 'receipt';
begin
  if jsonb_typeof(p_sale) is distinct from 'object' then
    raise exception 'ข้อมูลการขายไม่ถูกต้อง';
  end if;
  begin
    v_client := (p_sale->>'client_id')::uuid;
  exception when others then
    raise exception 'รหัสบิลไม่ถูกต้อง';
  end;
  if v_client is not null then
    select * into v_old from sales where client_id = v_client;
    if found then
      if v_old.store_id <> v_me.store_id then
        raise exception 'รหัสบิลไม่ถูกต้อง';
      end if;
      return private.receipt_json(v_old.sale_id) || jsonb_build_object('duplicate', true);
    end if;
  end if;
  if v_receipt is not null and v_receipt !~ '^[A-Z0-9]{2,8}-[0-9]{1,9}$' then
    raise exception 'เลขที่ใบเสร็จไม่ถูกต้อง';
  end if;
  if v_items is null or jsonb_typeof(v_items) <> 'array' or jsonb_array_length(v_items) = 0 then
    raise exception 'ไม่มีสินค้าในรายการขาย';
  end if;
  if jsonb_array_length(v_items) > 200 then
    raise exception 'รายการมากเกินไป';
  end if;
  if v_pay is null or v_pay not in ('cash', 'transfer', 'mixed') then
    raise exception 'วิธีชำระเงินไม่ถูกต้อง';
  end if;
  if v_received is not null then
    perform private.check_money(v_received, 'เงินที่รับมา');
  end if;
  if v_offline and p_sale->>'sold_at' is not null then
    v_sold_at := least((p_sale->>'sold_at')::timestamptz, now());
    if v_sold_at < now() - interval '40 days' then
      raise exception 'บิลเก่าเกิน 40 วัน ส่งเข้าระบบไม่ได้';
    end if;
  end if;
  v_bid := private.branch_for(v_me, private.branch_key(p_sale));
  -- (v_store: the branch, which has the seller and VAT details since v10)
  select * into v_store from branches where branch_id = v_bid;
  if not v_store.is_active then
    raise exception 'สาขานี้ปิดใช้งานแล้ว';
  end if;
  if p_sale->>'shift_id' is not null then
    select shift_id into v_shift from shifts
    where client_id = (p_sale->>'shift_id')::uuid and store_id = v_me.store_id and branch_id = v_bid;
  end if;
  -- The device that sold it is the first part of the receipt number.
  if v_receipt is not null then
    insert into pos_devices (store_id, tag, branch_id) values (v_me.store_id, split_part(v_receipt, '-', 1), v_bid)
    on conflict (store_id, tag) do update set last_seen = now(), branch_id = excluded.branch_id
    returning machine_no into v_machine;
  end if;
  -- VAT rate: the shop's now; for an offline bill, the one the phone printed
  -- with (it may have been sold before VAT was switched on or off).
  v_shoprate := case when v_store.vat_registered then v_store.vat_rate end;
  v_rate := v_shoprate;
  if v_offline and p_sale ? 'vat_rate' then
    begin
      v_rate := (p_sale->>'vat_rate')::numeric;
      if v_rate is not null and (v_rate <= 0 or v_rate > 30) then
        raise exception 'bad rate';
      end if;
    exception when others then
      v_rate := v_shoprate;
    end;
    if v_rate is distinct from v_shoprate then
      v_notes := v_notes || format('VAT ในมือถือ %s ตอนนี้ %s', coalesce(v_rate::text || '%', 'ไม่คิด'),
        coalesce(v_shoprate::text || '%', 'ไม่คิด'));
    end if;
  end if;

  insert into sales (store_id, branch_id, payment_method, subtotal, discount_amount, total_amount, cost_amount,
                     cash_amount, transfer_amount, created_by, receipt_no, client_id,
                     sale_date, offline, shift_id)
  values (v_me.store_id, v_bid, v_pay, 0, 0, 0, 0, 0, 0, v_me.user_id, v_receipt, v_client,
          v_sold_at, v_offline, v_shift)
  returning sale_id into v_sale_id;

  -- Merge duplicate lines and lock rows in a fixed order (no deadlocks).
  for v_item in
    select (e->>'product_id')::bigint as product_id, sum((e->>'quantity')::numeric) as quantity,
           max((e->>'unit_price')::numeric) as unit_price,
           bool_or((e->>'vat_exempt')::boolean) as vat_exempt
    from jsonb_array_elements(v_items) e
    group by 1
    order by 1
  loop
    perform private.check_qty(v_item.quantity);
    select * into v_prod from products
    where product_id = v_item.product_id and store_id = v_me.store_id;
    if found then
      select * into v_bs from branch_stock
      where product_id = v_item.product_id and branch_id = v_bid for update;
    end if;
    -- Offline: a product hidden in the meantime was still on the shelf.
    if v_prod.product_id is null or v_bs.product_id is null
       or ((not v_prod.is_active or not v_bs.is_sold) and not v_offline) then
      raise exception 'ไม่พบสินค้า (รหัส %)', v_item.product_id;
    end if;
    if not v_bs.is_sold then
      v_notes := v_notes || format('%s ปิดขายที่สาขานี้', v_prod.name);
    end if;
    if v_prod.unit <> 'kg' and v_item.quantity <> trunc(v_item.quantity) then
      raise exception '% ต้องขายเป็นจำนวนเต็ม', v_prod.name;
    end if;
    if v_prod.track_stock and v_bs.stock_quantity < v_item.quantity then
      if not v_offline then
        raise exception '% เหลือไม่พอ (เหลือ %)', v_prod.name, v_bs.stock_quantity;
      end if;
      v_notes := v_notes || format('%s สต็อกไม่พอ', v_prod.name);
    end if;

    v_price := v_bs.price;
    if v_offline and v_item.unit_price is not null then
      v_price := private.check_money(v_item.unit_price, 'ราคา');
      if v_price <> v_bs.price then
        v_notes := v_notes || format('%s ราคาในมือถือ %s ราคาปัจจุบัน %s', v_prod.name, v_price, v_bs.price);
      end if;
    end if;

    v_line := round(v_price * v_item.quantity, 2);
    v_subtotal := v_subtotal + v_line;
    v_cost := v_cost + round(v_bs.cost_price * v_item.quantity, 2);
    -- offline: exempt as the phone printed it
    v_ex_line := v_prod.vat_exempt;
    if v_offline and v_item.vat_exempt is not null then
      v_ex_line := v_item.vat_exempt;
      if v_ex_line <> v_prod.vat_exempt and v_rate is not null then
        v_notes := v_notes || format('%s ยกเว้น VAT ในมือถือไม่ตรงกับตอนนี้', v_prod.name);
      end if;
    end if;
    if v_ex_line then
      v_exsub := v_exsub + v_line;
    end if;

    insert into sale_items (store_id, sale_id, product_id, product_name, unit, quantity, unit_price, unit_cost,
                            subtotal, vat_exempt)
    values (v_me.store_id, v_sale_id, v_prod.product_id, v_prod.name, v_prod.unit, v_item.quantity,
            v_price, v_bs.cost_price, v_line, v_ex_line);

    -- Products sold without counting stock leave no stock movement.
    if v_prod.track_stock then
      update branch_stock set stock_quantity = stock_quantity - v_item.quantity, updated_at = now()
      where product_id = v_prod.product_id and branch_id = v_bid;

      insert into stock_movements (store_id, branch_id, product_id, change, reason, sale_id, balance, unit_cost, created_by)
      values (v_me.store_id, v_bid, v_prod.product_id, -v_item.quantity, 'sale', v_sale_id,
              v_bs.stock_quantity - v_item.quantity, v_bs.cost_price, v_me.user_id);
    end if;
  end loop;

  if v_discount > v_subtotal then
    if not v_offline then
      raise exception 'ส่วนลดมากกว่ายอดขาย';
    end if;
    v_discount := v_subtotal;
  end if;
  v_total := v_subtotal - v_discount;

  v_transfer := case v_pay
    when 'cash' then 0
    when 'transfer' then v_total
    else private.check_money(coalesce((p_sale->>'transfer')::numeric, 0), 'ยอดโอน')
  end;
  if v_transfer > v_total then
    if not v_offline then
      raise exception 'ยอดโอนมากกว่ายอดสุทธิ (%)', v_total;
    end if;
    v_transfer := v_total;
  end if;
  if v_received is not null and v_received < v_total - v_transfer and not v_offline then
    raise exception 'เงินสดที่รับมาไม่พอ (ต้องได้ %)', v_total - v_transfer;
  end if;

  -- VAT: the bill discount is shared between exempt and other goods by
  -- their value; VAT is taken out of the rest (prices include VAT).
  if v_rate is not null then
    if v_subtotal > 0 then
      v_exempt := v_exsub - round(v_discount * v_exsub / v_subtotal, 2);
    end if;
    v_vat := round((v_total - v_exempt) * v_rate / (100 + v_rate), 2);
  end if;

  -- What was printed: an abbreviated tax invoice only when the phone says it
  -- printed one and this device really has that machine number. Older apps
  -- send nothing and print a receipt. Online, tax invoice mode must be on;
  -- offline, it was on when the phone printed (it may be off by now).
  if p_sale->>'doc_kind' = 'abb_tax_invoice' then
    if v_rate is not null and v_store.tax_id is not null and v_machine is not null
       and v_machine = coalesce(p_sale->>'pos_no', v_machine)
       and (v_offline or (v_store.vat_registered and v_store.tax_invoice)) then
      v_doc := 'abb_tax_invoice';
    elsif v_offline then
      v_notes := v_notes || 'พิมพ์เป็นใบกำกับภาษีอย่างย่อ แต่เลขเครื่องหรือการตั้งค่าไม่ตรง'::text;
    end if;
  end if;

  update sales set
    vat_rate = v_rate,
    vat_base = case when v_rate is not null then v_total - v_exempt - v_vat else 0 end,
    vat_amount = v_vat,
    exempt_amount = v_exempt,
    doc_kind = v_doc,
    pos_no = v_machine,
    subtotal = v_subtotal,
    discount_amount = v_discount,
    total_amount = v_total,
    cost_amount = v_cost,
    cash_amount = v_total - v_transfer,
    transfer_amount = v_transfer,
    cash_received = case when v_total - v_transfer > 0 then v_received end,
    check_note = nullif(array_to_string(v_notes, ', '), '')
  where sale_id = v_sale_id;

  return private.receipt_json(v_sale_id) || jsonb_build_object('duplicate', false);
exception
  when unique_violation then
    raise exception 'เลขที่ใบเสร็จ % ซ้ำ', v_receipt;
end $$;

-- process_checkout: the v5 call, kept so older app versions still sell.
create or replace function process_checkout(
  p_items jsonb, p_payment_method text, p_discount_amount numeric default 0
) returns jsonb
language sql security definer set search_path = public as $$
  select checkout_sale(jsonb_build_object(
    'items', p_items, 'pay', p_payment_method, 'discount', coalesce(p_discount_amount, 0)
  ));
$$;

-- ---------------------------------------------------------------------
-- Shifts. Every call is safe to send twice (client_id from the phone),
-- so the phone can keep them while offline and send them later in order.
-- ---------------------------------------------------------------------

-- What a shift should have in the drawer: float + cash sales + cash in - cash out - cash refunds.
create or replace function private.shift_json(p_shift_id bigint) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'shift_id', sh.client_id, 'device_tag', sh.device_tag, 'branch_id', sh.branch_id,
    'opened_at', sh.opened_at, 'opened_by_name', ob.display_name,
    'closed_at', sh.closed_at, 'closed_by_name', cb.display_name,
    'opening_cash', sh.opening_cash, 'counted_cash', sh.counted_cash, 'note', sh.note,
    'bills', x.bills, 'sales_total', x.sales_total, 'cash_sales', x.cash_sales, 'transfer_sales', x.transfer_sales,
    'cash_in', m.cash_in, 'cash_out', m.cash_out, 'cash_refunds', r.cash_refunds, 'refunds', r.refunds,
    'expected_cash', coalesce(sh.expected_cash,
                              sh.opening_cash + x.cash_sales + m.cash_in - m.cash_out - r.cash_refunds),
    'difference', sh.counted_cash - coalesce(sh.expected_cash,
                              sh.opening_cash + x.cash_sales + m.cash_in - m.cash_out - r.cash_refunds)
  )
  from shifts sh
  left join staff ob on ob.user_id = sh.opened_by
  left join staff cb on cb.user_id = sh.closed_by
  cross join lateral (
    select count(*)::int as bills, coalesce(sum(total_amount), 0) as sales_total,
           coalesce(sum(cash_amount), 0) as cash_sales, coalesce(sum(transfer_amount), 0) as transfer_sales
    from sales where shift_id = sh.shift_id and status = 'completed'
  ) x
  cross join lateral (
    select coalesce(sum(amount) filter (where kind = 'in'), 0) as cash_in,
           coalesce(sum(amount) filter (where kind = 'out'), 0) as cash_out
    from shift_cash_moves where shift_id = sh.shift_id
  ) m
  cross join lateral (
    select coalesce(sum(cash_amount), 0) as cash_refunds, coalesce(sum(amount), 0) as refunds
    from refunds where shift_id = sh.shift_id
  ) r
  where sh.shift_id = p_shift_id;
$$;

-- When the phone says something happened: its time, but never in the future
-- and not absurdly old.
create or replace function private.phone_time(p_at text) returns timestamptz
language plpgsql stable as $$
declare
  v timestamptz := coalesce(p_at::timestamptz, now());
begin
  if v > now() then
    v := now();
  end if;
  if v < now() - interval '40 days' then
    raise exception 'ข้อมูลเก่าเกิน 40 วัน ส่งเข้าระบบไม่ได้';
  end if;
  return v;
end $$;

-- shift_open: {"client_id", "opening_cash", "opened_at", "device_tag"}
create or replace function shift_open(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me  staff := private.need('sell');
  v_id  bigint;
  v_tag text := private.clean(p->>'device_tag', 8, 'รหัสเครื่อง');
begin
  select shift_id into v_id from shifts where client_id = (p->>'client_id')::uuid;
  if v_id is null then
    insert into shifts (store_id, branch_id, client_id, device_tag, opened_by, opened_at, opening_cash)
    values (v_me.store_id, private.branch_for(v_me, private.branch_key(p)), (p->>'client_id')::uuid, v_tag,
            v_me.user_id, private.phone_time(p->>'opened_at'),
            private.check_money(coalesce((p->>'opening_cash')::numeric, 0), 'เงินทอนตั้งต้น'))
    returning shift_id into v_id;
  elsif not exists (select 1 from shifts where shift_id = v_id and store_id = v_me.store_id
                                           and private.sees_branch(v_me, branch_id)) then
    raise exception 'รหัสกะไม่ถูกต้อง';
  end if;
  return private.shift_json(v_id);
end $$;

-- shift_cash: money in or out of the drawer.
-- {"client_id", "shift_id", "kind": "in" | "out", "amount", "note", "at"}
create or replace function shift_cash(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me    staff := private.need('sell');
  v_shift shifts%rowtype;
begin
  select * into v_shift from shifts where client_id = (p->>'shift_id')::uuid and store_id = v_me.store_id
    and private.sees_branch(v_me, branch_id);
  if not found then
    raise exception 'ไม่พบกะนี้';
  end if;
  if not exists (select 1 from shift_cash_moves where client_id = (p->>'client_id')::uuid) then
    if v_shift.closed_at is not null then
      raise exception 'กะนี้ปิดแล้ว';
    end if;
    if p->>'kind' is null or p->>'kind' not in ('in', 'out') then
      raise exception 'ประเภทเงินเข้า/ออกไม่ถูกต้อง';
    end if;
    if coalesce((p->>'amount')::numeric, 0) <= 0 then
      raise exception 'จำนวนเงินต้องมากกว่า 0';
    end if;
    insert into shift_cash_moves (store_id, shift_id, client_id, kind, amount, note, moved_at, created_by)
    values (v_me.store_id, v_shift.shift_id, (p->>'client_id')::uuid, p->>'kind',
            private.check_money((p->>'amount')::numeric, 'จำนวนเงิน'), private.clean(p->>'note', 200, 'หมายเหตุ'),
            private.phone_time(p->>'at'), v_me.user_id);
  end if;
  return private.shift_json(v_shift.shift_id);
end $$;

-- shift_close: {"shift_id", "counted_cash", "closed_at", "note"}
-- Returns what the drawer should hold and the difference.
create or replace function shift_close(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me    staff := private.need('sell');
  v_shift shifts%rowtype;
begin
  select * into v_shift from shifts
  where client_id = (p->>'shift_id')::uuid and store_id = v_me.store_id and private.sees_branch(v_me, branch_id)
  for update;
  if not found then
    raise exception 'ไม่พบกะนี้';
  end if;
  if v_shift.closed_at is null then
    update shifts set
      closed_at = greatest(private.phone_time(p->>'closed_at'), opened_at),
      closed_by = v_me.user_id,
      counted_cash = private.check_money(coalesce((p->>'counted_cash')::numeric, 0), 'เงินที่นับได้'),
      note = private.clean(p->>'note', 200, 'หมายเหตุ')
    where shift_id = v_shift.shift_id;
    -- Freeze what was expected at closing; later voids do not change a closed count.
    update shifts set expected_cash = (private.shift_json(v_shift.shift_id)->>'expected_cash')::numeric
    where shift_id = v_shift.shift_id;
  end if;
  return private.shift_json(v_shift.shift_id);
end $$;

-- shifts_of_day: shifts opened on one Thai day, for the owner's report.
-- v10: p_branch null = the caller's branch, 0 = every branch.
drop function if exists shifts_of_day(date);
create or replace function shifts_of_day(p_day date, p_branch bigint default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_me     staff := private.need('reports');
  v_branch bigint := private.branch_for(v_me, p_branch, true);
begin
  return coalesce((
    select jsonb_agg(private.shift_json(sh.shift_id) order by sh.opened_at)
    from shifts sh
    where sh.store_id = v_me.store_id and (v_branch is null or sh.branch_id = v_branch)
      and sh.opened_at >= (p_day::timestamp at time zone 'Asia/Bangkok')
      and sh.opened_at <  ((p_day + 1)::timestamp at time zone 'Asia/Bangkok')
  ), '[]'::jsonb);
end $$;

-- void_sale: cancel a sale entered by mistake and put the stock back.
create or replace function void_sale(p_sale_id bigint) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_me     staff := private.need('void');
  v_status text;
  v_branch bigint;
  v_item   record;
  v_stock  numeric;
begin
  select status, branch_id into v_status, v_branch from sales
  where sale_id = p_sale_id and store_id = v_me.store_id and private.sees_branch(v_me, branch_id) for update;
  if v_status is null then
    raise exception 'ไม่พบรายการขาย';
  end if;
  if v_status = 'voided' then
    raise exception 'รายการนี้ถูกยกเลิกไปแล้ว';
  end if;
  if exists (select 1 from tax_invoices where sale_id = p_sale_id and cancelled_at is null) then
    raise exception 'บิลนี้ออกใบกำกับภาษีเต็มรูปแล้ว ยกเลิกใบกำกับภาษีก่อน';
  end if;
  if exists (select 1 from refunds where sale_id = p_sale_id) then
    raise exception 'บิลนี้คืนเงินไปบางส่วนแล้ว ใช้คืนเงินรายการที่เหลือแทน';
  end if;

  -- Only what the sale took out of stock goes back.
  for v_item in
    select si.product_id, sum(si.quantity) as quantity, max(si.unit_cost) as unit_cost from sale_items si
    where si.sale_id = p_sale_id
      and exists (select 1 from stock_movements sm
                  where sm.sale_id = p_sale_id and sm.product_id = si.product_id and sm.reason = 'sale')
    group by si.product_id order by si.product_id
  loop
    update branch_stock set stock_quantity = stock_quantity + v_item.quantity, updated_at = now()
    where product_id = v_item.product_id and branch_id = v_branch
    returning stock_quantity into v_stock;
    insert into stock_movements (store_id, branch_id, product_id, change, reason, sale_id, balance, unit_cost, created_by)
    values (v_me.store_id, v_branch, v_item.product_id, v_item.quantity, 'void', p_sale_id, v_stock, v_item.unit_cost,
            v_me.user_id);
  end loop;

  update sales set status = 'voided', voided_at = now(), voided_by = v_me.user_id where sale_id = p_sale_id;
end $$;

-- refund_sale: give back some or all of a bill: money out, stock back in.
-- p: {
--   "sale_id": 12,
--   "items": [{"sale_item_id": 34, "quantity": 1}, ...],  -- left out: everything not yet refunded
--   "pay": "cash" | "transfer",   -- how the money goes back; default as the bill was paid
--   "reason": "ของเสีย",           -- optional
--   "client_id": "<uuid>",        -- optional; sending the same one twice refunds once
--   "shift_id": "<uuid of the shift on the phone>"   -- optional, for the cash drawer
-- }
-- A line's refund is its share of what the customer really paid (after the
-- bill discount). The last refund of a bill takes whatever is left, so the
-- refunds of a bill always add up to exactly what it cost.
-- Needs the internet: the phone never refunds on its own.
create or replace function refund_sale(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me      staff := private.need('void');
  v_sale    sales%rowtype;
  v_client  uuid;
  v_old     refunds%rowtype;
  v_reason  text;
  v_pay     text;
  v_items   jsonb := p->'items';
  v_req     record;
  v_line    sale_items%rowtype;
  v_left    numeric;
  v_amount  numeric;
  v_total   numeric := 0;
  v_cost    numeric := 0;
  v_exempt  numeric := 0;
  v_vat     numeric := 0;
  v_refund  bigint;
  v_shift   bigint;
  v_stock   numeric;
  v_lines   integer := 0;
  v_rest    numeric;
  v_q       numeric;
  v_last    boolean := false;
begin
  if jsonb_typeof(p) is distinct from 'object' then
    raise exception 'ข้อมูลการคืนเงินไม่ถูกต้อง';
  end if;
  begin
    v_client := (p->>'client_id')::uuid;
  exception when others then
    raise exception 'รหัสรายการไม่ถูกต้อง';
  end;
  if v_client is not null then
    select * into v_old from refunds where client_id = v_client;
    if found then
      if v_old.store_id <> v_me.store_id then
        raise exception 'รหัสรายการไม่ถูกต้อง';
      end if;
      return private.receipt_json(v_old.sale_id) || jsonb_build_object('duplicate', true);
    end if;
  end if;
  v_reason := private.clean(p->>'reason', 200, 'เหตุผล');

  select * into v_sale from sales
  where sale_id = (p->>'sale_id')::bigint and store_id = v_me.store_id and private.sees_branch(v_me, branch_id)
  for update;
  if not found then
    raise exception 'ไม่พบรายการขาย';
  end if;
  if v_sale.status <> 'completed' then
    raise exception 'บิลนี้ถูกยกเลิกไปแล้ว';
  end if;
  if exists (select 1 from tax_invoices where sale_id = v_sale.sale_id and cancelled_at is null) then
    raise exception 'บิลนี้ออกใบกำกับภาษีเต็มรูปแล้ว ยกเลิกใบกำกับภาษีก่อน';
  end if;

  v_pay := coalesce(p->>'pay', case when v_sale.payment_method = 'transfer' then 'transfer' else 'cash' end);
  if v_pay not in ('cash', 'transfer') then
    raise exception 'วิธีคืนเงินไม่ถูกต้อง';
  end if;
  if p->>'shift_id' is not null then
    begin
      -- the phone's drawer: at the caller's branch (cash given back there),
      -- or at the bill's branch
      select shift_id into v_shift from shifts
      where client_id = (p->>'shift_id')::uuid and store_id = v_me.store_id
        and branch_id in (v_me.branch_id, v_sale.branch_id) and closed_at is null;
    exception when others then
      v_shift := null;
    end;
  end if;
  -- Cash comes out of a drawer: without a shift from the phone (the website,
  -- or a phone whose shift has not reached the database), use the caller's
  -- own open shift, else the only open shift of the caller's branch when the
  -- bill was sold there (v10: never another branch's drawer for the caller).
  if v_shift is null and v_pay = 'cash' then
    select shift_id into v_shift from shifts
    where store_id = v_me.store_id and closed_at is null and opened_by = v_me.user_id
    order by opened_at desc limit 1;
    if v_shift is null and v_me.branch_id = v_sale.branch_id
       and (select count(*) from shifts where branch_id = v_sale.branch_id and closed_at is null) = 1 then
      select shift_id into v_shift from shifts where branch_id = v_sale.branch_id and closed_at is null;
    end if;
  end if;

  if v_items is null or jsonb_typeof(v_items) = 'null' then
    -- everything not yet refunded
    select coalesce(jsonb_agg(jsonb_build_object('sale_item_id', si.sale_item_id,
             'quantity', si.quantity - coalesce((select sum(ri.quantity) from refund_items ri
                                                 where ri.sale_item_id = si.sale_item_id), 0))), '[]'::jsonb)
    into v_items
    from sale_items si where si.sale_id = v_sale.sale_id
      and si.quantity > coalesce((select sum(ri.quantity) from refund_items ri where ri.sale_item_id = si.sale_item_id), 0);
  end if;
  if jsonb_typeof(v_items) <> 'array' then
    raise exception 'ข้อมูลการคืนเงินไม่ถูกต้อง';
  end if;
  if jsonb_array_length(v_items) = 0 then
    raise exception 'ไม่มีรายการที่จะคืน';
  end if;
  if jsonb_array_length(v_items) > 200 then
    raise exception 'รายการมากเกินไป';
  end if;

  insert into refunds (store_id, branch_id, sale_id, client_id, created_by, shift_id, reason, amount)
  values (v_me.store_id, v_sale.branch_id, v_sale.sale_id, v_client, v_me.user_id, v_shift, v_reason, 0)
  returning refund_id into v_refund;

  for v_req in
    select (e->>'sale_item_id')::bigint as sale_item_id, sum((e->>'quantity')::numeric) as quantity
    from jsonb_array_elements(v_items) e group by 1 order by 1
  loop
    v_q := round(private.check_qty(v_req.quantity), 3);
    select * into v_line from sale_items where sale_item_id = v_req.sale_item_id and sale_id = v_sale.sale_id;
    if not found then
      raise exception 'ไม่พบรายการในบิลนี้';
    end if;
    if v_line.unit <> 'kg' and v_q <> trunc(v_q) then
      raise exception '% ต้องคืนเป็นจำนวนเต็ม', v_line.product_name;
    end if;
    v_left := v_line.quantity - coalesce((select sum(quantity) from refund_items where sale_item_id = v_line.sale_item_id), 0);
    if v_q > v_left then
      raise exception '% คืนได้อีกไม่เกิน %', v_line.product_name, v_left;
    end if;
    v_amount := case when v_sale.subtotal > 0
                     then round(v_line.subtotal * v_sale.total_amount / v_sale.subtotal * v_q / v_line.quantity, 2)
                     else 0 end;
    insert into refund_items (store_id, refund_id, sale_item_id, product_id, quantity, amount, unit_cost)
    values (v_me.store_id, v_refund, v_line.sale_item_id, v_line.product_id, v_q, v_amount, v_line.unit_cost);
    v_total := v_total + v_amount;
    v_cost := v_cost + round(v_line.unit_cost * v_q, 2);
    if v_line.vat_exempt then
      v_exempt := v_exempt + v_amount;
    end if;
    v_lines := v_lines + 1;

    -- Stock comes back only if the sale took it out.
    if exists (select 1 from stock_movements
               where sale_id = v_sale.sale_id and product_id = v_line.product_id and reason = 'sale') then
      update branch_stock set stock_quantity = stock_quantity + v_q, updated_at = now()
      where product_id = v_line.product_id and branch_id = v_sale.branch_id
      returning stock_quantity into v_stock;
      insert into stock_movements (store_id, branch_id, product_id, change, reason, sale_id, balance, unit_cost,
                                   created_by, note)
      values (v_me.store_id, v_sale.branch_id, v_line.product_id, v_q, 'refund', v_sale.sale_id, v_stock,
              v_line.unit_cost, v_me.user_id, v_reason);
    end if;
  end loop;

  -- The bill is now fully refunded: the money back is exactly what is left.
  if not exists (
    select 1 from sale_items si where si.sale_id = v_sale.sale_id
      and si.quantity > coalesce((select sum(ri.quantity) from refund_items ri where ri.sale_item_id = si.sale_item_id), 0)
  ) then
    -- The last refund takes exactly what is left, VAT included, so a bill
    -- refunded in parts leaves nothing behind in the reports.
    v_last := true;
    v_total := v_sale.total_amount - v_sale.refunded_amount;
    select v_sale.exempt_amount - coalesce(sum(exempt_amount), 0), v_sale.vat_amount - coalesce(sum(vat_amount), 0)
    into v_exempt, v_vat
    from refunds where sale_id = v_sale.sale_id and refund_id <> v_refund;
  end if;
  if v_total > v_sale.total_amount - v_sale.refunded_amount then
    v_total := v_sale.total_amount - v_sale.refunded_amount;
  end if;
  if v_sale.vat_rate is null then
    v_exempt := 0;
    v_vat := 0;
  elsif not v_last then
    v_vat := round((v_total - v_exempt) * v_sale.vat_rate / (100 + v_sale.vat_rate), 2);
  end if;

  -- keep the lines adding up to the refund (rounding goes on the biggest line)
  update refund_items set amount = amount + (v_total - (select sum(amount) from refund_items where refund_id = v_refund))
  where refund_item_id = (select refund_item_id from refund_items where refund_id = v_refund
                          order by amount desc, refund_item_id limit 1);
  update refunds set
    amount = v_total,
    cost_amount = v_cost,
    cash_amount = case when v_pay = 'cash' then v_total else 0 end,
    transfer_amount = case when v_pay = 'transfer' then v_total else 0 end,
    exempt_amount = v_exempt,
    vat_amount = v_vat,
    vat_base = case when v_sale.vat_rate is not null then v_total - v_exempt - v_vat else 0 end
  where refund_id = v_refund;
  update sales set refunded_amount = refunded_amount + v_total where sale_id = v_sale.sale_id;

  return private.receipt_json(v_sale.sale_id) || jsonb_build_object('duplicate', false, 'refund_id', v_refund);
exception
  when unique_violation then
    -- the same refund sent twice at once: the other one saved it
    select * into v_old from refunds where client_id = v_client;
    if found and v_old.store_id = v_me.store_id then
      return private.receipt_json(v_old.sale_id) || jsonb_build_object('duplicate', true);
    end if;
    raise;
end $$;

-- sales_of_day: bills of one Thai day with their lines, newest first.
-- v10: p_branch null = the caller's branch, 0 = every branch.
drop function if exists sales_of_day(date);
create or replace function sales_of_day(p_day date, p_branch bigint default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_me     staff := private.need('reports');
  v_branch bigint := private.branch_for(v_me, p_branch, true);
begin
  return coalesce((
    select jsonb_agg(
      jsonb_build_object(
        'sale_id', s.sale_id, 'sale_date', s.sale_date, 'payment_method', s.payment_method,
        'receipt_no', s.receipt_no, 'cash_amount', s.cash_amount, 'transfer_amount', s.transfer_amount,
        'cash_received', s.cash_received, 'offline', s.offline, 'check_note', s.check_note,
        'received_at', s.received_at,
        'subtotal', s.subtotal, 'discount_amount', s.discount_amount, 'total_amount', s.total_amount,
        'cost_amount', s.cost_amount, 'status', s.status, 'voided_at', s.voided_at,
        'created_by_name', cb.display_name, 'voided_by_name', vb.display_name,
        'vat_rate', s.vat_rate, 'vat_base', s.vat_base, 'vat_amount', s.vat_amount,
        'exempt_amount', s.exempt_amount, 'doc_kind', s.doc_kind, 'pos_no', s.pos_no,
        'tax_invoice', private.tax_invoice_json(s.sale_id),
        'refunded_amount', s.refunded_amount, 'refunds', private.refunds_json(s.sale_id),
        'branch_id', s.branch_id, 'branch_name', br.name,
        'sale_items', coalesce((
          select jsonb_agg(jsonb_build_object(
            'sale_item_id', i.sale_item_id, 'sale_id', i.sale_id, 'product_id', i.product_id,
            'product_name', i.product_name, 'unit', i.unit, 'quantity', i.quantity,
            'unit_price', i.unit_price, 'unit_cost', i.unit_cost, 'subtotal', i.subtotal,
            'vat_exempt', i.vat_exempt
          ) order by i.sale_item_id)
          from sale_items i where i.sale_id = s.sale_id
        ), '[]'::jsonb)
      ) order by s.sale_date desc)
    from sales s
    left join staff cb on cb.user_id = s.created_by
    left join staff vb on vb.user_id = s.voided_by
    join branches br on br.branch_id = s.branch_id
    where s.store_id = v_me.store_id and (v_branch is null or s.branch_id = v_branch)
      and s.sale_date >= (p_day::timestamp at time zone 'Asia/Bangkok')
      and s.sale_date <  ((p_day + 1)::timestamp at time zone 'Asia/Bangkok')
  ), '[]'::jsonb);
end $$;

-- receipts_of_day: bills of one Thai day as receipts, for reprinting.
-- Anyone who sells may see them; there are no cost prices in a receipt.
-- v10: of one branch (p_branch, or the caller's).
drop function if exists receipts_of_day(date);
create or replace function receipts_of_day(p_day date, p_branch bigint default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_me     staff := private.need('sell');
  v_branch bigint := private.branch_for(v_me, p_branch);
begin
  return coalesce((
    select jsonb_agg(private.receipt_json(s.sale_id) order by s.sale_date desc)
    from sales s
    where s.store_id = v_me.store_id and s.branch_id = v_branch
      and s.sale_date >= (p_day::timestamp at time zone 'Asia/Bangkok')
      and s.sale_date <  ((p_day + 1)::timestamp at time zone 'Asia/Bangkok')
  ), '[]'::jsonb);
end $$;

-- issue_tax_invoice: a full tax invoice for one bill, for a customer who
-- asks. p: {"buyer_name", "buyer_address", "buyer_tax_id", "buyer_branch"}.
-- A bill has at most one live invoice; to fix one, cancel it and issue again.
-- v10: the seller is the bill's branch, numbered per branch.
create or replace function issue_tax_invoice(p_sale_id bigint, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me     staff := private.need('owner');
  v_store  branches;
  v_sname  text;
  v_sale   sales;
  v_name   text := private.clean(p->>'buyer_name', 120, 'ชื่อผู้ซื้อ');
  v_addr   text := private.clean(p->>'buyer_address', 300, 'ที่อยู่ผู้ซื้อ');
  v_taxid  text := private.tax_id(p->>'buyer_tax_id', 'เลขประจำตัวผู้เสียภาษีของผู้ซื้อ');
  v_branch text;
  v_year   text;
  v_next   integer;
  v_id     bigint;
begin
  -- locked, so the bill cannot be voided while its invoice is being made
  select * into v_sale from sales where sale_id = p_sale_id and store_id = v_me.store_id for update;
  if not found then
    raise exception 'ไม่พบรายการขาย';
  end if;
  -- One at a time per branch, so numbers never repeat or skip. (An advisory
  -- lock, so selling is not held up.)
  perform pg_advisory_xact_lock(hashtext('tax_invoices'), v_sale.branch_id::integer);
  select * into v_store from branches where branch_id = v_sale.branch_id;
  select name into v_sname from stores where store_id = v_me.store_id;
  if not v_store.vat_registered or v_store.tax_id is null then
    raise exception 'ร้านยังไม่ได้ตั้งค่า VAT';
  end if;
  if v_store.receipt_address is null then
    raise exception 'ใส่ที่อยู่ร้านในหน้า "ร้านและใบเสร็จ" ก่อนออกใบกำกับภาษี';
  end if;
  if v_sale.status <> 'completed' then
    raise exception 'บิลนี้ถูกยกเลิกแล้ว';
  end if;
  if v_sale.refunded_amount > 0 then
    raise exception 'บิลนี้คืนเงินไปแล้ว ออกใบกำกับภาษีเต็มรูปไม่ได้';
  end if;
  if v_sale.vat_rate is null then
    raise exception 'บิลนี้ขายก่อนเปิด VAT ออกใบกำกับภาษีไม่ได้';
  end if;
  if v_name is null or v_addr is null then
    raise exception 'กรุณาใส่ชื่อและที่อยู่ผู้ซื้อ';
  end if;
  if v_taxid is not null then
    v_branch := private.branch_no(p->>'buyer_branch', 'เลขสาขาผู้ซื้อ');
  end if;
  if exists (select 1 from tax_invoices where sale_id = p_sale_id and cancelled_at is null) then
    raise exception 'บิลนี้มีใบกำกับภาษีแล้ว';
  end if;

  v_year := (extract(year from now() at time zone 'Asia/Bangkok')::integer + 543)::text;
  select coalesce(max(split_part(invoice_no, '-', 2)::integer), 0) + 1 into v_next
  from tax_invoices where branch_id = v_sale.branch_id and invoice_no like v_year || '-%';

  insert into tax_invoices (store_id, branch_id, sale_id, invoice_no, buyer_name, buyer_address, buyer_tax_id,
                            buyer_branch, seller_name, seller_address, seller_tax_id, seller_branch, issued_by, replaces)
  values (v_me.store_id, v_sale.branch_id, p_sale_id, v_year || '-' || lpad(v_next::text, 5, '0'), v_name, v_addr,
          v_taxid, v_branch,
          coalesce(v_store.receipt_name, v_sname), v_store.receipt_address, v_store.tax_id, v_store.branch_no,
          v_me.user_id,
          (select max(invoice_id) from tax_invoices where sale_id = p_sale_id and cancelled_at is not null))
  returning invoice_id into v_id;
  return private.tax_invoice_json(p_sale_id);
end $$;

-- cancel_tax_invoice: a wrong full tax invoice is cancelled (kept on file);
-- the reason is printed on the one that replaces it.
drop function if exists cancel_tax_invoice(bigint);
create or replace function cancel_tax_invoice(p_invoice_id bigint, p_reason text default null) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_me staff := private.need('owner');
begin
  update tax_invoices set cancelled_at = now(), cancelled_by = v_me.user_id,
    cancel_reason = private.clean(p_reason, 200, 'เหตุผล')
  where invoice_id = p_invoice_id and store_id = v_me.store_id and cancelled_at is null;
  if not found then
    raise exception 'ไม่พบใบกำกับภาษี หรือยกเลิกไปแล้ว';
  end if;
end $$;

-- Bills with VAT (+) and their refunds (-, on the day of the refund).
-- v10: of one branch (each branch files its own return).
drop function if exists private.vat_events(bigint, timestamptz, timestamptz);
create or replace function private.vat_events(p_branch bigint, p_start timestamptz, p_end timestamptz)
returns table (at timestamptz, bills integer, total numeric, exempt numeric, base numeric, vat numeric, refunds numeric)
language sql stable security definer set search_path = public as $$
  select s.sale_date, 1, s.total_amount, s.exempt_amount, s.vat_base, s.vat_amount, 0::numeric
  from sales s
  where s.branch_id = p_branch and s.status = 'completed' and s.vat_rate is not null
    and s.sale_date >= p_start and s.sale_date < p_end
  union all
  select r.refunded_at, 0, -r.amount, -r.exempt_amount, -r.vat_base, -r.vat_amount, r.amount
  from refunds r join sales s on s.sale_id = r.sale_id
  where r.branch_id = p_branch and s.status = 'completed' and s.vat_rate is not null
    and r.refunded_at >= p_start and r.refunded_at < p_end;
$$;

-- vat_report: output tax of one month (refunds of the month taken off) (for the monthly VAT return, ภ.พ.30),
-- per Thai day, plus the full tax invoices issued that month.
-- v10: of one branch (p_branch, or the caller's), with its seller details.
drop function if exists vat_report(date);
create or replace function vat_report(p_month date, p_branch bigint default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_me    staff := private.need('reports');
  v_br    branches;
  v_from  date := date_trunc('month', p_month)::date;
  v_to    date := (date_trunc('month', p_month) + interval '1 month')::date;
  v_start timestamptz := v_from::timestamp at time zone 'Asia/Bangkok';
  v_end   timestamptz := v_to::timestamp at time zone 'Asia/Bangkok';
begin
  select * into v_br from branches where branch_id = private.branch_for(v_me, p_branch);
  return jsonb_build_object(
    'month', v_from,
    'branch', jsonb_build_object('branch_id', v_br.branch_id, 'name', v_br.name, 'tax_id', v_br.tax_id,
                                 'branch_no', v_br.branch_no, 'seller_name', v_br.receipt_name,
                                 'vat_registered', v_br.vat_registered),
    'days', coalesce((
      select jsonb_agg(jsonb_build_object(
        'day', d.day, 'bills', d.bills, 'total', d.total, 'exempt', d.exempt, 'base', d.base, 'vat', d.vat,
        'refunds', d.refunds
      ) order by d.day)
      from (
        select (v.at at time zone 'Asia/Bangkok')::date as day, sum(v.bills) as bills,
               sum(v.total) as total, sum(v.exempt) as exempt, sum(v.base) as base, sum(v.vat) as vat,
               sum(v.refunds) as refunds
        from private.vat_events(v_br.branch_id, v_start, v_end) v
        group by 1
      ) d
    ), '[]'::jsonb),
    'totals', (
      select jsonb_build_object(
        'bills', coalesce(sum(v.bills), 0), 'total', coalesce(sum(v.total), 0), 'exempt', coalesce(sum(v.exempt), 0),
        'base', coalesce(sum(v.base), 0), 'vat', coalesce(sum(v.vat), 0), 'refunds', coalesce(sum(v.refunds), 0)
      )
      from private.vat_events(v_br.branch_id, v_start, v_end) v
    ),
    -- bills sold while VAT was off (not in the totals above)
    'no_vat_bills', (
      select count(*) from sales s
      where s.branch_id = v_br.branch_id and s.status = 'completed' and s.vat_rate is null
        and s.sale_date >= v_start and s.sale_date < v_end
    ),
    'invoices', coalesce((
      select jsonb_agg(jsonb_build_object(
        'invoice_no', t.invoice_no, 'issued_at', t.issued_at, 'receipt_no', s.receipt_no, 'sale_id', s.sale_id,
        'buyer_name', t.buyer_name, 'buyer_tax_id', t.buyer_tax_id, 'base', s.vat_base, 'vat', s.vat_amount,
        'exempt', s.exempt_amount, 'total', s.total_amount, 'cancelled', t.cancelled_at is not null
      ) order by t.invoice_no)
      from tax_invoices t join sales s on s.sale_id = t.sale_id
      where t.branch_id = v_br.branch_id and t.issued_at >= v_start and t.issued_at < v_end
    ), '[]'::jsonb)
  );
end $$;

-- =====================================================================
-- Reports
-- =====================================================================

-- income_summary: totals per Thai hour, day or month, completed sales only.
-- p_group: 'hour', 'day' or 'month'. p_from / p_to are inclusive dates.
-- bills/gross/discounts count on the day of the sale; refunds (v9) on the
-- day of the refund. revenue = gross - discounts - refunds; cash and
-- transfer are what stayed in the shop after refunds.
-- v10: p_branch null = the caller's branch, 0 = every branch together.
drop function if exists income_summary(date, date, text);
drop function if exists income_summary(date, date, text, bigint);
create function income_summary(p_from date, p_to date, p_group text default 'day', p_branch bigint default null)
returns table (
  period    date,
  bills     integer,
  revenue   numeric,
  cost      numeric,
  profit    numeric,
  cash      numeric,
  transfer  numeric,
  gross     numeric,
  discounts numeric,
  refunds   numeric,
  hour      integer
)
language plpgsql stable security definer set search_path = public as $$
declare
  v_me   staff := private.need('reports');
  v_br   bigint := private.branch_for(v_me, p_branch, true);
  v_unit text := case when p_group in ('hour', 'month') then p_group else 'day' end;
  v_t0   timestamptz := p_from::timestamp at time zone 'Asia/Bangkok';
  v_t1   timestamptz := (p_to + 1)::timestamp at time zone 'Asia/Bangkok';
begin
  return query
  with ev as (
    select s.sale_date as at, 1 as bills, s.subtotal as gross, s.discount_amount as discounts, 0::numeric as refunds,
           s.total_amount as revenue, s.cost_amount as cost, s.cash_amount as cash, s.transfer_amount as transfer
    from sales s
    where s.store_id = v_me.store_id and (v_br is null or s.branch_id = v_br)
      and s.status = 'completed' and s.sale_date >= v_t0 and s.sale_date < v_t1
    union all
    select r.refunded_at, 0, 0, 0, r.amount, -r.amount, -r.cost_amount, -r.cash_amount, -r.transfer_amount
    from refunds r join sales s on s.sale_id = r.sale_id
    where r.store_id = v_me.store_id and (v_br is null or r.branch_id = v_br)
      and s.status = 'completed' and r.refunded_at >= v_t0 and r.refunded_at < v_t1
  )
  select
    date_trunc(v_unit, ev.at at time zone 'Asia/Bangkok')::date,
    sum(ev.bills)::integer,
    sum(ev.revenue),
    sum(ev.cost),
    sum(ev.revenue - ev.cost),
    coalesce(sum(ev.cash), 0),
    coalesce(sum(ev.transfer), 0),
    sum(ev.gross),
    sum(ev.discounts),
    sum(ev.refunds),
    case when v_unit = 'hour' then extract(hour from ev.at at time zone 'Asia/Bangkok')::integer end
  from ev
  group by 1, 11
  order by 1, 11;
end $$;

-- branch_summary: each branch side by side between two Thai dates
-- (inclusive), counted as income_summary counts (owner or main-branch staff
-- who may see reports).
create or replace function branch_summary(p_from date, p_to date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_me staff := private.need('reports');
  v_t0 timestamptz := p_from::timestamp at time zone 'Asia/Bangkok';
  v_t1 timestamptz := (p_to + 1)::timestamp at time zone 'Asia/Bangkok';
begin
  if not private.at_main(v_me) then
    raise exception 'บัญชีนี้ไม่มีสิทธิ์ทำรายการนี้' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'branch_id', b.branch_id, 'name', b.name, 'is_main', b.is_main, 'is_active', b.is_active,
      'bills', x.bills, 'revenue', x.revenue, 'cost', x.cost, 'profit', x.revenue - x.cost,
      'cash', x.cash, 'transfer', x.transfer, 'refunds', x.refunds
    ) order by not b.is_main, b.name)
    from branches b
    cross join lateral (
      select coalesce(sum(e.bills), 0)::int as bills, coalesce(sum(e.revenue), 0) as revenue,
             coalesce(sum(e.cost), 0) as cost, coalesce(sum(e.cash), 0) as cash,
             coalesce(sum(e.transfer), 0) as transfer, coalesce(sum(e.refunds), 0) as refunds
      from (
        select 1 as bills, s.total_amount as revenue, s.cost_amount as cost, s.cash_amount as cash,
               s.transfer_amount as transfer, 0::numeric as refunds
        from sales s
        where s.branch_id = b.branch_id and s.status = 'completed' and s.sale_date >= v_t0 and s.sale_date < v_t1
        union all
        select 0, -r.amount, -r.cost_amount, -r.cash_amount, -r.transfer_amount, r.amount
        from refunds r join sales s on s.sale_id = r.sale_id
        where r.branch_id = b.branch_id and s.status = 'completed' and r.refunded_at >= v_t0 and r.refunded_at < v_t1
      ) e
    ) x
    where b.store_id = v_me.store_id and (b.is_active or x.bills > 0 or x.refunds > 0)
  ), '[]'::jsonb);
end $$;

-- branch_overview (v11): one card per branch for the website: today, this
-- month, the last p_days days of sales (for a small chart), and stock.
-- Counted as income_summary counts. Owner or main-branch staff with reports.
create or replace function branch_overview(p_days integer default 14) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_me    staff := private.need('reports');
  v_today date := (now() at time zone 'Asia/Bangkok')::date;
  v_days  integer := least(greatest(coalesce(p_days, 14), 1), 92);
  v_first date := least(date_trunc('month', v_today)::date, v_today - (v_days - 1));
  v_t0    timestamptz := v_first::timestamp at time zone 'Asia/Bangkok';
  v_owner boolean := v_me.role = 'owner';
begin
  if not private.at_main(v_me) then
    raise exception 'บัญชีนี้ไม่มีสิทธิ์ทำรายการนี้' using errcode = '42501';
  end if;
  return coalesce((
    with ev as (
      select s.branch_id, (s.sale_date at time zone 'Asia/Bangkok')::date as day, 1 as bills,
             s.total_amount as revenue, s.cost_amount as cost
      from sales s
      where s.store_id = v_me.store_id and s.status = 'completed' and s.sale_date >= v_t0
      union all
      select r.branch_id, (r.refunded_at at time zone 'Asia/Bangkok')::date, 0, -r.amount, -r.cost_amount
      from refunds r join sales s on s.sale_id = r.sale_id
      where r.store_id = v_me.store_id and s.status = 'completed' and r.refunded_at >= v_t0
    ),
    daily as (
      select ev.branch_id, ev.day, sum(ev.bills)::int as bills, sum(ev.revenue) as revenue, sum(ev.cost) as cost
      from ev group by 1, 2
    )
    select jsonb_agg(jsonb_build_object(
      'branch_id', b.branch_id, 'name', b.name, 'is_main', b.is_main, 'is_active', b.is_active,
      'staff', case when v_owner then (select count(*) from staff st where st.branch_id = b.branch_id and st.is_active) end,
      'today', (select jsonb_build_object('bills', coalesce(sum(d.bills), 0), 'revenue', coalesce(sum(d.revenue), 0),
                                          'profit', coalesce(sum(d.revenue - d.cost), 0))
                from daily d where d.branch_id = b.branch_id and d.day = v_today),
      'month', (select jsonb_build_object('bills', coalesce(sum(d.bills), 0), 'revenue', coalesce(sum(d.revenue), 0),
                                          'profit', coalesce(sum(d.revenue - d.cost), 0))
                from daily d where d.branch_id = b.branch_id and d.day >= date_trunc('month', v_today)::date),
      'days', (select jsonb_agg(jsonb_build_object('day', g.day, 'revenue', coalesce(d.revenue, 0)) order by g.day)
               from generate_series(v_today - (v_days - 1), v_today, interval '1 day') as g0(t)
               cross join lateral (select g0.t::date as day) g
               left join daily d on d.branch_id = b.branch_id and d.day = g.day),
      'stock', (select jsonb_build_object(
                  'products', count(*) filter (where p.track_stock),
                  'low', count(*) filter (where p.track_stock and bs.stock_quantity > 0 and bs.stock_quantity <= bs.low_stock_at),
                  'out', count(*) filter (where p.track_stock and bs.stock_quantity <= 0),
                  'value', coalesce(round(sum(greatest(bs.stock_quantity, 0) * bs.cost_price), 2), 0))
                from branch_stock bs join products p on p.product_id = bs.product_id
                where bs.branch_id = b.branch_id and p.is_active and bs.is_sold)
    ) order by not b.is_main, b.name)
    from branches b
    where b.store_id = v_me.store_id
  ), '[]'::jsonb);
end $$;

-- stock_report: per product, what came in and went out between two Thai
-- dates (inclusive), with opening and closing stock worked back from the
-- current stock and the movement log.
-- v10: p_branch null = the caller's branch, 0 = every branch together.
drop function if exists stock_report(date, date);
drop function if exists stock_report(date, date, bigint);
-- v11: transferred = goods in from the main branch (+) or sent out to other
-- branches (-); zero when every branch is counted together.
create function stock_report(p_from date, p_to date, p_branch bigint default null)
returns table (
  product_id     bigint,
  name           text,
  category       text,
  unit           text,
  is_active      boolean,
  cost_price     numeric,
  opening        numeric,
  received       numeric,
  received_value numeric,
  sold           numeric,
  removed        numeric,
  removed_value  numeric,
  adjusted       numeric,
  closing        numeric,
  transferred    numeric
)
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare
  v_me staff := private.need('reports');
  v_br bigint := private.branch_for(v_me, p_branch, true);
begin
  return query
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
                                         and sm.reason in ('sale', 'void', 'refund')), 0) as sold,
      coalesce(-sum(sm.change) filter (where sm.created_at >= b.t0 and sm.created_at < b.t1
                                         and sm.reason in ('waste', 'use', 'lost', 'return')), 0) as removed,
      coalesce(-sum(sm.change * coalesce(sm.unit_cost, 0)) filter (where sm.created_at >= b.t0 and sm.created_at < b.t1
                                         and sm.reason in ('waste', 'use', 'lost', 'return')), 0) as removed_value,
      coalesce(sum(sm.change) filter (where sm.created_at >= b.t0 and sm.created_at < b.t1
                                        and sm.reason = 'adjust'), 0) as adjusted,
      coalesce(sum(sm.change) filter (where sm.created_at >= b.t0 and sm.created_at < b.t1
                                        and sm.reason in ('transfer_in', 'transfer_out')), 0) as transferred
    from stock_movements sm cross join bounds b
    where sm.store_id = v_me.store_id and (v_br is null or sm.branch_id = v_br) and sm.created_at >= b.t0
    group by sm.product_id
  ),
  -- stock now, and the cost (averaged by stock when every branch is counted)
  q as (
    select bs.product_id, sum(bs.stock_quantity) as stock_quantity,
           -- weighted by stock (what the goods on hand cost), plain average when none is left
           round(coalesce(sum(bs.stock_quantity * bs.cost_price) filter (where bs.stock_quantity > 0)
                          / nullif(sum(bs.stock_quantity) filter (where bs.stock_quantity > 0), 0),
                          avg(bs.cost_price)), 2) as cost_price
    from branch_stock bs
    where bs.store_id = v_me.store_id and (v_br is null or bs.branch_id = v_br)
    group by bs.product_id
  )
  select p.product_id, p.name, p.category, p.unit, p.is_active, q.cost_price,
         q.stock_quantity - coalesce(m.after_end, 0) - coalesce(m.in_range, 0),
         coalesce(m.received, 0), round(coalesce(m.received_value, 0), 2), coalesce(m.sold, 0),
         coalesce(m.removed, 0), round(coalesce(m.removed_value, 0), 2), coalesce(m.adjusted, 0),
         q.stock_quantity - coalesce(m.after_end, 0), coalesce(m.transferred, 0)
  from products p
  join q on q.product_id = p.product_id
  left join m on m.product_id = p.product_id
  where p.store_id = v_me.store_id
    and (p.is_active or m.product_id is not null or q.stock_quantity <> 0)
  order by p.category, p.name;
end $$;

-- product_sales: what each product sold between two Thai dates (inclusive),
-- completed sales only. A bill discount is shared over its lines by line
-- value, so the totals here add up to income_summary.
-- v10: p_branch null = the caller's branch, 0 = every branch together.
drop function if exists product_sales(date, date);
drop function if exists product_sales(date, date, bigint);
create function product_sales(p_from date, p_to date, p_branch bigint default null)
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
language plpgsql stable security definer set search_path = public as $$
#variable_conflict use_column
declare
  v_me staff := private.need('reports');
  v_br bigint := private.branch_for(v_me, p_branch, true);
begin
  return query
  with lines as (
    select si.product_id, si.product_name, si.unit, si.quantity, s.sale_id,
           case when s.subtotal > 0 then si.subtotal * s.total_amount / s.subtotal else 0 end as revenue,
           si.unit_cost * si.quantity as cost
    from sale_items si
    join sales s on s.sale_id = si.sale_id
    where s.store_id = v_me.store_id and (v_br is null or s.branch_id = v_br)
      and s.status = 'completed'
      and s.sale_date >= (p_from::timestamp at time zone 'Asia/Bangkok')
      and s.sale_date <  ((p_to + 1)::timestamp at time zone 'Asia/Bangkok')
    union all
    -- refunds, on the day of the refund (sale_id null: not a bill sold)
    select ri.product_id, si.product_name, si.unit, -ri.quantity, null,
           -ri.amount, -ri.unit_cost * ri.quantity
    from refund_items ri
    join refunds r on r.refund_id = ri.refund_id
    join sale_items si on si.sale_item_id = ri.sale_item_id
    join sales s on s.sale_id = r.sale_id
    where r.store_id = v_me.store_id and (v_br is null or r.branch_id = v_br)
      and s.status = 'completed'
      and r.refunded_at >= (p_from::timestamp at time zone 'Asia/Bangkok')
      and r.refunded_at <  ((p_to + 1)::timestamp at time zone 'Asia/Bangkok')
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
end $$;

-- =====================================================================
-- Product photos: Supabase Storage, public bucket "product-images",
-- shrunk on the phone to about 480px (~20-40 KB). Anyone with the link can
-- view a photo (no secrets in product photos); only people who may edit
-- products can add or remove them, and only in their own shop's folder
-- (s<store_id>/p<product_id>/<time>.jpg).
-- Skipped on a plain PostgreSQL without Supabase Storage.
-- =====================================================================
do $$
begin
  if exists (select 1 from pg_namespace where nspname = 'storage') then
    insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
    values ('product-images', 'product-images', true, 300000, array['image/webp', 'image/jpeg'])
    on conflict (id) do update set
      public = true,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

    execute 'drop policy if exists product_images_insert on storage.objects';
    execute 'drop policy if exists product_images_delete on storage.objects';
    execute 'drop policy if exists product_images_select on storage.objects';
    execute $p$create policy product_images_insert on storage.objects for insert to authenticated
             with check (bucket_id = 'product-images'
                         and private.can_edit_photos((storage.foldername(name))[1]))$p$;
    execute $p$create policy product_images_delete on storage.objects for delete to authenticated
             using (bucket_id = 'product-images'
                    and private.can_edit_photos((storage.foldername(name))[1]))$p$;
    -- Deleting needs to find the file first.
    execute $p$create policy product_images_select on storage.objects for select to authenticated
             using (bucket_id = 'product-images'
                    and private.can_edit_photos((storage.foldername(name))[1]))$p$;
  end if;
end $$;

-- =====================================================================
-- Who may call what
-- =====================================================================

-- Functions made earlier could be called by anyone (PostgreSQL lets PUBLIC
-- execute new functions; Supabase also granted anon). Take that away.
revoke execute on all functions in schema private from public;
do $$
declare
  f regprocedure;
begin
  for f in
    select p.oid::regprocedure from pg_proc p
    where p.pronamespace = 'public'::regnamespace
      and p.proname in ('my_profile', 'claim_owner', 'staff_list', 'staff_update', 'list_products',
                        'save_product', 'archive_product', 'restore_product', 'rename_category',
                        'set_product_image', 'receive_stock', 'receive_stock_batch', 'adjust_stock',
                        'remove_stock', 'list_moves', 'product_moves', 'process_checkout', 'void_sale',
                        'checkout_sale', 'save_store_settings', 'receipts_of_day',
                        'register_device', 'device_list', 'save_device', 'issue_tax_invoice',
                        'cancel_tax_invoice', 'vat_report',
                        'shift_open', 'shift_cash', 'shift_close', 'shifts_of_day',
                        'sales_of_day', 'income_summary', 'stock_report', 'product_sales',
                        'refund_sale', 'branch_list', 'save_branch', 'price_table', 'save_branch_prices',
                        'branch_summary', 'transfer_stock', 'branch_overview')
  loop
    execute format('revoke execute on function %s from public', f);
    if exists (select 1 from pg_roles where rolname = 'anon') then
      execute format('revoke execute on function %s from anon', f);
    end if;
  end loop;
end $$;

-- New tables and functions are not opened to the API by themselves.
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'anon') then
    alter default privileges in schema public revoke select, insert, update, delete on tables from anon, authenticated;
    alter default privileges in schema public revoke execute on functions from anon, authenticated;
    alter default privileges in schema public revoke usage, select on sequences from anon, authenticated;
  end if;
  alter default privileges in schema public revoke execute on functions from public;
end $$;

-- Signed-in people may call the functions; each one checks permissions itself.
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'authenticated') then
    grant usage on schema private to anon, authenticated;
    grant execute on function private.check_request() to anon, authenticated;
    -- The rate limit runs before every API call, also the Edge Function's
    -- admin calls (service_role); without this they all fail.
    if exists (select 1 from pg_roles where rolname = 'service_role') then
      grant execute on function private.check_request() to service_role;
    end if;
    grant execute on function private.can_edit_photos(text) to authenticated;

    grant execute on function my_profile() to authenticated;
    grant execute on function claim_owner(text) to authenticated;
    grant execute on function staff_list() to authenticated;
    grant execute on function staff_update(uuid, text, jsonb, boolean) to authenticated;
    grant execute on function list_products(boolean, bigint) to authenticated;
    grant execute on function save_product(bigint, text, text, text, numeric, numeric, numeric, text, numeric, boolean, jsonb) to authenticated;
    grant execute on function archive_product(bigint) to authenticated;
    grant execute on function restore_product(bigint) to authenticated;
    grant execute on function rename_category(text, text) to authenticated;
    grant execute on function set_product_image(bigint, text) to authenticated;
    grant execute on function receive_stock(bigint, numeric, numeric, text, bigint) to authenticated;
    grant execute on function receive_stock_batch(jsonb, text, bigint) to authenticated;
    grant execute on function adjust_stock(bigint, numeric, text, bigint) to authenticated;
    grant execute on function remove_stock(bigint, numeric, text, text, bigint) to authenticated;
    grant execute on function list_moves(date, date, bigint, text[], integer, bigint) to authenticated;
    grant execute on function product_moves(bigint, integer, bigint) to authenticated;
    grant execute on function process_checkout(jsonb, text, numeric) to authenticated;
    grant execute on function checkout_sale(jsonb) to authenticated;
    grant execute on function save_store_settings(jsonb) to authenticated;
    grant execute on function receipts_of_day(date, bigint) to authenticated;
    grant execute on function register_device(text) to authenticated;
    grant execute on function device_list() to authenticated;
    grant execute on function save_device(text, text, text) to authenticated;
    grant execute on function issue_tax_invoice(bigint, jsonb) to authenticated;
    grant execute on function cancel_tax_invoice(bigint, text) to authenticated;
    grant execute on function vat_report(date, bigint) to authenticated;
    grant execute on function shift_open(jsonb) to authenticated;
    grant execute on function shift_cash(jsonb) to authenticated;
    grant execute on function shift_close(jsonb) to authenticated;
    grant execute on function shifts_of_day(date, bigint) to authenticated;
    grant execute on function void_sale(bigint) to authenticated;
    grant execute on function refund_sale(jsonb) to authenticated;
    grant execute on function sales_of_day(date, bigint) to authenticated;
    grant execute on function income_summary(date, date, text, bigint) to authenticated;
    grant execute on function stock_report(date, date, bigint) to authenticated;
    grant execute on function product_sales(date, date, bigint) to authenticated;
    grant execute on function branch_list() to authenticated;
    grant execute on function save_branch(jsonb) to authenticated;
    grant execute on function price_table() to authenticated;
    grant execute on function save_branch_prices(jsonb) to authenticated;
    grant execute on function branch_summary(date, date) to authenticated;
    grant execute on function transfer_stock(bigint, jsonb, text, uuid) to authenticated;
    grant execute on function branch_overview(integer) to authenticated;
  end if;
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant usage on schema private to service_role;
    grant select, insert, update on staff to service_role;
    grant select on stores to service_role;
    grant select on branches to service_role;
  end if;
end $$;

-- Run the rate limit before every API request.
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'authenticator') then
    alter role authenticator set pgrst.db_pre_request = 'private.check_request';
    notify pgrst, 'reload config';
  end if;
end $$;
