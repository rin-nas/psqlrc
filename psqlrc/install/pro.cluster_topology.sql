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
         coalesce((select string_agg(concat(cs.name, '=', cs.value), ' ' order by cs.pos)
                   from pro.connstring_parse(t.primary_conninfo) as cs
                   where cs.name in ('host', 'hostaddr', 'port'))
                  || ' dbname=psqlrc_db user=psqlrc_user application_name=cluster_topology_step1 connect_timeout=3') as q(conninfo),
         coalesce(inet_server_addr(), '127.0.0.1'::inet)            as a(addr),
         coalesce(inet_server_port(), current_setting('port')::int) as p(port)
    union all
    select d.*,
           m.level - 1 as level,
           array_append(m.path, hp.host_port) as path
    from m,
         pro.dblink(  -- в случае недоступности сетевого соединения dblink() возвратит ошибку
             m.conninfo,
             $sql$
                 select
                     not pg_is_in_recovery(),
                     q.conninfo,
                     inet_server_addr(),
                     inet_server_port()
                 from nullif(trim(current_setting('primary_conninfo')), '') as t(primary_conninfo),
                      coalesce((select string_agg(concat(cs.name, '=', cs.value), ' ' order by cs.pos)
                                from pro.connstring_parse(t.primary_conninfo) as cs
                                where cs.name in ('host', 'hostaddr', 'port'))
                               || ' dbname=psqlrc_db user=psqlrc_user application_name=cluster_topology_step1 connect_timeout=3') q(conninfo)
             $sql$,
             true --fail_on_error
         ) as d (is_primary bool,
                 conninfo   text,
                 addr       inet,
                 port       int),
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
           r.addr                as parent_addr,
           (d.pg_sr).client_addr as addr,
           r.port,
           d.last_lsn,
           d.pg_sr,
           d.pg_rs,
           d.receive_uptime,
           d.reply_ago,
           array_append(r.path, hp.host_port) as path
    from r,
         pro.dblink(
            format('host=%s port=%s dbname=psqlrc_db user=psqlrc_user application_name=cluster_topology_step2.%s connect_timeout=3', r.addr, r.port, r.level),
            $sql$
                select w.last_lsn,
                       pg_sr,
                       pg_rs,
                       now() - pg_sr.backend_start as receive_uptime,
                       now() - pg_sr.reply_time    as reply_ago
                from pg_stat_replication as pg_sr                                        -- https://postgrespro.ru/docs/postgresql/current/monitoring-stats#MONITORING-PG-STAT-REPLICATION-VIEW
                left join pg_replication_slots as pg_rs on pg_sr.pid = pg_rs.active_pid  -- https://postgrespro.ru/docs/postgresql/current/view-pg-replication-slots
                cross join coalesce(case when pg_is_in_recovery() then pg_last_wal_receive_lsn() else pg_current_wal_lsn() end) as w(last_lsn)
                where pg_sr.client_addr is not null  -- пример: архивация WAL через pg_receivewal с локальным подключением (pg_receivewal --directory=/save_wal_dir/ --no-loop --syncronous --compress=lz4)
            $sql$,
            true --fail_on_error
           ) as d (last_lsn       pg_lsn,
                   pg_sr          pg_stat_replication,
                   pg_rs          pg_replication_slots,
                   receive_uptime interval,
                   reply_ago      interval),
           concat_ws(':', (d.pg_sr).client_addr, r.port) as hp(host_port)
    where array_position(r.path, hp.host_port) is null -- защита от зацикливания с дубликатами
      and abs(r.level) < 100 -- защита от зацикливания с бесконечной рекурсией
)
-- select * from r order by r.level; -- для отладки
-- Шаг 3. Собираем информацию со всех серверов, подключаясь к каждому из них.
, p as (
    select r.*, d.*
    from r
    left join pro.dblink(
           format('host=%s port=%s dbname=psqlrc_db user=psqlrc_user application_name=cluster_topology_step3.%s connect_timeout=3', r.addr, r.port, r.level),
           $sql$
               with guc as (
                   select jsonb_object_agg_strict(name, nullif(trim(setting), '')) as pg_settings
                   from pg_settings
                   where name in (
                           -- https://postgrespro.ru/docs/postgresql/current/runtime-config-replication#RUNTIME-CONFIG-REPLICATION-PRIMARY
                           -- Главный сервер. Эти параметры можно задать на главном/ведущем сервере, который должен передавать данные репликации одному или нескольким ведомым.
                           'synchronous_standby_names',
                           'synchronized_standby_slots',
                           -- https://postgrespro.ru/docs/postgresql/current/runtime-config-replication#RUNTIME-CONFIG-REPLICATION-STANDBY
                           -- Ведомые серверы. Эти параметры управляют поведением ведомого сервера, который будет получать данные репликации. На ведущем сервере они не играют никакой роли.
                           'primary_conninfo',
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
                        || ' dbname=psqlrc_db user=psqlrc_user application_name=cluster_topology_ping connect_timeout=3'
                    ) as ping
           $sql$,
           true --fail_on_error
          ) as d (started_at   timestamptz,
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
          ) on true
)
-- select * from p; -- для отладки
-- Шаг 4. Финальная сборка колонок.
, rh as (
    select distinct
           t.addr,
           split_part(t.host, '.', 1) as host -- sub.domain.com -> sub
    from pro.resolve_hosts() as t
    -- limit 0 -- для теста
)
select
    p.level, p.is_primary,

    coalesce(
        (select rh.host from rh where rh.addr = p.ping_remote_addr limit 1), --resolves addr to host
        pc.parent_host -- retrieves from primary_conninfo
    ) as parent_host,

    -- p.parent_addr использовать нельзя, т.к. в значении может быть локальный IP 127.0.0.1, если этот запрос
    -- выполняется на узле с ролью "мастер" с локальным подключением или по сокету, а нам нужен внешний IP
    coalesce(
        p.ping_remote_addr,
        (select rh.addr from rh where rh.host = pc.parent_host limit 1) --resolves host to addr
    ) as parent_addr,

    h.host, a.addr, p.port,
    p.last_lsn, p.receive_uptime, p.reply_ago,
    p.started_at, p.start_uptime, p.loaded_at, p.load_uptime,
    p.wal_replay_pause_state,
    p.pg_version, trim((regexp_match(p.pg_version, ' \d+\S*'))[1]) as pg_version_dot, -- X[.Y[.Z]]
    p.pg_settings,
    p.ping_latency, p.ping_time_diff, p.ping_local_duration, p.ping_remote_duration,
    p.os_uptime, p.os_release, p.os_hostname, p.os_addrs, p.os_mem_total, p.os_nproc, p.os_load_1m, p.os_load_5m, p.os_load_15m,
    (p.pg_sr).*, (p.pg_rs).*
from p,

     coalesce(
         -- для узла с ролью "мастер" показываем внешний IP вместо локального IP 127.0.0.1
         (select pp.ping_remote_addr from p as pp where p.is_primary and pp.level = 2 and pp.ping_remote_addr != '127.0.0.1' limit 1),
         p.addr
     ) as a(addr),

     coalesce(
         p.os_hostname,
         (select rh.host from rh where rh.addr = a.addr limit 1), --resolves addr to host
         (p.pg_sr).client_hostname -- это поле будет не null только в случае соединений по IP и только при включённом режиме log_hostname
     ) as h(host),

     -- нет гарантии, что будет хост, а не IP:
     coalesce((
         select cs.value
         from pro.connstring_parse(p.pg_settings->>'primary_conninfo') as cs
         where cs.name in ('host', 'hostaddr')
         order by cs.pos
         limit 1
     )) as pc(parent_host);

COMMENT ON VIEW pro.cluster_topology IS 'Cluster topology. Returns servers: master and dependent replicas, including cascaded ones.';


------------------------------------------------------------------------------------------------------------------------
create function pro.cluster_topology()
    returns setof pro.cluster_topology
    volatile -- !!!
    returns null on null input
    parallel safe
    SECURITY DEFINER
    language sql
    set search_path = 'pg_catalog, pg_temp' -- prevent SQL injection and privilege escalation attacks
begin atomic
    table pro.cluster_topology;
end;

comment on function pro.cluster_topology() is 'Wrapper for view "pro.cluster_topology" due "SECURITY DEFINER" reason';