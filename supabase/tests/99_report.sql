:as_db
\pset tuples_only off
select count(*) filter (where ok) as passed, count(*) filter (where not ok) as failed from tests.results;
select name, detail from tests.results where not ok order by n;
do $$ begin
  if exists (select 1 from tests.results where not ok) then raise exception 'some database tests failed'; end if;
end $$;
