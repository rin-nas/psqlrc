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
    -- пробуем по IP получить названия хостов несколькими способами
    select
        case
        when cmd.stdout ~ '/resolvectl\M' then (
            /*
            Утилита resolvectl (из состава systemd) обычно отсутствует в контейнере Docker.
            Таймаут одной попытки DNS-запроса (Transaction / Attempt timeout) — 5 секунд.
            Максимальный таймаут всей транзакции (Transaction timeout) — 30 секунд.
            */
            select array_agg(trim(m[1], E' \n.'))
            from pro.shell_exec(format('resolvectl query --legend=no %L', reverse_dns.addr)) as s,
                 string_to_table(s.stdout, E'\n') as line,
                 regexp_match(line, '^(?:\d+\.\d+\.\d+\.\d+:?)?\s+(\S+)') as m
            where s.exit_code = '0' and m is not null
        )
        when cmd.stdout ~ '/host\M' then (
            /*
            Утилита host (входит в состава пакетов bind-utils или dnsutils) обычно отсутствует в Debian, RHEL, SUSE по умолчанию.
            По умолчанию у утилиты host таймаут составляет 5 секунд для UDP-запросов и 10 секунд для TCP-подключений.
            */
            select array_agg(trim(m[1], E' \n.'))
            from pro.shell_exec(format('host %L', reverse_dns.addr)) as s,
                 regexp_matches(s.stdout, ' domain name pointer (\S+)', 'g') as m
            where s.exit_code = '0' and m is not null
        )
        when cmd.stdout ~ '/nslookup\M' then (
            /*
            Утилита nslookup (входит в состава пакетов bind-utils или dnsutils) обычно отсутствует в Debian, RHEL, SUSE по умолчанию
            В Alpine Linux она встроена «из коробки» как часть busybox.
            Таймаут одной попытки запроса в nslookup составляет 5 секунд (при 3 попытках по умолчанию — итого около 15 секунд до окончательного сбоя).
            */
            select array_agg(trim(m[1], E' \n.'))
            from pro.shell_exec(format('nslookup %L', reverse_dns.addr)) as s,
                 regexp_matches(s.stdout, ' name = (\S+)', 'g') as m
            where s.exit_code = '0' and m is not null
        )
        -- утилиты ниже возвращают только одну запись, а не несколько
        when cmd.stdout ~ '/getent\M' then (
            /*
            getent hosts работает во всех дистрибутивах, где есть glibc (семейство Debian, RHEL, SUSE)
            НЕ работает (нет в системе) Alpine Linux и PostmarketOS. Эти системы используют облегчённую библиотеку musl вместо glibc, в которой утилита getent и механизм NSS (/etc/nsswitch.conf) не реализованы.
            getent hosts — это команда в Linux, которая выполняет разрешение доменного имени в IP-адрес (или обратный поиск имени по IP) через системный механизм NSS (Name Service Switch)
            В отличие от утилит dig, nslookup или host, которые обращаются напрямую к DNS-серверам,
            getent hosts проверяет источники строго в том порядке, который прописан в строке hosts:
            файла /etc/nsswitch.conf (обычно сначала локальный файл /etc/hosts, а затем DNS).
            */
            select array_agg(trim(m[1], E' \n.'))
            from pro.shell_exec(format('getent hosts %L', reverse_dns.addr)) as s,
                 string_to_table(s.stdout, E'\n') as line,
                 regexp_match(line, '^(?:\d+\.\d+\.\d+\.\d+:?)?\s+(\S+)') as m
            where s.exit_code = '0' and m is not null
        )
        when cmd.stdout ~ '/python3\M' then (
            /*
            Интерпретатор python3 обычно отсутствует в Linux только в минимальных дистрибутивах типа Alpine и базовых контейнерах Docker
            У функции socket.getnameinfo() нет собственного параметра таймаута, и на неё не влияет socket.setdefaulttimeout().
            Эта функция напрямую вызывает системную функцию C-библиотеки (getnameinfo() из glibc в Linux), поэтому время ожидания определяется настройками резолвера операционной системы:
            Linux (/etc/resolv.conf): По умолчанию используется таймаут 5 секунд на одну попытку (options timeout:5) и 2 попытки (options attempts:2) на каждый DNS-сервер.
            */
            select array_agg(t.stdout)
            from pro.shell_exec(format('python3 -c "import socket; print(socket.getnameinfo((%L, 0), socket.NI_NAMEREQD)[0])"', reverse_dns.addr)) as s
            inner join trim(s.stdout, E' \n.') as t(stdout) on t.stdout != ''
            where s.exit_code = '0'
        )
    end
    from pro.shell_exec('command -v resolvectl host nslookup getent python3') as cmd
    where cmd.exit_code = '0';
end;

comment on function pro.reverse_dns(addr inet) is 'Returns hosts by addr. Returns NULL if addr has not been resolved.';

/*
--TEST

select * from pro.reverse_dns(null);             -- null
select * from pro.reverse_dns('127.0.0.1');      -- {localhost}
select * from pro.reverse_dns('172.217.19.238'); -- {lcarna-ad-in-f14.1e100.net,par21s11-in-f14.1e100.net}
*/
