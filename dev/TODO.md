# Идеи для доработок

## Сделать отдельную короткую команду для вывода информации о железе и ОС

Сравнивать на серверах тип и версии ОС

```
concat(
    hardware_nproc, ' CPU, ', pro.size_pretty(hardware_mem_total),
    E'\n',
    os_release,
    E'\n'
) as U&"nproc, memtotal\000Aos_release",
```

## :LOG1
```
2026-12-14 11:56:19+03  postgres@prod-fps-11[172.26.106.114 172.185.2.60] /var/lib/postgresql
Postgres Pro (enterprise) 18.6.1 62b5838ca4a  postgres@[local]:5432/postgres
=# :LOG1
psql:/var/lib/postgresql/psqlrc/commands/LOG.psql:17: error: unrecognized value ":is_csvlog" for "\if expression": Boolean expected
```

## Считать размер папок через функции СУБД, потому что сейчас это работает только локально

Пример

```sql
2026-10-15 20:11:55+03  postgres@prod-fps-11[172.26.106.114 172.185.2.60] /var/lib/postgresql
Postgres Pro (enterprise) 18.6.1 62b5838ca4a  postgres@[local]:5432/psqlrc_db
=# select sum(size) from pg_ls_logdir();
┌───────────┐
│    sum    │
├───────────┤
│ 305339579 │
└───────────┘
```

## psql: путь поиска в приглашении (v19)

https://habr.com/ru/companies/postgrespro/articles/992426/#commit_b3ce55f41 

## Выводить предупреждение в случае наличия более новой версии расширения 

* 2026-08-27 21:26:54+00  postgres@dprs-ent-2[192.168.20.152] /home/postgres
  Postgres Pro (enterprise) 18.4.1 2a1f89e2632  postgres@[local]:5432/biha_db
  =# \dx
  List of installed extensions
  ┌────────────────┬─────────┬─────────────────┬────────────┬──────────────────────────────────────────────────────────────┐
  │      Name      │ Version │ Default version │   Schema   │                         Description                          │
  ├────────────────┼─────────┼─────────────────┼────────────┼──────────────────────────────────────────────────────────────┤
  │ biha           │ 1.7     │ 1.8             │ biha       │ BiHA                                                         │
  │ dblink         │ 1.2     │ 1.2             │ pro        │ connect to other PostgreSQL databases from within a database │
  │ pg_buffercache │ 1.6     │ 1.6             │ public     │ examine the shared buffer cache                              │
  │ plpgsql        │ 1.0.1   │ 1.0.1           │ pg_catalog │ PL/pgSQL procedural language                                 │
  │ tablefunc      │ 1.0     │ 1.0             │ public     │ functions that manipulate whole tables, including crosstab   │
  └────────────────┴─────────┴─────────────────┴────────────┴──────────────────────────────────────────────────────────────┘
  (5 rows)

## Прочее

* Документация: It is recommended to --- добавить причину performance/reliability reason
* https://wiki.postgresql.org/wiki/Don%27t_Do_This#Don't_use_trust_authentication_over_TCP/IP_(host,_hostssl)
* https://wiki.postgresql.org/wiki/Don%27t_Do_This#Don't_use_psql_-W_or_--password
* `idle_in_transaction_session_timeout` - warn при отсутствии ограничения
* Сделать функцию для выполнения SQL запросов на мастере, находясь на реплике?
  Например, так можно выполнить команды `SHOW` или `select * from pg_hba_file_rules order by rule_number;` или `select pg_reload_conf()`
* Добавить проверку, что установлены права 600 на файл .pgpass (см. https://postgrespro.ru/docs/postgresql/current/libpq-pgpass)?
* Добавить сколько времени назад были изменены файлы `config_file`, `hba_file`, `log_filename`, `~/.pgpass`?
* https://gitlab.com/depesz/pgWikiDont/-/blob/master/pgWikiDont.sql

* max_wal_size - Максимальный размер, до которого может вырастать WAL во время автоматических контрольных точек. Это мягкий предел; размер WAL может превышать max_wal_size при особых обстоятельствах, например при большой нагрузке, сбое в archive_command/archive_library или при большом значении wal_keep_size.
* wal_keep_size - Задаёт минимальный объём прошлых файлов WAL, который будет сохраняться в каталоге pg_wal, чтобы ведомый сервер мог выбрать их при потоковой репликации.
* max_slot_wal_keep_size - Задаёт максимальный размер файлов WAL, который может оставаться в каталоге pg_wal для слотов репликации после выполнения контрольной точки.

* Получить команду запуска `psql` с флагами:
```
\echo `ps -o cmd= -p $(ps -o ppid= -p $$)`
```
Альтернативный вариант - смотреть в `/proc/PID/`?

Прежде чем смотреть подробные отчёты о производительности часто бывает полезно оценить базовые настройки:
```sql
SELECT name, setting, unit, source
FROM pg_settings
WHERE name IN (
'shared_buffers',
'effective_cache_size',
'work_mem',
'maintenance_work_mem',
'max_connections',
'checkpoint_completion_target',
'checkpoint_timeout',
‘max_wal_size’,
'huge_pages',
'max_worker_processes'
);
```

Обнаруживать разорванные соединения примерно за 5–10 минут вместо стандартных 2 часов:
```
tcp_keepalives_idle = 300      # 5 минут простоя
tcp_keepalives_interval = 30   # повторять каждые 30 секунд
tcp_keepalives_count = 5       # после 5 неудач разорвать соединение
```

Пример получения параметров из `pg_settings` в колонках:
```sql
SELECT *
FROM crosstab(
    $sql$
        select null::text,
               s.name,
               nullif(trim(s.setting), '') 
        from pg_settings as s
        join unnest(array['biha.autorewind', 'biha.autowaltrim']::text[]) 
             with ordinality as n (name, position) on s.name = n.name  
        order by n.position
    $sql$
) as p (category text, autorewind text, autowaltrim text, asyncaction_timeout text);
```

Статистика архивации WAL
```
SELECT archived_count, last_archived_wal, last_archived_time, failed_count, last_failed_time
  FROM pg_stat_archiver;
```

Hit ratio буферного кэша
``` 
SELECT
sum(heap_blks_read)  AS heap_read,
sum(heap_blks_hit)   AS heap_hit,
round(
100.0 * sum(heap_blks_hit) / nullif(sum(heap_blks_read + heap_blks_hit),0),
2
) AS hit_ratio_pct
FROM pg_statio_user_tables;
```

## Юникод

⚠️    U+26A0 U+FE0F    UTF8: 0xE2 0x9A 0xA0

Unicode Character U+FE0F is Variation Selector-16 (VS16), a special hidden code that tells your device to show a character as a colorful emoji instead of plain text


1. https://unicode.org/charts/PDF/U2B00.pdf
1. https://unicode.org/charts/PDF/U25A0.pdf

1. https://stackoverflow.com/questions/8343250/how-can-i-get-position-of-cursor-in-terminal
1. https://unix.stackexchange.com/questions/184345/detect-how-much-of-unicode-my-terminal-supports-even-through-screen
1. https://www.reddit.com/r/bash/comments/139hvju/finding_the_current_cursor_position_in_bash/


## Разное

1. [How to use variables in psql scripts](https://postgres.ai/docs/postgres-howtos/development-tools/psql/how-to-use-variables-in-psql-scripts)
1. [Морской бой в PostgreSQL](https://habr.com/ru/companies/selectel/articles/519010/)


## Цвета:

1. https://misc.flogisoft.com/bash/tip_colors_and_formatting (see `256-colors.sh`)
1. https://en.wikipedia.org/wiki/ANSI_escape_code#3-bit_and_4-bit
1. https://postgres.ai/docs/postgres-howtos/development-tools/psql/how-to-format-text-output-in-psql-scripts


## Попробовать затащить plpgsql_check — статический анализ кода для PL/pgSQL
https://postgrespro.ru/docs/enterprise/18/plpgsql-check

## pg_receivewal
Настроить на кластере с Бихой архивацию логов через `pg_receivewal`, посмотреть, как он отображается в `psqlrc` и `pg_stat_replication`
`pg_receivewal --directory=/save_wal_dir/ --no-loop --syncronous --compress=lz4`

```sql
  SELECT
  application_name,
  client_addr,
  state,
  pg_size_pretty(pg_wal_lsn_diff(pg_current_wal_lsn(), write_lsn)) AS write_lag,
  pg_size_pretty(pg_wal_lsn_diff(pg_current_wal_lsn(), flush_lsn)) AS flush_lag
  FROM pg_stat_replication
  WHERE application_name = 'pg_receivewal';
```

## Запрос для сортировки по `host` с учётом иерархии 
```
with recursive
items as (
    select * from pro.cluster_topology()
)
, tree as (
    -- 1. базовая часть: выбираем корневые элементы (у которых нет родителя)
    select 
        *, 
        1 as level,
        array[host] as path -- массив host для правильной сортировки и защиты от циклов
    from items
    where parent_host is null

    union all

    -- 2. рекурсивная часть: находим дочерние элементы для текущего уровня
    select
        i.*, 
        t.level + 1,
        array_append(t.path, i.host)
    from items as i
    join tree t on i.parent_host = t.host
    -- защита от бесконечного цикла, если в данных есть петля (опционально)
    where array_position(t.path, i.host) is null
)
select *
from tree
order by path; -- сортировка выстроит элементы в порядке обхода дерева сверху вниз
```
