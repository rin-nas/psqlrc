CREATE EXTENSION IF NOT EXISTS dblink SCHEMA pro;

-- DROP VIEW IF EXISTS pro.cluster_topology;

CREATE VIEW pro.cluster_topology WITH (security_invoker = on) AS
with recursive
-- Шаг 1. Движемся от листа к корню с целью получить мастер.
m as (
    select not pg_is_in_recovery() as is_primary,
           q.conninfo,
           a.addr,
           p.port,
           0 as level,
           array[concat_ws(':', a.addr, p.port)] as path
    from nullif(trim(current_setting('primary_conninfo')), '') as t(primary_conninfo),
         /*
         Запрос 'SELECT sender_host, sender_port FROM pg_stat_wal_receiver' не подходит,
         т.к. возвращает информацию исключительно о текущем активном процессе walreceiver.
         Запрос ниже вернёт хост и порт из настроек, даже если репликация полностью остановлена.
         */
         coalesce((select string_agg(concat(cs.name, '=', cs.value), ' ' order by cs.pos)
                   from pro.connstring_parse(t.primary_conninfo) as cs
                   where cs.name in ('host', 'hostaddr', 'port'))
                  || ' dbname=psqlrc_db user=psqlrc_user application_name=cluster_topology connect_timeout=3 options=--transaction_timeout=30s') as q(conninfo),
         coalesce(inet_server_addr(), '127.0.0.1'::inet)            as a(addr),
         coalesce(inet_server_port(), current_setting('port')::int) as p(port)
    union all
    select d.*,
           m.level - 1 as level,
           array_append(m.path, hp.host_port) as path
    from m,
         pro.dblink_safe(
             m.conninfo,
             $sql$
                 select
                     not pg_is_in_recovery() as is_primary,
                     q.conninfo,
                     inet_server_addr() as addr,
                     inet_server_port() as port
                 from nullif(trim(current_setting('primary_conninfo')), '') as t(primary_conninfo),
                      coalesce((select string_agg(concat(cs.name, '=', cs.value), ' ' order by cs.pos)
                                from pro.connstring_parse(t.primary_conninfo) as cs
                                where cs.name in ('host', 'hostaddr', 'port'))
                               || ' dbname=psqlrc_db user=psqlrc_user application_name=cluster_topology connect_timeout=3 options=--transaction_timeout=30s') q(conninfo)
             $sql$,
             '30s', --timeout
             false --is_disconnect
         ) as j(data),
         jsonb_to_record(j.data) as d (
            is_primary bool,
            conninfo   text,
            addr       inet,
            port       int
         ),
         concat_ws(':', d.addr, d.port) as hp(host_port)
    where not m.is_primary
      and m.conninfo is not null
      and array_position(m.path, hp.host_port) is null -- защита от зацикливания с дубликатами
      and abs(m.level) < 100 -- защита от зацикливания с бесконечной рекурсией
)
-- select * from m order by m.level desc; -- для отладки

-- Шаг 2. Движемся от корня к листам с целью получить информацию о репликах.
, r as (
    -- master
    (select 1                          as level,
            m.is_primary               as is_primary,
            true                       as is_postgres,
            null::inet                 as parent_addr,
            m.addr                     as addr,
            m.port                     as port,
            null::pg_lsn               as last_lsn,
            null::pg_stat_replication  as pg_sr,
            null::pg_replication_slots as pg_rs,
            null::interval             as receive_uptime,
            null::interval             as reply_ago,
            array[concat(m.addr, ':', m.port)] as path
    from m
    order by m.level
    limit 1)
    union all
    --replicas
    select r.level + 1           as level,
           false                 as is_primary,
           (    (d.pg_sr).replay_lsn is not null -- test: pg_receivewal --directory=/save_wal_dir/ --no-loop --synchronous --compress=lz4
                and (d.pg_sr).application_name !~* '^(pg_receivewal|pg_basebackup|pg_probackup|pgbackrest|barman|wal-g|debezium)'
           )                     as is_postgres,
           r.addr                as parent_addr,
           (d.pg_sr).client_addr as addr,
           -- в правилах хорошего тона использовать одинаковый порт на разных узлах
           r.port, -- наследуем порт, потому что (d.pg_sr).client_port использовать нельзя, т.к. это порт на отправителе (например 46000 или 38128)
           d.last_lsn,
           d.pg_sr,
           d.pg_rs,
           d.receive_uptime,
           d.reply_ago,
           array_append(r.path, hp.host_port) as path
    from r,
         pro.dblink_safe(
             format('host=%s port=%s dbname=psqlrc_db user=psqlrc_user application_name=cluster_topology connect_timeout=3 options=--transaction_timeout=30s', r.addr, r.port),
             $sql$
                 select w.last_lsn,
                        pg_sr,
                        pg_rs,
                        now() - pg_sr.backend_start as receive_uptime,
                        now() - pg_sr.reply_time    as reply_ago
                 from pg_stat_replication as pg_sr                                        -- https://postgrespro.ru/docs/postgresql/current/monitoring-stats#MONITORING-PG-STAT-REPLICATION-VIEW
                 left join pg_replication_slots as pg_rs on pg_sr.pid = pg_rs.active_pid  -- https://postgrespro.ru/docs/postgresql/current/view-pg-replication-slots
                 cross join coalesce(case when pg_is_in_recovery() then pg_last_wal_receive_lsn() else pg_current_wal_lsn() end) as w(last_lsn)
             $sql$,
             '30s', --timeout
             false --is_disconnect
         ) as j(data),
         jsonb_to_record(j.data) as d (
                last_lsn       pg_lsn,
                pg_sr          pg_stat_replication,
                pg_rs          pg_replication_slots,
                receive_uptime interval,
                reply_ago      interval
         ),
         concat_ws(':', (d.pg_sr).client_addr, r.port) as hp(host_port)
    where r.is_postgres -- подключаемся только к настоящим репликам
      and array_position(r.path, hp.host_port) is null -- защита от зацикливания с дубликатами
      and abs(r.level) < 100 -- защита от зацикливания с бесконечной рекурсией
)
-- select *, (pg_sr).* from r order by r.level; -- для отладки

-- Шаг 3. Собираем информацию со всех серверов СУБД, подключаясь к каждому из них.
, i as (
    select
        r.addr as pg_addr,
        r.port as pg_port,
        d.*
    from r,
         pro.dblink_safe(
           format('host=%s port=%s dbname=psqlrc_db user=psqlrc_user application_name=cluster_topology connect_timeout=3 options=--transaction_timeout=30s', r.addr, r.port),
           $sql$
               with guc as (
                   select jsonb_object_agg_strict(name, nullif(trim(setting), '')) as pg_settings
                   from pg_settings
                   where name in (
                           -- https://postgrespro.ru/docs/enterprise/current/runtime-config-replication#RUNTIME-CONFIG-REPLICATION-SENDER
                           -- Передающие серверы. Эти параметры можно задать на любом сервере, который передаёт данные репликации одному или нескольким ведомым. Ведущий сервер всегда является передающим, так что на нём они должны задаваться всегда.
                           'wal_keep_size',
                           -- https://postgrespro.ru/docs/postgresql/current/runtime-config-replication#RUNTIME-CONFIG-REPLICATION-PRIMARY
                           -- Главный сервер. Эти параметры можно задать на главном/ведущем сервере, который должен передавать данные репликации одному или нескольким ведомым.
                           'synchronous_standby_names',
                           'synchronized_standby_slots',
                           -- https://postgrespro.ru/docs/postgresql/current/runtime-config-replication#RUNTIME-CONFIG-REPLICATION-STANDBY
                           -- Ведомые серверы. Эти параметры управляют поведением ведомого сервера, который будет получать данные репликации. На ведущем сервере они не играют никакой роли.
                           'primary_conninfo', -- берём строку подключения целиком, потому что пароль должен храниться в файле .pgpass
                           'primary_slot_name',
                           'hot_standby',
                           'max_standby_archive_delay',
                           'max_standby_streaming_delay',
                           'wal_receiver_status_interval',
                           'hot_standby_feedback',
                           'wal_receiver_timeout',
                           'wal_retrieve_retry_interval',
                           'recovery_min_apply_delay',
                           'sync_replication_slots',
                           -- https://postgrespro.ru/docs/enterprise/current/biha-reference#BIHA-OPTIONAL-CONFIGURATION-PARAMETERS
                           'biha.autorewind',
                           'biha.autowaltrim',
                           'biha.wal_validation'
                         )
               )
               select
                   pg_postmaster_start_time()         as started_at,
                   now() - pg_postmaster_start_time() as start_uptime,
                   pg_conf_load_time()                as loaded_at,
                   now() - pg_conf_load_time()        as load_uptime,
                   case when pg_is_in_recovery() then pg_get_wal_replay_pause_state() end as wal_replay_pause_state, -- not paused / pause requested / paused
                   coalesce(
                       (select nullif(trim(setting), '') from pg_settings where name = 'pgpro_version' limit 1),
                       version()
                   ) as pg_version,
                   guc.pg_settings as pg_settings,
                   -- ping() result
                   ping.remote_addr     as ping_remote_addr,
                   ping.latency         as ping_latency,
                   ping.time_diff       as ping_time_diff,
                   ping.local_duration  as ping_local_duration,
                   ping.remote_duration as ping_remote_duration,
                   -- os() result
                   os.uptime    as os_uptime,
                   os.release   as os_release,
                   os.hostname  as os_hostname,
                   os.addrs     as os_addrs,
                   os.mem_total as os_mem_total,
                   os.nproc     as os_nproc,
                   os.load_1m   as os_load_1m,
                   os.load_5m   as os_load_5m,
                   os.load_15m  as os_load_15m
               from guc,
                    pro.os() as os,
                    pro.ping(
                        (select string_agg(concat(cs.name, '=', cs.value), ' ' order by cs.pos)
                         from pro.connstring_parse(guc.pg_settings->>'primary_conninfo') as cs
                         where cs.name in ('host', 'hostaddr', 'port'))
                        || ' dbname=psqlrc_db user=psqlrc_user application_name=cluster_topology_ping connect_timeout=3 options=--transaction_timeout=30s',
                        '30s' --timeout
                    ) as ping
           $sql$,
           '30s', --timeout
           false --is_disconnect
         ) as j(data),
         jsonb_to_record(j.data) as d (
                started_at   timestamptz,
                start_uptime interval,
                loaded_at    timestamptz,
                load_uptime  interval,
                wal_replay_pause_state text,
                pg_version   text,
                pg_settings  jsonb,

                ping_remote_addr inet,
                ping_latency   interval,
                ping_time_diff interval,
                ping_local_duration interval,
                ping_remote_duration interval,

                os_uptime    interval,
                os_release   text,
                os_hostname  text,
                os_addrs     inet[],
                os_mem_total bigint,
                os_nproc     bigint,
                os_load_1m   numeric,
                os_load_5m   numeric,
                os_load_15m  numeric
         )
    where r.is_postgres -- подключаемся только к настоящим репликам
)
-- select * from i; -- для отладки
, t as (
    select r.*, i.*
    from r
    left join i on (r.addr, r.port) is not distinct from (i.pg_addr, i.pg_port)
)
-- select * from t; -- для отладки

-- Шаг 4. Финальная сборка колонок.
, rh as (
    select distinct
           t.addr,
           split_part(t.host, '.', 1) as host -- sub.domain.com -> sub
    from pro.resolve_hosts() as t
    --limit 0 -- для теста
)
, p as (
    select
        a.real_addr,
        h.real_hosts,
        t.*
    from t,
        coalesce(
            case when t.addr != '127.0.0.1'::inet then t.addr end,
            -- для узла с ролью "мастер" показываем внешний IP вместо локального IP 127.0.0.1
            (select tt.ping_remote_addr from t as tt where t.is_primary and tt.level = 2 and tt.ping_remote_addr != '127.0.0.1'::inet limit 1),
            t.os_addrs[1], -- в случае нескольких IP так делать не очень корректно, но это лучше, чем никак
            t.addr
        ) as a(real_addr),
        -- resolves addr to hosts
        pro.array_unique_stable(
            pro.reverse_dns(a.real_addr) -- remote DNS resolve
            || (select array_agg(rh.host) from rh where rh.addr = a.real_addr) -- local file /etc/hosts resolve
            || array[
                (t.pg_sr).client_hostname, -- PostgreSQL resolve (это поле будет не null только в случае соединений по IP и только при включённом режиме log_hostname)
                split_part(t.os_hostname, '.', 1) -- OS hostname resolve (sub.domain.com -> sub)
            ]::text[],
            true -- drop nulls
        ) as h(real_hosts)
)
--select * from p; -- для отладки

select
    p.level,
    p.is_primary,
    p.is_postgres,
    parent.real_hosts as parent_hosts,
    parent.real_addr as parent_addr,
    p.real_hosts as hosts,
    p.real_addr as addr,
    p.port,
    p.last_lsn, p.receive_uptime, p.reply_ago,
    p.started_at, p.start_uptime, p.loaded_at, p.load_uptime,
    p.wal_replay_pause_state,
    p.pg_version, trim((regexp_match(p.pg_version, ' \d+\S*'))[1]) as pg_version_dot, -- X[.Y[.Z]]
    p.pg_settings,
    p.ping_latency, p.ping_time_diff, p.ping_local_duration, p.ping_remote_duration,
    p.os_uptime, p.os_release, p.os_hostname, p.os_addrs, p.os_mem_total, p.os_nproc, p.os_load_1m, p.os_load_5m, p.os_load_15m,
    (p.pg_sr).*, (p.pg_rs).*,
    p.path
from p
left join lateral (
    select pp.real_hosts, pp.real_addr
    from p as pp
    where pp.addr = p.parent_addr
    limit 1
) as parent on true;

COMMENT ON VIEW pro.cluster_topology IS 'Cluster topology. Returns servers: master and dependent replicas, including cascaded ones.';


------------------------------------------------------------------------------------------------------------------------
create function pro.cluster_topology()
    returns setof pro.cluster_topology
    volatile -- !!!
    returns null on null input
    parallel restricted
    SECURITY DEFINER
    language sql
    set search_path = 'pg_catalog, pg_temp' -- prevent SQL injection and privilege escalation attacks
begin atomic
    table pro.cluster_topology;
end;

comment on function pro.cluster_topology() is 'Wrapper for view "pro.cluster_topology" due "SECURITY DEFINER" reason';