# How fast it is

What an enabled table costs: writes on `main`, writes and reads on a branch, drops and merges, and DDL beside branches.

- [Writes on main](#writes-on-main)
- [Writes on a branch](#writes-on-a-branch)
- [Unique indexes and exclusion constraints on expressions](#unique-indexes-and-exclusion-constraints-on-expressions)
- [Reads on a branch or a tag](#reads-on-a-branch-or-a-tag)
- [Planning on a branch](#planning-on-a-branch)
- [Drops and merges](#drops-and-merges)
- [Disk space](#disk-space)
- [Deciding conflicts](#deciding-conflicts)
- [Making and validating constraints](#making-and-validating-constraints)

## Writes on main

A statement that writes many rows on `main` takes longer than on a plain table, as each row is also recorded in the history. With both in memory, statements of 10,000 short rows took this many times as long as on a plain table:

| Statement | On `main` of an enabled table |
|---|---|
| `DELETE` | about nine to twelve times |
| `INSERT` | about one and a half to two times |
| `UPDATE` | up to about twice |

A write on `main` beside a branch or a tag also writes the history and its index. So where those do not fit in memory, reads from disk slow it sooner than they slow a write to a plain table.

## Writes on a branch

On a branch such a statement costs more, as a row it deletes or changes is written beside the table, with its index entries and a record of its own.

In statements of 10,000 short rows, with everything in memory, on a server with 12 CPUs, PostgreSQL 18.7 and `shared_buffers = 1GB`:

| Statement | On a branch, against a plain table |
|---|---|
| `DELETE` | 25 to 30 times as long, 8 to 10 microseconds a row. On `main` it took 3 to 4 microseconds. A plain table only marks the row |
| `INSERT` | about two and a half to four and a half times as long |
| `UPDATE` | about two and a half to four times as long |

Under a key `WITHOUT OVERLAPS` that is `NULLS NOT DISTINCT`, each row written on a branch with a NULL in the key reads the index of the key from end to end.

### The first job a worker takes from a queue

`SELECT ... FOR UPDATE SKIP LOCKED LIMIT 1` over a table of waiting jobs copies [every waiting job](reading-and-writing.md#inherited-rows-are-copied-to-be-locked) to the branch the first time. Other workers on the branch wait for that, also with `SKIP LOCKED`, until its transaction ends.

With 100,000 waiting jobs of about 100 bytes each the first statement on a branch took half a second and made the database 39 MB larger, and the later ones took 25 to 28 ms. On a plain table one took 0.6 to 0.7 ms. This was on a server with 12 CPUs, PostgreSQL 18.7 and `shared_buffers = 1GB`.

Take one job and commit before the workers of a branch start. A condition that reaches fewer rows copies fewer.

## Unique indexes and exclusion constraints on expressions

A write on a branch looks for its value in a copy of the index beside the table's history, so it does not slow as the history grows. An `UPDATE` or `DELETE` on `main` enters the old row in that copy.

A unique index on columns alone with a predicate has two such copies, one for writes and one for reads.

### Expressions that raise an error

The expression runs on the versions of rows that the history keeps, inside the index's predicate.

- Where it raises an error on a version that a branch reads, the index cannot be made
- Where it raises one on a version that no branch reads any more, the index is made. `CREATE INDEX CONCURRENTLY` then holds up writes to the table while it reads the history. As long as the history keeps the version, `REINDEX DATABASE` and a `VACUUM FULL` of the whole database raise that error. Once no branch and no tag needs it, `prune()` takes it out
- Where it raises one on a row that a branch left to the branches made from it when it took a merge, the index cannot be made either, even if each of them has written over that row
- Where a function in it was replaced and the new one raises an error on a row, an `UPDATE` or `DELETE` of that row on `main` fails, and so does a `TRUNCATE` there, where a plain table takes all three. They go through after a `DROP INDEX`, or once the function is what it was. The index can be made again when no branch reads a version it raises an error on

### Functions without a search_path

Where a function in such an index has no `search_path` of its own, some statements on `main` keep old rows without their values in the copy. From then on each row written on a branch under that index reads the history from end to end, and raises the error of an expression that raises one on a version kept there. [Functions that are handed hidden values](roles.md#functions-that-are-handed-hidden-values) lists these statements and says how to mend the index.

## Reads on a branch or a tag

A read of an enabled table on a branch or a tag uses the table's indexes as a read of a plain table does: for a condition, for a join and for the order of the rows. For each row of `main` that it meets it looks up whether the branch reads that row, and it adds the rows the branch reads in place of those it does not.

An index that is partial or on an expression, and not unique, is used only for the rows the branch has not changed. Those it has changed are all read each time, which is soon done for a few. Where one had changed 100,000 of 200,000 rows, `WHERE state = 'todo' ORDER BY id LIMIT 1` under an index `WHERE state = 'todo'` took 6 milliseconds on a laptop, and 0.1 on `main`. A plain index on the column serves the rows of the branch too.

Milliseconds for a statement on a table of 1,000,000 rows, on a server with 12 CPUs, PostgreSQL 18.7 and `shared_buffers = 2GB`, everything in memory. The table has an `integer` key, and since the branch was made 10,000 rows were changed on `main` and 10,000 others on the branch, both spread over the whole table:

| Statement | Plain table | On a branch |
|---|---|---|
| One row by its key | 0.01 | 0.12 |
| The first 20 rows in the order of the key | 0.02 | 0.19 |
| The 20 rows after a given key | 0.02 | 0.22 |
| The newest 20 rows, by an index on the time | 0.02 | 0.18 |
| The newest 10 rows of one customer, by an index on the customer | 0.02 | 0.23 |
| 101 rows by their keys, joined with their customers | 0.16 | 0.62 |
| `count(*)` of the table | 12.8 | 25.2 |
| A sum over the newest 14,400 rows | 0.9 | 1.7 |
| `UPDATE` of one row by its key | 0.02 | 0.21 |
| `INSERT` of one row | 0.02 | 0.17 |

Each time is the median of 15 runs and holds the planning of the statement. With a `uuid` key the statements that read few rows took as long on the branch, `count(*)` 38 and the sum 3.5 milliseconds.

Where the changed rows lie together at the start of an order, the first rows in that order take longer: with the first 10,000 keys changed on the branch the first 20 took about a millisecond, and three where they were changed on `main`.

A table that was never analyzed is planned badly on a branch as it is anywhere: the newest 10 rows of one customer took 54 milliseconds there and 47 on the plain table.

### Where a branch has changed most of a table

A read passes over each row of `main` that the branch has changed or deleted. Where that is most of them, it reads the table and the rows of the branch, and so do `ORDER BY` with `LIMIT`, `max` and `min`, which on a plain table stop at the first rows. It keeps the keys to pass over in memory, up to `work_mem` times `hash_mem_multiplier` for each of its processes, and takes longer where they do not fit.

Milliseconds on the same server with a `uuid` key, where the branch had changed all 1,000,000 rows:

| Statement | Plain table | On the branch | With `work_mem = 576kB` |
|---|---|---|---|
| One row by its key | 0.02 | 0.14 | 0.14 |
| The first 20 rows in the order of the key | 0.02 | 208 | 268 |
| The newest 20 rows | 0.02 | 208 | 269 |
| A sum over the table | 16 | 203 | 262 |
| The same under a condition that no index serves | 36 | 183 | 247 |
| A count of a fifth of the rows, by an index | 4 | 118 | 165 |
| A sum over the newest fifth | 8 | 114 | 158 |
| `count(DISTINCT ...)` of the customers | 30 | 279 | 353 |
| Sums in seven groups | 41 | 208 | 270 |

The same holds for a role that row-level security shows only rows the branch has changed: its first 20 rows took 336 milliseconds, where the branch had changed the half of the table that the role reads.

Right after so large a change some reads of the branch take two to three times as long as they do once autovacuum has been at the rows it wrote. Where autovacuum is off, a `VACUUM (ANALYZE)` of the whole database by the owner of the table does the same.

## Planning on a branch

A session plans its first statement of each kind on a branch in some milliseconds more than on a plain table, and again after a branch is made or dropped.

A statement that is sent as text is planned each time, as on a plain table. On a branch the planning takes most of the time of a read of one row by its key, and a prepared statement or one in a PL/pgSQL function, whose plan the session keeps, takes a fraction of it.

It keeps 18 to 21 kB for each branch and table it has read together, and about 75 kB more once it has written there, until a branch is made or dropped or the session ends.

## Drops and merges

`drop_branch`, `drop_tag`, `merge` and `merge_from` take longer the longer the histories of the enabled tables are, also those of tables that nothing was changed in: to find [the versions to delete](tags-and-history.md#which-calls-delete-old-versions) they read each history once from end to end.

How many branches and tags there are adds little to that, except where many were made while an older transaction that writes was open: each version that a statement of its own made or ended meanwhile is then compared with each of them.

On a server with 12 CPUs, PostgreSQL 18.7 and `shared_buffers = 1GB`, a history of 1,000,000 versions that a branch or a tag still reads adds about 30 ms to a drop and to a `merge_from` that `main` takes, and 64 to 88 ms to one that a branch takes from `main`. A call that deletes 1,000,000 versions takes 0.2 to 1.1 seconds.

A `merge_from` that a branch takes from `main` takes longer the more rows the branch itself has changed, also where `main` changed only a few since the last one. On the same server, where a branch had changed 300,000 of 900,000 rows, taking one row took 1.8 seconds and taking 100,000 took 3.1. Where another branch had been made from that branch since its last `merge_from`, taking one row took about 4 seconds, as all rows the branch has changed are then copied.

The first of these calls after rows were loaded into `main`, or passed through it, with no branch and no tag deletes a version for each row of it, and writes WAL for each. `prune()` right after the load takes that on instead.

A merge that deletes many rows wants an index on the columns that reference them, as a plain `DELETE` does: without one each deleted row reads the referencing table from end to end.

A call that deletes versions of a table counts as a write to that table: until its transaction ends, an `ALTER TABLE` or `CREATE INDEX` of it in another session waits.

A write on `main` goes past it, unless it changes a row at the very moment that such a call, or `prune()`, deletes the version kept of that row. Then it waits for the transaction of the call, and where that one goes on to write the same row, one of the two fails with a deadlock (`40P01`).

## Disk space

Making a branch or a tag takes no space. A row that a branch changes takes several times its own size in schema `rowbranch_storage`: the row, its version in the history and their indexes. This is the size of that schema for a table of 100,000 rows, 14 MB with its key:

| After | MB |
|---|---|
| A branch changed half the rows | 26 |
| Five rounds in which `main` changes 1,000 rows, the branch calls `merge_from('main')`, and `VACUUM` runs | 17 after each |
| The same, where the branch also changes its half again in each round | 20 to 22 |
| The same without a `VACUUM` | 46, 62, 79, 95 |
| Rounds with `VACUUM` in which `main` changes the rows that the branch changed, in another column | 56 to 59 |
| `drop_branch` and `prune()` after the first five rounds | 17 |
| A `VACUUM` after that | 4 |
| `VACUUM FULL`, or `disable` | less than 1 |

So while autovacuum keeps up, rounds over the same rows stay at one size, and a round adds the rows that the branch had not changed before. A tag adds the old version of each row that `main` changes after it, until the tag is dropped.

`drop_branch`, `merge` and `prune()` free space for new versions once a `VACUUM` has run, and that gives the system back only the empty end of each file. `VACUUM FULL` of the whole database, by the owner of the table, gives back the rest. It can run beside branches and keeps them, and holds up every read and write of a table while it is at it.

## Deciding conflicts

`resolve(branch, keep)`, which decides every row that is left, and `resolve_rows`, which decides those it is given, take a small fraction of the time of a call for each row, and the more so in a session on a branch.

## Making and validating constraints

Making or validating a unique index, a `CHECK` or a `NOT NULL` asks every branch about its rows, so the statement takes longer with each branch.

- For a `NOT NULL` that is about the rows the branch reads apart from `main`: its own, and those `main` has changed since
- A unique index and a `CHECK` ask about those rows alone in a table of more than 5,000 rows of which they are less than about an eighth, and otherwise read the whole table once for the branch. A `CHECK` also reads it whole for the one branch that reads the fewest rows apart
- A foreign key and an exclusion constraint always read it whole

A unique index reads the whole table for each branch as well where it

- is `NULLS NOT DISTINCT`,
- has both an expression and a `WHERE`,
- uses a function, an operator or a type PostgreSQL does not come with,
- or is made without `CONCURRENTLY` on a table updated while an older transaction was open.

So does a `CHECK` on a table whose primary key was made that way or is `WITHOUT OVERLAPS`.

`ADD CHECK` and `SET NOT NULL` block every read of the table until they end. Adding the constraint `NOT VALID` and validating it afterwards blocks no read on `main`.

Adding an exclusion constraint or a key `WITHOUT OVERLAPS` compares each row that a branch reads differently from `main` with every row of the branch. So where a branch differs in most of a large table it takes far longer than adding a unique constraint does.
