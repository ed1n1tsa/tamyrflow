"""Run as a local PostgreSQL administrator with anon/authenticated roles. No Supabase credentials."""
import json
import re
import subprocess
import uuid
from pathlib import Path

db = "test_hrv_" + uuid.uuid4().hex
host = "/var/run/postgresql"
psql = ["psql", "-XqAt", "-v", "ON_ERROR_STOP=1", "-h", host, "-d", db]
a, b = uuid.uuid4(), uuid.uuid4()
key = "a" * 64


def sql(statement, user=None, denied=False):
    if user:
        statement = f"set role authenticated; set request.jwt.claim.sub = '{user}'; " + statement
    result = subprocess.run(psql, input=statement, capture_output=True, text=True)
    if denied:
        assert result.returncode and any(s in result.stderr for s in (
            "permission denied", "Invalid HRV", "Account mismatch"
        )), result.stderr
    else:
        assert not result.returncode, result.stderr
    return result.stdout.strip()


def day(times, values, date="2026-01-01"):
    return dict(day=date, seconds_utc=times, offsets_min=[300] * len(times), values_ms=values)


def merge(*days, owner=a):
    return f"select sample_count from public.merge_hrv_days('{owner}','{key}','{json.dumps(days)}');"


def check():
    sql(f"""
        create schema auth;
        create function auth.uid() returns uuid language sql as
          $$ select current_setting('request.jwt.claim.sub',true)::uuid $$;
        grant usage on schema auth to authenticated;
        create table public.profiles(id uuid primary key);
        insert into public.profiles values ('{a}'), ('{b}');
    """)
    migration = Path(__file__).parents[1] / "migrations/20261228140000_hrv_days.sql"
    checks = re.findall(r"```sql(.*?)```", (migration.parents[1] / "HRV.md").read_text(), re.S)
    assert sql(checks[0]).endswith("||")
    sql(migration.read_text())
    assert sql(checks[1]) == "t|t|t|t|t|t"
    times = list(range(0, 86400, 600))
    full = day(times, [50] * 144)
    assert sql(merge(full), a) == "144"
    snapshot = sql("select to_json(h) from hrv_days h", a)
    assert sql(merge(day(times[:20], [90] * 20)), a) == "144"
    assert sql(merge(full), a) == "144"
    for invalid in [day([], []), day([1], []), day([1], [None]), day([1], [255]),
                    day([1], [0]), day([86400], [40])]:
        sql(merge(day([2], [42]), invalid), a, denied=True)
    assert sql("select to_json(h) from hrv_days h", a) == snapshot
    assert sql("select count(*) from hrv_days", b) == "0"
    sql(merge(full), b, denied=True)
    sql("update hrv_days set values_ms = '{}'", a, denied=True)
    sql("delete from hrv_days", a, denied=True)
    sql("set role anon; " + merge(full), denied=True)
    assert sql(merge(day([0], [20]), owner=b), b) == "1"

    # Hold an uncommitted update, then issue another batch on a separate connection.
    with subprocess.Popen(psql, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as first:
        first.stdin.write(f"set role authenticated; set request.jwt.claim.sub='{a}'; begin;\n")
        first.stdin.write(merge(day([5, 5], [30, 99])) + "\n")
        first.stdin.flush()
        assert first.stdout.readline().strip() == "145"
        with subprocess.Popen(psql, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as second:
            second.stdin.write(f"set role authenticated; set request.jwt.claim.sub='{a}'; select pg_backend_pid();\n")
            second.stdin.write(merge(day([6], [70]), day([0], [80], "2026-01-02")) + "\n")
            second.stdin.flush()
            pid = int(second.stdout.readline())
            try:
                assert any(sql(f"select cardinality(pg_blocking_pids({pid}))") == "1" for _ in range(30))
            finally:
                first.communicate("commit;\n", timeout=5)
            assert second.communicate(timeout=5)[0].splitlines() == ["146", "1"]
    assert sql("""
        select sample_count, min_ms, max_ms, avg_ms, seconds_utc[1:3], values_ms[1:3]
        from hrv_days where day='2026-01-01'
    """, a) == "146|30|70|50|{0,5,6}|{50,30,70}"
    assert sql(checks[2], a).endswith("|0")
    sql(f"delete from profiles where id='{a}'")
    assert sql("select count(*) from hrv_days", a) == "0"
    assert sql("select count(*) from hrv_days", b) == "1"


if __name__ == "__main__":
    subprocess.run(["createdb", "-h", host, db], check=True)
    try:
        check()
        print("HRV: partial, replay, invalid batch rollback, concurrency, RLS and cascade passed")
    finally:
        subprocess.run(["dropdb", "-h", host, db], check=True)
