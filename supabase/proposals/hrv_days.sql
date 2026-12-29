-- OBSOLETE DRAFT. Do not run. Beta 22 requires migrations/20261228140000_hrv_days.sql.
-- The original draft below cannot safely merge overlapping writes or represent offset changes.
-- Prevent accidental execution in the SQL editor.
/*
--
-- One row per account, watch and day. The row holds the daily aggregates and the day's
-- measurements as two parallel arrays. A separate table leaves public.measurements and
-- public.metric_type unchanged, so the existing readers of measurements, including the
-- Release app, load no extra rows.

create table if not exists public.hrv_days (
  user_id uuid not null references public.profiles (id) on delete cascade,
  -- Digest of the watch identifier, never the raw address.
  device_key text not null check (device_key ~ '^[0-9a-f]{64}$'),
  -- Day of the watch clock.
  day date not null,
  -- Minutes after midnight of each measurement and the matching HRV values in ms.
  minutes smallint[] not null,
  values_ms smallint[] not null,
  -- Offset of the watch clock from UTC when the day was recorded.
  utc_offset_minutes smallint not null check (utc_offset_minutes between -840 and 840),
  sample_count smallint generated always as (coalesce(array_length(values_ms, 1), 0)) stored,
  avg_ms real not null check (avg_ms between 1 and 210),
  min_ms smallint not null check (min_ms between 1 and 210),
  max_ms smallint not null check (max_ms between 1 and 210),
  day_avg_ms real check (day_avg_ms between 1 and 210),
  night_avg_ms real check (night_avg_ms between 1 and 210),
  algorithm text not null default 'veepoo_sdk_hrv',
  updated_at timestamptz not null default timezone('utc', now()),
  primary key (user_id, device_key, day),
  constraint hrv_days_samples_chk check (
    coalesce(array_length(values_ms, 1), 0) between 1 and 1440
    and array_length(minutes, 1) = array_length(values_ms, 1)
    and 0 <= all (minutes) and 1439 >= all (minutes)
    and 1 <= all (values_ms) and 210 >= all (values_ms)
    and min_ms <= max_ms
  )
);

create index if not exists hrv_days_user_day_idx on public.hrv_days (user_id, day desc);

drop trigger if exists hrv_days_set_updated_at on public.hrv_days;
create trigger hrv_days_set_updated_at
  before update on public.hrv_days
  for each row execute function public.set_updated_at();

alter table public.hrv_days enable row level security;

drop policy if exists hrv_days_select_own on public.hrv_days;
create policy hrv_days_select_own on public.hrv_days for select
  to authenticated using (user_id = (select auth.uid()));

drop policy if exists hrv_days_insert_own on public.hrv_days;
create policy hrv_days_insert_own on public.hrv_days for insert
  to authenticated with check (user_id = (select auth.uid()));

drop policy if exists hrv_days_update_own on public.hrv_days;
create policy hrv_days_update_own on public.hrv_days for update
  to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

drop policy if exists hrv_days_delete_own on public.hrv_days;
create policy hrv_days_delete_own on public.hrv_days for delete
  to authenticated using (user_id = (select auth.uid()));

revoke all on public.hrv_days from anon;
grant select, insert, update, delete on public.hrv_days to authenticated;

comment on table public.hrv_days is
  'Daily HRV of one watch. values_ms is the watch SDK HRV metric in milliseconds.';
*/
