--

-- drop function if exists pro.reverse_dns(addr inet);

create function pro.reverse_dns(addr inet)
    returns text[] -- hosts
    volatile -- !!!
    strict -- returns null if any parameter is null
    parallel safe
    security invoker
    language sql
    set search_path = 'pg_catalog, pg_temp' -- prevent SQL injection and privilege escalation attacks
begin atomic
    -- пробуем по IP получить названия хостов несколькими способами до первого найденного
    select coalesce(
        (
            -- утилита resolvectl (из состава systemd) обычно отсутствует в контейнере Docker
            select array_agg(trim(m[1], E' \n.'))
            from pro.shell_exec(format('resolvectl query --legend=no %L', reverse_dns.addr)) as s,
                 string_to_table(s.stdout, E'\n') as line,
                 regexp_match(line, '^(?:\d+\.\d+\.\d+\.\d+:)?\s+(\S+)') as m
            where s.exit_code = '0' and m is not null
        ),
        (
            -- утилита host (входит в состава пакетов bind-utils или dnsutils) обычно отсутствует в Linux по умолчанию
            select array_agg(trim(m[1], E' \n.'))
            from pro.shell_exec(format('host %L', reverse_dns.addr)) as s,
                 regexp_matches(s.stdout, ' domain name pointer (\S+)', 'g') as m
            where s.exit_code = '0' and m is not null
        ),
        (
            -- интерпретатор python3 обычно отсутствует в Linux только в минимальных дистрибутивах типа Alpine и базовых контейнерах Docker
            select array_agg(trim(s.stdout, E' \n.'))
            from pro.shell_exec(format('python3 -c "import socket; print(socket.getnameinfo((%L, 0), socket.NI_NAMEREQD)[0])"', reverse_dns.addr)) as s
            where s.exit_code = '0' and trim(s.stdout, E' \n.') != ''
        ),
        array[]::text[] -- пустое множество
    );
end;

comment on function pro.reverse_dns(addr inet) is 'Returns hosts by addr';

/*
--TEST

select * from pro.reverse_dns(null);
select * from pro.reverse_dns('127.0.0.1');
select * from pro.reverse_dns('172.217.19.238');
*/
