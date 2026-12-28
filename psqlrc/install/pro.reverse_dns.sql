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
            -- таймаут одной попытки DNS-запроса (Transaction / Attempt timeout) — 5 секунд.
            -- максимальный таймаут всей транзакции (Transaction timeout) — 30 секунд
            select array_agg(trim(m[1], E' \n.'))
            from pro.shell_exec(format('resolvectl query --legend=no %L', reverse_dns.addr)) as s,
                 string_to_table(s.stdout, E'\n') as line,
                 regexp_match(line, '^(?:\d+\.\d+\.\d+\.\d+:)?\s+(\S+)') as m
            where s.exit_code = '0' and m is not null
        ),
        (
            -- утилита host (входит в состава пакетов bind-utils или dnsutils) обычно отсутствует в Linux по умолчанию
            -- по умолчанию у утилиты host таймаут составляет 5 секунд для UDP-запросов и 10 секунд для TCP-подключений
            select array_agg(trim(m[1], E' \n.'))
            from pro.shell_exec(format('host %L', reverse_dns.addr)) as s,
                 regexp_matches(s.stdout, ' domain name pointer (\S+)', 'g') as m
            where s.exit_code = '0' and m is not null
        ),
        (
            -- интерпретатор python3 обычно отсутствует в Linux только в минимальных дистрибутивах типа Alpine и базовых контейнерах Docker
            /*
            У функции socket.getnameinfo() нет собственного параметра таймаута, и на неё не влияет socket.setdefaulttimeout().
            Эта функция напрямую вызывает системную функцию C-библиотеки (getnameinfo() из glibc в Linux), поэтому время ожидания определяется настройками резолвера операционной системы:
            Linux (/etc/resolv.conf): По умолчанию используется таймаут 5 секунд на одну попытку (options timeout:5) и 2 попытки (options attempts:2) на каждый DNS-сервер.
            */
            select array_agg(t.stdout)
            from pro.shell_exec(format('python3 -c "import socket; print(socket.getnameinfo((%L, 0), socket.NI_NAMEREQD)[0])"', reverse_dns.addr)) as s
            inner join trim(s.stdout, E' \n.') as t(stdout) on t.stdout != ''
            where s.exit_code = '0'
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
