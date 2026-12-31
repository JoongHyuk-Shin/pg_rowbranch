# pg_rowbranch

**This branch, `v0.2`, is under development. The released version is on [`main`](https://github.com/JoongHyuk-Shin/pg_rowbranch/tree/main).**

pg_rowbranch adds branches to the rows of ordinary PostgreSQL 18 tables. After `rowbranch.enable('accounts')`, a session picks a branch with `SET rowbranch.branch = 'feature'`, and plain SQL on `accounts` reads and writes that branch's rows only.

0.2 is a rewrite with a new storage structure: a trigger records the history of each enabled table, a branch is a point in that history plus a layer of the rows it changed, and the planner hook routes a session's statements to its branch. A database that uses 0.1 cannot be upgraded to this branch.

## Installation

pg_rowbranch needs PostgreSQL 18 with its server headers (on Debian and Ubuntu, the `postgresql-server-dev-18` package) and a C compiler. `make` uses the `pg_config` found on `PATH`, or the one that `PG_CONFIG` names:

```sh
git clone https://github.com/JoongHyuk-Shin/pg_rowbranch.git
cd pg_rowbranch
make PG_CONFIG=/path/to/postgresql-18/bin/pg_config
make PG_CONFIG=/path/to/postgresql-18/bin/pg_config install
```

The server must load the library at start. Add this line, which is also in `rowbranch.conf`, to `postgresql.conf` and restart the server:

```
shared_preload_libraries = 'pg_rowbranch'
```

Name it ahead of `pg_stat_statements`, which otherwise lists the extension's own statements as the session's. On a server that does not load it, `CREATE EXTENSION` and every write to an enabled table raise `55000`, but a session with `rowbranch.branch` set reads `main` without an error until something in it loads the library.

Then, in each database that should have branches:

```sql
CREATE EXTENSION pg_rowbranch;
```

## Walkthrough

This runs as a superuser in a new database in which `CREATE EXTENSION pg_rowbranch` ran. Each block is a session of its own, run in order with `psql -X -q -A -t -v VERBOSITY=sqlstate -d <database> < block`, and the block after it is what it prints, with empty lines left out. An error shows as its SQLSTATE only. A session starts on `main`.

Make a table as you would without the extension, enable it, and make two branches of `main`.

```sql
CREATE TABLE accounts (id int PRIMARY KEY, owner text, balance int);
INSERT INTO accounts VALUES (1, 'ana', 100), (2, 'ben', 50), (3, 'cy', 75);
SELECT rowbranch.enable('accounts');
SELECT rowbranch.create_branch('feature');
SELECT rowbranch.create_branch('hotfix');
SELECT name, parent FROM rowbranch.branches() ORDER BY name;
```

```text
feature|main
hotfix|main
main|
```

On `feature`, the same table name takes ordinary SQL.

```sql
SET rowbranch.branch = 'feature';
UPDATE accounts SET balance = balance - 10 WHERE id = 1;
INSERT INTO accounts VALUES (4, 'dee', 20);
SELECT * FROM accounts ORDER BY id;
```

```text
1|ana|90
2|ben|50
3|cy|75
4|dee|20
```

A session on `main` does not see those writes. `diff` lists the rows the branch changed, before and after.

```sql
SELECT * FROM accounts ORDER BY id;
SELECT tbl, pk, op, old_row, new_row FROM rowbranch.diff('feature') ORDER BY pk;
```

```text
1|ana|100
2|ben|50
3|cy|75
accounts|{"id": 1}|update|{"id": 1, "owner": "ana", "balance": 100}|{"id": 1, "owner": "ana", "balance": 90}
accounts|{"id": 4}|insert||{"id": 4, "owner": "dee", "balance": 20}
```

`merge` applies a branch's changes to the branch it was made from, here `main`, and returns how many rows the branch had changed.

```sql
SET rowbranch.branch = 'hotfix';
UPDATE accounts SET owner = 'Ana' WHERE id = 1;
RESET rowbranch.branch;
SELECT rowbranch.merge('hotfix');
SELECT * FROM accounts ORDER BY id;
```

```text
1
1|Ana|100
2|ben|50
3|cy|75
```

`merge_from` brings what `main` changed since into the branch. Both sides changed row 1, in different columns, so the row is combined.

```sql
SET rowbranch.branch = 'feature';
SELECT rowbranch.merge_from('main');
SELECT * FROM accounts ORDER BY id;
```

```text
1
1|Ana|90
2|ben|50
3|cy|75
4|dee|20
```

Now `main` changes the balance of row 1, which `feature` changed too. The merge is refused with `RB409` and changes nothing.

```sql
UPDATE accounts SET balance = 105 WHERE id = 1;
SELECT rowbranch.merge('feature');
SELECT * FROM accounts ORDER BY id;
```

```text
ERROR:  RB409
1|Ana|105
2|ben|50
3|cy|75
```

`conflicts_from` lists the rows in conflict: the key, the row the two sides had in common, the row on the session's branch, the row on `feature`, and the columns that clash.

```sql
SELECT pk, base_row, session_row, branch_row, columns FROM rowbranch.conflicts_from('feature');
```

```text
{"id": 1}|{"id": 1, "owner": "Ana", "balance": 100}|{"id": 1, "owner": "Ana", "balance": 105}|{"id": 1, "owner": "Ana", "balance": 90}|{balance}
```

`resolve` decides such a row. `'theirs'` takes the balance of `feature`, `'mine'` would keep that of `main`. The merge then goes through.

```sql
SELECT rowbranch.resolve('feature', 'accounts', '{"id": 1}', 'theirs');
SELECT rowbranch.merge('feature');
SELECT * FROM accounts ORDER BY id;
```

```text
2
1|Ana|90
2|ben|50
3|cy|75
4|dee|20
```

A tag names what `main` holds now. A session that sets it as its branch goes on reading that, and `history` shows one row as each tag saw it and, in its last line, as `main` has it now: here it is gone.

```sql
SELECT rowbranch.create_tag('before-cleanup');
DELETE FROM accounts WHERE balance < 60;
SELECT * FROM accounts ORDER BY id;
SET rowbranch.branch = 'before-cleanup';
SELECT * FROM accounts ORDER BY id;
SELECT tag, row_seen FROM rowbranch.history('accounts', '{"id": 2}');
```

```text
1|Ana|90
3|cy|75
1|Ana|90
2|ben|50
3|cy|75
4|dee|20
before-cleanup|{"id": 2, "owner": "ben", "balance": 50}
|
```

A branch or a tag that is no longer needed is dropped with the rows kept for it. Once there is none, `disable` makes the table a plain one again.

```sql
SELECT rowbranch.drop_branch('hotfix');
SELECT rowbranch.drop_branch('feature');
SELECT rowbranch.drop_tag('before-cleanup');
SELECT rowbranch.disable('accounts');
SELECT * FROM accounts ORDER BY id;
```

```text
1|Ana|90
3|cy|75
```

## Reference

`rowbranch.branch` is the branch or tag whose rows the session reads and writes. Empty, the default, it means `main`. Any role may set it.

All functions are in schema `rowbranch`.

| Function | Returns | What it does |
|---|---|---|
| `enable(tbl regclass)` | `void` | Lets a table have branches. It keeps its name and its rows, which are those of `main`. It needs a primary key, and it cannot be a partition or have inheritance children. The call waits for the transactions that write to the table or alter it, and goes by the table as they leave it |
| `disable(tbl regclass)` | `void` | Takes that back, once there is no branch and no tag |
| `prune(tbl regclass)` | `bigint` | Deletes the versions of rows of an enabled table that no branch and no tag reads any more, and says how many |
| `prune()` | `bigint` | The same for every enabled table the role owns |
| `create_branch(branch text, source text DEFAULT 'main')` | `void` | Makes a branch of the rows that `source` holds now. No rows are copied |
| `drop_branch(branch text)` | `void` | Drops a branch with the rows it changed |
| `branches()` | `TABLE (name text, parent text)` | The branches, `main` included, and the branch each was made from |
| `diff(branch text)` | `TABLE (tbl regclass, pk jsonb, op text, old_row jsonb, new_row jsonb)` | The rows that a branch changed against the branch it was made from |
| `merge(branch text)` | `bigint` | Applies a branch's changes to the branch it was made from |
| `conflicts(branch text)` | `TABLE (tbl regclass, pk jsonb, base_row jsonb, branch_row jsonb, parent_row jsonb, columns text[])` | The rows that both sides of that merge changed differently |
| `merge_from(branch text)` | `bigint` | Takes the changes of `branch` into the session's branch |
| `conflicts_from(branch text)` | `TABLE (tbl regclass, pk jsonb, base_row jsonb, session_row jsonb, branch_row jsonb, columns text[])` | The rows in conflict between the session's branch and `branch` |
| `resolve(branch text, tbl regclass, pk jsonb, keep text)` | `void` | Decides one of them: `'mine'`, `'theirs'` or `'undecided'` |
| `resolve(branch text, tbl regclass, pk jsonb, keep text, session_row jsonb, branch_row jsonb)` | `void` | The same, if the two rows are still those that `conflicts_from` listed |
| `set_merge_rule(tbl regclass, column_name name, rule text)` | `void` | `'mine'` takes a column out of conflicts; NULL takes that back. See [Columns that never clash](#columns-that-never-clash) |
| `merge_rules()` | `TABLE (tbl regclass, column_name name, rule text)` | The columns that have a rule |
| `create_tag(tag text)`, `drop_tag(tag text)` | `void` | Names what `main` holds now, and drops such a name |
| `tags()` | `TABLE (name text, taken_at timestamptz, taken_by name)` | The tags |
| `history(tbl regclass, pk jsonb)` | `TABLE (tag text, taken_at timestamptz, taken_by name, row_seen jsonb)` | One row as each tag saw it and as `main` has it now |

| Error | Meaning |
|---|---|
| `RB400` | The call is not allowed in the current state or for these arguments, such as `enable` of a table without a primary key |
| `RB404` | There is no branch or tag of that name |
| `RB409` | The merge stopped because both sides changed the same rows differently. It changed nothing |
| `RB412` | `resolve` was given rows that are not the ones in conflict now. It changed nothing |

## Columns that never clash

A table whose `BEFORE UPDATE` trigger sets `updated_at` has a conflict in that column for every row that both sides changed, also where they changed different columns otherwise. The owner of the table can take the column out of conflicts:

```sql
SELECT rowbranch.set_merge_rule('articles', 'updated_at', 'mine');
```

`merge`, `merge_from`, `conflicts`, `conflicts_from` and `resolve` then go by the other columns, and where both sides changed `updated_at`, the side that takes the merge keeps its own value: the session's branch in `merge_from`, and in `merge` the branch that is merged into. Where only the other side changed it, that value is taken, as in any other column. A merge into the branch that the other was made from still needs the right to update every column the branch changed, one with a rule included. `diff` goes on showing the column as changed.

A side that changed nothing of a row but such columns counts as not having changed it. So when the other side deleted the row, the merge deletes it, or leaves it deleted, without a conflict. Two rows that the sides inserted with one key and that differ in such columns alone are no conflict either.

The rule needs the rights of `ALTER TABLE`: the owner of the table, a member of that role, or a superuser. It is for the whole table and every branch, and counts from the next call on: `set_merge_rule` waits for the transactions of the `merge`, `merge_from` and `resolve` calls that are under way, and such calls wait for its transaction. It follows the column when it or the table is renamed, goes with a dropped column, and stays through `disable` and a new `enable`. `set_merge_rule` with NULL takes it back, and `merge_rules()` lists the rules. A column of the primary key, a generated column and a table that is not enabled are refused.

`'mine'` is the only rule. There is none for sums: two sides that each add 10 to one balance still end with one 10, with the rule and without it.

## What works

- `enable` and `disable`, by a superuser or the table's owner; [Privileges](#privileges) lists what a role that is no superuser has to be granted
- `create_branch`, `drop_branch` and `branches()`; a branch is made from `main` or from another branch, to any depth
- `SELECT`, `INSERT`, `UPDATE`, `DELETE`, `MERGE`, `COPY ... FROM` and `INSERT ... ON CONFLICT` on the primary key or another unique index, on a branch
- `UPDATE` of a key column on a branch: the row leaves its old key and is read at the new one. `diff` and `merge` see a delete and an insert, so a row that a branch and its parent each moved to a different key is at both keys after `merge`. A key that another row of the branch holds raises `23505`; two rows can take each other's key in one statement, which on `main` the table's own key refuses. Where a key column is generated, an `UPDATE` of a column its expression reads is an `UPDATE` of a key column, here and below. Where a row on the other side of a `merge` or `merge_from` references the old key, the call raises `23503`
- The table's unique indexes and constraints on a branch: among the rows a branch reads, its own and the ones it inherits, a write that would leave two rows with one value raises `23505` with the table's constraint name and a plain table's message. Indexes on expressions, partial indexes and `NULLS NOT DISTINCT` are held the same way, and so are columns of an enum, or of a domain over an enum or a type of PostgreSQL's own. An exclusion constraint is held with `23P01`, also where it needs the operator classes of an extension, such as `EXCLUDE USING gist (room WITH =, during WITH &&)` with `btree_gist`. A `DEFERRABLE` constraint is asked on a branch when it is on a plain table: at the end of the statement, or at the commit or at `SET CONSTRAINTS`, so one `UPDATE` can exchange two values, and under `INITIALLY DEFERRED` two can. A unique index made on a table is refused, with the branch named, while a branch reads two rows with one value
- The table's `NOT NULL` and `CHECK` constraints on a branch, also those added `NOT VALID`: a row the branch inserts or updates has to satisfy them (`23502`, `23514`, with a plain table's message), and a row from before the constraint can be read, locked and deleted as it is
- Several sessions that write one branch at once. Statements that write the same rows wait for each other, and two that each write several rows, an `UPDATE`, a `DELETE`, a `MERGE` or an `INSERT ... ON CONFLICT`, do not deadlock with each other for the rows they share, with the exceptions listed below. An `UPDATE ... FROM`, a `DELETE ... USING`, a `MERGE` or a joined `FOR UPDATE` that waited for a row joins the changed row to the source row it had joined before, as on a plain table, and does not read an enabled source again for it, with the exceptions listed below
- `SELECT ... FOR UPDATE`, `FOR NO KEY UPDATE`, `FOR SHARE` and `FOR KEY SHARE`, with `NOWAIT` and `SKIP LOCKED`. A lock taken on a branch holds up the sessions of that branch that write or lock the row, and not a write or a lock on `main` or on another branch. It is no change of the branch: `diff` does not show it and `merge` does not carry it
- `TRUNCATE` of an enabled table. On `main` it empties the table and every branch and tag goes on reading the rows it read. On a branch it empties the branch's view of the tables it names, and of the ones `CASCADE` reaches, and leaves `main` and the other branches as they were. Each row is kept for its readers, so the statement takes the time of deleting every row. After a `TRUNCATE` on `main`, a statement whose snapshot is older raises a serialization failure (`40001`) where it reads the table on a branch or a tag, or through `diff`, `conflicts`, `conflicts_from`, `resolve` or `history`, and in a `REPEATABLE READ` or `SERIALIZABLE` transaction also where it empties the table itself; run again in a new transaction it succeeds. A statement that empties the table on `main` in one function and reads it on a branch in another, under the snapshot it began with, is refused (`55000`)
- `diff`, `conflicts` and `merge` of a branch into the branch it was made from. `merge` needs `SELECT` on a table besides the rights for what it writes there: it compares the branch's rows with the rows it merges into
- `merge_from('b')`: the session's branch takes the rows that `b` changed since the two last had them in common, and the call returns how many. One of the two has to be made from the other. A branch takes what the branch it was made from changed since, `main` included, and keeps its own changes; `main`, or a branch others were made from, takes a branch's changes as `merge` does and the branch goes on from there. `merge('b')` besides moves `b` to the rows it was merged into, so a session on `b` then reads what others changed there, in rows the caller may not see too; after `merge_from('b')` it reads what it read before. The two can be called in any order and as often as wanted: what one side has taken is no change of the other the next time. A row both changed is combined column by column: what one side alone changed is taken from that side, and `merge` combines rows the same way; it returns the number of rows that `b` changed, those already equal in both included. The number that either call returns counts new rows that the role cannot see. Where both gave one column different values, where one deleted a row the other changed, or where both inserted one key with different rows, the call raises `RB409` and takes nothing; columns with a rule are [left out of this](#columns-that-never-clash). `conflicts_from('b')` lists those rows with the row they had in common, the row of each side and the columns that clash, which are NULL where the whole row is in conflict. Values are compared, not what was done to them: two sides that each add 10 to one balance have both 110 and no conflict, and one 10 is left after the merge. Two values are the same when PostgreSQL shows them as the same text, floating-point numbers with all their digits: `1.0` and `1.00` are different numerics, and an array is the same whether it was written at once or element by element, although PostgreSQL may store the two in different ways. `diff`, `conflicts`, `merge` and `resolve` go by this too, whatever the session's settings are. When a branch takes rows of the branch it was made from, it takes the ones committed before the call and those of its own transaction; the role needs the rights the same writes would need on the branch, and a value that a row of the branch and a row it takes would share under a unique index raises `23505`
- `resolve('b', 'accounts', '{"id": 1}', 'mine')`: decides one of the rows that `conflicts_from('b')` lists, by its table and key. `'theirs'` writes what `b` has in the clashing columns, or its whole row where that is in conflict, on the session's branch at once. `'mine'` keeps the session's side of them at the next merge between the two, which still takes the other columns `b` changed, and `'undecided'` takes that back. A decision is about the row of `b` that is there when it is made, also when that row changed after it was listed: once a value in the row of `b` is another one, it is listed again and the merge raises `RB409`. A decision holds in every session, whatever its `TimeZone`, `DateStyle`, `IntervalStyle`, `bytea_output` or `extra_float_digits`, and through a change of a generated column or of one with a rule, and `ADD COLUMN`, `DROP COLUMN` and an `ALTER TABLE` that gives a column another type or rewrites the table; after `ADD COLUMN` with a default, `VACUUM FULL` or `CLUSTER` of the table makes the row be listed again. Where a column no longer clashes at the merge, because one side set it back, the merge takes the side that changed it as it does without a decision. It is about that row alone. Where one side deleted a row and its children with it (`ON DELETE CASCADE`) and the other changed the row, only the row is in conflict: kept or written back by a decision, it stands without the children, whose deletion one side alone made. `conflicts_from('b')` leaves out a row that `'mine'` has decided; `conflicts('b')` goes on listing it. `merge('b')` uses the decisions made on the branch that `b` was made from. The role needs the rights to write the row of `b` for `'mine'` and `'theirs'`
- `resolve('b', 'accounts', '{"id": 1}', 'mine', session_row, branch_row)`: decides with the two rows as `conflicts_from('b')` listed them, NULL for a side without a row, and raises `RB412` and changes nothing where one of them is another row now, or the row is no longer in conflict. A program that shows conflicts to someone and passes back what it showed so never decides about values nobody saw, also when another session wrote the row in between; without the two rows, `resolve` decides about the rows of the moment. `'undecided'` takes them too. The rows can be listed in a session with another `TimeZone`, `DateStyle`, `IntervalStyle` or `bytea_output`: `diff`, `conflicts` and `conflicts_from` write the dates in the rows in the ISO style, those in ranges too, whatever `DateStyle` is, and a range written with day and month in another order is refused. They have to come back with the values as the server sent them: `1.10` in a `numeric` column without a scale is another value once a client turned it into `1.1`, and so is a floating-point number listed under an `extra_float_digits` below 1. A generated column and a column with a rule are not compared, a change that the list does not show, such as the spaces in a `json` value, is not noticed, and after `ADD COLUMN` the row has to be listed again. From `conflicts('b')`, `parent_row` is the `session_row` of a session on the branch that `b` was made from
- `set_merge_rule` and `merge_rules()`: columns that are never in conflict, such as an `updated_at` that a trigger sets
- `create_tag`, `drop_tag` and `tags()`: a session on a tag reads every enabled table as `main` was at that moment. A table enabled after the tag was made raises `55000` there, since what it held then was not kept. A branch made before the table was enabled reads it with the rows `main` had when it was enabled
- `history(table, key)`: the row as each tag made since the table was enabled saw it, and as it is now on `main`, also when the session is on a branch
- `drop_branch`, `drop_tag`, `merge` and `merge_from` delete every version of a row, in all enabled tables, that no branch and no tag reads any more, also those that none ever read. What the branch or tag read that such a call drops or merges itself is left to the next of these calls or to `prune()`, and so is what the call's own transaction wrote: after the last drop, a `prune()` deletes what remains. The call that comes next deletes it once no transaction can see that branch or tag any more. One that was open as the drop or merge committed still may, also where it only reads, so beside a long transaction of the same database, or one that has written in another database of the server, the versions of every branch and tag dropped since it began stay until it ends; a prepared one counts as open. To delete versions they wait for no one: while another transaction that has made, dropped or merged a branch or a tag is open they delete none, and the next call that no other overlaps deletes them. `drop_branch` waits for a transaction that has written on the branch. A version that another transaction is writing over, and a table that another holds locked against writes, are left to the next call too. `merge` and `merge_from` run under `READ COMMITTED` only. Where a `SERIALIZABLE` transaction that has read `tags()` or `branches()` writes an enabled table on `main` while another one calls `drop_tag` or `drop_branch`, the one that commits later raises `40001` and is to be run again. An application whose sessions make and drop branches and tags with no moment in between has to call `prune()` now and then, which waits for the transactions that these calls do not wait for, or its histories keep growing
- `prune(table)` and `prune()`: every version of a row that no branch and no tag reads is deleted, as by a drop, in one table or in all that the role owns. What every branch and tag that is left reads, and what `diff`, `conflicts`, `merge` and `history` say, stays as it was; `history` shows the rows that tags saw, and those stay. It can run beside sessions that read and write the table or make branches and tags. Unlike a drop it waits for the transactions that have made, dropped or merged a branch or a tag and are still open when it starts, and not for a transaction that only writes; a version that another transaction is writing over is left to the next call, and so are those that its own transaction made. As for a drop above, what a branch or a tag read stays while a transaction may still see it, also one that `prune` waited for, and the calling transaction itself where it dropped or merged it. Call it in a transaction of its own: in one that has written, made a branch or a tag or called `prune` before, it can deadlock (`40P01`) with a session that it waits for. `prune()` locks one table after another, so also alone it can deadlock with a transaction that alters two enabled tables. To an `ALTER TABLE` or `CREATE INDEX` in another session it is a write to the table: they wait for its transaction. The space is free for new versions after a `VACUUM`, by autovacuum or by hand. It is for the owner of the table, a member of that role, or a superuser; `prune()` passes over the tables of others. It deletes versions whatever the table's row-level security policies say, since those are no rows that anyone reads
- An `ALTER TABLE` that rewrites an enabled table while a branch or a tag exists: `ALTER COLUMN ... TYPE`, with or without `USING` for a column that is not in the primary key and without it for one that is, `ADD COLUMN ... GENERATED ALWAYS AS (...) STORED`, `SET EXPRESSION` and `DROP EXPRESSION` of a stored column, and `SET ACCESS METHOD`. Every branch and tag changes with the table, each row computed from its own columns, and `diff` and `merge` find the changes they found before. A decision of `resolve` that held before the statement holds after it. Three kinds have to be made again. One is about a row that is, on the deciding branch, made from the other, what the two had in common, because the branch had set it back or the statement made the two equal: it is asked about once that branch changes the row again. One is about a row whose value in a column with a [rule](#columns-that-never-clash) had changed since the decision: it is asked about when a rule of the table is taken away, or when an `ALTER TABLE` gives a column without a rule values from other columns, with `USING` or `DROP EXPRESSION`. And all that were made about the table before the statement are, where an event trigger writes or rewrites the table, or merges a branch that others were made from, before the statement has ended. Where the statement fails on a row of a branch or a tag, or a branch's rows would then break a constraint of the table, the error names the table and the branch or tag. Every row version kept for a branch or a tag is rewritten too, while no other session reads or writes the table. Afterwards a statement whose snapshot is from before the change raises a serialization failure (`40001`) where it reads or writes the table on a branch or a tag, reaches it through `diff`, `conflicts`, `conflicts_from`, `resolve` or `history`, drops a branch that changed it or empties it on `main`; run again in a new transaction it succeeds. A statement that changes the table in one function and reads it on a branch in another, under the snapshot it began with, is refused (`55000`)
- `ADD COLUMN` with a volatile default such as `gen_random_uuid()`, with `serial` or with an identity while a branch or a tag exists. A key gets one value: every version of its row, on `main`, on the branches and on the tags, has the same one, so the statement changes neither what `diff` nor what `conflicts` finds, and a unique column stays unique on each branch. The rows of `main` get theirs first, as on a plain table, then each key that only branches or tags read gets one of its own, in the order of the keys. A row that no branch and no tag reads any more gets none, so it uses up no number of a sequence and cannot make the statement fail; a row that a branch inserted, changed or deleted can still get one after nobody reads it any more, such as one that the branch inserted and deleted again. A rewrite like the ones above in all else: decisions, snapshots, locks and errors
- DDL on any table while other sessions enable, disable, alter and drop enabled tables: it goes through, or waits for them, apart from a [deadlock](#what-does-not-work-yet) now and then. In a `REPEATABLE READ` or `SERIALIZABLE` transaction too, DDL, `enable` and `disable` go by the tables, branches and tags that are there at that moment, as PostgreSQL's own DDL does, and not by the ones its snapshot shows
- A new type for a column of the primary key while a branch or a tag exists, where the old and the new type are in one operator family of the key's index, so that equal keys stay equal: `integer` to `bigint` and back, `varchar` to `text`, `date` to `timestamp`, a type to a domain over it. Branches, tags, conflicts, the decisions of `resolve` and the foreign keys that point at the key stay about the same rows. A key that does not fit the new type, or would get another value in it, such as `1.52` in `numeric(4,1)`, fails the statement, on `main` and where a branch or a tag reads it
- An `ALTER TABLE` that can check or rewrite rows, `VALIDATE CONSTRAINT` included, from a session on a branch or a tag does what it does from a session on `main`: it runs on `main`, so a constraint is checked against the rows of `main`, and a function in a `CHECK`, a `DEFAULT` or a `USING` reads the rows of `main`. What every branch is asked about its rows is the same from each session. After the statement, also one that failed, the session is on its branch again
- Row-level security and table privileges for reads and writes on a branch
- The history and the layers of an enabled table belong to the table's owner and are kept in schema `rowbranch_storage`, which no role is granted: `ANALYZE`, `VACUUM` and `REINDEX` run the code of the table's types with the owner's rights, and the owner cannot add triggers or indexes of its own to them. A role with `pg_read_all_data` or `pg_write_all_data` reaches these tables directly, where the policies of the enabled table do not apply

## Privileges

A role that is no superuser needs `USAGE` on schema `rowbranch`, which lets it call `enable`, `disable`, `prune` and `set_merge_rule` for a table it owns, and `EXECUTE` on each of the other functions it calls:

```sql
GRANT USAGE ON SCHEMA rowbranch TO dev;
GRANT EXECUTE ON FUNCTION rowbranch.create_branch(text, text), rowbranch.drop_branch(text), rowbranch.branches(),
  rowbranch.diff(text), rowbranch.conflicts(text), rowbranch.merge(text), rowbranch.conflicts_from(text), rowbranch.merge_from(text),
  rowbranch.resolve(text, regclass, jsonb, text), rowbranch.resolve(text, regclass, jsonb, text, jsonb, jsonb), rowbranch.create_tag(text), rowbranch.drop_tag(text), rowbranch.tags(),
  rowbranch.history(regclass, jsonb), rowbranch.merge_rules() TO dev;
```

The role that creates the extension has to stay a superuser. If it loses that, reads and writes on a branch, `create_branch`, `diff`, `merge` and `drop_branch` go on working, and `enable`, `disable`, `ALTER TABLE ... ADD COLUMN` and `CREATE INDEX` of a table of another role raise `must be owner of table` until it is a superuser again. The extension runs PL/pgSQL bodies of its own as this role, and the functions of its DDL event triggers run in the session of whichever role runs the statement, so the role is to be trusted as a superuser is, whether or not it still holds that. A role that is made the owner of schema `rowbranch` is to be trusted the same.

These functions then ask for the role's own rights on the tables whose rows they read or write, for a branch those of which it holds changed rows. Where the role may not read every column of a table, they ask also when the branch holds only rows equal to those it was made from: the answer would otherwise tell whether a value written there is the one the role may not read. An insert under a foreign key puts the row it references on the branch, so a role that merges such inserts needs `SELECT` on the referenced table too, and one that drops the branch needs `SELECT` or `DELETE` there. Plain SQL on a branch needs no grant besides those on the table. The rows are read there as the table's owner, so an owner who revokes their own `SELECT` on the table makes it unreadable on branches for every role.

Where row-level security applies to the role:

- `diff`, `conflicts` and `conflicts_from` leave out a row when the role's policies hide one of the versions they would show, and `history` shows such a version as NULL
- `merge`, `merge_from` and `resolve` raise `42501` and change nothing unless the role's own `INSERT`, `UPDATE` and `DELETE` could make the changes row by row. `merge` and `merge_from` ask the policies about every row before they write the first, and act on that one answer. A branch on which the role deleted a row that hidden rows reference cannot be merged by it, although its own `DELETE` does the same on `main`: the call raises `42501` for the rows that `ON DELETE` changed on the branch, and `23503` for ones inserted on `main` since
- A row that both sides changed raises `RB409` when the policies hide one of its versions, also where the two sides are equal or could be combined, so that the answer says nothing about the hidden values. The row is not listed, and is no row in conflict for `resolve`, whatever rows it is given; what another role decided about it does not count for this one. One that both sides deleted is no conflict, and is not counted
- `resolve` with `'mine'` writes nothing to the table, so it goes through for a row of `b` that only the `WITH CHECK` of an `UPDATE` policy would keep from the role, where `'theirs'` raises `42501`
- `'undecided'` takes a decision back only while the row is in conflict: once the conflict has ended it raises `RB400`, where a role without policies can still take the decision back
- A role that can write over a row its `SELECT` policies hide, by its `UPDATE` policies or by those for `DELETE` and `INSERT`, can still learn whether the row already held the values it wrote: a row written on a branch with the values it had is no change, and the answer of `merge`, `merge_from` or `drop_branch` shows that
- `merge`, and `merge_from` of a branch, raise `42501` for a row inserted on the branch that the role could insert but not read, where the table has a generated column, a `CHECK` constraint, or an index with an expression or a predicate: writing the row would compute these from hidden values
- `merge`, and `merge_from` of a branch, raise `40001` and change nothing where another transaction changes one of the rows during the call. Run again, they ask the policies about the row as it is then
- `merge_from` of the branch the session's branch was made from computes the expressions and predicates of unique indexes under the search path `pg_catalog, pg_temp`, so a function in one of them that finds another function or a type through the search path raises an error. In a session with temporary tables or types, the call raises `0A000` for a table with such an index that uses a function, an operator or a domain that is not built in
- `drop_branch` raises `42501` unless the role has `DELETE` on every table the branch changed, and its `DELETE` policies reach every row the branch inserted or updated there, and where the role may not read every column of the table also every row a foreign key locked on the branch. `SELECT` policies and rows the branch deleted are not asked about
- A policy that reads another enabled table reads it on the session's branch in `diff`, `conflicts`, `conflicts_from`, `history` and `resolve`, on the branch that is written, as it was before the call, in `merge` and `merge_from`, and on the dropped branch in `drop_branch`. So a permission that was withdrawn on `main` goes on counting for `diff` and `history` in a session on an older branch, also for rows written after that

## What does not work yet

These raise an error on a branch:

- A branch made from a tag
- `WHERE CURRENT OF`
- `MERGE` with an `UPDATE` action that changes a key, and `MERGE` with both `UPDATE` and `DELETE` actions by a role whose row-level security policies differ between the two commands; a policy `FOR ALL` is the same for both. `MERGE` with both a `WHEN NOT MATCHED` and a `WHEN NOT MATCHED BY SOURCE` action that joins on a type PostgreSQL cannot hash, such as `money`, `bit` or `tsvector`
- `UPDATE` of a key column with `SET (a, b) = (SELECT ...)`, and an `INSERT ... ON CONFLICT` whose `DO UPDATE` changes a key. `DO UPDATE SET id = excluded.id` on a conflict on `id`, which writes the key the row has, works; so does the same in a `MERGE`. A key that is equal and written differently, as `1.0` and `1.00`, is a changed one
- `UPDATE ... RETURNING` of a key column that its caller stops after a number of rows while more rows remain, as the row count of `SPI_execute` does. PL/pgSQL's `RETURNING ... INTO` gets this error, and not `too_many_rows`, when three rows or more match
- `UPDATE` of a key column with `RETURNING old.*` on a table of more than about 800 columns raises `54011`: the row is carried once with its new values and once with the old. `RETURNING old`, the row as one value, works
- A statement that reads or writes a table's rows on a branch, the session's or another, from inside an `UPDATE` of that table's key columns on a branch, such as a function in its `SET`, `WHERE` or `RETURNING`, or `merge`, `merge_from`, `resolve`, `diff`, `conflicts` and `conflicts_from` called there. A function there that sets `rowbranch.branch` to `main` reads and writes the table on `main`, one that sets it to a tag reads the tag, and `history` runs
- `TABLESAMPLE`
- A read of a system column of an enabled table, such as `ctid`, `xmin` or `tableoid`. `postgres_fdw` reads `ctid` for an `UPDATE` or `DELETE` that it does not send whole
- `COPY FROM` into a table with an `INSERT` rule and `TRUNCATE` of one with a `DELETE` rule, where the rule would run for the session
- `TRUNCATE` of an enabled table together with a table that is not enabled, of a table whose inheritance child is enabled, of an enabled table with `FORCE ROW LEVEL SECURITY`, and of one whose owner may not `DELETE` from it or has no `USAGE` on its schema
- A statement that reads or writes an enabled table from a trigger, or from a function in a default, a check or a generated column, that runs inside the `CASCADE`, `SET NULL` or `SET DEFAULT` action of a foreign key that references a table that is not enabled; a statement whose plan the session kept from a run outside such an action, as a PL/pgSQL function's is, is not refused there and reads and writes the branch. A rule that fires inside such an action is refused when its action or its condition names an enabled table, and so is any rule of an enabled table
- `resolve(..., 'theirs')`, and `merge_from` on a branch for a row it would combine, where the other side changed a `GENERATED ALWAYS` identity column; `merge` and `merge_from` of a branch that deleted a row and inserted another at the same key, where the two differ in such a column; `merge` of a branch that set such a column of a row to `DEFAULT`
- `merge` and `merge_from` of a branch that changed a table with an `INSERT`, `UPDATE` or `DELETE` rule on the commands the merge needs; `enable` takes the table, and the merge goes through while the rule is disabled
- A read, an `UPDATE` or a `DELETE` of a table through its inheritance parent, where the child is enabled, and an `INSERT` or a `COPY` through a partitioned table that gives a row to an enabled partition
- `history`, `diff`, `conflicts`, `conflicts_from`, `resolve`, `merge`, `merge_from` and `drop_branch` for a role whose row-level security policies on a table they read or write name a system column of it, such as `tableoid`
- `history`, `diff`, `conflicts`, `conflicts_from`, `resolve` and `drop_branch` for a role whose row-level security policies on a table they read have a subquery with `FOR UPDATE` or another row lock
- `history`, `diff`, `conflicts`, `conflicts_from`, `resolve`, `merge`, `merge_from` and `drop_branch` for a role that row-level security applies to on a table they read or write, or that lacks `SELECT`, `INSERT`, `UPDATE` or `DELETE` on it, where the primary key has a type that is compared, ordered or hashed by a function in a language other than C and `internal`, such as SQL or PL/pgSQL, in any of its operator classes that share its `=`. So has an array, a composite type, a range or a domain with such a type inside. The function could call one that the role made, and hand it keys the role may not read. A foreign key can take `merge`, `merge_from` and `resolve` to such a table too, and they are refused before they write: one that deletes a row or changes its referenced columns, where the key of the other table has an `ON DELETE` or `ON UPDATE` action, through any number of tables, or is itself the reference; and one that writes a row that references the key. A superuser, and a role with the four rights to which no policy applies, can make the calls

`TRUNCATE ... RESTART IDENTITY` of an enabled table that owns a sequence raises an error on `main` and on a branch: every branch draws from the one sequence. `COPY ... (FREEZE)` into an enabled table raises an error on `main` and on a branch.

A row decided with `'theirs'` stays in conflict when a trigger of the table changes what is written, such as one that sets `updated_at`; `'mine'` then keeps the written row. Under such a trigger a row that both sides changed conflicts in the column it sets, also where the two changed different columns. A [rule](#columns-that-never-clash) for that column ends both. A decision on a table with a key column of type `money` is found only in sessions with the same `lc_monetary`, and one with a key column that holds the name of an object, such as `regclass`, only in those with the same `search_path` and `quote_all_identifiers`; in others the row is listed again, and it is after a key column is renamed. Two values of type `regproc` or `regoper`, or that contain such ones, are compared as they are stored, since several functions or operators have one name

The extension keeps column names that start with `rb_` for itself: `enable` refuses a table that has such a column, and `ADD COLUMN` and `RENAME COLUMN` on an enabled table refuse such a name. `enable` also refuses a table with a generated column that reads `tableoid`, and an enabled table cannot be given one. An `AFTER ... FOR EACH ROW` trigger of an enabled table cannot have the name `rowbranch_history` or one that the extension gives its own triggers, which start with `rb_relay_`, `rb_moved_` or `rb_renamed_` (`23505`). It takes a permanent, logged table with a primary key that is not `DEFERRABLE`, and refuses a partition, a partitioned table and one with inheritance children, a key of more than 31 columns and a table of more than 1,593. An enabled table cannot become a partition or an inheritance parent (`42809`), and its primary key is dropped only by a statement that adds another (`RB400`).

An enabled table cannot be made `UNLOGGED` (`0A000`). While a branch or a tag exists, these raise `0A000` too: a changed primary key; a new type for one of its columns with `USING`, between types of two operator families, such as `integer` and `numeric` or `text` and `char(n)`, or between `timestamp` and `timestamptz`, where the time zone decides what a key becomes; another collation for one where either is nondeterministic, or `SET EXPRESSION` or `DROP EXPRESSION` of one; a new `VIRTUAL` column or one of a domain type, a new type for a `VIRTUAL` column, a domain, an enum or another type that is not PostgreSQL's own for a column under a unique index or an exclusion constraint that a branch holds, where the change rewrites the table; an array type for a column under a `DEFERRABLE` constraint that a branch holds and could not hold after it (listed below), also where the same statement drops the constraint and rewrites the table; a `USING` that reads the whole row or a system column; and one that is no more than a cast `WITHOUT FUNCTION` which PostgreSQL does not make by itself. So does a new type or a new expression for a column under a `UNIQUE` constraint that a branch holds, where the default operator class of any of its columns is not PostgreSQL's own by then: no branch could hold the constraint afterwards. An `ALTER TABLE` that rewrites the table can hold several of the changes that work and `ADD COLUMN` with a constant default or none; beside any other action it raises `0A000`, so write that as a statement of its own. One that adds columns with a volatile default, `serial` or an identity can hold several of them and other new columns with a default or none, and nothing else, and a function in such a default cannot run DDL. A volatile function in `USING` is called for each kept version of a row, so a row that a branch changed can get another value there than on `main`, which `diff` then shows. `create_branch` raises `0A000` in a transaction that, while there was no branch and no tag, rewrote the table or made its history again without rewriting it, as a changed primary key, a new `VIRTUAL` column and a type changed by such a cast `WITHOUT FUNCTION` do.

`SET NOT NULL` and `VALIDATE CONSTRAINT` of a `NOT NULL` raise `23502` while a branch or a tag reads a NULL there or a branch had one at the point it was made from. A NULL that a branch wrote into a row and then deleted does not count. A rewrite fails in the same places on a value it cannot convert, and on one in a row that a branch wrote and deleted. In a transaction above `READ COMMITTED` all of these raise `0A000`, also without a branch.

The history of an enabled table has the table's columns, so a constraint or `NOT NULL` of a domain that a row deleted or changed since `enable` breaks fails on it also while there is no branch and no tag, and goes through after `disable`, or after `prune` where no branch and no tag reads that row. `NOT NULL` of a domain, and a `CHECK` of one that a NULL breaks, can fail on it although no row ever had a NULL: a rewrite of the table while there is a branch or a tag leaves in the history only the key of a row that was inserted, or got that key, after the branch or the tag was made. When `ALTER DOMAIN` fails on a row that is not one of `main`, the detail of the error says whether a branch has or had the row, or the history of `main` keeps it. What a branch has or had goes when the branch is dropped. What `main` changed or deleted stays until `disable`, also after the tag that reads it is dropped, unless `prune()`, or a later drop or merge, deletes it: each deletes the versions that no branch and no tag reads any more, and a drop leaves those that its own branch or tag read to the next one. To see which branches and tags read such a row now, set `rowbranch.branch` to each of them in turn and `SELECT` the rows that break the constraint; a branch that had the row and changed it since does not show it.

An enabled table takes a shorter key than a plain table does: a key of one `bytea` column that does not compress can have 2,684 bytes on `main` and 2,680 on a branch, against 2,692. A row with a longer one raises `54000` when it is inserted, updated, deleted or truncated, also when it was there before `enable`.

An `ALTER TABLE` and a `DROP TABLE` reach every branch and tag: a dropped column or table is gone there too, so a tag does not bring back what a migration dropped.

An `ALTER TABLE` that adds, changes, validates or drops a column or a constraint, attaches or detaches a partition or sets a property of the table runs on `main` from a session on a branch or a tag, and so does what it calls: a function in a `DEFAULT`, a `CHECK` or a `USING`, and the event triggers of the statement. A write to an enabled table there raises `0A000`, as it would go to `main`, and so do `merge_from`, `conflicts_from` and `resolve`, which are about the session's branch. A function with a `SET rowbranch.branch` clause of its own reads and writes where that says, so an event trigger that logs into an enabled table needs one. A function that changes `rowbranch.branch` there for the rest of the session fails the statement (`0A000`); `SET LOCAL` ends with the statement. `DETACH PARTITION ... CONCURRENTLY` commits on its way, and its `ddl_command_end` event triggers then run on the session's branch. All of this holds for `ALTER INDEX ... SET` and `ALTER VIEW ... SET` as well. `RENAME`, `SET SCHEMA` and `ALTER TABLE ALL IN TABLESPACE` check no row, and their event triggers run on the session's branch. An `ALTER DOMAIN` that adds or validates a constraint is not covered: a function in it reads the rows of the session's branch.

A DDL event trigger of the database fires for the statements the extension runs on its own relations too, with the rights of the extension's owner and `search_path` set to `pg_catalog, pg_temp`. Its function has to name the schemas of what it uses: otherwise `enable`, `create_branch` and an `ALTER TABLE` of an enabled table fail with its error (`42P01`). An `ALTER DOMAIN` that adds or validates a constraint or sets `NOT NULL` runs in a subtransaction, so it fails when a trigger at `ddl_command_start` or `ddl_command_end` calls `pg_export_snapshot()`.

The extension keeps branches in step with DDL from event triggers of its own. Where the server fires none, with `event_triggers = off` and in single-user mode, the library does the same for each statement and leaves the event triggers of others alone, so the setting changes nothing for an enabled table.

A superuser who has to get past an error that every DDL statement of the database raises switches one of these event triggers off by name, with `ALTER EVENT TRIGGER rowbranch_keep_in_step DISABLE`. From then on no branch follows DDL: a write there takes what a new constraint forbids and is refused what a dropped one forbade, and a read or a write can fail or show the values of another column. `ALTER EVENT TRIGGER rowbranch_keep_in_step ENABLE ALWAYS` ends that. An `ALTER TABLE` of each table that was changed meanwhile then brings its branches in step, or raises the error that stands in the way: `23502`, `23503`, `23505`, `23514` or `23P01` where a branch holds a row that the table no longer allows, which names the branch and the constraint or the column, and `0A000` for a change that cannot be made beside a branch. Meanwhile leave `event_triggers` on, and do not rename or move a relation of schema `rowbranch_storage`. An enabled table that loses one of them that way, or with both off by a `DROP ... CASCADE`, is no longer enabled, and a write to it on a branch can change `main`. On a server that does not load the library at its start, an enabled table can also be given a child or be made a partition while the trigger is off. After a rename or a move every other DDL statement raises `2BP01` until it is undone with the trigger off, or the table is dropped.

`ALTER TABLE ... DISABLE TRIGGER ALL` and `ENABLE TRIGGER ALL` on an enabled table need a superuser, as on a table with a foreign key: the extension's own triggers on the table are system triggers. `DISABLE TRIGGER ALL` switches off the table's triggers and foreign-key checks and leaves the extension's triggers firing, so the history is still kept and a branch reads what it read before. A superuser's switch of one of the extension's own triggers by name reports `ALTER TABLE` and leaves the trigger firing.

A key type whose equality function calls another function without naming its schema needs a `search_path` that finds that function. Without it a read of the table on a branch, a write there that compares keys, `diff`, `conflicts`, `merge`, `resolve` and the two calls ending in `_from`, and on `main` an `UPDATE` of a row that has history, raise `42883`. A read or a write on a branch by a role under row-level security can hand a key that the policies hide to a function the role made and put first in its `search_path`; the calls are refused to such a role, see [What does not work yet](#what-does-not-work-yet).

`DROP EXTENSION pg_rowbranch` is refused while a table is enabled. With `CASCADE` it drops every branch and tag, and the enabled tables stay as plain tables with the rows of `main`. A session that had `rowbranch.branch` set before gets `RB404` for every table until it has no branch set, or runs `SET`, `RESET` or `DISCARD ALL` once the extension is created again. The setting, for example of `ALTER ROLE ... SET`, means nothing for a session that connects afterwards, and one from the configuration file for a session that had not read a table.

`pg_dump` does not carry branches. In the restored database an enabled table is a plain table with the rows of `main`, there is no branch and no tag, and the extension's storage relations arrive as plain tables and views that nothing reads, which `enable` and `create_branch` replace where they need the name; a session that sets `rowbranch.branch` to a branch's old name reads the rows of `main` there. For a role whose setting names a branch `pg_dump` fails (`55000`); run it with `PGOPTIONS='-c rowbranch.branch='`. A table owner who may not read schema `rowbranch_storage` runs it with `-N rowbranch_storage`, and one without `USAGE` on schema `rowbranch` with `-N rowbranch` besides. The rules of `set_merge_rule` are carried, and count once the table is enabled again.

`pg_upgrade` does not carry branches or tags either: merge what is to be kept before it. Afterwards a table that was enabled holds the rows of `main`, and a session with `rowbranch.branch` set gets `55000` for it until it is enabled again, or given up with `disable`. `branches()` and `tags()` still list the names; `merge`, `diff`, `create_branch` from one of them and `enable` raise `55000` until `drop_branch`, on a branch made from another before that other, and `drop_tag` have taken all of them off the list. `DROP TABLE` alone leaves the storage relations of such a table in the database: call `disable` on it first.

Logical replication carries the rows of `main`: a `rowbranch.branch` that a database or a role sets means nothing to a subscription, on either side. A publication `FOR ALL TABLES` publishes the extension's own tables too, under names of the publisher's database, and a subscriber stops with an error for them, with the extension or without it: publish the tables or their schemas by name. A copy of the whole database, as `pg_createsubscriber` makes one, has the same names. Where a superuser owns the subscription, it leaves the rows of these tables out and its branches are its own, until a table is enabled on the publisher or disabled on the subscriber. A published `TRUNCATE ... RESTART IDENTITY` of an enabled table restarts the sequence of the subscriber.

These go through on a branch and differ from a plain table:

- A write on a branch is checked against the table's primary key, its unique indexes and exclusion constraints, `NOT NULL`, `CHECK` constraints and the types of its columns. `merge_from`, `resolve` with `'theirs'` and a `merge` into another branch are such writes too: where the row they would write breaks a constraint added `NOT VALID`, as a row of `main` from before the constraint can, they raise `23502` or `23514` and change nothing until the row is put right on one of the two sides. A `CHECK` that reads the whole row or `tableoid` is applied by `merge` alone. Adding or validating a `CHECK` asks every branch and is refused (`23514`) while one reads a row that breaks it. It does not ask a tag, which goes on showing its rows as they were, nor a row a branch started from and has changed since; a `NOT NULL` asks both.
- The history keeps a row in about 32 bytes more than the table does, and that of a branch in about 40. A row that fits a page of the table with less room to spare raises `54000` when it is inserted, updated, deleted or truncated on a branch, and on `main` too once the table is enabled. The storage does not take the `STORAGE` and `COMPRESSION` settings of the columns, so one that is too long for a column set to `STORAGE PLAIN` can be taken there. The error for a taken value of a unique index other than the primary key (`23505`) has no `DETAIL`, and that of an exclusion constraint does not name the values, for a role other than the owner when the row in the way is one the branch wrote
- The table's triggers fire on a branch for the writes made there. `merge` and `merge_from` fire none of them, also not for a row that an `ON UPDATE` action of a foreign key reaches during the merge. Unlike on a plain table, the rows of one statement can reach the row triggers, and come from its `RETURNING`, in another order; a `BEFORE ... FOR EACH STATEMENT` trigger of a statement whose source is a `WITH` query that writes to the same table fires after that write; and an `AFTER ... FOR EACH ROW` trigger that another trigger drops, renames or gives another function during the statement is no longer called, or is called as it is by then. `TRUNCATE`, `ALTER TABLE ... DISABLE TRIGGER` and `ALTER COLUMN ... SET DEFAULT` go through on a branch while a deferred trigger or key check waits for the commit, which still comes then, where a plain table refuses the statement (`55006`)
- These raise `0A000` on a branch: an `UPDATE` that changes a key of a table with a trigger on `UPDATE`; a `BEFORE UPDATE` trigger that returns the row with another key, or with another value in a column that a generated key is made of; a `FOR EACH ROW` trigger that names a transition table; a trigger whose `WHEN` condition reads a system column other than `tableoid`
- `diff`, `merge`, `merge_from` and `drop_branch` look at every enabled table for rows of the branch. They wait for a transaction with an open `ALTER TABLE` of any of them, and take longer the more there are
- DDL can, seldom, deadlock (`40P01`) where it does not on plain tables, because it also locks what is kept beside enabled tables, those that a foreign key joins to the altered one included. Run the statement that failed again
- `merge` and `merge_from` raise `0A000` in a transaction above `READ COMMITTED`
- Above `READ COMMITTED`, `drop_branch` raises `40001` where another session has written on the branch since the transaction took its snapshot
- Above `READ COMMITTED`, `diff`, `conflicts`, `conflicts_from`, `history` and `resolve` raise `40001` where another session has added, dropped or renamed a column of a table they read since the transaction took its snapshot. Under `READ COMMITTED` a call that finds a table altered by another session since its statement began answers as of a moment after that, where the rest of the statement goes on reading as of its start
- `merge` or `merge_from` of a branch from which another branch was made raises `55006` inside a statement that writes to it, as in a trigger of a table written there. `merge`, `merge_from` and `drop_branch` raise `55006` while a cursor or a statement of the session that locks rows of a branch is open and the call would move or drop those rows, as inside a PL/pgSQL loop over `SELECT ... FOR UPDATE` there: call them after the loop. A loop without a locking clause goes on with the rows it began with
- A tag or a branch made while a statement writes an enabled table, by a row trigger or by a function the statement calls, holds the changes of a part of that statement. One made by an `AFTER ... FOR EACH STATEMENT` trigger holds all of them
- A foreign key is held among the rows a branch reads, with its `ON DELETE` actions, `MATCH FULL`, `DEFERRABLE` and `SET CONSTRAINTS` as on a plain table. A statement that deletes several rows can take them in another order than on a plain table, so where one row's `CASCADE` removes the row that references another of them, a `NO ACTION` key can raise `23503` where it does not on a plain table, and the other way round. A key with `PERIOD` is held by `merge` into `main` alone. `ALTER CONSTRAINT ... NOT DEFERRABLE` and `NOT ENFORCED` are refused (`55006`) in a transaction that deleted a row of the referenced table or changed its key on a branch, also where a plain table takes them, and `NOT DEFERRABLE` waits for the transactions that read or wrote the referenced table on a branch, and can deadlock with one that wrote it (`40P01`). The check of a new row locks the row it references, as below, so two sessions that insert rows referencing the same inherited rows in opposite orders can deadlock (`40P01`). An `UPDATE` of a row's own key checks what the row references again, also where the key is `NOT VALID` and the reference was broken before
- An `UPDATE` that changes a key raises `0A000` on a branch while an enabled table references the key by a foreign key with an `ON UPDATE` action. A key that is equal and written differently is a changed one. So does a `merge` into another branch of one that deleted a row and inserted it again with a key that is equal and written differently, as `'ann'` and `'Ann'` of type `citext`
- Where only one table of a foreign key is enabled, the other has the same rows on every branch. A write of that other table is checked against `main` and not against branches, and the `ON UPDATE` and `ON DELETE` actions of the key change the rows of `main`, from a session on a branch too, and leave the rows a branch reads as they were. From a session on a branch, an action that would move a row into an enabled partition raises `0A000`. A branch cannot delete a row it references or change the key of one, whatever the actions of the key are. The other table has no branches, so a row deleted from it is gone for a branch too: a row the branch wrote that references it stays there, and `merge` into `main` refuses it (`23503`)
- Where a referenced row gave up its key on a branch and another row took it, `merge` leaves the rows that the branch reads with that key where they are. A row that the branch does not read with it, such as one that only the other side has, follows the row it referenced by the key's `ON UPDATE` action. With `RESTRICT` the merge raises `23001` only for such a row
- `merge`, and `merge_from` of a branch, run no `ON DELETE` action. The rows that the branch's own `DELETE` took along are deleted or changed with it. Where the branch deleted a row that a row of the other side still references, one that was inserted there, pointed there since or kept by a decision, the call raises `23503`, names the key and the table, and changes nothing, whether the key says `CASCADE`, `SET NULL`, `SET DEFAULT` or `NO ACTION`. With `NO ACTION` it goes through where another row of the branch took the value the key references. To go on, delete the referencing row or let it reference another one, and merge again. `resolve` with `'theirs'` for a row that the other side deleted is a `DELETE` on the session's branch and runs the key's action there, also for a row the other side never read
- With `ON UPDATE RESTRICT`, an `UPDATE` on a branch that changes the key of a row goes through where another row takes the old key in the same statement, as with `NO ACTION`. A plain table raises `23001`
- Adding or validating a foreign key, changing the type of a column of one, or enabling a table that has one, asks every branch and is refused (`23503`) while one reads a row that breaks it. `ATTACH PARTITION` to a table with such a key asks `main` alone; a `merge` that would break the key is refused then. `merge_from` of a branch's source is refused in the same way where the rows the branch would then read break a key, also one that is `DEFERRABLE`, and so is `create_branch` in a transaction that has broken a `DEFERRABLE` key and not repaired it yet. `resolve` with `'theirs'` raises `23503` where the row references one the branch has not taken yet: write that row on the branch first
- The first lock on a branch of a row it inherits copies the row into the branch's storage, where it stays. The statement copies every inherited row that its `FROM` and `WHERE` reach, also the ones past a `LIMIT`, and every inherited row of the table where a locking subquery reads a column of the query around it or a `WITH` query, where the statement also writes in a `WITH` query that the locking part reads, where a subquery that reads a column of the query around it has a `WITH` query of its own and reads it in an inner subquery with a `LIMIT`, an aggregate or a window, or where it calls a volatile function or reads a `TABLESAMPLE` without `REPEATABLE` in `FROM` or `WHERE`. A `FOR UPDATE` that names no table with `OF` locks the rows of a view or a subquery in `FROM` too, and then counts as a locking subquery without a `LIMIT`: every inherited row is copied. While another transaction on the branch that made such a copy is open, the statement waits for it, also with `NOWAIT` and `SKIP LOCKED`, and above `READ COMMITTED` it raises `40001` where that transaction committed after the snapshot was taken. A statement that waited so holds, until its transaction ends, every row it waited for, also one it did not return. A `FOR UPDATE` or `FOR NO KEY UPDATE` that waits and has no `LIMIT` locks every row it reaches before it returns the first, so a cursor over one holds them all from its `DECLARE`, and above `READ COMMITTED` that `DECLARE` raises `40001` where another transaction has changed any of them since the snapshot; a plain table locks each row as it is fetched. Otherwise rows that are already in the storage of the branch are locked as on a plain table. An open transaction that has locked rows on a branch counts as one that has written there: a `TRUNCATE` and an `UPDATE` of a key column of any table on that branch wait for it, as do `merge` of the branch and a `TRUNCATE` of the locked table on `main`
- `MERGE` on a branch copies into the branch's storage every inherited row its source joins, also one that no action changes, and for its `WHEN NOT MATCHED BY SOURCE` actions every inherited row their conditions reach: the whole table where one of them has no condition. A row copied and not changed is no difference of the branch
- A `MERGE` on a branch with a `WHEN NOT MATCHED BY SOURCE` action that inserts at a key which another transaction deleted while the statement waited can raise `27000`, where a plain table inserts the row. It changes nothing then, and goes through when it is run again
- Where a statement is the first on its branch to write an inherited row and waited for another transaction that changed it, it joins the row as that transaction left it, where a plain table keeps the row it had joined before: `DELETE FROM t USING e WHERE e.k = t.k` that waited for a change of `t.k` deletes the row if another row of `e` matches the new value. A `SELECT ... FOR UPDATE` that locks the rows of two tables, joined by a column that transaction changed in both, can leave out the pair it made; run again it finds it
- An `UPDATE`, `DELETE` or `MERGE` on a branch that waited for a transaction which deleted a row and inserted its key again acts on the new row, where on a plain table it finds the old one deleted and passes the new one over
- A joined write or `SELECT ... FOR UPDATE` on a branch that waited for other transactions reads an enabled source again for each row it waited for, up to the row it had joined, where the statement calls a volatile function anywhere but in the values it sets or returns, or where the statement reads an expression over the source from the inner side of an outer join, as in `LEFT JOIN (SELECT id, coalesce(n, 0) AS n FROM e) s`. A function is volatile unless it is declared `STABLE` or `IMMUTABLE`
- `EXPLAIN` of a joined write or `SELECT ... FOR UPDATE` on a branch shows `Custom Scan (Rowbranch Source)` above the read of an enabled table, and with a `UNION ALL` in the statement `Custom Scan (Rowbranch Target)` above an index scan of the table it writes or locks
- A statement on a branch that waited for a transaction which deleted a row and inserted another at the same key reaches the new row, and an `UPDATE` or `DELETE` changes it; on a plain table it reaches neither
- `UPDATE` of a key column that sets a column from a subquery that locks rows of an enabled table raises `0A000`
- An `UPDATE`, `DELETE` or `MERGE` on a branch copies every inherited row of the table into the branch's storage where its `FROM`, `USING`, `ON` or `WHERE` calls a volatile function, reads a `TABLESAMPLE` without `REPEATABLE`, has a subquery that locks rows, except one that stands on its own and has a `LIMIT`, or has a subquery that reads a column of the query around it and has a `WITH` query of its own, read in an inner subquery with a `LIMIT`, an aggregate or a window. A row copied and not changed is no difference of the branch
- `FROM`, `USING`, `ON` and `WHERE` of an `UPDATE`, `DELETE`, `MERGE` or `SELECT ... FOR UPDATE` on a branch, and the conditions of the actions of a `MERGE`, are read twice. A subquery that stands on its own and has a `LIMIT`, a window without `PARTITION BY` or an aggregate without `GROUP BY`, itself or in a `WITH` query of its own, is read once, and a `WITH` query with one of them in it is computed as `MATERIALIZED`, also where it says `NOT MATERIALIZED`. Any other source whose rows are a matter of chance, such as a `STABLE` function with a `LIMIT` inside, a `LATERAL` one with a `LIMIT` over rows that its `ORDER BY` leaves tied, a `DISTINCT ON`, or one with a `LIMIT` beside a `FOR UPDATE` that is itself in a subquery, can give the second reading other rows, and an inherited row that only the second one reaches is then left unchanged without an error: give it an `ORDER BY` that leaves no ties
- `merge` of a branch that exchanged the values of two rows under a unique index or an exclusion constraint, or gave one row's value to another, can raise `23505` or `23P01`, as one `UPDATE` that does so can on a plain table; it goes through where the constraint is `DEFERRABLE`
- `create_branch`, `merge` and `merge_from` raise `23505` or `23P01` in a transaction that has left two rows with one value under a `DEFERRABLE` constraint and not repaired it yet, where the branch would go on reading them. After an `UPDATE` that changes the primary key on a branch, `ALTER TABLE` is refused (`55006`) while such a constraint waits for the commit, also where no other row had the value and a plain table takes it: `SET CONSTRAINTS ALL IMMEDIATE` before it asks at once. Two transactions that write one value on a branch at the same moment can deadlock (`40P01`) under a `DEFERRABLE` unique or exclusion constraint where they do not on a plain table
- These unique indexes and exclusion constraints are not held on a branch. `merge` into `main` writes the table itself, which applies them then and takes nothing of the merge when a row breaks one: a constraint `WITHOUT OVERLAPS` (of a primary key `WITHOUT OVERLAPS` a branch refuses the same key twice, and takes two that overlap); an index with an operator class, a column or an expression of a type that is not PostgreSQL's own, such as `citext`, a range or composite type of yours or an array of an enum, except enums, columns of a domain over an enum or a type of PostgreSQL's own, and, for an exclusion constraint, what an extension brings; an index on an expression that ends in a cast to a domain; an index whose expression or predicate reads the whole row; an index of 32 columns; a `UNIQUE NULLS NOT DISTINCT` constraint that is `DEFERRABLE` and has 32 columns or more when each key column of an array type is counted twice; an exclusion constraint `USING hash` or `USING spgist` with an operator that neither the default btree equality nor the default gist operator class of its type has
- `TRUNCATE` on a branch: until its transaction ends no other transaction writes on that branch, and it waits itself for the transactions that have written on the branch. A transaction whose snapshot is older goes on reading the branch's rows, where a plain table that was truncated reads as empty. In a `REPEATABLE READ` or `SERIALIZABLE` transaction it raises a serialization failure rather than leave a row its own transaction would go on reading, as it would after another transaction deleted a row on the branch, or updated one the branch had written, since the transaction's snapshot. A `TRUNCATE` that is its transaction's first statement takes that snapshot before it waits for the branch's writers. It runs the expressions of the table's indexes and generated columns as the table's owner under the search path `pg_catalog, pg_temp`, so a function in one of them that finds another function through the search path raises an error. On `main`, `TRUNCATE` of a plain table that an enabled table references is PostgreSQL's own: with `CASCADE`, or with the enabled table named beside it, it empties the enabled table on `main`, and a branch goes on reading rows that reference what is gone
- `INSERT ... ON CONFLICT` on a branch raises `23505` or `23P01` for a row that a `BEFORE INSERT` trigger gives a key, or a value under a unique index or an exclusion constraint, that a row the branch inherits holds, where a plain table updates or skips it. Without a conflict target, `DO NOTHING` takes no notice of the constraints a branch does not hold, those named above. A constraint or index that a branch does not hold as the target is refused with `0A000`; a deferrable one with `55000`, as on a plain table, and so is `DO NOTHING` without a target on a table that has one
- `INSERT ... ON CONFLICT DO UPDATE` on a branch raises `21000` for a row whose key a `WITH` query of the same statement deleted; a plain table inserts it
- `INSERT ... ON CONFLICT` on a branch computes every row it is given before it writes the first, so a volatile function that reads the table does not see the rows of its own statement, and rows it would then give another key can be skipped by `DO NOTHING`. Above `READ COMMITTED` it raises `40001` where a row it meets was deleted or added by a transaction that committed after its snapshot.
- `drop_branch`, `drop_tag`, `merge` and `merge_from` take longer the longer the histories of the enabled tables are, also those of tables that nothing was changed in: to find the versions to delete they read each history once from end to end. How many branches and tags there are adds little to that, except where many were made while an older transaction that writes was open: each version that a statement of its own made or ended meanwhile is then compared with each of them. On a server with 12 CPUs, PostgreSQL 18.7 and `shared_buffers = 1GB`, a history of 1,000,000 versions that a branch or a tag still reads adds about 30 ms to each call, and a call that deletes 1,000,000 versions takes 210 to 730 ms. The first of them after rows were loaded into `main`, or passed through it, with no branch and no tag deletes a version for each row of it, and writes WAL for each; `prune()` right after the load takes that on instead. A call that deletes versions of a table counts as a write to that table: until its transaction ends, an `ALTER TABLE` or `CREATE INDEX` of it in another session waits. A write on `main` goes past it, unless it changes a row at the very moment that such a call, or `prune()`, deletes the version kept of that row: then it waits for the transaction of the call, and where that one goes on to write the same row, one of the two fails with a deadlock (`40P01`)
- The history keeps one record for each row inserted on `main`, and one more for the row's first change or deletion after that and after each later branch, tag or merge. While no branch and no tag is made, dropped or merged, nothing deletes them: the history of a table that rows pass through, such as a queue, so grows in `rowbranch_storage` until the next of these calls or `prune`. Beside the row, a record takes about 40 bytes in an index on the key where that is an `integer`, and about 60 where it is a `uuid`. A write on `main` beside a branch or a tag also writes the history and its index, so where those do not fit in memory, reads from disk slow it sooner than they slow a write to a plain table
- A statement that writes many rows on `main` takes longer than on a plain table, as each row is also recorded in the history. With both in memory, a `DELETE` of 20,000 to 50,000 short rows takes about five to nine times as long, an `INSERT` about two and a half times and an `UPDATE` up to about twice
- A unique index or an exclusion constraint on an expression has no copy beside the table's history, so each row written on a branch under it reads the history from end to end, and the write slows as the history grows. The expression runs on the versions of rows that the history keeps for the branch, inside the index's predicate: where it raises an error on one that the branch reads, the index cannot be made, and where it raises one on a version that the branch has written over, the index is made and each write on the branch under it raises that error. Where the predicate calls a function whose `COST` is above 1000, or for an exclusion constraint one that costs more than the constraint's own operator and expression, as a PL/pgSQL function does unless told otherwise, the expression may run on rows outside the predicate, and an error it raises there fails the write
- A read of an enabled table on a branch or a tag uses the table's indexes for a condition that compares a column with a value the statement gives. A join, `IN (SELECT ...)`, `ORDER BY` with `LIMIT`, `max` and `min` read the whole table there
- A session plans its first statement of each kind on a branch in some milliseconds more than on a plain table, and again after a branch is made or dropped. It keeps about 25 kB for each branch and table it has read together, until a branch is made or dropped or the session ends
- A setting that a function changes while `merge`, `merge_from`, `resolve`, `diff` or another of these calls runs it, such as `search_path` by a function of a generated column, is back at its old value when the call goes on
- What is not a row of an enabled table is the same for every branch: a sequence, a table that is not enabled, a large object. A trigger that writes there, such as `lo_manage`, does so for a write on a branch too, and dropping the branch does not take it back
- Making or validating a unique index, a `CHECK` or a `NOT NULL` asks every branch about its rows, so the statement takes longer with each branch. For a `NOT NULL` that is about the rows the branch reads apart from `main`: its own, and those `main` has changed since. A unique index and a `CHECK` ask about those rows alone in a table of more than 5,000 rows of which they are less than about an eighth, and otherwise read the whole table once for the branch; a `CHECK` also reads it whole for the one branch that reads the fewest rows apart. A foreign key and an exclusion constraint always read it whole, and so does a unique index that is `NULLS NOT DISTINCT`, that has both an expression and a `WHERE`, that uses a function, an operator or a type PostgreSQL does not come with, or that is made without `CONCURRENTLY` on a table updated while an older transaction was open, and a `CHECK` on a table whose primary key was made that way or is `WITHOUT OVERLAPS`. `ADD CHECK` and `SET NOT NULL` block every read of the table until they end; adding the constraint `NOT VALID` and validating it afterwards blocks no read on `main`
- Adding an exclusion constraint asks every branch and is refused (`23P01`) while one reads two rows that conflict. It compares each row that a branch reads differently from `main` with every row of the branch, so where a branch differs in most of a large table it takes far longer than adding a unique constraint does
- A key, or a value under a unique index or an exclusion constraint, that an inherited row holds stays taken for a statement whose own trigger or function deletes or changes that row on the branch: `23505` or `23P01`, where a plain table takes the write
- A key, or a value under a unique index or an exclusion constraint, that an inherited row holds is refused while another transaction on the branch is changing or deleting that row, also where the write waits for that transaction and it commits; a plain table waits, and takes the write then, as a branch does under a `DEFERRABLE` constraint
- Above `READ COMMITTED`, a write on a branch of a key, or of a value under a unique constraint that is not `DEFERRABLE`, that another transaction on the branch has given up since the snapshot raises `23505`, or `40001` where the row was the branch's own. An `UPDATE`, `DELETE`, `MERGE` or `ON CONFLICT DO UPDATE` of an inherited row that another transaction has locked since the snapshot, or skipped with `DO NOTHING`, raises `40001`. So does a write on a branch where another session has made a `DEFERRABLE` unique or exclusion constraint of the table, or changed the type of a column under one, since the snapshot. A plain table takes all three, and they go through in a new transaction
- A unique index or an exclusion constraint cannot be made on an enabled table in a transaction above `READ COMMITTED`, except while the table has no history and no row written on a branch, nor on a table with `FORCE ROW LEVEL SECURITY` while row security applies to its owner. A new type for a column that the predicate or an expression of one reads makes it again, so above `READ COMMITTED` that raises `0A000` too. When `CREATE UNIQUE INDEX CONCURRENTLY` is refused for the rows of a branch, the index stays on the table, valid: a branch is then held to the values of the rows it inherits and not to those of its own rows, and each statement that changes the table's columns or indexes raises the same error until the index is dropped or the branch no longer reads the value twice
- For a role that cannot `SELECT` the whole table or that row security applies to, a `NOT NULL` or `CHECK` error on a branch has no `DETAIL`; a plain table shows the columns the role gave or may read, and none under row security. The error of the `WITH CHECK OPTION` of a view of an enabled table has no `DETAIL` on a branch, for any role
- Where a statement is the first on its branch to write an inherited row, reads that row through a second reference to the table as well, and waited for another transaction that changed the row, both references read the changed row; on a plain table the second one reads the row of the statement's snapshot
- Under row-level security, `INSERT ... ON CONFLICT ... DO UPDATE` on a branch of a key that a deleted row had there asks the `WITH CHECK` of the role's `UPDATE` policies of the new row besides that of its `INSERT` policies, and raises `42501` where the two differ and the row fails the first
- Under row-level security, an `INSERT`, a `MERGE` that inserts or an `UPDATE` of a key column on a branch that gives a row the role's policy forbids raises `23505`, and not the policy's error, when a row the role cannot see holds that key
- Under row-level security, a write on a branch, by `merge` and `merge_from` of a branch too, can compute the expression of a unique index for rows the policies hide, with the `search_path` of the caller. A function in such an index should set its own `search_path`, with `pg_temp` last, or it can call a function that the caller made and hand it a hidden value. So can the functions that compare, order or hash the type of a column under a unique index or a foreign key that is not part of the primary key, where they are written in SQL or PL/pgSQL: `merge`, `merge_from` and `resolve` are not refused for such a column
- A write or a `FOR UPDATE` or `FOR NO KEY UPDATE` of several rows on a branch locks the rows it reaches in the order of the primary key before it writes the first, whichever order the statement names them in. A `MERGE` locks the rows that a `WHEN` changes and every inherited row that its `ON` matches. The rows are not locked in that order, and two transactions that each take their rows in the order of the keys can deadlock (`40P01`) where they do not on a plain table, where the statement copies every inherited row of the table (the two entries on that above), where a lock has `NOWAIT`, `SKIP LOCKED` or a `LIMIT` or is a `FOR SHARE` or `FOR KEY SHARE`, where a `MERGE` changes rows both with and without a match in the source or has a volatile function or a subquery that locks rows in the condition of a `WHEN MATCHED`, and where an upsert adds new keys beside keys that another transaction added after the statement began. Outside these cases a `FOR UPDATE` cursor takes all its locks when it is declared, not row by row at `FETCH`: the `DECLARE` waits for another transaction that holds any of the rows, and above `READ COMMITTED` it raises `40001` for any of them changed since the snapshot. On a plain table the `FETCH` that reaches the row waits or raises
- A read of a branch whose snapshot is older than a `merge` or `merge_from` that moved the branch raises `40001`, in `READ COMMITTED` too: a statement that began before the merge committed, and in a `REPEATABLE READ` transaction every later one. Run again, or in a new transaction, it succeeds
- An `INSERT ... ON CONFLICT DO NOTHING` on a branch locks the row it skips until its transaction ends; a plain table does not
- `REFRESH MATERIALIZED VIEW` in a session on a branch stores the rows of that branch in the view, which every session reads
- At most 64 databases of one server can write enabled tables, or make branches or tags, between two starts of the server. In the next one these get `53400`, a write on `main` too. A database gives up its place when it is dropped, not when its tables are disabled
- An `UPDATE` of a key column, or of a column that `ON UPDATE CASCADE` carries into a key column of another enabled table, holds back the other writes of its branch, on any table, until its transaction ends, and waits itself for the transactions that have written on the branch; a plain table holds back only writes of the same rows. A write that waited reads the branch as that transaction left it: it finds the row at its new key too, where a plain table leaves out a row that moved to a key while the statement waited. Of two transactions that each wrote on a branch and then each update a key, one ends with `40P01`. `COPY (a write) TO`, `EXPLAIN ANALYZE` of a write and `CREATE TABLE AS` with a write in `WITH` hold back the other writes of the branch in the same way when the write is of an enabled table, or of a view or a table with rules, which may reach one

## Running the tests

```sh
PG_CONFIG=/path/to/postgresql-18/bin/pg_config bash test/run.sh
```

[CONTRIBUTING.md](CONTRIBUTING.md) describes the tests.
