create table if not exists public.platform_announcements (
  id uuid primary key default gen_random_uuid(), title text not null, body text not null,
  audience text not null default 'all' check (audience in ('all','member','church')),
  is_published boolean not null default false, created_by uuid references auth.users(id), created_at timestamptz not null default now()
);
create index if not exists platform_announcements_published_idx on public.platform_announcements(is_published, created_at desc);
alter table public.platform_announcements enable row level security;
grant select on public.platform_announcements to authenticated;
drop policy if exists "published platform announcements readable" on public.platform_announcements;
create policy "published platform announcements readable" on public.platform_announcements for select to authenticated using (is_published = true);

create table if not exists public.support_messages (
  id uuid primary key default gen_random_uuid(), sender_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  subject text not null, message text not null, app_code text not null check (app_code in ('members','church')),
  status text not null default 'open' check (status in ('open','in_progress','resolved')), created_at timestamptz not null default now()
);
create index if not exists support_messages_created_idx on public.support_messages(created_at desc);
alter table public.support_messages enable row level security;
grant insert, select on public.support_messages to authenticated;
drop policy if exists "users create own support messages" on public.support_messages;
create policy "users create own support messages" on public.support_messages for insert to authenticated with check (sender_id = auth.uid());
drop policy if exists "users read own support messages" on public.support_messages;
create policy "users read own support messages" on public.support_messages for select to authenticated using (sender_id = auth.uid());
