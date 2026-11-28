-- ════════════════════════════════════════════════════════════════
--  GULISTAN BY AJ — Supabase schema
--  Run once in: Supabase Dashboard → SQL Editor → New query → Run
-- ════════════════════════════════════════════════════════════════

create extension if not exists pgcrypto;

-- ── ADMINS ─────────────────────────────────────────────────────────
create table if not exists public.admins (
  email text primary key,
  created_at timestamptz default now()
);

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.admins where lower(email) = lower(coalesce(auth.jwt() ->> 'email', '')));
$$;

-- ── SETTINGS (key → json) ──────────────────────────────────────────
create table if not exists public.settings (
  key text primary key,
  value jsonb not null default '{}'::jsonb,
  updated_at timestamptz default now()
);

-- ── CATEGORIES ─────────────────────────────────────────────────────
create table if not exists public.categories (
  id text primary key,
  name text not null,
  emoji text default '',
  image text default '',
  sort int default 0,
  active boolean default true,
  created_at timestamptz default now()
);

-- ── PRODUCTS ───────────────────────────────────────────────────────
create table if not exists public.products (
  id text primary key,
  category_id text references public.categories(id) on update cascade on delete set null,
  name text not null,
  short text default '',
  size text default '',
  price numeric(10,0) not null default 0,
  compare_price numeric(10,0),
  badge text,
  featured boolean default false,
  stock int,                       -- null = unlimited
  active boolean default true,
  sort int default 0,
  images text[] default '{}',
  description text default '',
  benefits text[] default '{}',
  how_to text[] default '{}',
  ingredients text default '',
  bundle jsonb,                    -- {"pick":3,"options":["id1","id2"]}
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);
create index if not exists products_category_idx on public.products(category_id);

-- ── COUPONS ────────────────────────────────────────────────────────
create table if not exists public.coupons (
  code text primary key,
  type text not null default 'percent' check (type in ('percent','flat')),
  value numeric(10,0) not null default 0,
  min_order numeric(10,0) default 0,
  active boolean default true,
  expires_at timestamptz,
  max_uses int,
  uses int default 0,
  created_at timestamptz default now()
);

-- ── ORDERS ─────────────────────────────────────────────────────────
create sequence if not exists public.order_seq start 10001;

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  order_no text unique not null default ('GL-' || nextval('public.order_seq')),
  customer_name text not null,
  phone text not null,
  city text default '',
  address text default '',
  notes text default '',
  items jsonb not null default '[]'::jsonb,
  subtotal numeric(10,0) default 0,
  discount numeric(10,0) default 0,
  coupon text,
  gift_bag boolean default false,
  gift_fee numeric(10,0) default 0,
  delivery_fee numeric(10,0) default 0,
  total numeric(10,0) default 0,
  payment_method text default 'cod',
  receipt_url text,
  status text default 'pending' check (status in ('pending','confirmed','shipped','delivered','cancelled')),
  history jsonb default '[]'::jsonb,
  admin_note text default '',
  created_at timestamptz default now(),
  updated_at timestamptz default now()
);
alter table public.orders add column if not exists request_id uuid;
create unique index if not exists orders_request_id_idx on public.orders(request_id) where request_id is not null;
create index if not exists orders_created_idx on public.orders(created_at desc);
create index if not exists orders_phone_idx on public.orders(phone);

alter table public.orders add column if not exists gift_message text default '';
alter table public.orders add column if not exists courier text default '';
alter table public.orders add column if not exists tracking_no text default '';
alter table public.orders add column if not exists points_used int default 0;
alter table public.orders add column if not exists points_discount numeric(10,0) default 0;
alter table public.orders add column if not exists points_earned int default 0;

-- ── REVIEWS (verified buyers only) ────────────────────────────────
create table if not exists public.reviews (
  id uuid primary key default gen_random_uuid(),
  product_id text references public.products(id) on update cascade on delete cascade,
  order_no text,
  name text default '',
  city text default '',
  rating int not null check (rating between 1 and 5),
  body text default '',
  verified boolean default true,
  approved boolean default false,
  created_at timestamptz default now(),
  unique (order_no, product_id)
);

create or replace function public.orders_touch() returns trigger language plpgsql as $$
begin
  new.updated_at := now();
  if tg_op = 'INSERT' then
    new.history := jsonb_build_array(jsonb_build_object('status', new.status, 'at', now()));
  elsif new.status is distinct from old.status then
    new.history := coalesce(old.history, '[]'::jsonb) || jsonb_build_object('status', new.status, 'at', now());
  end if;
  return new;
end $$;
drop trigger if exists orders_touch on public.orders;
create trigger orders_touch before insert or update on public.orders
for each row execute function public.orders_touch();

-- ── ROW LEVEL SECURITY ─────────────────────────────────────────────
alter table public.admins     enable row level security;
alter table public.settings   enable row level security;
alter table public.categories enable row level security;
alter table public.products   enable row level security;
alter table public.coupons    enable row level security;
alter table public.orders     enable row level security;
alter table public.reviews    enable row level security;

drop policy if exists admins_admin on public.admins;
create policy admins_admin on public.admins for select using (public.is_admin());

drop policy if exists settings_read on public.settings;
create policy settings_read on public.settings for select using (key <> 'admin' or public.is_admin());
drop policy if exists settings_admin on public.settings;
create policy settings_admin on public.settings for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists categories_read on public.categories;
create policy categories_read on public.categories for select using (active or public.is_admin());
drop policy if exists categories_admin on public.categories;
create policy categories_admin on public.categories for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists products_read on public.products;
create policy products_read on public.products for select using (active or public.is_admin());
drop policy if exists products_admin on public.products;
create policy products_admin on public.products for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists coupons_admin on public.coupons;
create policy coupons_admin on public.coupons for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists reviews_read on public.reviews;
create policy reviews_read on public.reviews for select using (approved or public.is_admin());
drop policy if exists reviews_admin on public.reviews;
create policy reviews_admin on public.reviews for all using (public.is_admin()) with check (public.is_admin());

drop policy if exists orders_admin on public.orders;
create policy orders_admin on public.orders for all using (public.is_admin()) with check (public.is_admin());

-- ── RPC: validate coupon ───────────────────────────────────────────
create or replace function public.validate_coupon(p_code text, p_subtotal numeric)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare c public.coupons; d numeric;
begin
  select * into c from public.coupons where upper(code) = upper(trim(p_code));
  if not found or not c.active then return jsonb_build_object('valid', false, 'message', 'Invalid coupon code'); end if;
  if c.expires_at is not null and c.expires_at < now() then return jsonb_build_object('valid', false, 'message', 'This coupon has expired'); end if;
  if c.max_uses is not null and c.uses >= c.max_uses then return jsonb_build_object('valid', false, 'message', 'Coupon limit reached'); end if;
  if p_subtotal < coalesce(c.min_order, 0) then
    return jsonb_build_object('valid', false, 'message', 'Minimum order Rs ' || c.min_order::text);
  end if;
  d := case when c.type = 'percent' then round(p_subtotal * c.value / 100) else least(c.value, p_subtotal) end;
  return jsonb_build_object('valid', true, 'code', c.code, 'discount', d, 'type', c.type, 'value', c.value,
                            'message', case when c.type='percent' then c.value::text || '% off applied' else 'Rs ' || c.value::text || ' off applied' end);
end $$;

-- ── ROSE POINTS ───────────────────────────────────────────────────
create or replace function public.phone_key(p text) returns text language sql immutable as $$
  select right(regexp_replace(coalesce(p, ''), '\D', '', 'g'), 10);
$$;
create or replace function public.points_balance(p_phone text) returns int
language sql stable security definer set search_path = public as $$
  select coalesce(sum(case when status = 'delivered' then points_earned else 0 end), 0)::int
       - coalesce(sum(case when status <> 'cancelled' then points_used else 0 end), 0)::int
  from public.orders where public.phone_key(phone) = public.phone_key(p_phone) and public.phone_key(p_phone) <> '';
$$;
create or replace function public.get_points(p_phone text) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when auth.uid() is not null and exists(select 1 from auth.users u where u.id=auth.uid() and u.phone_confirmed_at is not null and public.phone_key(u.phone)=public.phone_key(p_phone)) then jsonb_build_object('balance', public.points_balance(p_phone),
    'pending', coalesce((select sum(points_earned) from public.orders where public.phone_key(phone) = public.phone_key(p_phone) and status in ('pending','confirmed','shipped')), 0)) else jsonb_build_object('balance',0,'pending',0,'verification_required',true) end;
$$;

-- ── RPC: place order (prices re-calculated on the server) ─────────
create or replace function public.place_order(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  it jsonb; sel jsonb; prod public.products; sub_prod public.products;
  qty int; line numeric; subtotal numeric := 0; items jsonb := '[]'::jsonb;
  sel_list jsonb; sel_total int;
  dsettings jsonb; fee numeric := 0; free_over numeric := 0; city text;
  gift boolean := coalesce((p->>'gift_bag')::boolean, false); gift_fee numeric := 0;
  coupon jsonb; discount numeric := 0; coupon_code text := nullif(trim(coalesce(p->>'coupon','')), '');
  pay text := coalesce(p->>'payment_method', 'cod');
  loyalty jsonb; want_pts int := greatest(0, coalesce((p->>'points')::int, 0)); pts_used int := 0; pts_disc numeric := 0; pts_earned int := 0;
  o public.orders;
  rid uuid := nullif(p->>'request_id','')::uuid;
  paysettings jsonb;
begin
  if rid is not null then
    perform pg_advisory_xact_lock(hashtextextended(rid::text,0));
    select * into o from public.orders where request_id=rid;
    if found then
      if public.phone_key(o.phone) <> public.phone_key(p#>>'{customer,phone}') then raise exception 'Invalid order request'; end if;
      return to_jsonb(o) - 'admin_note';
    end if;
  end if;
  if length(regexp_replace(coalesce(p#>>'{customer,phone}',''),'\D','','g')) < 10 or length(trim(coalesce(p#>>'{customer,address}',''))) < 6 or trim(coalesce(p#>>'{customer,city}',''))='' then raise exception 'Complete delivery details'; end if;
  select value into paysettings from public.settings where key='payments';
  if not ( (pay='cod' and coalesce((paysettings->>'cod')::boolean,true)) or (pay='easypaisa' and coalesce((paysettings#>>'{easypaisa,enabled}')::boolean,false) and coalesce(paysettings#>>'{easypaisa,number}','')<>'') or (pay='bank' and coalesce((paysettings#>>'{bank,enabled}')::boolean,false) and (coalesce(paysettings#>>'{bank,account}','')<>'' or coalesce(paysettings#>>'{bank,iban}','')<>'')) ) then raise exception 'Payment method unavailable'; end if;
  if coalesce(trim(p#>>'{customer,name}'), '') = '' or coalesce(trim(p#>>'{customer,phone}'), '') = '' then
    raise exception 'Name and phone are required';
  end if;
  if jsonb_array_length(coalesce(p->'items', '[]'::jsonb)) = 0 then raise exception 'Your bag is empty'; end if;

  for it in select * from jsonb_array_elements(p->'items') loop
    select * into prod from public.products where id = it->>'product_id' and active for update;
    if not found then raise exception 'A product in your bag is no longer available'; end if;
    qty := (it->>'qty')::int;
    if qty is null or qty < 1 or qty > 20 then raise exception 'Invalid quantity'; end if;
    if prod.stock is not null and prod.stock < qty then raise exception '% is out of stock', prod.name; end if;

    sel_list := '[]'::jsonb;
    if prod.bundle is not null then
      sel_total := 0;
      for sel in select * from jsonb_array_elements(coalesce(it->'selections', '[]'::jsonb)) loop
        if not (prod.bundle->'options') ? (sel->>'product_id') then raise exception 'Invalid bundle selection'; end if;
        select * into sub_prod from public.products where id = sel->>'product_id' and active for update;
        if not found or coalesce((sel->>'qty')::int,0)<=0 then raise exception 'Invalid bundle selection'; end if;
        if sub_prod.stock is not null then
          if sub_prod.stock < (sel->>'qty')::int * qty then raise exception '% is out of stock',sub_prod.name; end if;
          update public.products set stock=stock-(sel->>'qty')::int*qty where id=sub_prod.id;
        end if;
        sel_total := sel_total + coalesce((sel->>'qty')::int, 0);
        sel_list := sel_list || jsonb_build_object('product_id', sub_prod.id, 'name', sub_prod.name, 'qty', (sel->>'qty')::int);
      end loop;
      if sel_total <> coalesce((prod.bundle->>'pick')::int, 0) then raise exception 'Please pick % items for %', prod.bundle->>'pick', prod.name; end if;
    end if;

    line := prod.price * qty;
    subtotal := subtotal + line;
    items := items || jsonb_build_object('product_id', prod.id, 'name', prod.name, 'size', prod.size,
      'image', coalesce(prod.images[1], ''), 'price', prod.price, 'qty', qty, 'line_total', line, 'selections', sel_list);

    if prod.stock is not null then update public.products set stock = stock - qty where id = prod.id; end if;
  end loop;

  if gift then select coalesce(price, 50) into gift_fee from public.products where id = 'gift-bag'; gift_fee := coalesce(gift_fee, 50); end if;

  if coupon_code is not null then
    perform 1 from public.coupons where upper(code)=upper(coupon_code) for update;
    coupon := public.validate_coupon(coupon_code, subtotal);
    if (coupon->>'valid')::boolean then
      discount := (coupon->>'discount')::numeric;
      update public.coupons set uses = uses + 1 where upper(code) = upper(coupon_code);
    else raise exception '%', coupon->>'message'; end if;
  end if;

  select value into loyalty from public.settings where key = 'loyalty';
  if coalesce((loyalty->>'enabled')::boolean, false) then
    if want_pts > 0 then
      if auth.uid() is null or not exists(select 1 from auth.users u where u.id=auth.uid() and u.phone_confirmed_at is not null and public.phone_key(u.phone)=public.phone_key(p#>>'{customer,phone}')) then raise exception 'Verify your phone before redeeming points'; end if;
      perform pg_advisory_xact_lock(hashtextextended('points:'||public.phone_key(p#>>'{customer,phone}'),0));
      if want_pts < coalesce((loyalty->>'min_redeem')::int, 0) then raise exception 'Minimum % points to redeem', loyalty->>'min_redeem'; end if;
      if want_pts > public.points_balance(p#>>'{customer,phone}') then raise exception 'Not enough points'; end if;
      pts_used := want_pts;
      pts_disc := least(subtotal - discount, pts_used * coalesce((loyalty->>'point_value')::numeric, 1));
    end if;
    pts_earned := floor((subtotal - discount - pts_disc) / 100.0 * coalesce((loyalty->>'earn_per_100')::numeric, 0));
  end if;

  select value into dsettings from public.settings where key = 'delivery';
  city := trim(coalesce(p#>>'{customer,city}', ''));
  fee := coalesce((dsettings->>'fee')::numeric, 250);
  if dsettings ? 'cities' and (dsettings->'cities') ? city then fee := (dsettings->'cities'->>city)::numeric; end if;
  free_over := coalesce((dsettings->>'free_over')::numeric, 0);
  if free_over > 0 and (subtotal - discount - pts_disc) >= free_over then fee := 0; end if;

  insert into public.orders (request_id, customer_name, phone, city, address, notes, items, subtotal, discount, coupon,
                             gift_bag, gift_fee, delivery_fee, total, payment_method, receipt_url,
                             gift_message, points_used, points_discount, points_earned)
  values (rid, trim(p#>>'{customer,name}'), trim(p#>>'{customer,phone}'), city, coalesce(p#>>'{customer,address}', ''),
          coalesce(p#>>'{customer,notes}', ''), items, subtotal, discount, coupon_code, gift, gift_fee, fee,
          subtotal - discount - pts_disc + fee + gift_fee, pay, nullif(p->>'receipt_url', ''),
          left(coalesce(p->>'gift_message', ''), 300), pts_used, pts_disc, pts_earned)
  returning * into o;

  return to_jsonb(o) - 'admin_note';
end $$;

-- ── RPC: track order (needs order no + phone) ─────────────────────
create or replace function public.track_order(p_order_no text, p_phone text)
returns jsonb language sql stable security definer set search_path = public as $$
  select to_jsonb(o) - array['admin_note','address','phone','receipt_url','notes','customer_name','request_id','gift_message'] from public.orders o
  where upper(o.order_no) = upper(trim(p_order_no))
    and length(public.phone_key(p_phone))=10 and public.phone_key(o.phone)=public.phone_key(p_phone)
  limit 1;
$$;

-- ── RPC: submit review (only for delivered orders) ────────────────
create or replace function public.submit_review(p jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare o public.orders; r int := coalesce((p->>'rating')::int, 0);
begin
  if r < 1 or r > 5 then raise exception 'Please choose 1 to 5 stars'; end if;
  select * into o from public.orders
   where upper(order_no) = upper(trim(p->>'order_no')) and public.phone_key(phone) = public.phone_key(p->>'phone');
  if not found then raise exception 'Order not found'; end if;
  if o.status <> 'delivered' then raise exception 'You can review once your order is delivered'; end if;
  if not exists (select 1 from jsonb_array_elements(o.items) i where i->>'product_id' = p->>'product_id') then raise exception 'This product is not in your order'; end if;
  insert into public.reviews (product_id, order_no, name, city, rating, body)
  values (p->>'product_id', o.order_no, left(coalesce(nullif(trim(p->>'name'), ''), split_part(o.customer_name, ' ', 1)), 60), o.city, r, left(coalesce(p->>'body', ''), 1000))
  on conflict (order_no, product_id) do update set rating = excluded.rating, body = excluded.body, name = excluded.name, approved = false, created_at = now();
  return jsonb_build_object('ok', true);
end $$;

revoke execute on function public.points_balance(text) from public, anon, authenticated;
grant execute on function public.submit_review(jsonb) to anon, authenticated;
grant execute on function public.get_points(text) to anon, authenticated;
grant execute on function public.validate_coupon(text, numeric) to anon, authenticated;
grant execute on function public.place_order(jsonb) to anon, authenticated;
grant execute on function public.track_order(text, text) to anon, authenticated;

-- ── REALTIME (admin gets new orders instantly) ─────────────────────
do $$ begin
  alter publication supabase_realtime add table public.orders;
exception when others then null; end $$;

-- ── STORAGE: product images (media) + payment receipts ─────────────
insert into storage.buckets (id, name, public) values ('media', 'media', true) on conflict (id) do nothing;
insert into storage.buckets (id, name, public) values ('receipts', 'receipts', false) on conflict (id) do update set public=false;
update storage.buckets set file_size_limit=10485760, allowed_mime_types=array['image/webp','image/jpeg','image/png'] where id='receipts';

drop policy if exists "media read" on storage.objects;
create policy "media read" on storage.objects for select using (bucket_id='media' or (bucket_id='receipts' and public.is_admin()));
drop policy if exists "media admin write" on storage.objects;
create policy "media admin write" on storage.objects for insert with check (bucket_id = 'media' and public.is_admin());
drop policy if exists "media admin update" on storage.objects;
create policy "media admin update" on storage.objects for update using (bucket_id = 'media' and public.is_admin());
drop policy if exists "media admin delete" on storage.objects;
create policy "media admin delete" on storage.objects for delete using (bucket_id in ('media', 'receipts') and public.is_admin());
drop policy if exists "receipts upload" on storage.objects;
create policy "receipts upload" on storage.objects for insert with check (bucket_id = 'receipts');


-- ── SEED DATA (safe to re-run; existing rows are kept) ──────────
insert into public.settings(key,value) values ('store', '{"name":"Gulistan","tagline":"by AJ","whatsapp":"923146734350","phone":"+92 314 6734350","instagram":"https://instagram.com/gulistan_by_aj","facebook":"https://facebook.com/gulistan_by_aj","tiktok":"https://tiktok.com/@gulistan_by_aj","about":"Gulistan by AJ is a small-batch beauty brand from Pakistan. Every scrub and balm is handcrafted with love, cruelty free, and made to celebrate the natural beauty in you."}'::jsonb) on conflict (key) do nothing;
insert into public.settings(key,value) values ('announcement', '["Cash on Delivery available","Open 24 hours","Call +92 314 6734350","Handcrafted in Pakistan"]'::jsonb) on conflict (key) do nothing;
insert into public.settings(key,value) values ('trust', '["Handcrafted with love","Cruelty free","Made in Pakistan","Cash on Delivery","Premium quality"]'::jsonb) on conflict (key) do nothing;
insert into public.settings(key,value) values ('hero', '{"eyebrow":"Beauty · Cosmetic · Personal Care","title":"Glow that feels like a garden in","highlight":"bloom.","subtitle":"Handcrafted scrubs and lip balms, made in small batches to celebrate the natural beauty in you.","image":"assets/scrub-bundle-400.webp"}'::jsonb) on conflict (key) do nothing;
insert into public.settings(key,value) values ('delivery', '{"fee":250,"free_over":3000,"cities":{}}'::jsonb) on conflict (key) do nothing;
insert into public.settings(key,value) values ('payments', '{"cod":true,"easypaisa":{"enabled":true,"title":"Gulistan by AJ","number":""},"bank":{"enabled":false,"bank":"","title":"","account":"","iban":""}}'::jsonb) on conflict (key) do nothing;
insert into public.settings(key,value) values ('loyalty', '{"enabled":true,"earn_per_100":5,"point_value":1,"min_redeem":100}'::jsonb) on conflict (key) do nothing;
insert into public.settings(key,value) values ('stories', '[{"title":"New in","image":"assets/bubble-gum-400.webp","text":"Bubble Gum & Cotton Candy — now in big 400g jars.","cta":"Shop new","link":"#/shop/body-scrubs"},{"title":"Pick any 3","image":"assets/scrub-bundle-400.webp","text":"Choose any 3 body scrubs and save on the set.","cta":"Build a bundle","link":"#/p/scrub-bundle-400"},{"title":"Lip balms","image":"assets/balm-cupcake.webp","text":"Fruity balms from Rs 199. All 6 flavours for less.","cta":"Shop balms","link":"#/shop/lip-care"},{"title":"How to","image":"assets/kojic-400-info.webp","text":"Massage on damp skin, leave 1–2 minutes, rinse. Glow.","cta":"Shop scrubs","link":"#/shop/body-scrubs"}]'::jsonb) on conflict (key) do nothing;

insert into public.categories(id,name,emoji,image,sort,active) values ('body-scrubs', 'Body Scrubs', '🫙', 'assets/kojic-400.webp', 1, true) on conflict (id) do nothing;
insert into public.categories(id,name,emoji,image,sort,active) values ('mini-scrubs', 'Mini Scrubs', '🍬', 'assets/cotton-candy-150.webp', 2, true) on conflict (id) do nothing;
insert into public.categories(id,name,emoji,image,sort,active) values ('hair-care', 'Hair Care', '🌱', 'assets/herbal-oil.webp', 3, false) on conflict (id) do nothing;
insert into public.categories(id,name,emoji,image,sort,active) values ('lip-care', 'Lip Care', '💋', 'assets/balm-cupcake.webp', 4, true) on conflict (id) do nothing;
insert into public.categories(id,name,emoji,image,sort,active) values ('skin-care', 'Skin Care', '🌹', 'assets/rose-water.webp', 5, true) on conflict (id) do nothing;
insert into public.categories(id,name,emoji,image,sort,active) values ('deals', 'Deals & Bundles', '✨', 'assets/scrub-bundle-400.webp', 6, true) on conflict (id) do nothing;
insert into public.categories(id,name,emoji,image,sort,active) values ('add-ons', 'Add-ons', '🎁', 'assets/gift-bag.webp', 7, true) on conflict (id) do nothing;

insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('kojic-400', 'body-scrubs', 'Kojic Acid & Niacinamide Body Scrub', 'With Moroccan Nila powder', '400g', 999, 1450, 'bestseller', true, null, true, 1, array['assets/kojic-400.webp','assets/kojic-400-info.webp']::text[], 'Scrub away dullness, reveal radiant skin. A sugar body scrub with kojic acid, niacinamide and Moroccan Nila powder.', array['Brightening (Kojic & Nila)','Even skin tone (Niacinamide)','Deep exfoliation','Hydrating glow']::text[], array['Massage gently on damp skin','Leave for 1–2 minutes','Rinse thoroughly with cool water']::text[], '', null) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('cappuccino-400', 'body-scrubs', 'Cappuccino Sugar Coffee Scrub', 'Cookies & coffee in a jar', '400g', 999, 1550, 'bestseller', true, null, true, 2, array['assets/cappuccino-400.webp','assets/cappuccino-400-info.webp']::text[], 'Cookies & coffee in a jar — dessert, but for your skin. Natural sugar and coffee buff away dead skin with a warm cappuccino aroma.', array['Intense exfoliation','Natural sugar & coffee','Warm cappuccino aroma','Deeply hydrating']::text[], array['Massage onto damp skin in circular motions','Leave on 5–10 minutes','Rinse with warm water','Use 2–3 times a week']::text[], '', null) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('turmeric-400', 'body-scrubs', 'Turmeric Sugar Body Scrub', 'Brightening glow', '400g', 999, 1450, null, true, null, true, 3, array['assets/turmeric-400.webp','assets/turmeric-400-info.webp']::text[], 'Made with nourishing butters, rich oils and skin-loving actives. Gently exfoliates dead skin cells, leaving skin soft, refreshed and beautifully radiant.', array['Intense exfoliation','Deep brightening','Soothes skin','Balances skin tone']::text[], array['Cleanse skin','Massage into damp skin in circular motions','Rinse with warm water','Follow with body cream']::text[], '', null) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('bubble-gum-400', 'body-scrubs', 'Bubble Gum Sugar Body Scrub', 'Bubble gum goodness in every scoop', '400g', 999, 1450, 'new', false, null, true, 4, array['assets/bubble-gum-400.webp','assets/bubble-gum-150.webp']::text[], 'Bubble gum goodness in every scoop. A playful sugar scrub that smells exactly like bubble gum and leaves skin silky smooth.', array['Sweet bubble gum scent','Smooth, soft skin','Gentle exfoliation']::text[], array['Massage onto damp skin','Rinse with warm water']::text[], '', null) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('cotton-candy-400', 'body-scrubs', 'Cotton Candy Sugar Body Scrub', 'Glow as sweet as cotton candy', '400g', 999, 1250, 'new', false, null, true, 5, array['assets/cotton-candy-400.webp','assets/cotton-candy-150.webp']::text[], 'Glow as sweet as cotton candy. Intense exfoliation with a dreamy, sugary scent.', array['Cotton candy scent','Intense exfoliation','Soft, glowing skin']::text[], array['Massage onto damp skin','Rinse with warm water']::text[], '', null) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('cappuccino-150', 'mini-scrubs', 'Cappuccino Coffee Scrub', 'Best selling', '150g', 399, 450, 'bestseller', true, null, true, 10, array['assets/cappuccino-150.webp']::text[], 'Our best selling mini scrub — rich coffee exfoliation in a travel-friendly jar.', array['Best seller','Coffee exfoliation']::text[], array['Massage onto damp skin','Rinse with warm water']::text[], '', null) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('cotton-candy-200', 'mini-scrubs', 'Cotton Candy Scrub', 'Smells like cotton candy', '200g', 399, 450, null, false, null, true, 11, array['assets/cotton-candy-150.webp']::text[], 'Smells just like cotton candy. A sweet, gentle sugar scrub.', array['Cotton candy scent','Gentle exfoliation']::text[], array['Massage onto damp skin','Rinse with warm water']::text[], '', null) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('bubble-gum-200', 'mini-scrubs', 'Bubble Gum Scrub', 'Smells exactly like bubble gum', '200g', 399, 450, null, false, null, true, 12, array['assets/bubble-gum-150.webp']::text[], 'Smells exactly like bubble gum. Fun, fresh and smoothing.', array['Bubble gum scent','Smooth skin']::text[], array['Massage onto damp skin','Rinse with warm water']::text[], '', null) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('rice-200', 'mini-scrubs', 'Rice Scrub', 'Best for glowing skin', '200g', 399, 450, null, true, null, true, 13, array['assets/rice-150.webp']::text[], 'Best for glowing skin. A gentle rice scrub for a soft, bright finish.', array['Glowing skin','Gentle exfoliation']::text[], array['Massage onto damp skin','Rinse with warm water']::text[], '', null) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('matcha-200', 'mini-scrubs', 'Matcha Scrub', 'Best for intense exfoliation', '200g', 399, 450, null, false, null, true, 14, array['assets/matcha-150.webp']::text[], 'Best for intense exfoliation. A refreshing green matcha scrub.', array['Intense exfoliation','Refreshing']::text[], array['Massage onto damp skin','Rinse with warm water']::text[], '', null) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('turmeric-200', 'mini-scrubs', 'Turmeric Scrub', 'With peach fragrance', '200g', 399, 450, null, false, null, true, 15, array['assets/turmeric-150.webp']::text[], 'Turmeric scrub with a juicy peach fragrance.', array['Peach fragrance','Brightening']::text[], array['Massage onto damp skin','Rinse with warm water']::text[], '', null) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('lavender-200', 'mini-scrubs', 'Lavender Scrub', 'Floral fragrance', '200g', 399, 450, null, false, null, true, 16, array['assets/lavender-150.webp']::text[], 'A calming lavender scrub with a soft floral fragrance.', array['Floral fragrance','Calming']::text[], array['Massage onto damp skin','Rinse with warm water']::text[], '', null) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('nila-150', 'mini-scrubs', 'Nila Powder Scrub', 'Moroccan Nila', '150g', 399, 450, null, false, null, false, 17, array['assets/nila-150.webp']::text[], 'Brightening scrub with Moroccan Nila powder.', array['Brightening']::text[], array['Massage onto damp skin','Rinse with warm water']::text[], '', null) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('herbal-oil', 'hair-care', 'Herbal Hair Oil', 'Healthy, hydrated & beautified', '150ml', 1250, 1700, null, true, null, false, 20, array['assets/herbal-oil.webp','assets/herbal-oil-back.webp']::text[], 'Your hair deserves natural care. Made with carefully selected herbs to help nourish your scalp, strengthen your hair and enhance its natural shine.', array['Nourishes roots','Reduces dryness','Silky, shiny hair']::text[], array['Apply to scalp and hair','Massage gently for 5–10 minutes','Leave for 1–2 hours or overnight, then wash']::text[], 'Rosemary Oil, Coconut Oil, Castor Oil, Black Seed Oil, Argan Oil, Almond Oil, Jojoba Oil, Vitamin E', null) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('hair-oil', 'hair-care', 'Hair Oil', 'Strength, shine & growth', '150ml', 1250, 1700, null, false, null, false, 21, array['assets/hair-oil.webp','assets/hair-oil-back.webp']::text[], 'Made to nourish your hair and leave it looking smooth, shiny and healthy. A premium blend of natural oils.', array['Strength','Shine','Growth']::text[], array['Apply a small amount to scalp and hair','Massage gently','Leave 1–2 hours or overnight before washing']::text[], 'Mustard Oil, Coconut Oil, Fenugreek Seed Extract, Onion Oil, Nigella Seed Extract, Guava Leaf Extract, Jojoba Oil, Castor Oil, Vitamin E', null) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('balm-cupcake', 'lip-care', 'Mini Cup Cake Lip Balm', 'Natural pink · Glossy lips', 'Tin', 199, 450, 'sale', true, null, true, 30, array['assets/balm-cupcake.webp']::text[], 'Natural pink tint with a glossy finish and a sweet cupcake scent.', array['Natural pink','Glossy lips']::text[], array['Apply on lips as needed']::text[], '', null) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('balm-guava', 'lip-care', 'Guava Lip Balm', 'Smooth finish · Instant hydration', 'Tin', 199, 450, 'sale', false, null, true, 31, array['assets/balm-guava.webp']::text[], 'Smooth finish and instant hydration with a fresh guava scent.', array['Smooth finish','Instant hydration']::text[], array['Apply on lips as needed']::text[], '', null) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('balm-beetroot', 'lip-care', 'Beetroot Lip Balm', 'Buttery smooth · Glossy shine', 'Tin', 199, 450, 'sale', false, null, true, 32, array['assets/balm-beetroot.webp']::text[], 'Buttery smooth with a glossy shine. Your daily essential.', array['Buttery smooth','Glossy shine','Daily essential']::text[], array['Apply on lips as needed']::text[], '', null) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('balm-coconut', 'lip-care', 'Coconut & Shea Butter Lip Balm', 'Baby lips · Non sticky', 'Tin', 199, 450, 'sale', false, null, true, 33, array['assets/balm-coconut.webp']::text[], 'Baby-soft, pink lips with a non-sticky coconut & shea butter formula.', array['Baby lips','Pink lips','Non sticky']::text[], array['Apply on lips as needed']::text[], 'Coconut Oil, Shea Butter', null) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('rose-water', 'skin-care', 'Rose Water', 'Tones · Hydrates · Glows', '150ml', 299, 350, null, true, null, true, 40, array['assets/rose-water.webp','assets/rose-water-2.webp']::text[], 'Pure and refreshing. Our rose water tones, hydrates and leaves your skin feeling soft, balanced and naturally radiant.', array['Tones','Hydrates','Natural radiance']::text[], array['Spray on clean face','Use morning and night']::text[], 'Rose water', null) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('hair-combo', 'deals', 'Hair Oils Combo', 'Herbal Oil + Hair Oil', '2 × 150ml', 2250, 2500, 'deal', true, null, false, 50, array['assets/hair-combo.webp','assets/herbal-oil.webp','assets/hair-oil.webp']::text[], 'The perfect pair for your hair — our Herbal Hair Oil and Hair Oil together.', array['Herbal Hair Oil 150ml','Hair Oil 150ml']::text[], array[]::text[], '', null) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('scrub-bundle-400', 'deals', 'Pick Any 3 Body Scrubs', '3 × 400g of your choice', '3 × 400g', 2550, 3000, 'deal', true, null, true, 51, array['assets/scrub-bundle-400.webp']::text[], 'Choose any 3 of your favourite 400g body scrubs and get an exclusive discount.', array['Mix & match','Exclusive discount']::text[], array[]::text[], '', '{"pick":3,"options":["kojic-400","cappuccino-400","turmeric-400","bubble-gum-400","cotton-candy-400"]}'::jsonb) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('mini-scrub-deal', 'deals', 'Pick Any 3 Mini Scrubs', '3 mini scrubs of your choice', '3 jars', 1100, 1200, 'deal', false, null, true, 52, array['assets/cotton-candy-150.webp','assets/bubble-gum-150.webp','assets/matcha-150.webp']::text[], 'Choose any 3 of your favourite mini scrubs and get a discount.', array['Mix & match','Great for gifting']::text[], array[]::text[], '', '{"pick":3,"options":["cappuccino-150","cotton-candy-200","bubble-gum-200","rice-200","matcha-200","turmeric-200","lavender-200"]}'::jsonb) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('balm-all6', 'deals', 'All 6 Lip Balm Flavours', 'Buy all 6 & save extra', '6 tins', 999, 1200, 'deal', true, null, true, 53, array['assets/balm-all6.webp']::text[], 'Buy all 6 fruity balms and get an extra discount.', array['6 flavours','Extra discount']::text[], array['Apply on lips as needed']::text[], '', null) on conflict (id) do nothing;
insert into public.products(id,category_id,name,short,size,price,compare_price,badge,featured,stock,active,sort,images,description,benefits,how_to,ingredients,bundle) values ('gift-bag', 'add-ons', 'Gulistan Gift Bag', 'Branded gift packaging', '', 50, 70, null, false, null, true, 60, array['assets/gift-bag.webp','assets/gift-bag-2.webp','assets/gift-bag-3.webp']::text[], 'Add our branded bag to your order — perfect for gifting and a refined finishing touch.', array[]::text[], array[]::text[], '', null) on conflict (id) do nothing;

insert into public.coupons(code,type,value,min_order,active) values ('WELCOME10', 'percent', 10, 1500, false) on conflict (code) do nothing;

-- ── MAKE YOURSELF ADMIN ────────────────────────────────────────────
-- 1) Supabase → Authentication → Users → "Add user" (email + password, tick Auto Confirm)
-- 2) Put the same email below and run this line:
-- insert into public.admins(email) values ('owner@example.com') on conflict do nothing;

-- Retire hair oil listings without deleting historical orders.
update public.products set active=false where category_id='hair-care' or id in ('herbal-oil','hair-oil','hair-combo');
update public.categories set active=false where id='hair-care';
update public.categories set image='assets/scrub-bundle-400.webp' where id='deals' and image='assets/hair-combo.webp';
