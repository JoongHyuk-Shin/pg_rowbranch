# Changelog

All notable changes to pg_rowbranch are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- PostgreSQL 19. On a branch `INSERT ... ON CONFLICT DO SELECT` raises `0A000`, `COPY ... TO` of a partitioned table with an enabled partition raises `55000`, and a statement whose snapshot is older than a `REPACK (CONCURRENTLY)` of the table raises `40001`.
- The Docker image comes with PostgreSQL 19 too.

## [0.2.1] - 2027-01-02

### Added

- A [Docker image](https://github.com/JoongHyuk-Shin/pg_rowbranch/blob/v0.2.1/README.md#docker) with PostgreSQL 18, for amd64 and arm64.

### Fixed

- A statement on a branch that names a row by its key and compares or joins another column that has a BRIN index no longer ends the server.
- A read on a branch no longer fails with `XX000` or `54001` where the planner let go of a path that one of its sorts still read.
- A statement on a branch that reads an enabled table inside a `LATERAL` no longer ends a server built with assertions.
- The hint of the error that a database of 0.1 raises says that every branch has to be dropped before `disable`, a merged one too.

## [0.2.0] - 2027-01-02

0.2 stores branches in a new way. A database that uses 0.1 cannot be upgraded to it: merge what you want to keep, drop every branch, `disable` the tables and drop the extension before installing 0.2. `disable` wants a foreign key between enabled tables dropped first. Make it again afterwards.

Where 0.2 was installed without that, every read and write of an enabled table raises `55000`. Nothing is lost: install 0.1.2 again, restart the server and take these steps. `DROP EXTENSION ... CASCADE` would drop the enabled tables, which are views in 0.1, and leave their rows in tables named `rowbranch.data_<number>`. The rows of `main` are those `WHERE rb_branch = 1 AND NOT rb_dead`, and `CREATE TABLE ... AS` can take them from there. A dump of a database that uses 0.1 restores with errors where 0.2 is installed and leaves the rows in such tables too, so take the steps before the dump.

### Added

- `rowbranch.merge_from(text)`, which takes the changes of a branch into the session's branch, in either direction between a branch and the one it was made from, as often as wanted.
- `rowbranch.conflicts_from(text)`, which lists the rows in conflict before such a merge, and `rowbranch.resolve(text, regclass, jsonb, text)`, which decides one of them for one side or the other. Given the two rows as they were listed as well, it raises `RB412` when they are not the rows of now. Taking a row that the other side deleted takes along the rows that side deleted with it, and [raises `23503` rather than delete any other](https://github.com/JoongHyuk-Shin/pg_rowbranch/blob/v0.2.0/docs/merging.md#taking-a-deleted-row). `rowbranch.resolve(text, text)` decides every row that is left for one side, and `rowbranch.resolve_rows(text, regclass, jsonb[], text)` [the rows of a table whose keys it is given](https://github.com/JoongHyuk-Shin/pg_rowbranch/blob/v0.2.0/docs/merging.md#deciding-many-rows-of-a-table).
- `resolve` with `'refused'` [refuses a row](https://github.com/JoongHyuk-Shin/pg_rowbranch/blob/v0.2.0/docs/merging.md#refusing-a-change) that the other branch changed, in conflict or not: merges leave all of it out until that branch changes it again. `resolve(branch, 'refused')` [refuses every row that the branch changed](https://github.com/JoongHyuk-Shin/pg_rowbranch/blob/v0.2.0/docs/merging.md#refusing-many-changes). `rowbranch.decided_from(text)` lists what a merge will leave out.
- `rowbranch.create_tag(text)`, `rowbranch.drop_tag(text)` and `rowbranch.tags()`: a tag names what `main` holds at that moment, and a session that sets `rowbranch.branch` to it goes on reading that.
- `rowbranch.history(regclass, jsonb)`, which shows a row as each tag saw it and as it is now. Like `diff` and `conflicts`, it leaves a `VIRTUAL` column that cannot be computed for a row out of that row.
- `rowbranch.prune(regclass)` and `rowbranch.prune()`, which delete the versions of rows that no branch and no tag reads any more. `drop_branch`, `drop_tag`, `merge` and `merge_from` do so as well, so under `SERIALIZABLE` a drop can raise `40001`, or make a transaction beside it raise it.
- `rowbranch.set_merge_rule(regclass, name, text)`, which takes a column such as `updated_at` out of conflicts or lets a merge add up what both sides changed in one such as `on_hand`, and `rowbranch.merge_rules()`, which lists the columns that have a rule.
- `rowbranch.bind_role(regrole, text)`, which lets a role write enabled tables on one branch only, whatever `rowbranch.branch` is set to, `rowbranch.unbind_role(regrole)` and `rowbranch.unbind_role_by_name(name)`, which take that back, and `rowbranch.bound_roles()`, which lists such roles.
- `rowbranch.conflicts(text)` returns the columns that clash in `columns`.

### Changed

- An enabled table stays the table it was, with its own indexes and constraints, instead of becoming a view. So `ctid` and the other system columns, `TABLESAMPLE` and `WHERE CURRENT OF` work on `main`.
- A read on a branch or a tag uses those indexes for its conditions, its joins and the order of its rows. Where the branch has changed most of a table it reads the whole table, also for the first few rows in an order. See [how long reads take](https://github.com/JoongHyuk-Shin/pg_rowbranch/blob/v0.2.0/docs/performance.md#reads-on-a-branch-or-a-tag).
- A merge combines a row that both sides changed column by column. It is a conflict only where both gave one column different values, where one side deleted the row, or where both inserted it. With a row that one side deleted, the rows that `ON DELETE CASCADE`, `SET NULL` or `SET DEFAULT` took along are in conflict too. Values that PostgreSQL shows as the same text are the same, also where it stores them in different ways.
- A table can be enabled while branches exist.
- An `ALTER TABLE` that rewrites an enabled table while branches exist takes the tags along with the branches and, but for [three kinds](https://github.com/JoongHyuk-Shin/pg_rowbranch/blob/v0.2.0/docs/schema-changes.md#decisions-through-a-rewrite), keeps the decisions of `resolve`: another type for a column, a stored generated column added, changed or made a plain one, another access method, and a new column with a volatile default, `serial` or an identity.
- `ADD COLUMN` with a volatile default, `serial` or an identity gives each key one value, the same on `main`, on every branch and on every tag, so the new column shows in no `diff` as changed and causes no conflict. In 0.1 a row that either side had changed got another value on the branch than on `main`.
- While a branch or a tag exists, an `ALTER TABLE` that 0.1 took can raise `0A000`: a type with `USING` for a column of the primary key, or one from another operator family, such as `numeric` for `integer`; a new type or expression for a column under a `UNIQUE` constraint, an exclusion constraint or a unique index that a branch holds and could not hold afterwards; a `DEFERRABLE` constraint made with `USING INDEX` of a unique index that a branch holds and could not hold as that constraint; one of the rewrites above in one statement with an action such as `DROP COLUMN` or `ADD CONSTRAINT`; a new column whose default calls a function that runs DDL; and a rewrite that calls a function which writes the table. [Schema changes and migrations](https://github.com/JoongHyuk-Shin/pg_rowbranch/blob/v0.2.0/docs/schema-changes.md#changes-that-are-refused-while-a-branch-or-a-tag-exists) lists them all.
- On a branch, and in `merge`, a statement that 0.1 took can raise `0A000` where it runs with the rights of another role than the session's, by the action of a foreign key or in a `SECURITY DEFINER` function, and a unique index, a generated column, a `CHECK` or a domain of the table calls a function without a `search_path` of its own. The error names the function and the `ALTER FUNCTION` that mends it.
- On a branch, an `UPDATE` or `DELETE` that reads no column, or that goes through a view with the rights of another role, raises `0A000` for a role that may not read every row of the table, where a unique index of it calls such a function. So does an `INSERT ... ON CONFLICT` through such a view, a `MERGE` that reads no column or goes through such a view, and every `UPDATE`, `DELETE`, `MERGE`, `INSERT ... ON CONFLICT` and `SELECT` that locks rows there for a role that may not read a column which such an index computes from. After a statement on `main` that reaches rows its role may not read, or after a `TRUNCATE` there, every write of such a role on a branch can raise it. See [Functions that are handed hidden values](https://github.com/JoongHyuk-Shin/pg_rowbranch/blob/v0.2.0/docs/roles.md#functions-that-are-handed-hidden-values).
- `diff` and `conflicts` write the dates in ranges in the ISO style whatever `DateStyle` is, as they write all other dates.
- The statements that `diff`, `conflicts`, `conflicts_from`, `decided_from`, `merge`, `merge_from`, `resolve`, `history` and `drop_branch` run are not compiled with JIT, whatever `jit` is in the session.
- The DDL event triggers of a database no longer fire for the statements the extension runs on its own relations, but for [two exceptions](https://github.com/JoongHyuk-Shin/pg_rowbranch/blob/v0.2.0/docs/schema-changes.md#event-triggers-of-your-own).
- Adding or validating a `CHECK` no longer asks the row a branch started from, once the branch has changed that row.
- On a server that does not preload the library, a session with `rowbranch.branch` set reads `main` without an error until something in it loads the library. In 0.1 every read of an enabled table failed there. A write still does.
- A unique index or an exclusion constraint on a type of yours, such as `citext` or a composite type, and [some others](https://github.com/JoongHyuk-Shin/pg_rowbranch/blob/v0.2.0/docs/constraints-and-triggers.md#constraints-that-a-branch-does-not-hold) are not held on a branch. The merge into `main` applies them, and raises `23505`, `23P01` or the error of the index's expression where a row of the branch breaks one.
- Where only one table of a foreign key is enabled, a write to the other one is checked against `main` alone, and an `ON DELETE` action no longer reaches the rows that branches read. The merge raises `23503` for a row that is left without its parent. See [Foreign keys where only one table is enabled](https://github.com/JoongHyuk-Shin/pg_rowbranch/blob/v0.2.0/docs/constraints-and-triggers.md#foreign-keys-where-only-one-table-is-enabled).
- After a `CREATE UNIQUE INDEX CONCURRENTLY` that was refused for the rows of a branch, an `INSERT` on a branch, and an `UPDATE` there of a column the index uses, raises `0A000` until the index is dropped or made again. In 0.1 only a write of a value that is already there was refused, with `23505`. See [Unique indexes](https://github.com/JoongHyuk-Shin/pg_rowbranch/blob/v0.2.0/docs/schema-changes.md#unique-indexes).
- `merge` in a session with `session_replication_role = replica` asks no foreign key.
- `merge` needs `SELECT` on a table also where it only inserts rows there.
- On a branch, a `DELETE` of several rows can take the rows of a foreign key's `ON DELETE CASCADE` in another order, and an `UPDATE` of a row's own key checks what the row references again. Either can raise `23503` where 0.1 did not.
- While a check or a trigger waits for the commit on a branch, [some `ALTER TABLE` and `CREATE INDEX` statements](https://github.com/JoongHyuk-Shin/pg_rowbranch/blob/v0.2.0/docs/constraints-and-triggers.md#what-goes-through-where-a-plain-table-refuses-it) go through that 0.1 refused with `55006`. What waits is still checked.
- Another type for a column fails also on a value that cannot be converted in a row that a branch wrote and deleted.
- A read or a write on a branch raises `42883` where the equality function of a key's type calls a function that the session's `search_path` does not find. So does a read by a role that may not read the whole table where that function is not in `pg_catalog`, see [Key types with functions in SQL or PL/pgSQL](https://github.com/JoongHyuk-Shin/pg_rowbranch/blob/v0.2.0/docs/enabling-tables.md#key-types-with-functions-in-sql-or-plpgsql).
- The rows of a branch do not take the `STORAGE` and `COMPRESSION` settings of the table's columns.
- `ALTER TABLE ... DISABLE TRIGGER ALL` on an enabled table needs a superuser.

### Removed

- `pg_dump` and `pg_upgrade` no longer carry branches. A table restored from a dump is a plain one with the rows of `main`, which a session that sets `rowbranch.branch` to the old name of a branch reads too. After `pg_upgrade` such a session gets `55000`. See [Backup, upgrade and replication](https://github.com/JoongHyuk-Shin/pg_rowbranch/blob/v0.2.0/docs/operations.md).
- On a branch these raise `0A000`: an `UPDATE` of a primary key of a table that an enabled table references with `ON UPDATE CASCADE`, `SET NULL` or `SET DEFAULT`, or that has a trigger on `UPDATE`; a `BEFORE UPDATE` trigger that gives the row another key; an `INSERT ... ON CONFLICT DO UPDATE` or a `MERGE` that changes a key; a `FOR EACH ROW` trigger that names a transition table; and a `TRUNCATE` of an enabled table together with one that is not.
- `merge` above `READ COMMITTED` raises `0A000`.
- `enable` refuses an unlogged table, a `DEFERRABLE` primary key, a column whose name starts with `rb_` and a generated column that reads `tableoid`.

## [0.1.2] - 2026-12-14

### Fixed

- The PGXN distribution is marked `stable` in `META.json`; 0.1.1 was marked `testing`.

## [0.1.1] - 2026-12-12

### Fixed

- `SELECT ... FOR UPDATE` and `FOR SHARE` that waited for another session's change no longer return and lock a row that the change hid from a row-level security policy reading a column the role may not select.
- A read of an enabled table through a set-returning `LANGUAGE sql` function in `FROM` that PostgreSQL inlines now gets the table's row-level security policies, on `main` and on every branch, as the same function over a plain table does; before, a role under a policy read every row that way, and under `FORCE` a branch could show a row the policy hides.

## [0.1.0] - 2026-12-09

### Added

- `rowbranch.enable(regclass)` and `rowbranch.disable(regclass)`, which turn an ordinary table with a primary key into a table with branches and back, keeping its name and the rows of `main`.
- The `rowbranch.branch` setting, which selects the branch whose rows a session reads and writes with ordinary SQL.
- `rowbranch.create_branch(text, text)`, `rowbranch.drop_branch(text)` and `rowbranch.branches()` to create, drop and list branches. Creating a branch copies no rows.
- `rowbranch.diff(text)`, which lists the rows a branch changed, with the row before and after as JSON.
- `rowbranch.merge(text)`, which applies a branch's changes to the branch it was made from and resets the branch, and `rowbranch.conflicts(text)`, which lists the rows that make the merge fail with `RB409`.
- Support on enabled tables for unique and exclusion constraints, foreign keys, triggers, row-level security policies, generated and identity columns, `INSERT ... ON CONFLICT`, `COPY`, `ALTER TABLE` and index statements, with the differences from a plain table listed under "Not supported" in the README.
- Support for `pg_dump`, `pg_restore` and `pg_upgrade` of databases with enabled tables.
- Regression, isolation and TAP tests, and a test runner, `test/run.sh`.
