# Psqlrc

## Назначение

**`Psqlrc`** — это набор стартовых скриптов [`psql`](https://postgrespro.ru/docs/postgresql/current/app-psql) 
для администраторов СУБД [`PostgreSQL`](https://www.postgresql.org/) и [`Postgres Pro`](https://postgrespro.ru/).
Позволяет оперативно мониторить кластера прямо из интерактивной сессии `psql`.

Ключевая идея — максимум полезной диагностической информации при подключении, минимум действий для её получения, без установки отдельного мониторингового ПО.

## Основная функциональность

1. вывод ключевой информация о сервере СУБД при подключении
1. улучшенное приглашение командной строки в `psql`
1. короткие команды для DBA

## Область применения

* тестовые и промышленные среды на ОС Linux
* помощь в оперативной диагностике и решении проблем с СУБД (когда мониторинговое ПО с GUI отсутствует, сломалось или метрики появляются с задержками)

## Что отображается в командной строке `psql`

По умолчанию [`psql`](https://postgrespro.ru/docs/postgresql/current/app-psql) показывает в приглашении командной строки только название текущей базы и всё.
Используя файл [`~/.psqlrc`](https://postgrespro.ru/docs/postgresql/current/app-psql#APP-PSQL-FILES-PSQLRC) можно значительно улучшить приглашение.

**Было:**
```text
[postgres@redos1 ~]$ psql -q demo
demo=#
```

**Стало:**
```text
[postgres@redos1 ~]$ psql -v pro=0 -q demo

2026-06-05 14:43:10+03  postgres@redos1[192.168.23.239] /var/lib/pgsql
Postgres Pro (enterprise) 17.9.2 c3d046b75bf  postgres@[local]:5432/demo
=#
```

В первой строке — информация, относящаяся к ОС текущего сервера:
1. текущая дата и время с часовой зоной (в формате [RFC 3339](https://ijmacd.github.io/rfc3339-iso8601/))
1. `user@host[IP_addresses] current_directory`

Во второй строке — информация, относящаяся к СУБД:
1. название сервера, версия; хеш сборки сервера (для `Postgres Pro`)
1. DSN подключения: `user@host:port/database`

Во третьей строке — приглашение для ввода команд `psql` и SQL запросов к СУБД

## Использование

### Интерактивный режим с приглашением командной строки

```bash
su - postgres

# подключитесь локально по сокету
psql -v pro=1

# или подключитесь сразу к мастеру
psql -v pro=1 'postgresql://postgres@host-1,host-2,host-3,host-4/postgres?target_session_attrs=read-write&connect_timeout=3'

# только приглашение командной строки без вывода информационных сообщений, предупреждений, ошибок, подсказок,
# без кол-ва строк под таблицами, без времени выполнения запросов (с флагом -q)
psql -v pro=0 -q
```

Значения опции `-v pro`:
1. `psql -v pro=1` — с вычислением размера директорий для локальных подключений (медленно при большом количестве файлов), игнорируется с флагом `-q`
1. `psql -v pro=0` — без вычисления размера директорий (быстро) и секции **`# OS`**

Благодаря опции `-v pro`, поведение уже ранее созданных скриптов для `psql` не меняется, явно указывать параметр `-X` (`--no-psqlrc`) не нужно.

Используйте опцию `-v emoji=0`, если терминал отображает символы [эмодзи](https://ru.wikipedia.org/wiki/%D0%AD%D0%BC%D0%BE%D0%B4%D0%B7%D0%B8) некорректно (заменяются прямоугольником, обрезаются, без цвета).
В этом случае эмодзи будут заменены на другие альтернативные символы.

### Встраивание в `bash` скрипты на примере выполнения коротких команд

```bash
psql -v pro=0 -q -f ~/psqlrc/commands/T.psql -U psqlrc_user -P title="Cluster topology at ($(date --rfc-3339=seconds))" psqlrc_db

psql -v pro=0 -q -f ~/psqlrc/commands/B.psql -U biha_replication_user -P title="BiHA cluster state and config" biha_db

psql -v pro=0 -v emoji=0 -q -f ~/psqlrc/commands/TB.psql -U biha_replication_user -P title="BiHA topology, cluster state, config" biha_db
```
Для привлечения внимания в таблицах некоторые символы и слова могут выделяться цветом, особенно с опцией `-v emoji=0`.
`less` умеет корректно отображать данные с цветовой раскраской, а `pspg` — нет.

### Замечания по безопасности

Только для мониторинга СУБД (используются привилегии роли `pg_monitor`) и выполнения коротких команд 
подключитесь к базе `postgres` под пользователем `psqlrc_user`, который был создан при инсталляции.

При наличии [BiHA](https://postgrespro.ru/docs/enterprise/current/biha-reference) 
так же можно подключиться к базе `biha_db` под пользователем `biha_replication_user`.
В этом случае даже не потребуется добавлять пароль пользователя `psqlrc_user` в файл `~/.pgpass`.

Таким образом возможно подключится к СУБД с минимальными правами под любым из двух указанных пользователей.
   
## Короткие команды для DBA

Короткие команды — это сценарии `psql`, в которых выполняется один или несколько SQL запросов и выводится результат их выполнения в виде таблиц и/или сообщений.

Основные команды:
* `:H` — помощь и полный список коротких команд
* `:W` — информация о текущей базе, расширениях, пользователе, сессии, схеме, версии ОС и СУБД, IP адресах и т.д.
* `:A` — агрегированная информация из `pg_stat_activity`.
* `:T` — топология кластера СУБД. Возвращает серверы: мастер и зависимые реплики, включая каскадные.
  Для каждой реплики имеется детализированная информация о размере и длительности отставания от зависимых серверов.
  Запускать лучше на мастере, но это не обязательно.
* `:B` — [BiHA](https://postgrespro.ru/docs/enterprise/current/biha-reference): состояние и конфигурация узлов кластера.
* `:TB` — [BiHA](https://postgrespro.ru/docs/enterprise/current/biha-reference): топология, состояние, конфигурация узлов кластера.

Отображение протоколов работы СУБД в табличном виде:
* `:LOG0` — Postgres current server log, last 1000 lines.
* `:LOG1` — Postgres current server log.
* `:LOG2` — Postgres previous (2) server log.
* `:LOG3` — Postgres previous (3) server log.
* ...
* `:LOG7` — Postgres previous (7) server log.

Прочее:
* `:INSTALL`, `:REINSTALL`, `:UNINSTALL` — (re/un)install some database objects (required to run some short commands).

Для выполнения команды просто введите её в приглашении `psql` и нажмите клавишу `Enter`.

Если для выполнения короткой команды нужна другая база, то будет автоматическое временное переключение на эту базу с возвратом на исходную.    

### Предупреждения для значений с отклонениями от нормы

В `psql` при выводе данных в табличном виде выделить текст цветом затруднительно, а рамки таблиц отображаются некорректно.
Поэтому в таблицах коротких команд перед «проблемными» значениями показывается цветной индикатор или знак предупреждения ⚠️. 
Конкретные условия см. в разделе с примерами.

## Поддержка внешнего ПО

Используется пейджер [`pspg`](https://github.com/okbob/pspg), если он установлен.
Иначе используется [`less`](https://en.wikipedia.org/wiki/Less_(Unix)), если он установлен.

Пейджер — важный вспомогательный инструмент при просмотре больших результатов запросов, когда таблицы не помещаются на экране по ширине или длине.
Например, по умолчанию результат простого запроса `select * from pg_stat_activity` обычно не помещается, а таблица «разваливается» с переносами строк.
Пейджер позволяет просматривать таблицу в читабельном виде по частям, прокручивая её влево-вправо и вверх-вниз.

## Инсталляция, обновление, удаление

Для этих действий нужна учётная запись СУБД с правами суперпользователя (например, `postgres`).

### ✅ Инсталляция

Что происходит в СУБД при инсталляции?
1. Создаётся роль `psqlrc_role` и пользователь `psqlrc_user`, если они не существуют. 
1. В базу `psqlrc_db` (и `biha_db`, при наличии [BiHA](https://postgrespro.ru/docs/enterprise/current/biha-reference)) в схему `pro` устанавливаются расширения `dblink` и `file_fdw`, создаётся несколько объектов (функции, таблицы, представления).
1. Настраиваются права доступа к созданным объектам СУБД и членство в ролях. 

```bash
# 1) из репозитория скопируйте папку "psqlrc" в домашнюю папку пользователя postgres, установите владельца и права на папку и файлы
sudo chown -R postgres: ~postgres/psqlrc
sudo chmod -R 755 ~postgres/psqlrc

# 2) создайте символическую ссылку
sudo su - postgres
ln -sv ~/psqlrc/main.psql ~/.psqlrc

# выполнение следующих шагов необходимо только для использования коротких команд :T, :B, :TB

# 3) выполните команду инсталляции
psql -v pro=0 -q -f ~/psqlrc/commands/INSTALL.psql

# 4) на каждом узле кластера добавьте пароль для базы psqlrc_db и пользователя psqlrc_user в файл .pgpass
set +o history  # отключаем запись истории введённых команд, чтобы не скомпрометировать пароль
echo '*:*:psqlrc_db:psqlrc_user:my_secret' >> ~/.pgpass 
echo '*:*:biha_db:psqlrc_user:my_secret' >> ~/.pgpass # если имеется база biha_db
chmod 600 ~/.pgpass  
set -o history  # включаем запись истории введённых команд
```

Пример файла `pg_hba.conf` с простыми и понятными правилами доступа, которые подходят для тестовых сред.

<details>
<summary>pg_hba.conf (показать/скрыть)</summary>

```text
# ВНИМАНИЕ! Любые изменения должны быть согласованы с DBA!
# TYPE   DATABASE        USER    ADDRESS    METHOD

local    all             all                peer
local    replication     all                peer

host     all             all     all        scram-sha-256
host     replication     all     all        scram-sha-256
```
</details>

### 🆙 Обновление на новую версию

Пересоздаётся полностью заново только схема `pro`, роль `psqlrc_role` и пользователь `psqlrc_user` остаются без изменений.   

```bash
# 1) переименуйте старую папку "psqlrc"
sudo mv ~postgres/psqlrc ~postgres/psqlrc.$(date +%Y-%m-%d.%H%M%S)

# 2) из репозитория скопируйте папку "psqlrc" в домашнюю папку пользователя postgres, установите владельца и права на папку и файлы 
sudo chown -R postgres: ~postgres/psqlrc
sudo chmod -R 755 ~postgres/psqlrc

# 3) выполните команду обновления, если используете короткие команды :T, :B, :TB 
sudo su - postgres
psql -v pro=0 -q -f ~/psqlrc/commands/REINSTALL.psql
```

### ❌ Удаление

```bash
# 1) выполните команду удаления, если использовали короткие команды :T, :B, :TB
sudo su - postgres
psql -v pro=0 -q -f ~/psqlrc/commands/UNINSTALL.psql

# 2) удалите папку "psqlrc" и символическую ссылку
rm -R ~/psqlrc && rm ~/.psqlrc
```

## Что отображается при запуске `psql`

Выводится дополнительная полезная информация для поверхностной оценки состояния сервера СУБД и текущей базы.

### Сервер СУБД

1. systemd unit name, включена ли автозагрузка, PID основного процесса
1. дата и время, когда был запущен сервер (и сколько времени прошло)
1. дата и время, когда в последний раз сервер загружал файлы конфигурации (и сколько времени прошло)
1. директория с выполняемыми файлами (`bin`) для локального подключения
1. директория с данными (`data_directory`), занятый и свободный размер для локального подключения
1. файл текущим с протоколом (`log_filename`), занятый и свободный размер директории (`log_directory`) для локального подключения 
1. директория с WAL, занятый и свободный размер для локального подключения; 
   для символической ссылки дополнительно отображается настоящая директория
1. количество подключений: текущее, максимальное и сколько использовано в процентах
1. размер кеша текущий, максимальный и сколько использовано в процентах
1. роль сервера: основной (мастер) `primary` или резервный (реплика) `replica`
1. откуда принимаются WAL файлы (мастер или реплика - всегда одна):
    * название слота или подключения
    * DSN подключения: `user@host:port/database`
    * статус: `starting/stopped/stopping/streaming`
    * пауза: `not paused / pause requested / paused`
    * отставание во времени и байтах (форматированное)
1. куда передаются WAL файлы (в скобках указано количество реплик):
   * название слота или подключения
   * DSN подключения: `user@host:port/database`
   * тип репликации: `physical/logical`
   * тип слота: `temporary/persistent/unknown`
   * тип синхронизации: `async/potential/sync/quorum`
   * состояние репликации: `startup/catchup/streaming/backup/stopping`
   * отставание во времени и байтах (форматированное)
1. `synchronous_commit`: `on /off`
1. `synchronous_standby_names`
1. `shared_preload_libraries`
1. `walsender_plugin_libraries`
1. архивация:
   * режим (`archive_mode`): `off/on/always`
   * ограничение времени существования неархивированных данных (`archive_timeout`)
   * команда ОС для архивации (`archive_command`)
   * команда ОС для восстановления (`restore_command`)

### Текущая база данных

1. название базы и её размер
1. процент попадания в кеш 
1. установленные расширения и их версии

## Валидация при запуске `psql`

1. Отображаются ошибки в конфигурационном файле `postgresql.conf`, если такие имеются.
   Выводится название конфигурационного файла, номера строк, название параметра, текст ошибки.
1. Отображаются ошибки в конфигурационном файле `pg_hba.conf`, если такие имеются. 
   Выводится название конфигурационного файла, номера строк, название параметра, текст ошибки.

## Примеры

Примеры могут быть не полностью актуальными, т.к. функциональность развивается быстрее, чем создаются примеры. 

### Автономная СУБД

<details>
<summary>Без применения .psqlrc (показать/скрыть)</summary>

```text
[postgres@redos1 ~]$ psql demo
psql (18.3, server 17.9)
Type "help" for help.

demo=# \d+
                                    List of relations
 Schema |   Name   | Type  |  Owner   | Persistence | Access method | Size  | Description 
--------+----------+-------+----------+-------------+---------------+-------+-------------
 public | my_table | table | postgres | permanent   | heap          | 16 kB | 
(1 row)

demo=#  
```
</details>

<details>
<summary>С применением .psqlrc (показать/скрыть)</summary>

```text
[postgres@redos1 ~]$ psql -v pro=1 demo
~/.psqlrc version: 697fd3f0  https://github.com/rin-nas/psqlrc

# OS
top - 11:01:45 up 21 days, 18:00,  1 user,  load average: 0.01, 0.01, 0.00
Tasks: 144 total,   1 running, 141 sleeping,   2 stopped,   0 zombie
%Cpu(s):  0.0 us,  0.0 sy,  0.0 ni,100.0 id,  0.0 wa,  0.0 hi,  0.0 si,  0.0 st
MiB Mem :   7937.3 total,    227.7 free,    441.3 used,   7268.3 buff/cache
MiB Swap:   1881.0 total,   1878.2 free,      2.8 used.   7083.5 avail Mem 

# SERVER
Systemd unit:          postgrespro-ent-17.service (pid: 1465665, autostart: enabled)
Started at:            2026-06-03 16:57:18+03 (1 day 21:45:52 ago)
Config loaded at:      2026-06-05 00:01:06+03 (14:42:04 ago)
Bin directory:         /opt/pgpro/ent-17/bin
Data directory:        /var/lib/pgpro/ent-17/data (size: 2.9G total, 74G free)
WAL directory:         /var/lib/pgpro/ent-17/data/pg_wal (size: 993M total, 74G free)
Log directory:         /var/lib/pgpro/ent-17/data/log (size: 2.1M files, 74G free)
Connections:           12 of 61 (used 20%)
Shared buffers/cache:  7608 kB of 492 MB (used 2%)
Server role:           primary (read-write)
WAL send (0):          
Synchronous commit:    on
Shared preload libs:   pgpro_bindump, ptrack
Walsender plugin libs: pgpro_bindump
Archive mode:          off

# DATABASE
Current database:      demo (size: 1379 MB total)
Cache hit ratio:       0%
Installed extensions:  btree_gist 1.8.1, cube 1.5, earthdistance 1.2, pg_buffercache 1.6, plpgsql 1.0.1, ptrack 2.5

# SHORT COMMANDS
:H — Help and full list of short commands

psql (18.3, server 17.9)
Type "help" for help.


2026-06-05 14:43:10+03  postgres@redos1[192.168.23.239] /var/lib/pgsql
Postgres Pro (enterprise) 17.9.2 c3d046b75bf  postgres@[local]:5432/demo
=# \d+
                                    List of relations
┌────────┬──────────┬────────┬──────────┬─────────────┬───────────────┬───────┬─────────────┐
│ Schema │   Name   │  Type  │  Owner   │ Persistence │ Access method │ Size  │ Description │
├────────┼──────────┼────────┼──────────┼─────────────┼───────────────┼───────┼─────────────┤
│ public │ my_table │ table  │ postgres │ permanent   │ heap          │ 16 kB │ ∅           │
└────────┴──────────┴────────┴──────────┴─────────────┴───────────────┴───────┴─────────────┘
(1 row)


2026-06-05 14:48:59+03  postgres@redos1[192.168.23.239] /var/lib/pgsql
Postgres Pro (enterprise) 17.9.2 c3d046b75bf  postgres@[local]:5432/demo
=# 
```
</details>

### Кластерная СУБД

<details>
<summary>С применением .psqlrc, мастер (показать/скрыть)</summary>

```text
postgres@sdm18-1:~$ psql -v pro=1
~/.psqlrc version: 697fd3f0  https://github.com/rin-nas/psqlrc

# OS 
top - 11:01:45 up 21 days, 18:00,  1 user,  load average: 0.01, 0.01, 0.00
Tasks: 144 total,   1 running, 141 sleeping,   2 stopped,   0 zombie
%Cpu(s):  0.0 us,  0.0 sy,  0.0 ni,100.0 id,  0.0 wa,  0.0 hi,  0.0 si,  0.0 st
MiB Mem :   7937.3 total,    227.7 free,    441.3 used,   7268.3 buff/cache
MiB Swap:   1881.0 total,   1878.2 free,      2.8 used.   7083.5 avail Mem 

# SERVER
Systemd unit:          postgrespro-ent-18.service (pid: 1465665, autostart: enabled)
Started at:            2026-05-06 10:36:04+00 (30 days 01:10:49 ago)
Config loaded at:      2026-05-06 10:36:17+00 (30 days 01:10:36 ago)
Data directory:        /pgdata/keeper-sdm18-test-shard-1-1/postgres (size: 15G total, 74G free)
WAL directory:         /pgdata/keeper-sdm18-test-shard-1-1/postgres/pg_wal (size: 13G total, 74G free)
Log current file:      /pgdata/geo/postgres-sdm18-test-geo-shard-1-sdm18-1-keeper_1.log (dir size: 348M files used, 74G free)
Connections:           40 of 1000 (used 4%)
Shared buffers/cache:  13 MB of 2600 MB (used 0%)
Server role:           primary (read-write)
WAL send (1):          biha_node_2  biha_replication_user@192.168.22.141:57560  physical persistent  quorum streaming  (lag: 1ms, 128 bytes)
Synchronous commit:    on
Shared preload libs:   shardman, biha, pgpro_bindump, pg_stat_statements
Walsender plugin libs: pgpro_bindump
Archive mode:          on (timeout: 1800)
Archive command:       /usr/bin/pg_probackup3 archive-push -B /backups/sdm --instance shard-1 --wal-file-path=%p --wal-file-name=%f --log-level-console=debug -j 1 --compress-algorithm zstd --compress-level 3

# DATABASE
Current database:      postgres (size: 125 MB total)
Cache hit ratio:       0%
Installed extensions:  pg_buffercache 1.6, pg_stat_statements 1.12, pgstattuple 1.5, plpgsql 1.0.1, shardman 0.2.106

# SHORT COMMANDS
:H — Help and full list of short commands

psql (18.3)
Type "help" for help.


2026-06-05 14:46:52+03  postgres@sdm18-1[192.168.22.146] /home/postgres
Postgres Pro (shardman) 18.3.3 fbc0896965c  postgres@[local]:5432/postgres
=# 
```
</details>

<details>
<summary>С применением .psqlrc, реплика (показать/скрыть)</summary>

```text
postgres@sdm18-4:~$ psql -v pro=1
~/.psqlrc version: 697fd3f0  https://github.com/rin-nas/psqlrc

# OS 
top - 11:01:45 up 21 days, 18:00,  1 user,  load average: 0.01, 0.01, 0.00
Tasks: 144 total,   1 running, 141 sleeping,   2 stopped,   0 zombie
%Cpu(s):  0.0 us,  0.0 sy,  0.0 ni,100.0 id,  0.0 wa,  0.0 hi,  0.0 si,  0.0 st
MiB Mem :   7937.3 total,    227.7 free,    441.3 used,   7268.3 buff/cache
MiB Swap:   1881.0 total,   1878.2 free,      2.8 used.   7083.5 avail Mem 

# SERVER
Systemd unit:          postgrespro-ent-18.service (pid: 1465665, autostart: enabled)
Started at:            2026-05-06 10:36:16+00 (30 days 01:10:07 ago)
Config loaded at:      2026-05-06 10:36:23+00 (30 days 01:10:00 ago)
Data directory:        /pgdata/keeper-sdm18-test-shard-1-2/postgres (size: 1.1G total, 74G free)
WAL directory:         /pgdata/keeper-sdm18-test-shard-1-2/postgres/pg_wal (size: 17M total, 74G free)
Log current file:      /pgdata/geo/postgres-sdm18-test-geo-shard-1-sdm18-1-keeper_1.log (dir size: 348M files used, 74G free)
Connections:           32 of 1000 (used 3%)
Shared buffers/cache:  2600 MB
Server role:           replica (read only)
WAL receive (1):       biha_node_2  biha_replication_user@sdm18-1:5432  streaming  not paused  (lag: 1s 158ms, 296 bytes)
WAL send (0):
Synchronous commit:    on
Shared preload libs:   shardman, biha, pgpro_bindump, pg_stat_statements, pgpro_activity_collector
Walsender plugin libs: pgpro_bindump
Archive mode:          on (timeout: 1800)
Archive command:       /usr/bin/pg_probackup3 archive-push -B /backups/sdm --instance shard-1 --wal-file-path=%p --wal-file-name=%f --log-level-console=debug -j 1 --compress-algorithm zstd --compress-level 3

# DATABASE
Current database:      postgres (size: 118 MB total)
Cache hit ratio:       0%
Installed extensions:  pg_stat_statements 1.12, pgstattuple 1.5, plpgsql 1.0.1, shardman 0.2.106

# SHORT COMMANDS
:H — Help and full list of short commands

psql (18.3)
Type "help" for help.


2026-06-05 14:46:23+03  postgres@sdm18-4[192.168.22.141] /home/postgres
Postgres Pro (shardman) 18.3.3 fbc0896965c  postgres@[local]:5432/postgres
=# 
```
</details>

### Короткие команды

<details>
<summary>:W (показать/скрыть)</summary>

```text
2026-11-03 14:13:42+00  postgres@dprs-ent-1[192.168.22.104] /home/postgres
Postgres Pro (enterprise) 18.6.2 23d8f3b  postgres@127.0.0.1:5432/postgres
=# :W
                                                          Who am I (at 2026-11-03 14:13:59+00)
┌────┬───────────────────────┬──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────┐
│  # │         name          │                                                     value (not null)                                                     │
├────┼───────────────────────┼──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────┤
│  1 │ now()                 │ 2026-11-03 14:13:59+00                                                                                                   │
│  2 │ pg_backend_pid()      │ 588000                                                                                                                   │
│  3 │ version()             │ PostgreSQL 18.6 on x86_64-pc-linux-gnu, compiled by gcc (Ubuntu 11.4.0-1ubuntu1~22.04.3) 11.4.0, 64-bit                  │
│  4 │ pgpro_version         │ Postgres Pro (enterprise) 18.6.2 on x86_64-pc-linux-gnu, compiled by gcc (Ubuntu 11.4.0-1ubuntu1~22.04.3) 11.4.0, 64-bit │
│  5 │ pgpro_build           │ 23d8f3b                                                                                                                  │
│  6 │ is_superuser          │ true                                                                                                                     │
│  7 │ CURRENT_USER          │ postgres                                                                                                                 │
│  8 │ SESSION_USER          │ postgres                                                                                                                 │
│  9 │ current_database()    │ postgres                                                                                                                 │
│ 10 │ pg_extensions         │ pg_buffercache 1.6, pg_proaudit 2.1, pg_query_state 1.2, pg_wait_sampling 1.1, pgpro_stats 1.10, plpgsql 1.0.1           │
│ 11 │ current_schema()      │ public                                                                                                                   │
│ 12 │ current_schemas(true) │ {pg_catalog,public}                                                                                                      │
│ 13 │ pg_current_logfile()  │ log/postgresql-2026-11-03.csv                                                                                            │
│ 14 │ inet_client_addr()    │ 127.0.0.1                                                                                                                │
│ 15 │ inet_client_port()    │ 55756                                                                                                                    │
│ 16 │ inet_server_addr()    │ 127.0.0.1                                                                                                                │
│ 17 │ inet_server_port()    │ 5432                                                                                                                     │
│ 18 │ pg_jit_available()    │ false                                                                                                                    │
│ 19 │ pg_numa_available()   │ true                                                                                                                     │
│ 20 │ unicode_version()     │ 16.0                                                                                                                     │
│ 21 │ icu_unicode_version() │ 14.0                                                                                                                     │
└────┴───────────────────────┴──────────────────────────────────────────────────────────────────────────────────────────────────────────────────────────┘
(21 rows)

Time: 4.442 ms
```

</details>

<details>
<summary>:A (показать/скрыть)</summary>

```text
2026-08-18 11:54:05+00  postgres@dprs-ent-2[192.168.20.152] /home/postgres
Postgres Pro (enterprise) 18.4.1 2a1f89e2632  postgres@[local]:5432/biha_db
=# :A
                                                    Stat activity groups counts (at 2026-08-18 11:54:30+00)
┌──────────────────────────────┬────────────┬─────────┬───────────────────────┬───────────────────┬─────────────────────┬───────────────┬─────────────────────┐
│        backend_type ↓        │ database ↓ │ state ↓ │        user ↓         │ wait_event_type ↓ │    wait_event ↓     │ count_total ↓ │ count_state_changed │
│                              │            │         │                       │                   │                     │               │  > 1s/5s/1m/1h ago  │
├──────────────────────────────┼────────────┼─────────┼───────────────────────┼───────────────────┼─────────────────────┼───────────────┼─────────────────────┤
│ BiHA pgc worker              │ biha_db    │ ∅       │ postgres              │ Extension         │ Extension           │             1 │   0   0   0   0     │
│ BiHA worker                  │ biha_db    │ ∅       │ postgres              │ ∅                 │ ∅                   │             1 │   0   0   0   0     │
│ CFS GC worker                │ ∅          │ idle    │ ∅                     │ Activity          │ CfsGcEnable         │             1 │   1   0   0   0     │
│ autovacuum launcher          │ ∅          │ ∅       │ ∅                     │ Activity          │ AutovacuumMain      │             1 │   0   0   0   0     │
│ background freezer           │ ∅          │ ∅       │ ∅                     │ Activity          │ BgfreezerMain       │             1 │   0   0   0   0     │
│ background writer            │ ∅          │ ∅       │ ∅                     │ Activity          │ BgwriterHibernate   │             1 │   0   0   0   0     │
│ cfs gc launcher              │ ∅          │ ∅       │ ∅                     │ Activity          │ CfsGcEnable         │             1 │   0   0   0   0     │
│ checkpointer                 │ ∅          │ ∅       │ ∅                     │ Activity          │ CheckpointerMain    │             1 │   0   0   0   0     │
│ client backend               │ biha_db    │ active  │ postgres              │ ∅                 │ ∅                   │             1 │   0   0   0   0     │
│ client backend               │ biha_db    │ idle    │ postgres              │ Client            │ ClientRead          │             4 │   3   3   0   0     │
│ io worker                    │ ∅          │ ∅       │ ∅                     │ Activity          │ IoWorkerMain        │             3 │   0   0   0   0     │
│ logical replication launcher │ ∅          │ ∅       │ postgres              │ Activity          │ LogicalLauncherMain │             1 │   0   0   0   0     │
│ walsender                    │ ∅          │ active  │ biha_replication_user │ Activity          │ WalSenderMain       │             2 │   2   2   2   2     │
│ walwriter                    │ ∅          │ ∅       │ ∅                     │ Activity          │ WalWriterMain       │             1 │   0   0   0   0     │
└──────────────────────────────┴────────────┴─────────┴───────────────────────┴───────────────────┴─────────────────────┴───────────────┴─────────────────────┘
(14 rows)

Time: 1.478 ms
```
</details>

<details>
<summary>:T (показать/скрыть)</summary>

```text
postgres@dprs-ent-2:~$ psql -v pro=0 -q -f ~/psqlrc/commands/T.psql -U psqlrc_user -P title="Cluster topology at ($(date --rfc-3339=seconds | sed 's/:00$//'))" psqlrc_db
                                                                                      Cluster topology at (2026-08-22 19:47:37+00)
┌─────────┬─────────┬────────────────┬────────────────┬───────────┬──────────┬───────────────┬─────────────────────────────────┬────────────────────┬───────────┬──────────────┬───────────────┬─────────────┬─────────────┐
│ level ↓ │  role   │  parent_host   │      host      │   ping    │  mode ↑  │  wal_state ↓  │            lag_size             │      lag_time      │ reply_ago │ start_uptime │ hold_wal_size │  slot_name  │  slot_type  │
│         │ version │  parent_addr   │      addr      │ time_diff │ priority │  wal_replay   │  send+write+flush+replay=total  │ write<flush<replay │ hot_st_fb │ load_uptime  │ safe_wal_size │ wal_status  │ active temp │
├─────────┼─────────┼────────────────┼────────────────┼───────────┼──────────┼───────────────┼─────────────────────────────────┼────────────────────┼───────────┼──────────────┼───────────────┼─────────────┼─────────────┤
│    1    │ primary │                │ dprs-ent-2     │           │          │               │ SSN: ANY 1 (biha_node_1         │                    │           │   10d 3h 55m │               │             │             │
│         │ 18.4.1  │                │ 192.168.20.152 │           │          │               │ ,biha_node_2)                   │                    │           │    8d 7h 31m │               │             │             │
│         │         │                │                │           │          │               │                                 │                    │           │              │               │             │             │
│    2    │ replica │ dprs-ent-2     │ dprs-ent-1     │ 🟢 1ms    │ quorum   │ 🟢 streaming  │ 0 + 0 + 0 + 224 B = 224 B       │ 0 < 0 < 6.9s       │ 2.52s     │   19d 2h 27m │ 0             │ biha_node_1 │ physical    │
│         │ 18.4.1  │ 192.168.20.152 │ 192.168.22.104 │ 🟢 3ms    │ 1        │ 🟢 not paused │                                 │                    │ f         │    8d 7h 29m │ 5134 MB       │ 🟢 reserved │ t f         │
│         │         │                │                │           │          │               │                                 │                    │           │              │               │             │             │
│    2    │ replica │ dprs-ent-2     │ dprs-ent-3     │ 🟢 1ms    │ async    │ 🟢 streaming  │ 0 + 0 + 0 + 224 B = 224 B       │ 0 < 1ms < 6.9s     │ 2.51s     │   26d 2h 47m │ 0             │ biha_node_3 │ physical    │
│         │ 18.4.1  │ 192.168.20.152 │ 192.168.22.145 │ 🟢 5ms    │ 0        │ 🟢 not paused │                                 │                    │ f         │    8d 7h 27m │ 5134 MB       │ 🟢 reserved │ t f         │
│         │         │                │                │           │          │               │                                 │                    │           │              │               │             │             │
│    3    │ replica │ dprs-ent-3     │ dprs-ent-4     │ 🟢 1ms    │ async    │ 🟢 streaming  │ 0 + 0 + 0 + 224 B = 224 B       │ 0 < 0 < 6.9s       │ 2.63s     │   10d 3h 54m │ 0             │ biha_node_4 │ physical    │
│         │ 18.4.1  │ 192.168.22.145 │ 192.168.22.86  │ 🟢 8ms    │ 0        │ 🟢 not paused │                                 │                    │ f         │   10d 3h 47m │ 52 GB         │ 🟢 reserved │ t f         │
│         │         │                │                │           │          │               │                                 │                    │           │              │               │             │             │
└─────────┴─────────┴────────────────┴────────────────┴───────────┴──────────┴───────────────┴─────────────────────────────────┴────────────────────┴───────────┴──────────────┴───────────────┴─────────────┴─────────────┘
```

Описание некоторых колонок таблицы: 

1. `ping` — сетевая задержка между серверами `host` и `parent_host`
1. `time_diff` — разница во времени между серверами `host` и `parent_host`
1. `reply_ago` — сколько времени прошло с момента последнего ответа реплики
1. `hot_st_fb` — значение параметра `hot_standby_feedback`
1. `start_uptime`, `load_uptime` — сколько времени прошло с момента (ре)старта сервера, (пере)загрузки конфигурации сервера
1. `hold_wal_size` — сохранённый размер WAL, удерживаемый слотом (`(case when pg_is_in_recovery() then pg_last_wal_receive_lsn() else pg_current_wal_lsn() end) - pg_replication_slots.restart_lsn`)
1. `safe_wal_size` — предел размера WAL, который ещё можно сохранить на диск до момента потери реплики
   * = `max_slot_wal_keep_size`, если есть слот 
   * = `wal_keep_size`, если нет слота
1. `wal_state`:
   * 🟡 `startup` — Передатчик WAL запускается.
   * ✳️ `catchup` — Подключённый к этому передатчику WAL ведомый сервер догоняет ведущий.
   * 🟢 `streaming` — Передатчик WAL транслирует изменения после того, как подключённый к нему ведомый сервер нагнал ведущий.
   * 🔵 `backup` — Передатчик WAL передаёт резервную копию.
   * 🟡 `stopping` — Передатчик WAL останавливается.
1. `wal_replay`:
   * 🟢 `not paused` — приостановка не запрашивалась
   * 🟡 `pause requested` — получен запрос на приостановку
   * 🔴 `paused` — восстановление приостановлено
1. `wal_status`:
   * 🟢 `reserved` — объём требуемых файлов вписывается в max_wal_size.
   * 🟡 `extended` — предел max_wal_size превышен, но файлы всё ещё сохраняются, потому что вписываются в wal_keep_size или нужны слоту репликации.
   * ⭕ `unreserved` — для слота больше не сохраняются требуемые файлы WAL и некоторые из них будут удалены при следующей контрольной точке.
   * 🔴 `lost` — данный слот уже нельзя использовать.


Условия отображения предупреждения ⚠️:

1. если отставание реплики > 100 MB или 30s
1. если версии узлов отличаются

</details>

<details>
<summary>:B (показать/скрыть)</summary>

Если [BiHA](https://postgrespro.ru/docs/enterprise/current/biha-reference) находится в сервисном режиме, то перед таблицей будет показано предупреждение об этом.  

```text
postgres@dprs-ent-2:~$ psql -v pro=0 -q -f ~/psqlrc/commands/B.psql -U biha_replication_user -P title="BiHA cluster state and config" biha_db'
           BiHA cluster state and config
┌────────────────┬─────────────────────────────────┐
│    function    │             return              │
├────────────────┼─────────────────────────────────┤
│ now()          │ 2026-08-22 19:48:27+00          │
│ biha.get_ssn() │ ANY 1 (biha_node_1,biha_node_2) │
└────────────────┴─────────────────────────────────┘

                                                                               BiHA cluster state and config
┌──────┬──────┬────────────┬──────────────┬─────────────┬─────────┬────────────────┬─────────────────┬──────────┬───────────┬────────────┬───────────────────┬───────────────┬────────────────────┐
│ id ↓ │ term │    host    │  biha_state  │  pg_state   │ last_hb │ hb_send_period │ repl_pref_roles │ priority │  nquorum  │  minnodes  │ sync_standbys_min │ can_be_leader │ no_wal_on_follower │
│      │      │    name    │  last_known  │ conn_state  │ online  │  hb_max_lost   │  max_replicas   │ (delay)  │ (on fail) │ (for L rw) │  (for L commit)   │   can_vote    │  deny_wal_sources  │
├──────┼──────┼────────────┼──────────────┼─────────────┼─────────┼────────────────┼─────────────────┼──────────┼───────────┼────────────┼───────────────────┼───────────────┼────────────────────┤
│  1   │   34 │ dprs-ent-1 │ 🟢 FOLLOWER  │ 🟢 Recovery │ 820ms   │ 1000 ms        │ L               │   1 s    │         2 │          2 │                -1 │ t             │ 500000 ms          │
│      │      │            │              │ 🟢 ACTIVE   │ t       │ 10             │               2 │          │           │            │                   │ t             │                    │
│      │      │            │              │             │         │                │                 │          │           │            │                   │               │                    │
│  2   │   34 │ dprs-ent-2 │ 🟢 LEADER_RW │             │ 820ms   │ 1000 ms        │ L               │   3 s    │         2 │          2 │                -1 │ t             │ 500000 ms          │
│      │      │            │              │             │ t       │ 10             │                 │          │           │            │                   │ t             │                    │
│      │      │            │              │             │         │                │                 │          │           │            │                   │               │                    │
│  3   │   34 │ dprs-ent-3 │ 🟢 FOLLOWER  │ 🟢 Recovery │ 820ms   │ 1000 ms        │ L               │   2 s    │         2 │          2 │                -1 │ t             │ 500000 ms          │
│      │      │            │              │ 🟢 ACTIVE   │ t       │ 10             │                 │          │           │            │                   │ t             │                    │
│      │      │            │              │             │         │                │                 │          │           │            │                   │               │                    │
│  4   │   34 │ dprs-ent-4 │ 🟢 FOLLOWER  │ 🟢 Recovery │ 820ms   │ 1000 ms        │ FL              │   4 s    │         2 │          2 │                -1 │ t             │ 500000 ms          │
│      │      │            │              │ 🟢 ACTIVE   │ t       │ 10             │                 │          │           │            │                   │ t             │                    │
│      │      │            │              │             │         │                │                 │          │           │            │                   │               │                    │
└──────┴──────┴────────────┴──────────────┴─────────────┴─────────┴────────────────┴─────────────────┴──────────┴───────────┴────────────┴───────────────────┴───────────────┴────────────────────┘
```
Если для BiHA настроены функции обратного вызова (callbacks), то под таблицей будет показана соответствующая таблица.

```text
2026-10-08 23:35:46+03  postgres@sdm18-1[192.168.22.146] /home/postgres
Postgres Pro (shardman) 18.6.1 fafc0ffe4f6  postgres@[local]:5432/postgres
=# :B
BiHA cluster state and config (at 2026-10-08 23:36:00+03)
┌────────────────┬───────────────────────────────────────┐
│    function    │                return                 │
├────────────────┼───────────────────────────────────────┤
│ now()          │ 2026-10-08 20:36:00+00                │
│ biha.get_ssn() │ ANY 4 MIN 1 (biha_node_1,biha_node_2) │
└────────────────┴───────────────────────────────────────┘
(2 rows)

Time: 1.524 ms
                                                                          BiHA cluster state and config (at 2026-10-08 23:36:00+03)
┌──────────────────┬──────┬──────┬─────────────┬─────────────────────┬───────────────────┬─────────┬────────────────┬─────────────────┬──────────┬───────────┬────────────┬───────────────────┬───────────────┬────────────────────┐
│ deny_wal_sources │ id ↓ │ term │    host     │     biha_state      │     pg_state      │ last_hb │ hb_send_period │ repl_pref_roles │ priority │  nquorum  │  minnodes  │ sync_standbys_min │ can_be_leader │ no_wal_on_follower │
│                  │      │      │    name     │     last_known      │    conn_state     │ online  │  hb_max_lost   │  max_replicas   │ (delay)  │ (on fail) │ (for L rw) │  (for L commit)   │   can_vote    │   leader_timeout   │
├──────────────────┼──────┼──────┼─────────────┼─────────────────────┼───────────────────┼─────────┼────────────────┼─────────────────┼──────────┼───────────┼────────────┼───────────────────┼───────────────┼────────────────────┤
│ ∅                │  1   │    1 │ sdm18-1     │ 🟢 LEADER_RW        │                   │ 220ms   │ 1000 ms        │ L               │  10 s    │         2 │          2 │                 1 │ t             │ 20000 ms           │
│                  │      │      │ biha_node_1 │                     │                   │ t       │ 10             │ ∞               │          │           │            │                   │ t             │ 20000 ms           │
│                  │      │      │             │                     │                   │         │                │                 │          │           │            │                   │               │                    │
│ ∅                │  2   │    1 │ sdm18-4     │ 🟢 FOLLOWER         │ 🟢 Recovery       │ 220ms   │ 1000 ms        │ L               │  -1 s    │         2 │          2 │                 1 │ t             │ 20000 ms           │
│                  │      │      │ biha_node_2 │                     │ 🟢 ACTIVE         │ t       │ 10             │ ∞               │          │           │            │                   │ t             │ 20000 ms           │
│                  │      │      │             │                     │                   │         │                │                 │          │           │            │                   │               │                    │
│ ∅                │  3   │    1 │ sdm1        │ 🔵 REFEREE (no WAL) │ 🔵 Recovery pause │ 220ms   │ 1000 ms        │ L               │  -1 s    │         2 │          2 │                 1 │ t             │ 20000 ms           │
│                  │      │      │ biha_node_3 │                     │ 🟢 ACTIVE         │ t       │ 10             │ ∞               │          │           │            │                   │ t             │ 20000 ms           │
│                  │      │      │             │                     │                   │         │                │                 │          │           │            │                   │               │                    │
└──────────────────┴──────┴──────┴─────────────┴─────────────────────┴───────────────────┴─────────┴────────────────┴─────────────────┴──────────┴───────────┴────────────┴───────────────────┴───────────────┴────────────────────┘
(3 rows)

Time: 3.314 ms
                         BiHA callbacks (at 2026-10-08 23:36:00+03)
┌────┬─────────────────────┬───────────────────────────────┬──────────┬──────────┬──────────┐
│ id │        event        │             func              │    db    │ executor │ priority │
├────┼─────────────────────┼───────────────────────────────┼──────────┼──────────┼──────────┤
│  1 │ CANDIDATE_TO_LEADER │ shardman.set_pre_promote_mode │ postgres │ postgres │        0 │
│  2 │ OFFERED_TO_LEADER   │ shardman.set_pre_promote_mode │ postgres │ postgres │        0 │
└────┴─────────────────────┴───────────────────────────────┴──────────┴──────────┴──────────┘
(2 rows)

Time: 0.225 ms
```

**Цветные индикаторы** 

`biha_state`:
* 🟡 `PRESTARTUP`, `STARTUP`, `CSTATE_FORMING`, `FOLLOWER_OFFERED`, `CANDIDATE` (переходные статусы)
* ⭕ `LEADER_RO`
* 🟢 `LEADER_RW`, `FOLLOWER`, `FRONT_FOLLOWER` (`flw_ro = true`)
* ✳️ `LEADER_RW`, `FOLLOWER`, `FRONT_FOLLOWER` (`flw_ro = false`)
* 🔵 `REFEREE`
* 🔴 `NODE_ERROR`
* ⚪ `UNKNOWN`

`pg_state`:
*  🟢 `Recovery`, `Promoted` (штатное состояние для реплики / мастера)
*  🔵 `Recovery pause` (штатное состояние для рефери)
*  🟡 `Prestartup`, `Startup`, `Promoting` (переходные статусы)

`conn_state`:
* 🟢 `ACTIVE`, `IDLE`
* 🟡 `INIT`, `CONNECTING`, `SSLCONNECT`, `SSLACCEPT`

</details>

<details>
<summary>:TB (показать/скрыть)</summary>

Комбинация команд `:T` и `:B` для оперативного мониторинга.

```text
postgres@dprs-ent-2:~$ psql -v pro=0 -v emoji=0 -q -f ~/psqlrc/commands/TB.psql -U biha_replication_user -P title="BiHA topology, cluster state, config" biha_db
                                                   BiHA topology, cluster state, config
┌──────────────────┬──────┬─────────────┬────────┬─────────────┬──────────────┬──────────────────┬───────────────┬────────────────┬───────────────────────────────┐
│     parent_id    │ id ↓ │    state    │  mode  │    ping     │   priority   │ repl_pref_roles  │ can_be_leader │ rewind waltrim │           lag_size            │
│ deny_wal_sources │      │             │        │  time_diff  │ max_replicas │ nquorum minnodes │   can_vote    │ wal_validation │ send+write+flush+replay=total │
├──────────────────┼──────┼─────────────┼────────┼─────────────┼──────────────┼──────────────────┼───────────────┼────────────────┼───────────────────────────────┤
│ 2                │    1 │ ✓ FOLLOWER  │ quorum │ ✓ 1ms ✓ 0   │  -1 s     ∞  │ L     2    2     │ t    t        │ t    t    t    │ 0 + 0 + 0 + 8 B = 8 B         │
│ ¤                │    2 │ ✓ LEADER_RW │ ¤      │             │ 300 s     ∞  │ L     2    2     │ t    t        │ t    t    t    │ ANY 1 (id=2,id=3,id=4,id=1)   │
│ 2                │    3 │ ✓ FOLLOWER  │ quorum │ ✓ 2ms ✓ 0   │  -1 s     ∞  │ L     2    2     │ t    t        │ t    t    t    │ 0 + 0 + 0 + 8 B = 8 B         │
│ 2                │    4 │ ✓ FOLLOWER  │ quorum │ ✓ 2ms ✓ 1ms │  -1 s     ∞  │ L     2    2     │ t    t        │ t    t    t    │ 0 + 0 + 0 + 8 B = 8 B         │
└──────────────────┴──────┴─────────────┴────────┴─────────────┴──────────────┴──────────────────┴───────────────┴────────────────┴───────────────────────────────┘
```

Если репликация разрывается, то в колонке `parent_id` отображается красный индикатор. 

</details>

## Ссылки по теме

* [Удобное цветное приглашение командной строки в `bash`](../bashrc)
* https://wiki.postgresql.org/wiki/Psqlrc
* [Как использовать `pspg`, видео на русском языке](https://pgconf.ru/talk/1589147)
