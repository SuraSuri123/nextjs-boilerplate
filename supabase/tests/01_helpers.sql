-- Tiny test kit: every check writes one row; 99_report.sql fails the run if
-- any row failed. Checks run as whichever role the test switched to.
drop schema if exists tests cascade;
create schema tests;
grant usage on schema tests to public;
create table tests.results (n serial primary key, name text not null, ok boolean not null, detail text);
grant insert, select on tests.results to public;
grant usage on sequence tests.results_n_seq to public;

create function tests.ok(p_ok boolean, p_name text, p_detail text default null) returns boolean
language plpgsql as $$
begin
  insert into tests.results (name, ok, detail) values (p_name, coalesce(p_ok, false), p_detail);
  if not coalesce(p_ok, false) then raise warning 'FAIL: % %', p_name, coalesce(p_detail, ''); end if;
  return p_ok;
end $$;

create function tests.eq(p_got anyelement, p_want anyelement, p_name text) returns boolean
language sql as $$
  select tests.ok(p_got is not distinct from p_want, p_name, format('got %s, want %s', p_got, p_want));
$$;

-- Runs p_sql and passes when it fails with an error matching p_like.
create function tests.throws(p_sql text, p_like text, p_name text) returns boolean
language plpgsql as $$
begin
  execute p_sql;
  return tests.ok(false, p_name, 'no error');
exception when others then
  return tests.ok(sqlerrm ilike p_like, p_name, 'error was: ' || sqlerrm);
end $$;

-- Runs p_sql and passes when it does not fail.
create function tests.lives(p_sql text, p_name text) returns boolean
language plpgsql as $$
begin
  execute p_sql;
  return tests.ok(true, p_name);
exception when others then
  return tests.ok(false, p_name, 'error was: ' || sqlerrm);
end $$;
