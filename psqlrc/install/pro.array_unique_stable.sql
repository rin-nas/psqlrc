-- https://github.com/rin-nas/postgresql-patterns-library/blob/master/functions/array/array_unique_stable.sql

/*
Using DISTINCT implicitly sorts the array. 
If the relative order of the array elements needs to be preserved while removing duplicates, 
the function can be designed like the following: (should work from 9.4 onwards)
*/
CREATE FUNCTION pro.array_unique_stable(anyarray)
    returns anyarray
    immutable
    strict -- returns null if any parameter is null
    parallel safe
    security invoker
    language sql
    set search_path = 'pg_catalog, pg_temp' -- prevent SQL injection and privilege escalation attacks
as $$
    SELECT
        array_agg(distinct_value ORDER BY first_index)
    FROM (
        SELECT
            value AS distinct_value,
            min(index) AS first_index
        FROM unnest($1) WITH ORDINALITY AS input(value, index)
        GROUP BY value
    ) AS u;
$$;


CREATE FUNCTION pro.array_unique_stable(
    anyarray, -- input array
    boolean -- flag to drop nulls
)
    returns anyarray
    immutable
    strict -- returns null if any parameter is null
    parallel safe
    security invoker
    language sql
    set search_path = 'pg_catalog, pg_temp' -- prevent SQL injection and privilege escalation attacks
as $$
    SELECT
        array_agg(distinct_value ORDER BY first_index)
    FROM (
        SELECT
            value AS distinct_value,
            min(index) AS first_index
        FROM unnest($1) WITH ORDINALITY AS input(value, index)
        WHERE NOT $2 OR input.value IS NOT NULL
        GROUP BY value
    ) AS u;
$$;

--TEST
--select pro.array_unique_stable(array[3, 1, null, 4, 1, 3], true); -- {3,1,4}