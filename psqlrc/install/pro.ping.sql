-- https://github.com/rin-nas/postgresql-patterns-library/blob/master/functions/ping.sql

CREATE EXTENSION IF NOT EXISTS dblink SCHEMA pro;

-- drop function if exists pro.ping(connection_str text);

create function pro.ping(
    connection_str text,
    remote_addr out inet, -- для подключения по хосту узнаём его IP
    latency     out interval,
    time_diff   out interval
)
    returns record
    volatile -- !!!
    returns null on null input
    parallel safe
    SECURITY DEFINER -- due dblink() restriction reason: avoid pass password in connection string, read it from file "~/.pgpass"
    language plpgsql
    set search_path = 'pg_catalog, pg_temp' -- prevent SQL injection and privilege escalation attacks
as $$
begin
    select s.remote_addr,
           d3.latency,
           s.local_connection_start + d3.latency - s.remote_connection_start as time_diff
    into   remote_addr, latency, time_diff
    from pro.dblink(  -- в случае недоступности сетевого соединения dblink() возвратит ошибку
               ping.connection_str,
               format($sql$
                      select
                          %L                 as local_connection_start,
                          inet_server_addr() as remote_addr,
                          a.backend_start    as remote_connection_start,
                          clock_timestamp()  as remote_connection_end
                      from pg_stat_activity as a
                      where a.pid = pg_backend_pid()
                      $sql$, clock_timestamp()),
               true --fail_on_error
    ) as s (local_connection_start  timestamptz,
            remote_addr             inet,
            remote_connection_start timestamptz,
            remote_connection_end   timestamptz
           ),
    coalesce(clock_timestamp() /*local_connection_end*/ - s.local_connection_start) as d2(local_connection_duration),
    coalesce(s.remote_connection_end - s.remote_connection_start)                   as d1(remote_connection_duration),
    coalesce(d2.local_connection_duration - d1.remote_connection_duration)          as d3(latency);
exception
    -- перехватываем любые исключения уровня SQL и dblink (неверный пароль, неизвестный хост, отказ в соединении, ошибки синтаксиса или прав)
    when others then
        RAISE WARNING 'pro.ping (%): %, connection_str: %', SQLSTATE, SQLERRM, connection_str;
        --raise warning; -- raise the original exception as warning instead error
end;
$$;

comment on function pro.ping(connection_str text) is 'Get remote IP, latency and date-time difference between current and remote servers';
