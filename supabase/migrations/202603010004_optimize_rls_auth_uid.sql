-- Avoid per-row re-evaluation of auth.uid() inside RLS policies.
-- Supabase recommends wrapping auth helpers in a SELECT so Postgres can cache them per statement.

drop policy if exists "Users can read own transcript history" on public.transcript_requests;
create policy "Users can read own transcript history"
  on public.transcript_requests
  for select
  to authenticated
  using ((select auth.uid()) = user_id);

drop policy if exists "Users can insert own transcript history" on public.transcript_requests;
create policy "Users can insert own transcript history"
  on public.transcript_requests
  for insert
  to authenticated
  with check ((select auth.uid()) = user_id);

drop policy if exists "Users can read own usage stats" on public.user_usage_stats;
create policy "Users can read own usage stats"
  on public.user_usage_stats
  for select
  to authenticated
  using ((select auth.uid()) = user_id);

drop policy if exists "Users can read own app stats" on public.user_app_stats;
create policy "Users can read own app stats"
  on public.user_app_stats
  for select
  to authenticated
  using ((select auth.uid()) = user_id);
