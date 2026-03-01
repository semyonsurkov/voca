create extension if not exists pgcrypto;

create table if not exists public.transcript_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  transcript text not null default '',
  word_count integer not null default 0 check (word_count >= 0),
  character_count integer not null default 0 check (character_count >= 0),
  duration_seconds integer not null default 0 check (duration_seconds >= 0),
  transcription_mode text not null default 'online' check (transcription_mode in ('online', 'offline')),
  recognition_language text,
  created_at timestamptz not null default timezone('utc', now())
);

create index if not exists transcript_requests_user_created_at_idx
  on public.transcript_requests (user_id, created_at desc);

alter table public.transcript_requests enable row level security;

drop policy if exists "Users can read own transcript history" on public.transcript_requests;
create policy "Users can read own transcript history"
  on public.transcript_requests
  for select
  to authenticated
  using (auth.uid() = user_id);

drop policy if exists "Users can insert own transcript history" on public.transcript_requests;
create policy "Users can insert own transcript history"
  on public.transcript_requests
  for insert
  to authenticated
  with check (auth.uid() = user_id);

create table if not exists public.user_usage_stats (
  user_id uuid primary key references auth.users(id) on delete cascade,
  total_requests integer not null default 0 check (total_requests >= 0),
  total_words bigint not null default 0 check (total_words >= 0),
  total_characters bigint not null default 0 check (total_characters >= 0),
  total_recording_seconds bigint not null default 0 check (total_recording_seconds >= 0),
  requests_today integer not null default 0 check (requests_today >= 0),
  words_today integer not null default 0 check (words_today >= 0),
  stats_date date not null default current_date,
  last_request_at timestamptz,
  updated_at timestamptz not null default timezone('utc', now())
);

alter table public.user_usage_stats enable row level security;

drop policy if exists "Users can read own usage stats" on public.user_usage_stats;
create policy "Users can read own usage stats"
  on public.user_usage_stats
  for select
  to authenticated
  using (auth.uid() = user_id);

grant select, insert on public.transcript_requests to authenticated;
grant select on public.user_usage_stats to authenticated;

create or replace function public.bump_user_usage_stats()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.user_usage_stats as stats (
    user_id,
    total_requests,
    total_words,
    total_characters,
    total_recording_seconds,
    requests_today,
    words_today,
    stats_date,
    last_request_at,
    updated_at
  )
  values (
    new.user_id,
    1,
    new.word_count,
    new.character_count,
    new.duration_seconds,
    1,
    new.word_count,
    current_date,
    new.created_at,
    timezone('utc', now())
  )
  on conflict (user_id)
  do update set
    total_requests = stats.total_requests + 1,
    total_words = stats.total_words + new.word_count,
    total_characters = stats.total_characters + new.character_count,
    total_recording_seconds = stats.total_recording_seconds + new.duration_seconds,
    requests_today = case
      when stats.stats_date = current_date then stats.requests_today + 1
      else 1
    end,
    words_today = case
      when stats.stats_date = current_date then stats.words_today + new.word_count
      else new.word_count
    end,
    stats_date = current_date,
    last_request_at = new.created_at,
    updated_at = timezone('utc', now());

  return new;
end;
$$;

drop trigger if exists transcript_requests_usage_stats_after_insert on public.transcript_requests;
create trigger transcript_requests_usage_stats_after_insert
after insert on public.transcript_requests
for each row
execute function public.bump_user_usage_stats();
