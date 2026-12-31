-- Afghan App database foundation for Supabase (PostgreSQL)
-- Run this file in Supabase SQL Editor after creating a FREE project.
-- This schema does not expose service-role keys or disable row-level security.

create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text unique,
  display_name text not null default '',
  bio text not null default '',
  avatar_url text,
  preferred_language text not null default 'ps'
    check (preferred_language in ('ps','fa','en')),
  created_at timestamptz not null default now()
);

create table if not exists public.posts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 5000),
  image_url text,
  created_at timestamptz not null default now()
);

create table if not exists public.follows (
  follower_id uuid not null references public.profiles(id) on delete cascade,
  following_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (follower_id, following_id),
  check (follower_id <> following_id)
);

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references public.profiles(id) on delete cascade,
  receiver_id uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 10000),
  source_language text,
  translated_body text,
  translated_language text,
  created_at timestamptz not null default now(),
  check (sender_id <> receiver_id)
);

create index if not exists posts_created_at_idx on public.posts(created_at desc);
create index if not exists posts_user_id_idx on public.posts(user_id);
create index if not exists messages_pair_created_idx
  on public.messages(sender_id, receiver_id, created_at desc);

alter table public.profiles enable row level security;
alter table public.posts enable row level security;
alter table public.follows enable row level security;
alter table public.messages enable row level security;

-- Profiles are publicly readable; each user can only create/update their own.
drop policy if exists "Profiles are visible" on public.profiles;
create policy "Profiles are visible" on public.profiles
  for select using (true);
drop policy if exists "Users create own profile" on public.profiles;
create policy "Users create own profile" on public.profiles
  for insert with check (auth.uid() = id);
drop policy if exists "Users update own profile" on public.profiles;
create policy "Users update own profile" on public.profiles
  for update using (auth.uid() = id) with check (auth.uid() = id);

-- Public community posts are readable; only their author can manage them.
drop policy if exists "Posts are visible" on public.posts;
create policy "Posts are visible" on public.posts
  for select using (true);
drop policy if exists "Users create own posts" on public.posts;
create policy "Users create own posts" on public.posts
  for insert with check (auth.uid() = user_id);
drop policy if exists "Users update own posts" on public.posts;
create policy "Users update own posts" on public.posts
  for update using (auth.uid() = user_id) with check (auth.uid() = user_id);
drop policy if exists "Users delete own posts" on public.posts;
create policy "Users delete own posts" on public.posts
  for delete using (auth.uid() = user_id);

-- A user can see and manage only follow records where they are the follower.
drop policy if exists "Follows are visible to participants" on public.follows;
create policy "Follows are visible to participants" on public.follows
  for select using (auth.uid() = follower_id or auth.uid() = following_id);
drop policy if exists "Users follow others" on public.follows;
create policy "Users follow others" on public.follows
  for insert with check (auth.uid() = follower_id);
drop policy if exists "Users unfollow" on public.follows;
create policy "Users unfollow" on public.follows
  for delete using (auth.uid() = follower_id);

-- Only sender and receiver can read a conversation. Sender creates; receiver cannot forge.
drop policy if exists "Participants read messages" on public.messages;
create policy "Participants read messages" on public.messages
  for select using (auth.uid() = sender_id or auth.uid() = receiver_id);
drop policy if exists "Sender creates message" on public.messages;
create policy "Sender creates message" on public.messages
  for insert with check (auth.uid() = sender_id);
drop policy if exists "Sender deletes own message" on public.messages;
create policy "Sender deletes own message" on public.messages
  for delete using (auth.uid() = sender_id);

-- Create a profile automatically whenever a new auth account is registered.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, display_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'display_name', ''));
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();
