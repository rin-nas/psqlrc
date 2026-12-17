-- drop function if exists pro.hardware();

create function pro.hardware(
    nproc     out bigint, -- количество процессоров (в штуках)
    mem_total out bigint  -- объём оперативной памяти (в байтах)
)
    returns record
    volatile -- !!!
    returns null on null input
    parallel safe
    SECURITY DEFINER
    language sql
    set search_path = 'pg_catalog, pg_temp' -- prevent SQL injection and privilege escalation attacks
begin atomic
    select
        (select count(*) from regexp_matches(pg_read_file('/proc/cpuinfo', true), '\mProcessor[\s:]+\d+', 'ig')) as nproc,
        (select m[1]::bigint * 1024 from regexp_match(pg_read_file('/proc/meminfo', true), '\mMemTotal[\s:]+(\d+)', 'i') as m) as mem_total;
end;

comment on function pro.hardware() is 'Returns some hardware information';

-- TEST
-- select * from pro.hardware();