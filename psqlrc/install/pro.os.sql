-- drop function if exists pro.os();

create function pro.os(
    uptime    out interval, -- длительность работы ОС (почти аналог Linux команды `uptime`)
    release   out text,     -- версия ядра Linux (аналог Linux команды `uname -r`), например '5.15.0-186-generic'
    hostname  out text,     -- network node hostname (аналог Linux команды `uname -n` или `hostname`)
    addrs     out inet[],   -- список IP адресов (аналог Linux команды `hostname -I`)
    mem_total out bigint,   -- объём оперативной памяти всего (в байтах)
    nproc     out bigint,   -- количество процессоров (аналог Linux команды `nproc`)
    load_1m   out numeric,  -- CPU load average за 1 минуту на 1 процессор, в процентах
    load_5m   out numeric,  -- CPU load average за 5 минут  на 1 процессор, в процентах
    load_15m  out numeric   -- CPU load average за 15 минут на 1 процессор, в процентах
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
        (select justify_hours(m[1]::interval) from regexp_match(pg_read_file('/proc/uptime', true), '\d+') as m) as uptime,

        nullif(trim(pg_read_file('/proc/sys/kernel/osrelease', true), E' \n'), '') as release,
        nullif(trim(pg_read_file('/proc/sys/kernel/hostname', true), E' \n'), '') as hostname,

        (select array_agg(distinct m[1]::inet)
         from regexp_matches(
                 pg_read_file('/proc/net/fib_trie'),
                 $regexp$
                     \s
                     (\d+\.\d+\.\d+\.\d+) #1 IPv4
                     \s*\n\s*
                     /32\s+host
                     \s
                 $regexp$,
                 'gix'
              ) as m
         where m[1] not like '127.%') as addrs,

        (select m[1]::bigint * 1024 from regexp_match(pg_read_file('/proc/meminfo', true), '\mMemTotal[\s:]+(\d+)', 'i') as m) as mem_total,

        nproc,
        round((load_1m  / nproc) * 100, 1) as load_1m,
        round((load_5m  / nproc) * 100, 1) as load_5m,
        round((load_15m / nproc) * 100, 1) as load_15m
    from (
        select
            a[1]::numeric as load_1m,
            a[2]::numeric as load_5m,
            a[3]::numeric as load_15m
        from string_to_array(trim(pg_read_file('/proc/loadavg'), E' \n'), ' ') as a
    ) as loadavg,
    (   select nullif(count(*), 0) as nproc
        from regexp_matches(pg_read_file('/proc/cpuinfo'), '\mProcessor[\s:]+\d+', 'ig')
    ) as cpuinfo;

end;

comment on function pro.os() is 'Returns some OS information';

-- TEST
-- select * from pro.os();