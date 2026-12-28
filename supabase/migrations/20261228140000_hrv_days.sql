-- Beta 22. Standalone migration, not an upgrade of the unpublished proposal.
-- UTC day + seconds within it uniquely identify an instant even across DST.
-- offsets_min preserves the original local clock for each measurement.
begin;

create table public.hrv_days (
  user_id uuid not null references public.profiles(id) on delete cascade,
  device_key text not null check (device_key ~ '^[0-9a-f]{64}$'),
  day date not null check (isfinite(day) and day >= date '2000-01-01'),
  seconds_utc integer[] not null,
  values_ms smallint[] not null,
  offsets_min smallint[] not null,
  sample_count integer generated always as (cardinality(values_ms)) stored,
  min_ms smallint not null,
  max_ms smallint not null,
  avg_ms double precision not null,
  updated_at timestamptz not null default now(),
  primary key (user_id, device_key, day)
);

alter table public.hrv_days enable row level security;
revoke all on public.hrv_days from public, anon, authenticated;
grant select on public.hrv_days to authenticated;
create policy hrv_days_read_own on public.hrv_days for select
  to authenticated using (user_id = (select auth.uid()));

-- An INSERT ... ON CONFLICT locks the actual conflicting row before this
-- UPDATE trigger sees OLD. Existing valid values win ties; retries are no-ops.
create function public.hrv_merge_points() returns trigger
language plpgsql set search_path = pg_catalog as $$
declare
  n integer := cardinality(new.seconds_utc);
  prior_times integer[];
  prior_values smallint[];
  prior_offsets smallint[];
begin
  if new.day > (now() at time zone 'UTC')::date + 1
    or n is null or n not between 1 and 86400
    or cardinality(new.values_ms) is distinct from n
    or cardinality(new.offsets_min) is distinct from n
    or array_ndims(new.seconds_utc) <> 1 or array_ndims(new.values_ms) <> 1
    or array_ndims(new.offsets_min) <> 1
    or exists (
      select from unnest(new.seconds_utc, new.values_ms, new.offsets_min) p(t,v,z)
      where t is null or v is null or z is null
         or t not between 0 and 86399 or v not between 1 and 210 or z not between -840 and 840
    ) then
    raise exception 'Invalid HRV series' using errcode = '22023';
  end if;

  if tg_op = 'UPDATE' then
    prior_times := old.seconds_utc;
    prior_values := old.values_ms;
    prior_offsets := old.offsets_min;
  end if;

  select array_agg(t order by t), array_agg(v order by t), array_agg(z order by t),
         min(v), max(v), avg(v)
    into new.seconds_utc, new.values_ms, new.offsets_min, new.min_ms, new.max_ms, new.avg_ms
  from (
    select distinct on (t) t, v, z
    from unnest(prior_times || new.seconds_utc, prior_values || new.values_ms,
                prior_offsets || new.offsets_min) with ordinality p(t,v,z,pos)
    order by t, pos
  ) points;

  if tg_op = 'UPDATE' and new.seconds_utc = prior_times then return null; end if;
  new.updated_at := clock_timestamp();
  return new;
end;
$$;
revoke all on function public.hrv_merge_points() from public, anon, authenticated;
create trigger hrv_merge_points before insert or update on public.hrv_days
  for each row execute function public.hrv_merge_points();

-- Only this RPC can write. Bind both the write and returned rows to the JWT.
-- The expected id prevents an in-flight batch from following a session switch.
create function public.merge_hrv_days(p_user_id uuid, p_device_key text, p_days jsonb)
returns setof public.hrv_days
language plpgsql security definer set search_path = pg_catalog as $$
declare
  uid uuid := auth.uid();
  item record;
begin
  if uid is null or uid is distinct from p_user_id then
    raise exception 'Account mismatch' using errcode = '42501';
  end if;
  if p_days is null or jsonb_typeof(p_days) <> 'array' or jsonb_array_length(p_days) not between 1 and 32 then
    raise exception 'Invalid HRV batch' using errcode = '22023';
  end if;

  -- Consistent lock order across phones, including batches in reverse order.
  for item in
    select * from jsonb_to_recordset(p_days)
      as d(day date, seconds_utc integer[], values_ms smallint[], offsets_min smallint[])
    order by day
  loop
    insert into public.hrv_days(user_id, device_key, day, seconds_utc, values_ms, offsets_min)
      values (uid, p_device_key, item.day, item.seconds_utc, item.values_ms, item.offsets_min)
    on conflict (user_id, device_key, day) do update
      set seconds_utc = excluded.seconds_utc, values_ms = excluded.values_ms, offsets_min = excluded.offsets_min;
  end loop;

  -- Also acknowledge a replay where the trigger skipped the UPDATE.
  return query select h.* from public.hrv_days h
    where h.user_id = uid and h.device_key = p_device_key
      and h.day in (select d.day from jsonb_to_recordset(p_days) as d(day date))
    order by h.day;
end;
$$;
revoke all on function public.merge_hrv_days(uuid,text,jsonb) from public, anon, authenticated;
grant execute on function public.merge_hrv_days(uuid,text,jsonb) to authenticated;

commit;
