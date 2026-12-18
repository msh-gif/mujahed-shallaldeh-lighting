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
