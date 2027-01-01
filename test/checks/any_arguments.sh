#!/bin/bash
set -euo pipefail
export PGUSER=${PGUSER:-postgres}
run=$(mktemp -d /tmp/rowbranch-arguments.XXXXXX)
control_path=$(psql -X -At -d postgres -c 'SHOW extension_control_path')
library_path=$(psql -X -At -d postgres -c 'SHOW dynamic_library_path')
trap 'pg_ctl -D "$run/data" -m immediate stop > /dev/null 2>&1 || true; rm -rf "$run"' EXIT
export PGHOST=$run PGDATABASE=postgres
ulimit -c 0
initdb -D "$run/data" -U "$PGUSER" -E UTF8 --no-locale -A trust --no-sync > /dev/null
cat >> "$run/data/postgresql.conf" <<CONF
extension_control_path = '$control_path'
dynamic_library_path = '$library_path'
shared_preload_libraries = 'pg_rowbranch'
fsync = off
full_page_writes = off
autovacuum = off
log_min_messages = log
log_min_error_statement = panic
listen_addresses = ''
unix_socket_directories = '$run'
CONF
pg_ctl -D "$run/data" -l "$run/log" -w start > /dev/null

psql -X -q -v ON_ERROR_STOP=1 > /dev/null <<'SQL'
create extension pg_rowbranch;
create role granted login;
create schema authorization current_user;
create schema authorization granted;
grant usage on schema rowbranch to granted;
grant execute on all functions in schema rowbranch to granted;
create foreign data wrapper nowhere;
create server nowhere foreign data wrapper nowhere;
grant usage on foreign server nowhere to granted;
create schema calls;
grant usage, create on schema calls to granted;
create table calls.given (role name, type text, is_likely boolean, value text);
grant select, insert on calls.given to granted;

create function calls.beside(tbl regclass, kind text) returns regclass language sql stable as $$
    select oid::regclass from pg_class where relnamespace = 'rowbranch_storage'::regnamespace and relname = kind || '_' || tbl::oid
$$;

create function calls.named(relation regclass) returns text language sql stable as $$
    select format('%I.%I', c.relnamespace::regnamespace, c.relname) from pg_class c where c.oid = relation
$$;

create function calls.keep_as_the_history(relation regclass) returns void language plpgsql security definer as $$
declare
    recorded regclass := format('%I.written', session_user);
begin
    execute format('alter table %s rename to hist_%s', calls.named(relation), recorded::oid);
    execute format('alter table %s set schema rowbranch_storage', calls.named(relation));
end
$$;

create function calls.record_written_in(history regclass, key regclass) returns void language plpgsql as $$
begin
    perform calls.keep_as_the_history(history);
    perform rowbranch.add_system_triggers('written', calls.named(history), calls.named(key), '{}');
end
$$;

create function calls.arguments(types text[], hostile integer, takes_null boolean) returns setof text language sql stable as $$
    with recursive so_far(place, list) as (
        select 0, ''
        union all
        select place + 1, list || case place when 0 then '' else ', ' end || g.value
          from so_far join calls.given g on g.role = current_user and g.type = types[place + 1] and (g.is_likely or place + 1 = hostile) and (takes_null or g.value not like 'null%'))
    select list from so_far where place = cardinality(types)
$$;

create function calls.run(statement text, on_branch text, then_writes boolean) returns boolean language plpgsql as $$
declare
    layer regclass := calls.beside('t', 'layer');
    write text;
begin
    perform set_config('rowbranch.branch', on_branch, false);
    execute statement;
    if then_writes then
        perform set_config('rowbranch.branch', current_user || '_b', false);
        foreach write in array array['select count(*) from t', 'insert into t values (9, ''z'', 9)', 'update t set v = v || 1, n = n + 100', 'update t set id = id + 100',
                                     'delete from t where id = 109', 'update kid set t_id = 3', format('insert into %s (rb_layer, rb_dead, id, span) values (0, false, 71, ''empty''), (0, true, 72, ''empty'')', layer), format('update %s set rb_dead = not rb_dead', layer),
                                     format('delete from %s', layer), 'truncate t'] loop
            begin
                execute write;
            exception when others then null;
            end;
        end loop;
    end if;
    raise exception 'done' using errcode = 'RB999';
exception
    when others then
        if sqlstate = 'RB999' then
            perform set_config('calls.answered', (current_setting('calls.answered')::integer + 1)::text, false);
        elsif sqlstate like 'XX%' and current_setting('calls.internal') = '' then
            perform set_config('calls.internal', format('%s: %s', sqlerrm, statement), false);
        end if;
        perform set_config('calls.made', (current_setting('calls.made')::integer + 1)::text, false);
        return sqlstate = 'RB999';
end
$$;

create function calls.make(called regprocedure) returns void language plpgsql as $$
declare
    callee pg_proc := (select p from pg_proc p where oid = called);
    types text[] := array(select format_type(t, null) from unnest(callee.proargtypes::oid[]) with ordinality as a(t, nth) order by nth);
    unknown text := (select string_agg(t, ', ') from unnest(types) t where not exists (select 1 from calls.given g where g.role = current_user and g.type = t));
    arguments text;
    call text;
begin
    if unknown is not null then
        raise exception 'no arguments are given for %', unknown;
    end if;
    for arguments in select distinct a from generate_series(least(1, cardinality(types)), cardinality(types)) hostile, calls.arguments(types, hostile, not callee.proisstrict) a loop
        call := format('rowbranch.%I(%s)', callee.proname, arguments);
        if callee.prorettype = 'record'::regtype and callee.proargmodes is null then
            perform calls.run(format('select * from %s as q (id integer)', call), b, true) from unnest(array['main', current_user || '_b']) b;
        elsif callee.proretset then
            perform calls.run(format('select * from %s', call), b, false) from unnest(array['main', current_user || '_b']) b;
        elsif calls.run(format('select %s', call), 'main', callee.prorettype = 'void'::regtype) and (callee.prorettype = 'void'::regtype or types = '{}') then
            perform calls.run(format('update t set n = n + 10 returning %s', call), current_user || '_b', false);
        end if;
    end loop;
end
$$;

create function calls.relayed(tbl regclass) returns setof text language sql stable as $$
    select quote_literal(oid || ' 0') from pg_trigger where tgrelid = tbl and tgname <> 't_before' and tgname not like 'rowbranch%'
$$;

create function calls.fire_once(called regprocedure, target text, times text, event text, level text, argument text) returns void language plpgsql as $$
begin
    perform calls.run(format('do $do$ begin create trigger fired %s %s on %s for each %s execute function %s(%s); %s; end $do$', times, event, target, level, called::oid::regproc, argument,
                             format('{"insert": "insert into %1$s (id) values (50)", "update": "update %1$s set id = id + 7, v = null", "delete": "delete from %1$s", "truncate": "truncate %1$s"}'::jsonb->>event, target)), 'main', false);
end
$$;

create function calls.fire(called regprocedure) returns void language plpgsql as $$
declare
    argument text;
    target text;
begin
    for argument in select '' union all select '''1'', ''2''' union all select calls.relayed('beneath') loop
        foreach target in array array['written', quote_ident('layer_' || 'beneath'::regclass::oid), 'shown'] loop
            perform calls.fire_once(called, target, times, event, level, argument)
               from unnest(array['before', 'after', 'instead of']) times, unnest(array['insert', 'update', 'delete', 'truncate']) event, unnest(array['row', 'statement']) level;
        end loop;
    end loop;
    if called::text like '%record_%' then
        perform calls.run(format('do $do$ begin perform calls.record_written_in(%s::regclass, %s::regclass); %s; end $do$', h.oid, k.oid, write), 'main', false)
           from pg_class h join pg_class k on k.relnamespace = h.relnamespace and k.relname like 'key%', unnest(array['insert into written (id) values (50), (51)', 'update written set v = null', 'update written set id = id + 7', 'truncate written']) write
          where h.relnamespace = current_user::regnamespace and h.relname like 'history%';
        return;
    end if;
    perform calls.run(format('select rowbranch.add_layer_trigger(%L, %L, 0::oid)', calls.beside('t', 'layer'),
                             format('create trigger laid %s %s on t for each row execute function %s(%s)', times, event, called::oid::regproc, given)), current_user || '_b', true)
       from (select '''1'', ''2''' union all select '''0 0''' union all select calls.relayed('t')) as arguments(given),
            unnest(array['before', 'after']) times, unnest(array['insert or update', 'delete']) event;
end
$$;

create function calls.happen(called regprocedure) returns void language plpgsql as $$
declare
    event text;
    statement text;
begin
    foreach event in array array['login', 'ddl_command_start', 'ddl_command_end', 'sql_drop', 'table_rewrite'] loop
        foreach statement in array array['create table made ()', 'drop table written', 'alter table written alter column id type bigint', 'alter table t add column w integer'] loop
            perform calls.run(format('do $do$ begin create event trigger happened on %s execute function %s(); %s; end $do$', event, called::oid::regproc, statement), 'main', false);
        end loop;
    end loop;
end
$$;
SQL

for role in "$PGUSER" granted; do
  psql -X -q -v ON_ERROR_STOP=1 -U "$role" > /dev/null <<'SQL'
create type pair as (a integer, b text);
create domain above_zero as integer check (value > 0);
create function pass() returns trigger language plpgsql as 'begin return coalesce(new, old); end';
create table t (id integer primary key, v text, n integer unique deferrable, twice bigint generated always as (n * 2) stored, span int4range not null default 'empty', parent integer references t, check (n < 1000), check (v <> 'q'), exclude using gist (span with &&));
insert into t values (1, 'one', 1), (2, 'two', 2), (3, 'three', 3);
create index t_expression on t ((n + 1)) where v <> '';
create trigger t_row after insert or update or delete on t for each row execute function pass();
create trigger t_before before insert or update or delete on t for each row execute function pass();
create trigger t_added after insert on t referencing new table as added for each statement execute function pass();
create constraint trigger t_later after update on t deferrable for each row execute function pass();
create table kid (id integer primary key, t_id integer references t on update cascade on delete cascade);
insert into kid values (1, 1), (2, 2);
create table apart (id text primary key, v bigint, n text check (n <> '' and id <> ''), twice text generated always as (n || 'x') stored, span text, unique (v), exclude (span with =));
insert into apart values ('a', 1, 'a');
create table narrow (id integer primary key check (id > 0));
create table turned (v text, id integer primary key, n text, check (v is not null));
create table written (id integer primary key, v text, n bigint);
insert into written values (1, 'one', 1), (2, 'two', 2);
create table beneath (id text primary key, v text);
create trigger beneath_before before insert or update on beneath for each row execute function pass();
create trigger beneath_after after insert or update on beneath for each row execute function pass();
do $$ begin execute format('create table layer_%s (id integer, v boolean default false, a integer default 77, b text)', 'beneath'::regclass::oid); execute format('insert into layer_%s values (1, false, 1, ''x'')', 'beneath'::regclass::oid); end $$;
create view shown as select * from written;
create materialized view kept as select * from written;
create sequence counted;
create table parted (id integer primary key, v text) partition by range (id);
create table part partition of parted for values from (0) to (10);
create foreign table elsewhere (id integer) server nowhere;
create table history (bx xid8 not null, bs bigint not null, dx xid8 not null, ds bigint not null, ab boolean not null, id integer, v text, n bigint);
create index key on history (id, ds desc);
create index key_expression on history ((id + 1), ds desc);
create index key_on_a_stamp on history (bs, ds desc);
create table history_parted (like history) partition by list (id);
create index key_parted on history_parted (id, ds desc);
create table broad (a text, b text, c text, d text, e text, f text);
create index key_of_another on broad (f, a);
create table history_of_texts (bx text, bs text, dx text, ds text, ab text, id integer, v text, n bigint);
create index key_of_texts on history_of_texts (id, ds desc);
create view history_shown as select * from history;
create sequence history_counted;
select rowbranch.enable('t'), rowbranch.enable('kid'), rowbranch.create_branch(current_user || '_b');
select set_config('rowbranch.branch', current_user || '_b', false);
update t set v = 'branch' where id = 1;
delete from t where id = 3;
insert into kid values (3, 2);
set rowbranch.branch = main;
insert into calls.given
with mine as (
    select c.oid, c.oid in (calls.beside('t', 'layer'), calls.beside('t', 'hist')) or c.relnamespace = current_user::regnamespace and c.relname in ('t', 't_n_key', 't_span_excl') as is_likely
      from pg_class c
     where c.relnamespace = current_user::regnamespace and c.relname !~ '^(key_|history_|part$|part_|kid|beneath|narrow|turned|broad|apart_|written_)' or c.oid in (select calls.beside('t', kind) from unnest(array['layer', 'hist', 'lhist']) kind)),
indexes as (select i.indexrelid from pg_index i where i.indrelid = calls.beside('t', 'layer')),
relations as (
    select oid, is_likely from mine
    union select indexrelid, false from indexes where indexrelid not in (select oid from mine)
    union select oid, false from pg_class where oid in ('pg_class'::regclass, 'rowbranch.branch_list'::regclass) or oid = (select reltoastrelid from pg_class where oid = 't'::regclass)
    union select 0, false union select 4294967295, false),
layer_of_t as (select calls.beside('t', 'layer') as layer, 'create trigger laid after insert or update on t for each row execute function rowbranch.relay_row(''0 0'')' as laid)
select current_user, type, is_likely, value from (
    select 'regclass', is_likely, format('%s::regclass', oid) from relations
    union all select 'oid', is_likely, format('%s::oid', oid) from relations where not is_likely
    union all select 'oid', c.conrelid = 't'::regclass and c.conname = 't_n_check' or c.conrelid = 'kid'::regclass and c.contype = 'f', format('%s::oid', c.oid) from pg_constraint c
               where c.conrelid in ('t'::regclass, 'kid'::regclass, 'apart'::regclass, 'narrow'::regclass, 'turned'::regclass, calls.beside('t', 'layer')) or c.contypid = 'above_zero'::regtype
    union all select 'oid', g.oid = (select min(oid) from pg_trigger where tgrelid = (select layer from layer_of_t) and tgfoid = 'rowbranch.relay_before'::regproc), format('%s::oid', g.oid) from pg_trigger g where g.tgrelid = 't'::regclass and not g.tgisinternal or g.tgrelid = calls.beside('t', 'layer') and g.tgfoid <> 'rowbranch.relay_row'::regproc
    union all select 'oid', true, v from unnest(array['current_user::regrole::oid']) v
    union all select 'oid', false, v from unnest(array['10::oid', '23::oid', '403::oid', '96::oid', '3500::oid', '783::oid', 'null::oid']) v
    union all select 'text', v like '%\_b', quote_literal(v) from layer_of_t, unnest(array['', 'b', 'main', current_user || '_b', 'select 1', 'update t set v = v returning id', 'select', 'select 1; select 2',
              laid, laid || '; select 1', 'create trigger laid before insert or update on t for each row execute function rowbranch.relay_before(''1 0'')', 'create constraint trigger laid after insert on t for each row execute function pass()',
              'drop column rb_dead', 'drop column rb_layer', 'alter column rb_layer type text', 'drop column v', 'add column w integer', 'rename to moved', 'add column w integer; select 1']) v
    union all select 'text', false, 'null::text'
    union all select type, is_likely, value from (values
        ('integer', true, '2'), ('integer', true, '4'), ('integer', false, '0'), ('integer', false, '-2'), ('integer', false, '1'), ('integer', false, '5'), ('integer', false, '100'), ('integer', false, '2147483647'), ('integer', false, '-2147483648'), ('integer', false, 'null::integer'),
        ('bigint', true, '1::bigint'), ('bigint', false, '0::bigint'), ('bigint', false, '-9223372036854775808'), ('bigint', false, '9223372036854775807'), ('bigint', false, 'null::bigint'),
        ('smallint', true, '1::smallint'), ('smallint', false, '-32768::smallint'), ('smallint', false, 'null::smallint'),
        ('double precision', true, '1::float8'), ('double precision', false, '''NaN''::float8'), ('double precision', false, 'null::float8'),
        ('"any"', true, '1'), ('"any"', false, '''x''::text'), ('"any"', false, 'null::integer'),
        ('boolean', true, 'false'), ('boolean', true, 'true'), ('boolean', false, 'null::boolean'),
        ('name', true, '''btree''::name'), ('name', true, 'null::name'), ('name', false, '''''::name'), ('name', false, '''gist''::name'), ('name', false, '''hash''::name'), ('name', false, '''id''::name'),
        ('cstring', true, '''x''::cstring'), ('cstring', false, '''''::cstring'), ('cstring', false, 'null::cstring'),
        ('bytea', true, '''\x3100''::bytea'), ('bytea', false, '''\x31''::bytea'), ('bytea', false, '''''::bytea'), ('bytea', false, '''\x310032''::bytea'), ('bytea', false, '''\x31003200''::bytea'), ('bytea', false, 'null::bytea'),
        ('internal', true, 'null'),
        ('tid', true, '''(0,1)''::tid'), ('tid', false, '''(0,0)''::tid'), ('tid', false, '''(4294967295,65535)''::tid'), ('tid', false, 'null::tid'),
        ('xid', true, '''3''::xid'), ('xid', true, 'pg_current_xact_id()::xid'), ('xid', false, '''0''::xid'), ('xid', false, '''4294967295''::xid'), ('xid', false, 'null::xid'),
        ('regrole', true, '''granted''::regrole'), ('regrole', false, '0::regrole'), ('regrole', false, '4294967295::regrole'), ('regrole', false, 'null::regrole'),
        ('rowbranch.bound_role', true, '''granted''::rowbranch.bound_role'), ('rowbranch.bound_role', false, '''''::rowbranch.bound_role'), ('rowbranch.bound_role', false, 'repeat(''x'', 100)::rowbranch.bound_role'), ('rowbranch.bound_role', false, 'null::rowbranch.bound_role'),
        ('xid8', true, '''3''::xid8'), ('xid8', false, '''18446744073709551615''::xid8'), ('xid8', false, 'null::xid8'),
        ('pg_snapshot', true, 'pg_current_snapshot()'), ('pg_snapshot', false, '''1:1:''::pg_snapshot'), ('pg_snapshot', false, 'null::pg_snapshot'),
        ('jsonb', true, '''{"id": 1, "v": "one"}''::jsonb'), ('jsonb', false, '''[]''::jsonb'), ('jsonb', false, '''1''::jsonb'), ('jsonb', false, '''{}''::jsonb'), ('jsonb', false, 'null::jsonb'),
        ('jsonb[]', true, 'array[''{"id": 1}''::jsonb]'), ('jsonb[]', true, '''{}''::jsonb[]'), ('jsonb[]', false, 'array[''1''::jsonb, null]'), ('jsonb[]', false, 'null::jsonb[]'),
        ('text[]', true, '''{}''::text[]'), ('text[]', true, '''{v}''::text[]'), ('text[]', false, '''{NULL}''::text[]'), ('text[]', false, '''{{a,b},{c,d}}''::text[]'), ('text[]', false, 'null::text[]'),
        ('smallint[]', true, '''{1}''::smallint[]'), ('smallint[]', false, '''{NULL}''::smallint[]'), ('smallint[]', false, '''{}''::smallint[]'),
        ('integer[]', true, '''{1}''::integer[]'), ('integer[]', false, '''{}''::integer[]'), ('integer[]', false, '''{NULL}''::integer[]'), ('integer[]', false, 'null::integer[]'),
        ('oid[]', true, '''{96}''::oid[]'), ('oid[]', true, '''{96,98}''::oid[]'), ('oid[]', false, '''{}''::oid[]'), ('oid[]', false, '''{NULL,96}''::oid[]'), ('oid[]', false, '''{{96,96},{96,96}}''::oid[]'), ('oid[]', false, 'null::oid[]'),
        ('oidvector', true, '''1978''::oidvector'), ('oidvector', true, '''1978 3126''::oidvector'), ('oidvector', false, '''''::oidvector'), ('oidvector', false, 'null::oidvector'),
        ('tid[]', true, '''{"(0,1)"}''::tid[]'), ('tid[]', false, '''{}''::tid[]'), ('tid[]', false, '''{"(0,0)"}''::tid[]'), ('tid[]', false, '''{NULL}''::tid[]'), ('tid[]', false, '''{"(4294967295,65535)"}''::tid[]'), ('tid[]', false, '''{"(9999,1)"}''::tid[]'), ('tid[]', false, '''{"(4294967295,1)"}''::tid[]'),
        ('regclass[]', true, 'array[''t'']::regclass[]'), ('regclass[]', false, '''{}''::regclass[]'), ('regclass[]', false, 'array[null, ''t'']::regclass[]'), ('regclass[]', false, 'array[0]::regclass[]'), ('regclass[]', false, 'array[''shown'']::regclass[]'),
        ('record', true, '(select t from t order by id limit 1)'), ('record', true, 'row()'), ('record', true, 'row(1, ''one''::text)'), ('record', false, 'row(''one''::text, 1)'), ('record', false, 'row(1)'), ('record', false, 'row(null::text, null::integer)'),
        ('record', false, '(select a from apart a)'), ('record', false, 'row(1, ''one'')::pair'), ('record', false, 'null::record'),
        ('rowbranch.row_image', true, 'rowbranch.image_of((select t from t order by id limit 1))'), ('rowbranch.row_image', true, 'rowbranch.image_of(row())'), ('rowbranch.row_image', true, 'rowbranch.image_of(row(1, ''one''::text))'),
        ('rowbranch.row_image', false, 'rowbranch.image_of((select a from apart a))'), ('rowbranch.row_image', false, 'null::rowbranch.row_image'),
        ('anyelement', true, '1'), ('anyelement', true, '''a''::text'), ('anyelement', true, 'row(1, ''one'')::pair'), ('anyelement', false, 'null::integer'), ('anyelement', false, 'array[1, null]'), ('anyelement', false, '1.50'), ('anyelement', false, '''{}''::jsonb'),
        ('"any"', true, '1'), ('"any"', true, '''a''::text'), ('"any"', false, 'null::integer'), ('"any"', false, 'variadic array[1, null]'),
        ('pg_node_tree', true, format('(select adbin from pg_attrdef where adrelid = %s::regclass)', 't'::regclass::oid)), ('pg_node_tree', false, format('(select conbin from pg_constraint where contypid = %s::regtype and conbin is not null)', 'above_zero'::regtype::oid)),
        ('pg_node_tree', false, format('(select ev_action from pg_rewrite where ev_class = %s::regclass)', 'shown'::regclass::oid)), ('pg_node_tree', false, 'null::pg_node_tree')) as v(type, is_likely, value)
    union all select 'regclass[]', true, format('array[%s]::regclass[]', layer::oid) from layer_of_t
) as v(type, is_likely, value);
SQL
done

died=
internal=
made=0
answered=0
functions=0
call() {
  local role=$1 maker=$2 called=$3 counted calls_answered said_inside
  if counted=$(psql -X -q -At -v ON_ERROR_STOP=1 -U "$role" -c "set calls.made = 0; set calls.answered = 0; set calls.internal = ''; set lock_timeout = '1s'; set client_min_messages = error" \
      -c "do \$do\$ begin perform calls.$maker('$called'); end \$do\$" -c "select current_setting('calls.made'), current_setting('calls.answered'), current_setting('calls.internal')" 2> "$run/said"); then
    IFS='|' read -r counted calls_answered said_inside <<< "$counted"
    made=$((made + counted))
    answered=$((answered + calls_answered))
    [ -z "$said_inside" ] || internal+="$role:$maker:${called%%(*}(${said_inside:0:300}) "
    [ -z "${SHOW_CALLS:-}" ] || echo "$SECONDS $role $maker $called $counted|$calls_answered" >&2
    return
  fi
  died+="$role:$maker:${called%%(*}($(grep -m 1 -E "ERROR|terminated|closed" "$run/said" | cut -c1-150)) "
  until psql -X -q -c 'select 1' > /dev/null 2>&1; do sleep 0.1; done
}

while IFS='|' read -r called returned; do
  functions=$((functions + 1))
  for role in "$PGUSER" granted; do
    call "$role" make "$called" < /dev/null
    if [ "$returned" = trigger ]; then call "$role" fire "$called" < /dev/null; fi
  done
  if [ "$returned" = event_trigger ]; then call "$PGUSER" happen "$called" < /dev/null; fi
done < <(psql -X -q -At -v only="${ONLY_CALLED:-.}" <<'SQL'
select p.oid::regprocedure, p.prorettype::regtype from pg_proc p join pg_language l on l.oid = p.prolang where p.pronamespace = 'rowbranch'::regnamespace and l.lanname = 'c' and p.proname ~ :'only' order by 1::text
SQL
)
answers=$(psql -X -q -At -v ON_ERROR_STOP=1 2>&1 <<'SQL' || true
set client_min_messages = error;
create table twin (id integer primary key, v text, n integer, twice bigint generated always as (n * 2) stored);
create table triplet (like twin including all);
create table plain (like twin);
select from rowbranch.enable('twin');
select from rowbranch.enable('triplet');
set event_triggers = off;
create index t_text on t (v);
create index t_text_expression on t ((v || 'x'));
create index t_text_predicate on t (id) where v > 'a';
create table filled as select i as a, repeat('j', 40) as b from generate_series(1, 200000) i;
drop table filled;
create function calls.answer(statement text) returns text language plpgsql as $$
begin
    execute statement;
    raise exception 'done' using errcode = 'RB999';
exception
    when others then return replace(sqlstate, 'RB999', 'answered');
end
$$;
create table calls.refused (state text, statement text);
insert into calls.refused values
    ('42809', $$select rowbranch.alter_as_the_owner('t', 'add column w integer')$$),
    ('42601', $$select rowbranch.alter_as_the_owner(:layer, 'add column w integer; select 1')$$),
    ('42601', $$select rowbranch.alter_as_the_owner(:layer, 'rename to moved')$$),
    ('answered', $$select rowbranch.alter_as_the_owner(:layer, 'add column w integer')$$),
    ('42809', $$select rowbranch.bind_to_table('shown', 't')$$),
    ('42P01', $$select rowbranch.bind_to_table(:layer, 0)$$),
    ('42809', $$select rowbranch.bind_to_table(:layer, 'twin')$$),
    ('answered', $$select rowbranch.bind_to_table(:layer, 't')$$),
    ('42809', $$select rowbranch.bind_to_table(format('rowbranch.branch_%s', b.layer)::regclass, 't') from rowbranch.branch_list b where b.name = current_user || '_b'$$),
    ('answered', $$select rowbranch.bind_to_table(format('rowbranch.branch_%s', b.layer)::regclass, 'rowbranch.branch_list') from rowbranch.branch_list b where b.name = current_user || '_b'$$),
    ('42809', $$select rowbranch.bind_to_table('rowbranch.enabled', 'rowbranch.branch_list')$$),
    ('42809', $$create view shown_1 as select 1 as id; select rowbranch.bind_to_table('shown_1', 'rowbranch.branch_list')$$),
    ('42809', $$select rowbranch.unbind_from_table('t')$$),
    ('42809', $$select rowbranch.unbind_from_table('rowbranch.enabled')$$),
    ('42809', $$select rowbranch.drop_beside(:layer, :history, 'apart')$$),
    ('42P01', $$select rowbranch.add_system_triggers(0, 'h', 'k', '{}')$$),
    ('22004', $$select rowbranch.add_system_triggers('t', 'h', 'k', '{null}')$$),
    ('42809', $$select rowbranch.add_system_triggers('t', 'h', 'k', '{apart}')$$),
    ('42809', $$select rowbranch.add_system_triggers('t', 'h', 'k', array[:layer, calls.beside('twin', 'layer')])$$),
    ('42P01', $$select rowbranch.copy_check(c.oid, 0) from pg_constraint c where conname = 't_n_check'$$),
    ('42809', $$select rowbranch.copy_check(c.oid, 'apart') from pg_constraint c where conname = 't_n_check'$$),
    ('42809', $$select rowbranch.copy_check(c.oid, :layer) from pg_constraint c where contypid = 'above_zero'::regtype$$),
    ('42809', $$select rowbranch.copy_check(c.oid, calls.beside('twin', 'layer')) from pg_constraint c where conname = 't_n_check' and conrelid = 't'::regclass$$),
    ('42804', $$select rowbranch.alter_as_the_owner(:layer, 'alter column v type varchar'); select rowbranch.copy_check(c.oid, :layer) from pg_constraint c where conname = 't_v_check' and conrelid = 't'::regclass$$),
    ('42809', $$select rowbranch.alter_as_the_owner(:layer, 'drop column rb_dead cascade, add column rb_dead boolean'); select rowbranch.copy_check(c.oid, :layer) from pg_constraint c where conname = 't_n_check'$$),
    ('22004', $$select rowbranch.copy_index(null, :layer, 'x', false, null)$$),
    ('42809', $$select rowbranch.copy_index('t_expression', 'apart', 'x', false, null)$$),
    ('42809', $$select rowbranch.copy_index('t_expression', :history, 'x', true, null)$$),
    ('42809', $$select rowbranch.copy_index('t_span_excl', :history, 'x', false, 'gist')$$),
    ('42809', $$select rowbranch.copy_index('t_expression', :layer, 'x', false, 'btree')$$),
    ('42809', $$select rowbranch.copy_index('t_n_key', :layer, 'x', true, null)$$),
    ('42809', $$select rowbranch.copy_index('t_text', calls.beside('twin', 'layer'), 'x', false, null)$$),
    ('42804', $$select rowbranch.alter_as_the_owner(:layer, 'alter column v type varchar'); select rowbranch.copy_index('t_text', :layer, 'x', false, null)$$),
    ('42804', $$truncate rowbranch_storage.:layer_name; select rowbranch.alter_as_the_owner(:layer, 'alter column v type varchar'); select rowbranch.copy_index('t_text_expression', :layer, 'x', false, null)$$),
    ('42804', $$select rowbranch.alter_as_the_owner(:layer, 'alter column v type varchar'); select rowbranch.copy_index('t_text_predicate', :layer, 'x', false, null)$$),
    ('42804', $$alter event trigger rowbranch_keep_in_step disable; alter table t add column w integer check (w > 0); select rowbranch.copy_check(c.oid, :layer) from pg_constraint c where conname = 't_w_check'$$),
    ('42804', $$alter event trigger rowbranch_keep_in_step disable; alter table t add column w integer, add column x integer, add column y integer; create index t_id on t (id); select rowbranch.copy_index('t_id', :layer, 'x', false, null)$$),
    ('42809', $$lock table t, twin in access exclusive mode; select rowbranch.drop_copy('t', i.indexrelid) from pg_index i where i.indrelid = calls.beside('twin', 'layer')$$),
    ('42P01', $$select rowbranch.copy_missing_value(0, 3, :history, 8)$$),
    ('42809', $$select rowbranch.copy_missing_value('t', 3, calls.beside('twin', 'hist'), 8)$$),
    ('answered', $$select rowbranch.copy_missing_value('t', 3, :history, 8)$$),
    ('42704', $$select rowbranch.copy_check(0, :layer)$$),
    ('42809', $$select rowbranch.copy_check(c.oid, :layer) from pg_constraint c where conname = 't_pkey' and conrelid = 't'::regclass$$),
    ('42809', $$select rowbranch.check_is_copied(c.oid, c.oid) from pg_constraint c where conname = 't_pkey' and conrelid = 't'::regclass$$),
    ('42P01', $$select rowbranch.has_column_made_from_tableoid(0)$$),
    ('42P01', $$select rowbranch.kept_key(0, 1, 2)$$),
    ('42P01', $$select rowbranch.values_are_asked_about_later(0)$$),
    ('answered', $$select rowbranch.is_to_be_asked_about(4294967295)$$),
    ('42P01', $$select rowbranch.was_a_child_of_the_row(0, '(0,1)', '3')$$),
    ('42P01', $$select rowbranch.copy_rows(0, '{}', 2, 10, '')$$),
    ('42P01', $$select rowbranch.delete_rows_of(0, 1)$$),
    ('42704', $$select rowbranch.is_cast_on_assignment(0, 23)$$),
    ('42704', $$select rowbranch.is_cast_on_assignment(23, 0)$$),
    ('answered', $$select rowbranch.wait_for_a_validation(4294967295)$$),
    ('42704', $$select rowbranch.is_compared_by_names(0)$$),
    ('42704', $$select rowbranch.is_given_to_names_by(0, 96)$$),
    ('42883', $$select rowbranch.is_given_to_names_by(23, 0)$$),
    ('22004', $$select * from rowbranch.rows_as(null, 'select 1', '', true) as q (id integer)$$),
    ('42601', $$select * from rowbranch.rows_as(10, 'create temporary table made ()', '', false) as q (id integer)$$),
    ('42601', $$select rowbranch.keep_rows(10, '', '', false, false)$$),
    ('22023', $$select rowbranch.method_that_excludes('{null,96}', '1978 1978', 783)$$),
    ('22023', $$select rowbranch.method_that_excludes('{96,96}', '1978', 783)$$),
    ('42809', $$select rowbranch.delete_rows_of('t', 1)$$),
    ('42809', $$select rowbranch.delete_rows_of(:layer, 1, true)$$),
    ('42809', $$select rowbranch.has_rows_of('t', 0)$$),
    ('42809', $$select rowbranch.has_rows_of(:history, 1)$$),
    ('42809', $$select rowbranch.has_rows_died_after(:layer, 0, 1, '3', pg_current_snapshot())$$),
    ('42809', $$select rowbranch.alter_as_the_owner(:kid, 'alter column rb_layer type bigint'); select rowbranch.has_rows_of(:kid, 1)$$),
    ('42809', $$select rowbranch.add_layer_trigger('t', 'create trigger x after insert on t for each row execute function pass()', 0)$$),
    ('42601', $$select rowbranch.add_layer_trigger(:layer, 'create trigger x after insert on t for each row execute function pass(); select 1', 0)$$),
    ('22023', $$select rowbranch.add_layer_trigger(:layer, 'create trigger x after insert on t for each row execute function pass()', c.oid) from pg_constraint c where conname = 't_n_check'$$),
    ('22023', $$select rowbranch.add_layer_trigger(:layer, 'create constraint trigger x after insert on t for each row execute function pass()', 0)$$),
    ('42704', $$select rowbranch.add_layer_trigger(:layer, 'create constraint trigger x after insert on t for each row execute function pass()', 1)$$),
    ('42809', $$select rowbranch.drop_layer_trigger('t', g.oid) from pg_trigger g where tgname = 't_row'$$),
    ('42704', $$select rowbranch.drop_layer_trigger(:layer, g.oid) from pg_trigger g where tgname = 't_row'$$),
    ('42809', $$select rowbranch.change_layer_trigger('t', g.oid, 'x', false, '') from pg_trigger g where tgname = 't_row'$$),
    ('42704', $$select rowbranch.change_layer_trigger(:layer, g.oid, 'x', false, '') from pg_trigger g where tgname = 't_row'$$),
    ('22023', $$select rowbranch.change_layer_trigger(:layer, g.oid, 'x', false, '') from pg_trigger g where tgrelid = :layer and tgnargs = 1$$),
    ('22023', $$select rowbranch.change_layer_trigger(:layer, g.oid, 'x', false, '\x31003200') from pg_trigger g where tgrelid = :layer and tgnargs = 1$$),
    ('22023', $$select rowbranch.change_layer_trigger(:layer, g.oid, 'x', false, '\x310032') from pg_trigger g where tgrelid = :layer and tgnargs = 1$$),
    ('42804', $$select rowbranch.copy_generation_expression('t', 4, :layer, -4)$$),
    ('42804', $$select rowbranch.copy_generation_expression('t', 4, :layer, 2147483647)$$),
    ('42P01', $$select rowbranch.copy_generation_expression(0, 4, :layer, 2)$$),
    ('42809', $$select rowbranch.copy_generation_expression('t', 4, calls.beside('twin', 'layer'), 2)$$),
    ('42804', $$select rowbranch.alter_as_the_owner(:layer, 'alter column twice set expression as (id::bigint)'); select rowbranch.alter_as_the_owner(:layer, 'alter column n type bigint'); select rowbranch.copy_generation_expression('t', 4, :layer, 2)$$),
    ('42804', $$select rowbranch.alter_as_the_owner(:layer, 'alter column twice type numeric'); select rowbranch.copy_generation_expression('t', 4, :layer, 2)$$),
    ('42809', $$select rowbranch.copy_rows('t', '{}', 2, 10, '')$$),
    ('42704', $$select rowbranch.copy_rows(:layer, '{}', 2, 4294967295, '')$$),
    ('P0002', $$select rowbranch.copy_rows(:layer, '{"(0,0)"}', 2, 10, '')$$),
    ('P0002', $$insert into rowbranch_storage.:layer_name (rb_layer, rb_dead, id, span) select 1, false, i, 'empty' from generate_series(100, 700) i;
        select rowbranch.copy_rows(:layer, array(select l.ctid from rowbranch_storage.:layer_name l where l.id >= 100) || format('(%s,1)', pg_relation_size(:layer) / 8192)::tid, 1000, 10, '')$$),
    ('P0002', $$select rowbranch.copy_rows(:layer, array[format('(%s,1)', pg_relation_size(:layer) / 8192)::tid], 2, 10, '')$$),
    ('P0002', $$select rowbranch.copy_rows(:layer, '{"(4294967295,1)"}', 2, 10, '')$$),
    ('answered', $$select rowbranch.copy_rows(:layer, array(select l.ctid from rowbranch_storage.:layer_name l), 1000, 10, '')$$),
    ('P0002', $$do $do$ declare place tid; begin insert into rowbranch_storage.:layer_name (rb_layer, rb_dead, id, span) values (1, false, 70, 'empty') returning ctid into place; delete from rowbranch_storage.:layer_name where ctid = place; perform rowbranch.copy_rows(:layer, array[place], 1000, 10, ''); end $do$; $$),
    ('P0002', $$do $do$ declare place tid; begin begin insert into rowbranch_storage.:layer_name (rb_layer, rb_dead, id, span) values (1, false, 70, 'empty') returning ctid into place; raise division_by_zero; exception when division_by_zero then null; end; perform rowbranch.copy_rows(:layer, array[place], 1000, 10, ''); end $do$; $$),
    ('0A000', $$select from rowbranch.rows_holding(null::t, 't_expression'::regclass, '{}', '{}', 1)$$),
    ('0A000', $$select rowbranch.has_a_key(row(1))$$),
    ('42804', $$select rowbranch.is_row_of_image(rowbranch.image_of(row(1, 'one'::text)), row(1, 'one'::text), '{}')$$),
    ('39P03', $$create event trigger x on ddl_command_start execute function rowbranch.keep_in_step(); set local event_triggers = on; create table made ()$$),
    ('39P03', $$create event trigger x on ddl_command_end execute function rowbranch.note_a_partition_taken_off(); set local event_triggers = on; create table made ()$$),
    ('39P01', $$create trigger x after insert on written for each row execute function rowbranch.leave_applied_row_out(); insert into written values (5)$$),
    ('39P01', $$create trigger x before insert on written execute function rowbranch.leave_applied_row_out(); insert into written values (5)$$),
    ('42809', $$create trigger x before insert on written for each row execute function rowbranch.leave_applied_row_out(); insert into written values (5)$$),
    ('42809', $$create trigger x before insert on t for each row execute function rowbranch.leave_applied_row_out(); insert into t values (50)$$),
    ('answered', $$create trigger x before insert on rowbranch_storage.:layer_name for each row execute function rowbranch.leave_applied_row_out(); insert into rowbranch_storage.:layer_name (rb_layer, rb_dead, id, span) values (1, false, 70, 'empty')$$),
    ('answered', $$create trigger x before insert on rowbranch.branch_list for each row execute function rowbranch.leave_applied_row_out(); select rowbranch.create_branch('made')$$),
    ('39P01', $$create trigger x before insert on written for each row execute function rowbranch.relay_row('0 0'); insert into written values (5)$$),
    ('39P01', $$create trigger x after insert on written for each row execute function rowbranch.relay_row('0 0'); insert into written values (5)$$),
    ('39P01', $$select rowbranch.add_layer_trigger(:layer, 'create trigger x after insert on t for each row execute function rowbranch.relay_row()', 0); insert into rowbranch_storage.:layer_name (rb_layer, rb_dead, id, span) values (1, false, 70, 'empty')$$),
    ('39P01', $$select rowbranch.add_layer_trigger(:layer, 'create trigger x after delete on t for each row execute function rowbranch.relay_row(''0 0'')', 0); delete from rowbranch_storage.:layer_name$$),
    ('42809', $$select rowbranch.add_system_triggers('written', calls.named('history'), calls.named('key'), '{}'); insert into written values (5)$$),
    ('answered', $$select calls.record_written_in('history', 'key'); insert into written values (5)$$),
    ('42809', $$select calls.record_written_in('history_of_texts', 'key_of_texts'); insert into written values (5)$$),
    ('42809', $$select calls.record_written_in('history_parted', 'key_parted'); insert into written values (5)$$),
    ('42809', $$select calls.record_written_in('history', 'key_of_another'); insert into written values (5)$$),
    ('0A000', $$select calls.record_written_in('history', 'key_expression'); insert into written values (5)$$),
    ('42809', $$select rowbranch.add_system_triggers('plain', calls.named(calls.beside('twin', 'hist')), calls.named(calls.beside('twin', 'hist')) || '_key', '{}'); insert into plain values (5)$$),
    ('42809', $$select rowbranch.add_system_triggers('plain', calls.named(calls.beside('twin', 'hist')), calls.named(calls.beside('twin', 'hist')) || '_key', '{}'); truncate plain$$),
    ('42809', $$alter table plain set schema rowbranch_storage; select rowbranch.add_system_triggers('rowbranch_storage.plain', calls.named(calls.beside('twin', 'hist')), calls.named(calls.beside('twin', 'hist')) || '_key', '{}'); insert into rowbranch_storage.plain values (5)$$),
    ('42809', $$do $do$ begin execute format('create trigger x after insert on %s for each row execute function rowbranch.record_history(%L, %L)', calls.beside('twin', 'layer'), calls.named(calls.beside('triplet', 'lhist')), calls.named(calls.beside('triplet', 'lhist')) || '_key'); execute format('insert into %s values (0, false, 5)', calls.beside('twin', 'layer')); end $do$; $$);
select format('%s, not %s: %s', a.state, r.state, r.statement)
  from calls.refused r, calls.beside('t', 'layer') as layer, calls.beside('t', 'hist') as history, pg_class c,
       calls.answer(replace(replace(replace(replace(r.statement, ':layer_name', c.relname), ':layer', format('%s::regclass', layer::oid)), ':history', format('%s::regclass', history::oid)), ':kid', format('%s::regclass', calls.beside('kid', 'layer')::oid))) as a(state)
 where c.oid = layer and a.state <> r.state;
select 'asked ' || count(*) from calls.refused;
SQL
)
signals=$(grep -c 'terminated by signal' "$run/log") || true
echo "any_arguments: every C function of the schema with arguments of the types it declares, by the owner and by a role that may call them all: functions=$functions calls_were_made=$((made > 0)) backends_terminated_by_a_signal=$signals died='$died' answered_with_an_internal_error='$internal'"
echo "any_arguments: calls that one clause refuses, by the SQLSTATE of the answer: $(tail -n 1 <<< "$answers") $(grep -v '^asked ' <<< "$answers" | paste -sd ' ' || true)"
if [ "$signals" = 0 ] && [ -z "$died" ] && [ -z "$internal" ] && [[ $answers =~ ^asked\ [0-9]+$ ]] && [ "$functions" -gt 0 ] && [ "$answered" -gt 0 ]; then echo "any_arguments: PASS"; else grep -E 'TRAP|terminated by signal' "$run/log" | cut -c1-200 | sort | uniq -c | head -20 || true; echo "any_arguments: FAIL"; exit 1; fi
[ -z "${SHOW_CALLS:-}" ] || echo "any_arguments: calls=$made answered=$answered"
