--

CREATE EXTENSION IF NOT EXISTS dblink SCHEMA pro;

-- drop function if exists pro.dblink_safe(conn_str text, query text, timeout text, is_disconnect boolean);

create function pro.dblink_safe(
    conn_str      text,                -- строка подключения к удалённому серверу
    query         text,                -- SQL запрос для выполнения на удалённом сервере через dblink()
    timeout       text default '0',    -- ограничение длительности выполнения локального запроса dblink(); если 0, то отключено
    is_disconnect boolean default true -- закрыть соединение или оставить для возможности повторного переиспользования с тем же conn_str
                                       -- повторное переиспользование экономит время на подключение к СУБД и ускоряет выполнение удалённых запросов
)
    returns setof jsonb
    volatile             -- is inherited from dblink()
    returns null on null input
    parallel restricted  -- is inherited from dblink()
    security invoker     -- is inherited from dblink()
    language plpgsql
    set search_path = 'pg_catalog, pg_temp' -- prevent SQL injection and privilege escalation attacks
as $func$
declare
    conn_name            text := 'conn_' || case when dblink_safe.is_disconnect
                                                 then extract('epoch' from clock_timestamp())::text
                                                 else md5(conn_str)
                                            end;
    param_timeout        text;
    exception_sqlstate   text;
    exception_message    text;
    exception_detail     text;
    exception_hint       text;
    exception_constraint text;
    exception_schema     text;
    exception_table      text;
    exception_column     text;
    exception_datatype   text;
    exception_context    text;
begin
    if dblink_safe.timeout != '0' then
        param_timeout := case when current_setting('server_version_num')::int >= 170000
                              then 'transaction_timeout' -- общее ограничение длительности транзакции (явной или неявной), независимо от того, выполняется запрос или пауза
                              else 'statement_timeout'   -- ограничение длительности выполнения одного запроса
                         end;
        perform set_config(param_timeout, dblink_safe.timeout, true/*is_local*/);
    end if;

    -- повторное переиспользование уже существующего подключения
    if dblink_safe.is_disconnect or array_position(pro.dblink_get_connections(), conn_name) is null then
        /*
        Из dblink_connect() доступ к файлу "~/.pgpass" возможен только под суперпользователем!
        https://postgrespro.ru/docs/postgresql/current/contrib-dblink-connect :
            Использовать dblink_connect() для создания подключений, не требующих аутентификации по паролю,
            сквозной аутентификации SCRAM или аутентификации GSSAPI, разрешено только суперпользователям.
            Если такая возможность нужна обычным пользователям, следует воспользоваться функцией dblink_connect_u().
        */
        perform pro.dblink_connect(conn_name, dblink_safe.conn_str);
        --raise warning E'%\n%', conn_str, query;
    --else raise warning E'CONNECTED %\n%', conn_str, query;
    end if;

    return query -- не выполняет возврат из функции, а просто добавляет строки в результирующее множество
    select * from pro.dblink( -- в случае недоступности сетевого соединения dblink() возвратит ошибку
        conn_name,
        format('select to_jsonb(_t) from (%s) as _t', dblink_safe.query),
        true --fail_on_error
    ) as t(data jsonb);

    if dblink_safe.is_disconnect then
        perform pro.dblink_disconnect(conn_name);
    end if;
exception
    -- перехватываем любые исключения уровня SQL и dblink (неверный пароль, неизвестный хост, отказ в соединении, ошибки синтаксиса или прав)
    -- https://www.postgrespro.ru/docs/postgresql/current/errcodes-appendix
    when others then
        -- https://www.postgrespro.ru/docs/postgresql/current/plpgsql-control-structures
        GET STACKED DIAGNOSTICS
            exception_sqlstate   := RETURNED_SQLSTATE,
            exception_message    := MESSAGE_TEXT,
            exception_detail     := PG_EXCEPTION_DETAIL,
            exception_hint       := PG_EXCEPTION_HINT,
            exception_constraint := CONSTRAINT_NAME,
            exception_schema     := SCHEMA_NAME,
            exception_table      := TABLE_NAME,
            exception_column     := COLUMN_NAME,
            exception_datatype   := PG_DATATYPE_NAME,
            exception_context    := PG_EXCEPTION_CONTEXT;

        -- превращаем raise error (выполнение запроса прерывается с ошибкой) в raise warning (выполнение запроса продолжается, ошибка запишется в журнал)
        -- https://www.postgrespro.ru/docs/postgresql/current/plpgsql-errors-and-messages
        -- raise;         -- raise the original exception (так работает, но нам нужен warning)
        -- raise warning; -- raise the original exception as warning instead error (так НЕ работает)
        raise warning using
            message = exception_message,
            detail  = concat_ws(E'\n',
                            nullif(exception_detail, ''),
                            -- протоколируем строку подключения целиком, потому что пароль должен храниться в файле .pgpass
                            'conn_str: ' || conn_str,
                            'CONTEXT: ' || nullif(exception_context, '')
                      ),
            hint    = exception_hint,
            errcode = exception_sqlstate,
            constraint  = exception_constraint,
            schema      = exception_schema,
            table       = exception_table,
            column      = exception_column,
            datatype    = exception_datatype;
end;
$func$;

comment on function pro.dblink_safe(
    conn_str      text,
    query         text,
    timeout       text,
    is_disconnect boolean
) is 'Like dbink(), but returns empty set and warning instead error';

/*
-- тестирование возвращаемого результата
select r.*
from pro.dblink_safe('', $$
    select 1 as id, '9 days 8 hours 1ms'::interval as i, now() as t, true as b, '127.0.0.1' as ip
$$, '1s') as j(data),
jsonb_to_record(j.data) as r(id integer, i interval, t timestamptz, b bool, ip inet);

-- тестирование ограничения длительности выполнения локального запроса
select pro.dblink_safe('', 'select pg_sleep(5)', '2s');

-- тестирование ограничения длительности выполнения удалённого запроса
select pro.dblink_safe('options=--transaction_timeout=2s', 'select pg_sleep(5)');
select pro.dblink_safe('options=--statement_timeout=2s', 'select pg_sleep(5)');
*/