-- DEZXKYU Store schema. Jalankan di Supabase SQL Editor.
create extension if not exists pgcrypto;
create table public.profiles (
 id uuid primary key references auth.users(id) on delete cascade,
 email text,
 role text not null default 'member' check (role in ('member','admin')),
 created_at timestamptz not null default now()
);
create table public.products (
 id uuid primary key default gen_random_uuid(),
 name text not null,
 description text,
 category text,
 price bigint not null check(price >= 0),
 delivery_mode text not null default 'manual' check(delivery_mode in ('manual','automatic','both')),
 -- Isi hanya dengan konten digital yang aman dan legal. Jangan simpan kredensial akun pihak ketiga.
 delivery_content text,
 active boolean not null default true,
 created_at timestamptz not null default now()
);
create table public.orders (
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references auth.users(id),
 product_id uuid not null references public.products(id),
 amount bigint not null check(amount >= 0),
 status text not null default 'awaiting_payment' check(status in ('awaiting_payment','payment_submitted','paid','rejected','delivered','cancelled')),
 customer_note text,
 created_at timestamptz not null default now()
);
create table public.payments (
 id uuid primary key default gen_random_uuid(),
 order_id uuid not null references public.orders(id) on delete cascade,
 user_id uuid not null references auth.users(id),
 proof_path text not null,
 status text not null default 'pending' check(status in ('pending','approved','rejected')),
 owner_note text,
 reviewed_at timestamptz,
 created_at timestamptz not null default now()
);
create table public.deliveries (
 id uuid primary key default gen_random_uuid(),
 order_id uuid not null unique references public.orders(id) on delete cascade,
 user_id uuid not null references auth.users(id),
 delivery_type text not null check(delivery_type in ('manual','automatic')),
 content text,
 delivered_at timestamptz,
 created_at timestamptz not null default now()
);
create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path=public
as $$ select exists(select 1 from public.profiles where id=auth.uid() and role='admin'); $$;
alter table public.profiles enable row level security;
alter table public.products enable row level security;
alter table public.orders enable row level security;
alter table public.payments enable row level security;
alter table public.deliveries enable row level security;
create policy "profile read self or admin" on public.profiles for select using(id=auth.uid() or public.is_admin());
create policy "profile self update limited" on public.profiles for update using(id=auth.uid()) with check(id=auth.uid() and role='member');
create policy "public read active products" on public.products for select using(active=true or public.is_admin());
create policy "admin manage products" on public.products for all using(public.is_admin()) with check(public.is_admin());
create policy "member read own orders" on public.orders for select using(user_id=auth.uid() or public.is_admin());
create policy "member create own orders" on public.orders for insert with check(user_id=auth.uid());
create policy "admin update orders" on public.orders for update using(public.is_admin()) with check(public.is_admin());
create policy "member read own payments" on public.payments for select using(user_id=auth.uid() or public.is_admin());
create policy "member submit own payment" on public.payments for insert with check(user_id=auth.uid());
create policy "admin review payments" on public.payments for update using(public.is_admin()) with check(public.is_admin());
create policy "member read own deliveries" on public.deliveries for select using(user_id=auth.uid() or public.is_admin());
create policy "admin manage deliveries" on public.deliveries for all using(public.is_admin()) with check(public.is_admin());
-- Profil otomatis dibuat ketika akun terdaftar.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path=public
as $$ begin insert into public.profiles(id,email) values(new.id,new.email); return new; end; $$;
create trigger on_auth_user_created after insert on auth.users for each row execute procedure public.handle_new_user();
-- Owner: setelah akun dibuat, ubah role akun owner menjadi admin dari SQL Editor:
-- update public.profiles set role='admin' where email='EMAIL_OWNER';
-- Buat Storage bucket bernama payment-proofs (private), lalu tambahkan policy upload/read
-- berbasis auth.uid() dan admin. Jangan jadikan bucket bukti pembayaran public.
