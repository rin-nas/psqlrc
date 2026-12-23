--

CREATE EXTENSION IF NOT EXISTS dblink SCHEMA pro;

-- drop function if exists pro.dblink_safe(connection_str text, query_str text);

create function pro.dblink_safe(
    connection_str text, -- строка подключения к удалённому серверу
    query_str text       -- SQL запрос для выполнения на удалённом сервере
)
    returns setof jsonb
    volatile -- !!!
    returns null on null input
    parallel safe
    SECURITY DEFINER -- due dblink() restriction reason: avoid pass password in connection string, read it from file "~/.pgpass"
    language plpgsql
    set search_path = 'pg_catalog, pg_temp' -- prevent SQL injection and privilege escalation attacks
as $func$
declare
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
    return query
    select * from pro.dblink( -- в случае недоступности сетевого соединения dblink() возвратит ошибку
        connection_str,
        format('select to_jsonb(_t) from (%s) as _t', query_str),
        true --fail_on_error
    ) as t(data jsonb);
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
                            'connection_str: ' || connection_str,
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

comment on function pro.dblink_safe(connection_str text, query_str text) is 'Like dbink(), but returns empty set and warning instead error';

/*
-- тестирование

select r.*
from pro.dblink_safe('', $$
    select 1 as id, '9 days 8 hours 1ms'::interval as i, now() as t, true as b, '127.0.0.1' as ip
$$) as j(data),
jsonb_to_record(j.data) as r(id integer, i interval, t timestamptz, b bool, ip inet);
*/