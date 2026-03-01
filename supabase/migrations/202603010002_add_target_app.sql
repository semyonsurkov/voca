-- Добавляем поле для отслеживания целевого приложения
alter table public.transcript_requests
  add column if not exists target_app text;

-- Создаем индекс для быстрого поиска по приложениям
create index if not exists transcript_requests_user_app_idx
  on public.transcript_requests (user_id, target_app);

-- Создаем таблицу для статистики по приложениям
create table if not exists public.user_app_stats (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  target_app text not null,
  usage_count integer not null default 1 check (usage_count >= 0),
  last_used_at timestamptz not null default timezone('utc', now()),
  updated_at timestamptz not null default timezone('utc', now()),
  unique(user_id, target_app)
);

-- Индекс для быстрого поиска
create index if not exists user_app_stats_user_idx
  on public.user_app_stats (user_id);

alter table public.user_app_stats enable row level security;

-- Политики безопасности
drop policy if exists "Users can read own app stats" on public.user_app_stats;
create policy "Users can read own app stats"
  on public.user_app_stats
  for select
  to authenticated
  using (auth.uid() = user_id);

grant select on public.user_app_stats to authenticated;

-- Триггер для обновления статистики по приложениям
create or replace function public.bump_user_app_stats()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.user_app_stats as stats (
    user_id,
    target_app,
    usage_count,
    last_used_at,
    updated_at
  )
  values (
    new.user_id,
    coalesce(new.target_app, 'unknown'),
    1,
    new.created_at,
    timezone('utc', now())
  )
  on conflict (user_id, target_app)
  do update set
    usage_count = stats.usage_count + 1,
    last_used_at = new.created_at,
    updated_at = timezone('utc', now());

  return new;
end;
$$;

-- Привязываем триггер
drop trigger if exists transcript_requests_app_stats_after_insert on public.transcript_requests;
create trigger transcript_requests_app_stats_after_insert
after insert on public.transcript_requests
for each row
execute function public.bump_user_app_stats();
