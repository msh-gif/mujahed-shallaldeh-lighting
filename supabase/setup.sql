create table if not exists public.gallery (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(title) between 1 and 100),
  category text not null check (category in ('lighting', 'electrical', 'interior')),
  image_path text not null unique,
  created_at timestamptz not null default now()
);

create table if not exists public.site_admins (
  user_id uuid primary key references auth.users (id) on delete cascade
);

create table if not exists public.gallery_categories (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  name text not null,
  icon text not null default 'fa-lightbulb',
  sort_order integer not null default 0,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

alter table public.gallery_categories
  add column if not exists icon text not null default 'fa-lightbulb';

alter table public.gallery_categories
  drop constraint if exists gallery_categories_icon_check;

alter table public.gallery_categories
  add constraint gallery_categories_icon_check
  check (icon in (
    'fa-lightbulb', 'fa-bolt', 'fa-plug', 'fa-house', 'fa-building',
    'fa-couch', 'fa-fan', 'fa-sun', 'fa-shield-halved',
    'fa-screwdriver-wrench', 'fa-wrench', 'fa-snowflake', 'fa-door-open',
    'fa-droplet', 'fa-camera', 'fa-tree', 'fa-paint-roller', 'fa-fire'
  ));

create table if not exists public.site_settings (
  key text primary key,
  value text not null
);

do $$
declare
  constraint_record record;
begin
  for constraint_record in
    select conname
    from pg_constraint
    where conrelid = 'public.gallery'::regclass
      and contype = 'c'
      and pg_get_constraintdef(oid) ilike '%category%'
  loop
    execute format(
      'alter table public.gallery drop constraint %I',
      constraint_record.conname
    );
  end loop;
end
$$;

alter table public.gallery enable row level security;
alter table public.site_admins enable row level security;

create or replace function public.is_site_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.site_admins
    where user_id = (select auth.uid())
  );
$$;

revoke all on function public.is_site_admin() from public;
grant execute on function public.is_site_admin() to authenticated;

grant select on public.gallery to anon, authenticated;
grant insert, delete on public.gallery to authenticated;
grant select on public.site_admins to authenticated;

drop policy if exists "Anyone can view gallery" on public.gallery;
create policy "Anyone can view gallery"
  on public.gallery for select
  to anon, authenticated
  using (true);

drop policy if exists "Only owner can add gallery entries" on public.gallery;
create policy "Only owner can add gallery entries"
  on public.gallery for insert
  to authenticated
  with check ((select public.is_site_admin()));

drop policy if exists "Only owner can delete gallery entries" on public.gallery;
create policy "Only owner can delete gallery entries"
  on public.gallery for delete
  to authenticated
  using ((select public.is_site_admin()));

drop policy if exists "Owners can read their own admin record" on public.site_admins;
create policy "Owners can read their own admin record"
  on public.site_admins for select
  to authenticated
  using (user_id = (select auth.uid()));

insert into storage.buckets (id, name, public)
values ('gallery', 'gallery', true)
on conflict (id) do update set public = true;

drop policy if exists "Anyone can view gallery images" on storage.objects;
create policy "Anyone can view gallery images"
  on storage.objects for select
  to anon, authenticated
  using (bucket_id = 'gallery');

drop policy if exists "Only owner can upload gallery images" on storage.objects;
create policy "Only owner can upload gallery images"
  on storage.objects for insert
  to authenticated
  with check (bucket_id = 'gallery' and (select public.is_site_admin()));

drop policy if exists "Only owner can delete gallery images" on storage.objects;
create policy "Only owner can delete gallery images"
  on storage.objects for delete
  to authenticated
  using (bucket_id = 'gallery' and (select public.is_site_admin()));

alter table public.gallery_categories enable row level security;
alter table public.site_settings enable row level security;

grant select on public.gallery_categories to anon, authenticated;
grant insert, update, delete on public.gallery_categories to authenticated;
grant select on public.site_settings to anon, authenticated;
grant insert, update, delete on public.site_settings to authenticated;

drop policy if exists "Anyone can view categories" on public.gallery_categories;
create policy "Anyone can view categories"
  on public.gallery_categories for select
  to anon, authenticated
  using (active);

drop policy if exists "Only owner can add categories" on public.gallery_categories;
create policy "Only owner can add categories"
  on public.gallery_categories for insert
  to authenticated
  with check ((select public.is_site_admin()));

drop policy if exists "Only owner can update categories" on public.gallery_categories;
create policy "Only owner can update categories"
  on public.gallery_categories for update
  to authenticated
  using ((select public.is_site_admin()))
  with check ((select public.is_site_admin()));

drop policy if exists "Only owner can delete categories" on public.gallery_categories;
create policy "Only owner can delete categories"
  on public.gallery_categories for delete
  to authenticated
  using ((select public.is_site_admin()));

drop policy if exists "Anyone can view site settings" on public.site_settings;
create policy "Anyone can view site settings"
  on public.site_settings for select
  to anon, authenticated
  using (true);

drop policy if exists "Only owner can add site settings" on public.site_settings;
create policy "Only owner can add site settings"
  on public.site_settings for insert
  to authenticated
  with check ((select public.is_site_admin()));

drop policy if exists "Only owner can update site settings" on public.site_settings;
create policy "Only owner can update site settings"
  on public.site_settings for update
  to authenticated
  using ((select public.is_site_admin()))
  with check ((select public.is_site_admin()));

drop policy if exists "Only owner can delete site settings" on public.site_settings;
create policy "Only owner can delete site settings"
  on public.site_settings for delete
  to authenticated
  using ((select public.is_site_admin()));

insert into public.gallery_categories (slug, name, sort_order)
values
  ('lighting', 'إنارة وأسقف', 1),
  ('electrical', 'لوحات كهرباء', 2),
  ('interior', 'تصاميم داخلية', 3)
on conflict (slug) do update set name = excluded.name, sort_order = excluded.sort_order;

alter table public.gallery drop constraint if exists gallery_category_fk;
alter table public.gallery
  add constraint gallery_category_fk
  foreign key (category)
  references public.gallery_categories (slug)
  on update cascade
  on delete restrict;

notify pgrst, 'reload schema';
