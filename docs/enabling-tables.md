# Enabling tables

What a table needs before it can have branches, what `enable` waits for, how to go back to a plain table, and what a server can hold.

- [Who can enable a table](#who-can-enable-a-table)
- [Which tables are enabled](#which-tables-are-enabled)
- [Tables that enable refuses](#tables-that-enable-refuses)
- [Changes that an enabled table refuses](#changes-that-an-enabled-table-refuses)
- [Reserved names](#reserved-names)
- [How long a key and a row can be](#how-long-a-key-and-a-row-can-be)
- [Key types with functions in SQL or PL/pgSQL](#key-types-with-functions-in-sql-or-plpgsql)
- [What enable waits for](#what-enable-waits-for)
- [Going back to a plain table](#going-back-to-a-plain-table)
- [How many databases of a server](#how-many-databases-of-a-server)

## Who can enable a table

`enable` and `disable` are for a superuser or the table's owner. [Privileges](roles.md#privileges) lists what a role that is no superuser has to be granted.

## Which tables are enabled

The column `relid` of the view `rowbranch.enabled` lists them:

```sql
SELECT relid FROM rowbranch.enabled ORDER BY relid::text;
```

The other columns name what the extension keeps beside a table and can change with a release.

A superuser can read the view. Another role needs `USAGE` on schema `rowbranch` and `GRANT SELECT (relid) ON rowbranch.enabled`, and then sees every enabled table, also those it has no right on.

## Tables that enable refuses

`enable` takes a permanent, logged table with a primary key that is not `DEFERRABLE`. It refuses:

- a partition, a partitioned table and a table with inheritance children
- a key of more than 31 columns
- a table of more than 1,593 columns
- a table that has a column whose name starts with `rb_`
- a table with a generated column that reads `tableoid`
- a table whose key `WITHOUT OVERLAPS`, primary or unique and not `DEFERRABLE`, has 32 columns or an operator class that comes neither with PostgreSQL nor with an extension (`RB400`)
- a table with such a key, an exclusion constraint or a `DEFERRABLE` unique constraint on a column of an enum, where the enum has an implicit cast of yours to another type, such as `integer`

`enable` does not look at the functions that the table's constraints, unique indexes and generated columns call. Where one has no `search_path` of its own, a write on a branch can raise `0A000`, such as an `INSERT` by a role that does not own the table it references. See [Writes with the rights of another role](roles.md#writes-with-the-rights-of-another-role).

## Changes that an enabled table refuses

- It cannot become a partition or an inheritance parent (`42809`)
- Its primary key is dropped only by a statement that adds another (`RB400`)
- It cannot be made `UNLOGGED` (`0A000`)
- `ADD COLUMN` and `RENAME COLUMN` refuse a name that starts with `rb_`
- It cannot be given a generated column that reads `tableoid`
- It cannot be given a key `WITHOUT OVERLAPS` of the kind that `enable` refuses (`0A000`)
- It cannot be given a constraint of the kinds named above on a column of an enum that has an implicit cast of yours to another type (`42725`)
- An `INSERT` on a branch into a table with a foreign key on a column of such an enum, and an `UPDATE` there of that column, raise `42725`, as on every table of PostgreSQL 18. PostgreSQL 19 takes them on `main` and on a plain table

[Schema changes and migrations](schema-changes.md) lists the changes that are refused only while a branch or a tag exists.

## Reserved names

The extension keeps column names that start with `rb_` for itself.

An `AFTER ... FOR EACH ROW` trigger of an enabled table cannot have the name `rowbranch_history` or one that the extension gives its own triggers, which start with `rb_relay_`, `rb_moved_` or `rb_renamed_` (`23505`).

## How long a key and a row can be

An enabled table takes a shorter key than a plain table does. A key of one `bytea` column that does not compress can have 2,684 bytes on `main` and 2,680 on a branch, against 2,692. A row with a longer one raises `54000` when it is inserted, updated, deleted or truncated, also when it was there before `enable`.

The history keeps a row in about 32 bytes more than the table does, and that of a branch in about 40. A row that fits a page of the table with less room to spare raises `54000` when it is inserted, updated, deleted or truncated on a branch, and on `main` too once the table is enabled.

The storage does not take the `STORAGE` and `COMPRESSION` settings of the columns. This changes no value that is read or merged, only how it is kept:

- A row that is too long for a column set to `STORAGE PLAIN` can be taken on a branch. `merge` into `main` then raises `54000` for it, unless the value fits compressed
- A long value of a column set to `STORAGE EXTERNAL` is compressed on a branch, and stays so in `main` after a merge until it is written there again

## Key types with functions in SQL or PL/pgSQL

A key type whose equality function calls another function without naming its schema needs a `search_path` that finds that function. Without it these raise `42883`:

- a read of the table on a branch
- a write there that compares keys
- `diff`, `conflicts`, `merge`, `resolve` and the three calls ending in `_from`
- on `main`, an `UPDATE` of a row that has history

A read on a branch looks up keys with the `search_path` `pg_catalog, pg_temp` for a role that lacks `SELECT` on the table or a column of it, or is under row-level security. So it raises `42883` for such a role where the function has no `search_path` of its own and calls one outside `pg_catalog` without naming its schema. For any other role it uses the `search_path` of the session.

A write uses the `search_path` of the session for every role, on `main` too. One by a role that may not read every row and column can hand a key it may not read to a function the role made and put first in its `search_path`. A function that sets a `search_path` of its own is kept from that. The calls are refused to such a role, see [Policies and key types that the calls refuse](roles.md#policies-and-key-types-that-the-calls-refuse).

The same function can run with the rights of the table's owner, on `main` too, see [Functions that this does not cover](roles.md#functions-that-this-does-not-cover).

## What enable waits for

`enable` waits for the transactions that write the table or alter it, and goes by the table as they leave it.

Where another table references it by a foreign key that is `NOT VALID`, `enable` also waits for a `VALIDATE CONSTRAINT`, an `ANALYZE`, a `VACUUM`, an index build or an `ALTER TABLE` of that table that is under way. Until the transaction of the `enable` ends, these and `TRUNCATE` of that table wait for it. Reads and writes of that table go on.

A transaction that wrote the table and then runs one of these on the other can deadlock (`40P01`) with an `enable` that waits for it.

## Going back to a plain table

`disable` makes the table a plain one again, once there is no branch and no tag.

`DROP EXTENSION pg_rowbranch` is refused while a table is enabled. With `CASCADE` it drops every branch and tag, and the enabled tables stay as plain tables with the rows of `main`.

A session that had `rowbranch.branch` set before the `DROP EXTENSION` gets `RB404` for every table until it has no branch set, or runs `SET`, `RESET` or `DISCARD ALL` once the extension is created again.

After it, the setting, for example of `ALTER ROLE ... SET`, means nothing for a session that connects afterwards, and one from the configuration file for a session that had not read a table.

## How many databases of a server

At most 64 databases of one server can write enabled tables, or make branches or tags, between two starts of the server. In the next one these get `53400`, a write on `main` too. A database gives up its place when it is dropped, not when its tables are disabled.
