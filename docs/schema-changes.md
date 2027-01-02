# Schema changes and migrations

What `ALTER TABLE` and other DDL do while branches and tags exist, how to write a migration that keeps the branches' values, and what is refused.

- [Migrations](#migrations)
- [What reaches every branch and tag](#what-reaches-every-branch-and-tag)
- [Changes that work while a branch or a tag exists](#changes-that-work-while-a-branch-or-a-tag-exists)
- [After a rewrite](#after-a-rewrite)
- [Decisions through a rewrite](#decisions-through-a-rewrite)
- [Changes that are refused while a branch or a tag exists](#changes-that-are-refused-while-a-branch-or-a-tag-exists)
- [Several changes in one ALTER TABLE](#several-changes-in-one-alter-table)
- [Functions that an ALTER TABLE calls](#functions-that-an-alter-table-calls)
- [ALTER TABLE in a session on a branch](#alter-table-in-a-session-on-a-branch)
- [Adding and validating constraints](#adding-and-validating-constraints)
- [Adding and validating a foreign key](#adding-and-validating-a-foreign-key)
- [ATTACH PARTITION and DETACH PARTITION](#attach-partition-and-detach-partition)
- [Domains](#domains)
- [DDL beside other sessions](#ddl-beside-other-sessions)
- [Event triggers of your own](#event-triggers-of-your-own)
- [Getting past an error that every DDL statement raises](#getting-past-an-error-that-every-ddl-statement-raises)

## Migrations

An `ALTER TABLE` reaches every branch and tag. An `UPDATE`, an `INSERT` or a `DELETE` of an enabled table writes on the branch the session is on, in a migration too. So a migration that adds a column, fills it from another with `UPDATE` and drops that one leaves the new column empty on every branch, and the values that branches had in the old one are gone.

Where the new value can be computed from the row, let `ALTER TABLE` compute it.

The blocks go on from the [walkthrough](../README.md#walkthrough), in the same way.

### A column computed from others

```sql
CREATE TABLE people (id int PRIMARY KEY, full_name text);
INSERT INTO people VALUES (1, 'Ana Silva'), (2, 'Ben Cho');
SELECT rowbranch.enable('people');
SELECT rowbranch.create_branch('names');
SET rowbranch.branch = 'names';
UPDATE people SET full_name = 'Ben Chow' WHERE id = 2;
INSERT INTO people VALUES (3, 'Cy Young');
```

```sql
BEGIN;
ALTER TABLE people
  ADD COLUMN first_name text GENERATED ALWAYS AS (split_part(full_name, ' ', 1)) STORED,
  ADD COLUMN last_name text GENERATED ALWAYS AS (split_part(full_name, ' ', 2)) STORED;
ALTER TABLE people ALTER COLUMN first_name DROP EXPRESSION, ALTER COLUMN last_name DROP EXPRESSION;
ALTER TABLE people DROP COLUMN full_name, ALTER COLUMN first_name SET NOT NULL;
COMMIT;
SELECT pk, op, new_row FROM rowbranch.diff('names') ORDER BY pk;
SET rowbranch.branch = 'names';
SELECT * FROM people ORDER BY id;
```

```text
{"id": 2}|update|{"id": 2, "last_name": "Chow", "first_name": "Ben"}
{"id": 3}|insert|{"id": 3, "last_name": "Young", "first_name": "Cy"}
1|Ana|Silva
2|Ben|Chow
3|Cy|Young
```

A stored generated column gets its value in every row of every branch and tag, and `DROP EXPRESSION` makes it an ordinary column that keeps them. The branch needs no `merge_from` and can have rows in conflict.

It does not fit where

- the expression calls a function that is not `IMMUTABLE`, reads another table or another generated column: PostgreSQL refuses it. Write the values as in the next section
- the expression is NULL for a row that a branch or a tag reads: `SET NOT NULL` raises `23502` and names the branch or tag. Give the expression a value for it, as with `coalesce`
- the table cannot be locked for as long as it takes: each `ALTER TABLE` that adds such a column writes the whole table again, with [every version kept for a branch or a tag](#alter-table-statements-that-rewrite-the-table)

### A column filled with UPDATE

Otherwise run the statements that write rows for each branch that `branches()` lists, in the same transaction, a branch before those made from it:

```sql
CREATE TABLE homes (person int PRIMARY KEY, city text);
INSERT INTO homes VALUES (1, 'Porto'), (2, 'Seoul'), (3, 'Leeds');
```

```sql
BEGIN;
SET LOCAL rowbranch.branch = 'main';
ALTER TABLE people ADD COLUMN city text;
UPDATE people SET city = homes.city FROM homes WHERE homes.person = people.id;
SET LOCAL rowbranch.branch = 'names';
SELECT rowbranch.merge_from('main');
UPDATE people SET city = homes.city FROM homes WHERE homes.person = people.id;
ALTER TABLE people ALTER COLUMN city SET NOT NULL;
COMMIT;
SET rowbranch.branch = 'names';
SELECT * FROM people ORDER BY id;
```

```text
2
1|Ana|Silva|Porto
2|Ben|Chow|Seoul
3|Cy|Young|Leeds
```

### Why this example calls merge_from

`merge_from` also takes whatever else changed on the parent, and raises `RB409` where that has to be decided first.

Without it the branches keep their values too, but the row that `names` had edited is then in conflict at the next merge, and `SET NOT NULL` is refused (`23502`), because the row that the branch started from still has a NULL.

### Tags and a new column

A tag cannot be written: what a new column has there comes from its default or its expression. Drop the tags that show a NULL before `SET NOT NULL`.

`ADD COLUMN ... NOT NULL DEFAULT` with a constant needs neither that nor a `merge_from`. It rewrites no row, but while it holds the table locked it reads every row that a branch has written.

### New tables

Make a new table, enable it and then fill it, which can be one transaction.

Until `enable`, a session on a branch writes the table for everyone. Once it has rows `enable` is refused (`23503`) where a branch deleted a row that they reference, or was made before it was inserted.

The branches made earlier take the rows with `merge_from`.

### Changed primary keys

Change a primary key with one statement, `ALTER TABLE ... DROP CONSTRAINT ..., ADD PRIMARY KEY (...)`, while there is no branch and no tag.

Alembic's `drop_constraint` and `create_primary_key` are two, and the first is refused (`RB400`): give the one statement to `op.execute`.

### Alembic with include_schemas

With `include_schemas=True`, Alembic's autogenerate wants to drop the tables of the extension. Give `context.configure` a filter too: `include_name=lambda name, type_, parent_names: type_ != "schema" or name not in ("rowbranch", "rowbranch_storage")`

### Deadlocks

A migration that ends with a [deadlock](#ddl-beside-other-sessions) (`40P01`) beside other sessions is to be run again.

### Filling a column and indexing it in one transaction

`CREATE INDEX` and `ALTER TABLE` work in a transaction that has updated the table on a branch. What refuses them is under [Checks that wait for the commit](constraints-and-triggers.md#checks-that-wait-for-the-commit).

## What reaches every branch and tag

An `ALTER TABLE` and a `DROP TABLE` reach every branch and tag: a dropped column or table is gone there too, so a tag does not bring back what a migration dropped.

An `ALTER TABLE` that can check or rewrite rows, `VALIDATE CONSTRAINT` included, does the same from a session on a branch or a tag as from a session on `main`. It runs on `main`, so a constraint is checked against the rows of `main`, and a function in a `CHECK`, a `DEFAULT` or a `USING` reads the rows of `main`. What every branch is asked about its rows is the same from each session. After the statement, also one that failed, the session is on its branch again.

## Changes that work while a branch or a tag exists

### ALTER TABLE statements that rewrite the table

- `ALTER COLUMN ... TYPE`, with or without `USING` for a column that is not in the primary key and without it for one that is
- `ADD COLUMN ... GENERATED ALWAYS AS (...) STORED`
- `SET EXPRESSION` and `DROP EXPRESSION` of a stored column
- `SET ACCESS METHOD`

Every branch and tag changes with the table, each row computed from its own columns, and `diff` and `merge` find the changes they found before.

Where the statement fails on a row of a branch or a tag, or a branch's rows would then break a constraint of the table, the error names the table and the branch or tag.

Every row version kept for a branch or a tag is rewritten too, while no other session reads or writes the table.

A rewrite fails on a value it cannot convert that a branch or a tag reads or that a branch had at the point it was made from, and on one in a row that a branch wrote and deleted.

### A new column with a volatile default, serial or an identity

`ADD COLUMN` works with a volatile default such as `gen_random_uuid()`, with `serial` and with an identity.

A key gets one value: every version of its row, on `main`, on the branches and on the tags, has the same one. So the statement changes neither what `diff` nor what `conflicts` finds, and a unique column stays unique on each branch.

The rows of `main` get theirs first, as on a plain table, then each key that only branches or tags read gets one of its own, in the order of the keys.

A row that no branch and no tag reads any more gets none, so it uses up no number of a sequence and cannot make the statement fail. A row that a branch inserted, changed or deleted can still get one after nobody reads it any more, such as one that the branch inserted and deleted again.

It is a rewrite like the ones above in all else: decisions, snapshots, locks and errors.

### VIRTUAL columns

A new `VIRTUAL` column, and another type or expression for one, work. Every branch and tag computes the column from its own rows, no row is rewritten, and a `NOT NULL` or a `CHECK` on it is asked of the rows of every branch too.

As on a plain table, a row that the expression cannot be computed for fails only what reads the column there. On a branch made from another branch a query can also fail on a row that it has changed as long as the other branch holds one that cannot be computed.

A type that no longer holds a value fails the statement, which a plain table takes, on a column that became `NOT NULL` after `enable`, in a row that only a branch or a tag reads.

### A new column of a domain

With a constraint on the domain, `NOT NULL` or `CHECK`, the statement is a rewrite like the ones above. The constraint is asked of the rows of every branch and tag too, as the role that runs the statement, and the error names the branch or tag. A function in the `CHECK` is called for each kept version of a row and reads the rows of `main`.

Without a constraint no row is rewritten.

### Another type for a column of the primary key

This works where the old and the new type are in one operator family of the key's index, so that equal keys stay equal: `integer` to `bigint` and back, `varchar` to `text`, `date` to `timestamp`, a type to a domain over it.

Branches, tags, conflicts, the decisions of `resolve` and the foreign keys that point at the key stay about the same rows.

A key that does not fit the new type, or would get another value in it, such as `1.52` in `numeric(4,1)`, fails the statement, on `main` and where a branch or a tag reads it.

## After a rewrite

A statement whose snapshot is from before the change raises a serialization failure (`40001`) where it reads or writes the table on a branch or a tag, reaches it through `diff`, `conflicts`, `conflicts_from`, `decided_from`, `resolve` or `history`, drops a branch that changed it or empties it on `main`. Run again in a new transaction it succeeds.

A statement that changes the table in one function and reads it on a branch in another, under the snapshot it began with, is refused (`55000`).

## Decisions through a rewrite

A decision of `resolve` that held before the statement holds after it. Three kinds have to be made again:

- One is about a row that is, on the deciding branch, made from the other, what the two had in common, because the branch had set it back or the statement made the two equal. It is asked about once that branch changes the row again
- One is about a row whose value in a column with a [rule](merging.md#columns-that-never-clash) had changed since the decision. It is asked about when a rule of the table is taken away, or when an `ALTER TABLE` gives a column without a rule values from other columns, with `USING` or `DROP EXPRESSION`
- All that were made about the table before the statement, where an event trigger writes or rewrites the table, or merges a branch that others were made from, before the statement has ended

Of these only the last concerns a row that was [refused](merging.md#refusing-a-change). The row is then listed as one that changed again.

`ALTER TYPE ... RENAME VALUE` rewrites nothing. Where an enum is part of a primary key, decisions about rows with that value still name it as it was, and merges and `resolve` between those two branches raise `22P02`. Take such decisions back with `'undecided'` before the value is renamed. To do it afterwards, give the value its old name first.

## Changes that are refused while a branch or a tag exists

These raise `0A000`:

- a changed primary key
- a new type for a column of the primary key with `USING`
- a new type for one between types of two operator families, such as `integer` and `numeric` or `text` and `char(n)`, or between `timestamp` and `timestamptz`, where the time zone decides what a key becomes
- another collation for one where either is nondeterministic
- `SET EXPRESSION` or `DROP EXPRESSION` of a column of the primary key
- a `USING` that reads the whole row or a system column
- a `USING` that is no more than a cast `WITHOUT FUNCTION` which PostgreSQL does not make by itself

### Columns under a unique index or an exclusion constraint

These raise `0A000` too, for a column under a unique index or an exclusion constraint that a branch holds:

- a domain, an enum or another type that is not PostgreSQL's own, where the change rewrites the table or the column is one of a primary key `WITHOUT OVERLAPS`
- an array type for a column under a `DEFERRABLE` constraint that a branch could not hold after it, also where the same statement drops the constraint and rewrites the table
- any other new type or new expression where no branch could hold the `UNIQUE` constraint, the exclusion constraint or the unique index afterwards, such as a type or an operator class that is not PostgreSQL's own
- a `DEFERRABLE` constraint made with `USING INDEX` of a unique index that a branch holds and could not hold as that constraint

[Constraints that a branch does not hold](constraints-and-triggers.md#constraints-that-a-branch-does-not-hold) lists what no branch can hold. A constraint that the same statement drops by name, or an event trigger drops behind it, is let go.

### create_branch after such a change

`create_branch` raises `0A000` in a transaction that, while there was no branch and no tag, rewrote the table or made its history again without rewriting it, as a changed primary key and a type changed by a cast `WITHOUT FUNCTION` of the kind above do.

## Several changes in one ALTER TABLE

An `ALTER TABLE` that rewrites the table can hold several of the changes that work, new and changed `VIRTUAL` columns and `ADD COLUMN` with a constant default or none. Beside any other action it raises `0A000`, so write that as a statement of its own.

One that adds columns with a volatile default, `serial` or an identity can hold several of them, other new columns with a default or none, and new and changed `VIRTUAL` columns, and nothing else. So can one that adds a column of a domain with a constraint and gives it or another new column a default such as `now()`.

## Functions that an ALTER TABLE calls

### Functions in a volatile default, serial or identity

A function in such a default cannot run DDL and cannot write the table, neither on `main` nor on a branch, where the error is `42703` while the rows of `main` get their values. From a session on `main` it can write other tables.

A function in a volatile `DEFAULT` of an enabled table reads `main` for the rows of the branches too, whatever a `ddl_command_end` event trigger has set, also from a session on `main`. A `SET LOCAL rowbranch.branch` in a `ddl_command_start` event trigger decides what it reads for the rows of `main`.

### Functions in USING, a CHECK or a stored generated column

While an `ALTER TABLE` rewrites the table, a function that it calls for these cannot write the table either, nor lock a row of it on a branch.

A volatile function in `USING` is called for each kept version of a row, so a row that a branch changed can get another value there than on `main`, which `diff` then shows.

### What none of them can do

None of these functions can drop a branch that wrote rows of the table, or run a `merge_from` that lets go of such rows.

A function that `ALTER TABLE` or `CREATE INDEX` calls for the rows of the branches, as one in an index, an exclusion constraint or a `CHECK`, cannot change the columns of an enabled table, its `NOT NULL`, `CHECK` and foreign key constraints or its triggers, be it the same table or another. The statement raises `0A000` and names the table. Change that table in a statement of its own.

## ALTER TABLE in a session on a branch

An `ALTER TABLE` that adds, changes, validates or drops a column or a constraint, attaches or detaches a partition or sets a property of the table runs on `main` from a session on a branch or a tag. So does what it calls: a function in a `DEFAULT`, a `CHECK` or a `USING`, and the event triggers of the statement.

### What a function called there can do

- A write to an enabled table there raises `0A000`, as it would go to `main`, and so do `merge_from`, `conflicts_from`, `decided_from` and `resolve`, which are about the session's branch
- A call that names its branches, such as `merge('b')`, goes through and writes `main`
- A function with a `SET rowbranch.branch` clause of its own reads and writes where that says, so an event trigger that logs into an enabled table needs one
- A function that changes `rowbranch.branch` there for the rest of the session fails the statement (`0A000`). `SET LOCAL` ends with the statement
- A function in a `CHECK` that writes an enabled table is not always held to this

Behind a `ddl_command_start` event trigger that has set `rowbranch.branch`, what a function in a `DEFAULT` writes in an `ALTER TABLE` from a session on a branch goes to the branch the trigger named. It raises `0A000` only if the altered table has a row that only a branch or a tag reads. This is an open point, and may change.

`DETACH PARTITION ... CONCURRENTLY` commits on its way, and its `ddl_command_end` event triggers then run on the session's branch.

### Which statements this is about

All of this holds for every statement that PostgreSQL parses as an `ALTER TABLE`: `ALTER TABLE`, `ALTER INDEX`, `ALTER VIEW`, `ALTER MATERIALIZED VIEW`, `ALTER FOREIGN TABLE`, an `ALTER SEQUENCE` with `OWNER TO`, `SET LOGGED` or `SET UNLOGGED`, and an `ALTER TYPE` that adds, drops or changes an attribute.

The other forms of `ALTER SEQUENCE` and `ALTER TYPE`, and `RENAME`, `SET SCHEMA`, `DEPENDS ON EXTENSION` and `ALTER TABLE ALL IN TABLESPACE`, check no row, and their event triggers run on the session's branch.

An `ALTER DOMAIN` that adds or validates a constraint is not covered: a function in it reads the rows of the session's branch.

## Adding and validating constraints

Each of these asks every branch about its rows. How long that takes is under [Making and validating constraints](performance.md#making-and-validating-constraints).

### NOT NULL

`SET NOT NULL` and `VALIDATE CONSTRAINT` of a `NOT NULL` raise `23502` while a branch or a tag reads a NULL there or a branch had one at the point it was made from. A NULL that a branch wrote into a row and then deleted does not count.

### CHECK

Adding or validating a `CHECK` is refused (`23514`) while a branch reads a row that breaks it. It does not ask a tag, which goes on showing its rows as they were, nor a row a branch started from and has changed since. A `NOT NULL` asks both.

### Unique indexes

A unique index is refused, with the branch named, while a branch reads two rows with one value.

It cannot be made on a table with `FORCE ROW LEVEL SECURITY` while row security applies to its owner. Neither can an exclusion constraint.

When `CREATE UNIQUE INDEX CONCURRENTLY` is refused for the rows of a branch, the index stays on the table, valid. An `INSERT` on a branch, and an `UPDATE` there of a column the index uses, then raises `0A000`, on the other branches too, and each statement that changes the table's columns or indexes raises the same `23505`. Either of these ends that:

- drop the index
- delete one of the two rows on that branch, then run `REINDEX INDEX CONCURRENTLY` of the index. The deleted row can be inserted again with another value

After a `DROP INDEX CONCURRENTLY` that was cancelled while it dropped the copy of the same index, the index stays not valid instead, and the branches are held to it. The same two ways end that.

### Exclusion constraints and keys WITHOUT OVERLAPS

Adding one is refused (`23P01`) while a branch reads two rows that conflict, and such a key also (`23514`) while one reads an empty period.

### Above READ COMMITTED

In a transaction above `READ COMMITTED`, `SET NOT NULL`, `VALIDATE CONSTRAINT` of a `NOT NULL` and a rewrite raise `0A000`, also without a branch.

A unique index or an exclusion constraint cannot be made on an enabled table in such a transaction, except while the table has no history and no row written on a branch. A new type for a column that the predicate or an expression of one reads makes it again, so that raises `0A000` there too.

## Adding and validating a foreign key

Adding or validating a foreign key, changing the type of a column of one, or enabling a table that has one, asks every branch and is refused (`23503`) while one reads a row that breaks it.

In a transaction above `READ COMMITTED` all of these, `ATTACH PARTITION` and `DETACH PARTITION` too, raise `0A000`, also where the table was enabled after the transaction took its snapshot. The exception is while the enabled tables that the key joins have no history and no row written on a branch: then they go through.

## ATTACH PARTITION and DETACH PARTITION

`ATTACH PARTITION` asks every branch whether the rows of the new partition hold a key to an enabled table. `DETACH PARTITION`, also `CONCURRENTLY`, asks whether a row of an enabled table still references one of the partition.

The refusal of `DETACH PARTITION` shows no row, but it tells whoever runs the statement that a branch has one, also where row-level security hides it from that role.

### A name that an event trigger gives away

`ATTACH PARTITION` and `DETACH PARTITION` do not ask about a table that gets the name in the statement only while a `ddl_command_start` event trigger of it runs, so a branch can then read a row that breaks the key.

Where the event trigger gives the name to a table in a schema that comes earlier in `search_path`, they attach or detach the table that had the name ahead of the statement, and PostgreSQL alone would take the new one.

### What DETACH PARTITION waits for

`DETACH PARTITION`, also `CONCURRENTLY`, locks the tables that reference the partition and then waits for the transactions that have made, dropped or merged a branch or a tag. So one of these that goes on to write or to enable such a table, or without `CONCURRENTLY` to read the partitioned table, which is locked against readers all that while, can deadlock with it (`40P01`): that transaction can be the one that is undone, with the branch it made.

Without `CONCURRENTLY` so can a transaction that has read a table that references the partition and then makes, drops or merges a branch or a tag.

## Domains

### ALTER DOMAIN and the history

The history of an enabled table has the table's columns. So a constraint or `NOT NULL` of a domain that a row deleted or changed since `enable` breaks fails on it also while there is no branch and no tag. It goes through after `disable`, or after `prune` where no branch and no tag reads that row.

A value that a row was inserted with on `main` stays longer, even if the row was changed or deleted since: as long as there is a branch or a tag from before the insert, `prune` keeps it in the record that the row was not there yet. Drop those, and it goes through after `prune`. An `UPDATE` that gives a row another key counts as an insert here.

`NOT NULL` of a domain, and a `CHECK` of one that a NULL breaks, can fail on the history although no row ever had a NULL. A rewrite of the table while there is a branch or a tag leaves in the history only the key of a row that was inserted, or got that key, after the branch or the tag was made.

### Finding the row an ALTER DOMAIN fails on

When `ALTER DOMAIN` fails on a row that is not one of `main`, the detail of the error says whether a branch has or had the row, or the history of `main` keeps it.

- What a branch has or had goes when the branch is dropped
- What `main` changed or deleted stays until `disable`, also after the tag that reads it is dropped, unless `prune()`, or a later drop or merge, [deletes it](tags-and-history.md#when-a-version-goes)

To see which branches and tags read such a row now, set `rowbranch.branch` to each of them in turn and `SELECT` the rows that break the constraint. A branch that had the row and changed it since does not show it.

### ALTER DOMAIN and event triggers

An `ALTER DOMAIN` that adds or validates a constraint or sets `NOT NULL` runs in a subtransaction, so it fails when a trigger at `ddl_command_start` or `ddl_command_end` calls `pg_export_snapshot()`.

## DDL beside other sessions

DDL on any table while other sessions enable, disable, alter and drop enabled tables goes through, or waits for them, apart from a deadlock now and then.

DDL can, seldom, deadlock (`40P01`) where it does not on plain tables, because it also locks what is kept beside enabled tables, those that a foreign key joins to the altered one included. Run the statement that failed again.

In a `REPEATABLE READ` or `SERIALIZABLE` transaction too, DDL, `enable` and `disable` go by the tables, branches and tags that are there at that moment, as PostgreSQL's own DDL does, and not by the ones its snapshot shows.

## Event triggers of your own

A DDL event trigger of the database does not fire for the statements the extension runs on its own relations, only for yours. There are two exceptions:

- Where the function of an event trigger runs an `ALTER TABLE` that rewrites an enabled table beside a branch, a `table_rewrite` trigger fires for those relations too
- Among what a `DROP TABLE` of an enabled table dropped, a `sql_drop` trigger finds those relations and the extension's triggers on the table

The extension keeps branches in step with DDL from event triggers of its own. Where the server fires none, with `event_triggers = off` and in single-user mode, the library does the same for each statement and leaves the event triggers of others alone. So on a server that preloads the library the setting changes nothing for an enabled table.

On a server that [does not preload it](operations.md#a-server-that-does-not-preload-the-library), DDL under `event_triggers = off` in a session that has not loaded the library does not reach the branches. After an `ADD COLUMN` made so, a read on a branch fails in a session that has loaded it, and a write on `main` once the server preloads it, until another `ALTER TABLE` of the table brings the branches in step.

## Getting past an error that every DDL statement raises

A superuser who has to get past such an error switches one of the extension's event triggers off by name:

```sql
ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE;
```

From then on no branch follows DDL: a write there takes what a new constraint forbids and is refused what a dropped one forbade, and a read or a write can fail or show the values of another column. This ends that:

```sql
ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS;
```

An `ALTER TABLE` of each table that was changed meanwhile then brings its branches in step, or raises the error that stands in the way:

- `23502`, `23503`, `23505`, `23514` or `23P01` where a branch holds a row that the table no longer allows, which names the branch and the constraint or the column
- `0A000` for a change that cannot be made beside a branch

### While the trigger is off

Leave `event_triggers` on, and do not rename or move a relation of schema `rowbranch_storage`.

An enabled table that loses one of these relations that way, or with both off by a `DROP ... CASCADE`, is no longer enabled, and a write to it on a branch can change `main`.

On a server that does not load the library at its start, an enabled table can also be given a child or be made a partition while the trigger is off.

After a rename or a move every other DDL statement raises `2BP01` until it is undone with the trigger off, or the table is dropped.
