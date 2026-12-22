# pg_rowbranch

**This branch, `v0.2`, is under development. The released version is on [`main`](https://github.com/JoongHyuk-Shin/pg_rowbranch/tree/main).**

pg_rowbranch adds branches to the rows of ordinary PostgreSQL 18 tables. After `rowbranch.enable('accounts')`, a session picks a branch with `SET rowbranch.branch = 'feature'`, and plain SQL on `accounts` reads and writes that branch's rows only.

0.2 is a rewrite with a new storage structure: a trigger records the history of each enabled table, a branch is a point in that history plus a layer of the rows it changed, and the planner hook routes a session's statements to its branch. A database that uses 0.1 cannot be upgraded to this branch.

## What works

- `enable` and `disable`, by a superuser or the table's owner
- `create_branch`, `drop_branch` and `branches()`; a branch is made from `main` or from another branch, to any depth
- `SELECT`, `INSERT`, `UPDATE`, `DELETE`, `COPY ... FROM` and `INSERT ... ON CONFLICT` on the primary key, on a branch
- `UPDATE` of a key column on a branch: the row leaves its old key and is read at the new one. `diff` and `merge` see a delete and an insert, so a row that a branch and its parent each moved to a different key is at both keys after `merge`. A key that another row of the branch holds raises `23505`; two rows can take each other's key in one statement, which on `main` the table's own key refuses
- `diff`, `conflicts` and `merge` of a branch into the branch it was made from
- `create_tag`, `drop_tag` and `tags()`: a session on a tag reads every enabled table as `main` was at that moment
- `history(table, key)`: the row as each tag saw it, and as it is now
- Row-level security and table privileges for reads and writes on a branch
- The history and the layers of an enabled table belong to the table's owner and are kept in schema `rowbranch_storage`, which no role is granted: `ANALYZE`, `VACUUM` and `REINDEX` run the code of the table's types with the owner's rights, and the owner cannot add triggers or indexes of its own to them

## What does not work yet

These raise an error on a branch:

- A branch made from a tag
- `SELECT ... FOR UPDATE` and the other locking clauses
- `MERGE`, `INSERT ... ON CONFLICT` on another unique key, and `WHERE CURRENT OF`
- `UPDATE` of a key column with `RETURNING` of `old` values or of another table's columns, or with `SET (a, b) = (SELECT ...)`, or by the `DO UPDATE` of an `INSERT ... ON CONFLICT`
- `TABLESAMPLE`
- `diff`, `conflicts`, `merge` and `drop_branch` for a role that a row-level security policy applies to

These go through on a branch and differ from a plain table:

- A write on a branch is checked against the table's primary key, `NOT NULL` and the types of its columns. `CHECK`, unique and exclusion constraints, foreign keys and the table's triggers are not applied on a branch: `merge` into `main` writes the table itself, which applies them then and takes nothing of the merge when a row breaks one
- An `UPDATE` of a key column holds back the other writes of its branch, on any table, until its transaction ends, and waits itself for the transactions that have written on the branch; a plain table holds back only writes of the same rows. A write that waited finds the row at its new key, as on a plain table. Of two transactions that each wrote on a branch and then each update a key, one ends with `40P01`

## Build and test

```sh
make PG_CONFIG=/path/to/postgresql-18/bin/pg_config
PG_CONFIG=/path/to/postgresql-18/bin/pg_config bash test/run.sh
```

The server must load the library at start: `shared_preload_libraries = 'pg_rowbranch'`. [CONTRIBUTING.md](CONTRIBUTING.md) describes the tests.
