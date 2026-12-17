-- drop function if exists pro.os();

create function pro.os(
    uptime   out interval, -- длительность работы ОС
    release  out text,     -- версия ядра Linux, например '5.15.0-186-generic'
    hostname out text,     -- network node hostname (аналог Linux команды `uname -n` или `hostname`)
    addrs    out inet[]    -- список IP адресов (аналог Linux команды `hostname -I`)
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
        trim(pg_read_file('/proc/sys/kernel/osrelease', true), E' \n') as release,
        trim(pg_read_file('/proc/sys/kernel/hostname', true), E' \n') as hostname,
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
         where m[1] not like '127.%') as addrs;
end;

comment on function pro.os() is 'Returns some OS information';

-- TEST
-- select * from pro.os();