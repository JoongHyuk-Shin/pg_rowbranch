# Changelog

All notable changes to pg_rowbranch are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

0.2 stores branches in a new way. A database that uses 0.1 cannot be upgraded to it: merge or drop its branches, `disable` its tables and drop the extension before installing 0.2.

### Added

- `rowbranch.merge_from(text)`, which takes the changes of a branch into the session's branch, in either direction between a branch and the one it was made from, as often as wanted.
- `rowbranch.conflicts_from(text)`, which lists the rows in conflict before such a merge, and `rowbranch.resolve(text, regclass, jsonb, text)`, which decides one of them for one side or the other. Given the two rows as they were listed as well, it raises `RB412` when they are not the rows of now.
- `rowbranch.create_tag(text)`, `rowbranch.drop_tag(text)` and `rowbranch.tags()`: a tag names what `main` holds at that moment, and a session that sets `rowbranch.branch` to it goes on reading that.
- `rowbranch.history(regclass, jsonb)`, which shows a row as each tag saw it and as it is now. Like `diff` and `conflicts`, it leaves a `VIRTUAL` column that cannot be computed for a row out of that row.
- `rowbranch.prune(regclass)` and `rowbranch.prune()`, which delete the versions of rows that no branch and no tag reads any more. `drop_branch`, `drop_tag`, `merge` and `merge_from` do so as well, so under `SERIALIZABLE` a drop can raise `40001`, or make a transaction beside it raise it.
- `rowbranch.set_merge_rule(regclass, name, text)`, which takes a column such as `updated_at` out of conflicts, and `rowbranch.merge_rules()`, which lists such columns.
- `rowbranch.bind_role(regrole, text)`, which lets a role write enabled tables on one branch only, whatever `rowbranch.branch` is set to, `rowbranch.unbind_role(regrole)` and `rowbranch.unbind_role_by_name(name)`, which take that back, and `rowbranch.bound_roles()`, which lists such roles.
- `rowbranch.conflicts(text)` returns the columns that clash in `columns`.

### Changed

- An enabled table stays the table it was, with its own indexes and constraints, instead of becoming a view.
- A merge combines a row that both sides changed column by column. It is a conflict only where both gave one column different values, where one side deleted the row, or where both inserted it. With a row that one side deleted, the rows that `ON DELETE CASCADE`, `SET NULL` or `SET DEFAULT` took along are in conflict too. Values that PostgreSQL shows as the same text are the same, also where it stores them in different ways.
- A table can be enabled while branches exist.
- An `ALTER TABLE` that rewrites an enabled table while branches exist takes the tags along with the branches and, but for [three kinds](docs/schema-changes.md#decisions-through-a-rewrite), keeps the decisions of `resolve`: another type for a column, a stored generated column added, changed or made a plain one, another access method, and a new column with a volatile default, `serial` or an identity.
- `ADD COLUMN` with a volatile default, `serial` or an identity gives each key one value, the same on `main`, on every branch and on every tag, so the new column shows in no `diff` as changed and causes no conflict. In 0.1 a row that either side had changed got another value on the branch than on `main`.
- While a branch or a tag exists, an `ALTER TABLE` that 0.1 took can raise `0A000`: a type with `USING` for a column of the primary key, or one from another operator family, such as `numeric` for `integer`; a new type or expression for a column under a `UNIQUE` constraint, an exclusion constraint or a unique index that a branch holds and could not hold afterwards; a `DEFERRABLE` constraint made with `USING INDEX` of a unique index that a branch holds and could not hold as that constraint; one of the rewrites above in one statement with an action such as `DROP COLUMN` or `ADD CONSTRAINT`; a new column whose default calls a function that runs DDL; and a rewrite that calls a function which writes the table. [Schema changes and migrations](docs/schema-changes.md#changes-that-are-refused-while-a-branch-or-a-tag-exists) lists them all.
- On a branch, and in `merge`, a statement that 0.1 took can raise `0A000` where it runs with the rights of another role than the session's, by the action of a foreign key or in a `SECURITY DEFINER` function, and a unique index, a generated column, a `CHECK` or a domain of the table calls a function without a `search_path` of its own. The error names the function and the `ALTER FUNCTION` that mends it.
- `diff` and `conflicts` write the dates in ranges in the ISO style whatever `DateStyle` is, as they write all other dates.
- The statements that `diff`, `conflicts`, `conflicts_from`, `merge`, `merge_from`, `resolve`, `history` and `drop_branch` run are not compiled with JIT, whatever `jit` is in the session.
- The DDL event triggers of a database no longer fire for the statements the extension runs on its own relations, but for [two exceptions](docs/schema-changes.md#event-triggers-of-your-own).
- Adding or validating a `CHECK` no longer asks the row a branch started from, once the branch has changed that row.
- A merge goes through where the branch exchanged values under a unique index between rows, or gave one row's value to another.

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
