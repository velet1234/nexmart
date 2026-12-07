-- NEXMART Supabase database schema
-- Run this entire file in Supabase SQL Editor for a new project.
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  phone text,
  created_at timestamptz not null default now()
);

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  category text not null default 'other',
  description text,
  image_url text,
  price numeric(12,2) not null check (price >= 0),
  currency text not null default 'TRY',
  is_active boolean not null default true,
  stock_status text not null default 'available' check (stock_status in ('available','unavailable','limited')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete restrict,
  order_number bigint generated always as identity unique,
  status text not null default 'pending' check (status in ('pending','awaiting_payment','paid','processing','completed','cancelled','refunded')),
  total numeric(12,2) not null check (total >= 0),
  currency text not null default 'TRY',
  customer_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  product_id uuid references public.products(id) on delete set null,
  product_name text not null,
  quantity integer not null check (quantity > 0),
  unit_price numeric(12,2) not null check (unit_price >= 0),
  subtotal numeric(12,2) not null check (subtotal >= 0),
  created_at timestamptz not null default now()
);

create table if not exists public.payment_records (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete restrict,
  provider text not null default 'manual',
  provider_reference text,
  amount numeric(12,2) not null check (amount >= 0),
  currency text not null default 'TRY',
  status text not null default 'pending' check (status in ('pending','verified','failed','refunded')),
  proof_url text,
  created_at timestamptz not null default now()
);

create index if not exists products_active_idx on public.products(is_active, category);
create index if not exists orders_user_created_idx on public.orders(user_id, created_at desc);
create index if not exists order_items_order_idx on public.order_items(order_id);
create index if not exists payments_order_idx on public.payment_records(order_id);

alter table public.profiles enable row level security;
alter table public.products enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;
alter table public.payment_records enable row level security;

drop policy if exists "Profiles can read own profile" on public.profiles;
create policy "Profiles can read own profile" on public.profiles for select to authenticated using (auth.uid() = id);
drop policy if exists "Profiles can update own profile" on public.profiles;
create policy "Profiles can update own profile" on public.profiles for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);

drop policy if exists "Anyone can read active products" on public.products;
create policy "Anyone can read active products" on public.products for select to anon, authenticated using (is_active or (auth.jwt() -> 'app_metadata' ->> 'role') = 'admin');
drop policy if exists "Admins manage products" on public.products;
create policy "Admins manage products" on public.products for all to authenticated using ((auth.jwt() -> 'app_metadata' ->> 'role') = 'admin') with check ((auth.jwt() -> 'app_metadata' ->> 'role') = 'admin');

drop policy if exists "Users read own orders and admins read all" on public.orders;
create policy "Users read own orders and admins read all" on public.orders for select to authenticated using (auth.uid() = user_id or (auth.jwt() -> 'app_metadata' ->> 'role') = 'admin');
drop policy if exists "Users create own pending orders" on public.orders;
create policy "Users create own pending orders" on public.orders for insert to authenticated with check (auth.uid() = user_id and status = 'pending');
drop policy if exists "Admins update orders" on public.orders;
create policy "Admins update orders" on public.orders for update to authenticated using ((auth.jwt() -> 'app_metadata' ->> 'role') = 'admin') with check ((auth.jwt() -> 'app_metadata' ->> 'role') = 'admin');

drop policy if exists "Read items belonging to own orders or admin" on public.order_items;
create policy "Read items belonging to own orders or admin" on public.order_items for select to authenticated using (exists (select 1 from public.orders o where o.id = order_id and (o.user_id = auth.uid() or (auth.jwt() -> 'app_metadata' ->> 'role') = 'admin')));
drop policy if exists "Insert items into own pending orders" on public.order_items;
create policy "Insert items into own pending orders" on public.order_items for insert to authenticated with check (exists (select 1 from public.orders o where o.id = order_id and o.user_id = auth.uid() and o.status = 'pending'));
drop policy if exists "Admins manage order items" on public.order_items;
create policy "Admins manage order items" on public.order_items for all to authenticated using ((auth.jwt() -> 'app_metadata' ->> 'role') = 'admin') with check ((auth.jwt() -> 'app_metadata' ->> 'role') = 'admin');

drop policy if exists "Users read own payments or admins" on public.payment_records;
create policy "Users read own payments or admins" on public.payment_records for select to authenticated using (auth.uid() = user_id or (auth.jwt() -> 'app_metadata' ->> 'role') = 'admin');
drop policy if exists "Users create own pending payment records" on public.payment_records;
create policy "Users create own pending payment records" on public.payment_records for insert to authenticated with check (auth.uid() = user_id and status = 'pending');
drop policy if exists "Admins manage payment records" on public.payment_records;
create policy "Admins manage payment records" on public.payment_records for all to authenticated using ((auth.jwt() -> 'app_metadata' ->> 'role') = 'admin') with check ((auth.jwt() -> 'app_metadata' ->> 'role') = 'admin');

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public
as $$
begin
  insert into public.profiles (id, display_name, phone)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'full_name', new.raw_user_meta_data ->> 'name'), new.phone)
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
for each row execute procedure public.handle_new_user();

-- Important: totals must be calculated/validated on a trusted server before accepting payment.
-- Never put a Supabase service_role key or payment/provider secrets in browser code.
