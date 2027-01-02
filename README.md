# pg_rowbranch

![An agent's UPDATE, INSERT and DELETE go to its own branch, then are reviewed and merged into main](docs/images/branch.png)

pg_rowbranch adds branches to the rows of ordinary PostgreSQL tables. After `rowbranch.enable('accounts')`, a session picks a branch with `SET rowbranch.branch = 'feature'`, and plain SQL on `accounts` reads and writes that branch's rows only.

## A short example

```sql
CREATE TABLE prices (item text PRIMARY KEY, price int);
INSERT INTO prices VALUES ('tea', 4), ('coffee', 5);
SELECT rowbranch.enable('prices');
SELECT rowbranch.create_branch('sale');
SET rowbranch.branch = 'sale';
UPDATE prices SET price = 3 WHERE item = 'tea';
RESET rowbranch.branch;
SELECT * FROM prices ORDER BY item;
SELECT pk, op, new_row FROM rowbranch.diff('sale');
SELECT rowbranch.merge('sale');
SELECT * FROM prices ORDER BY item;
SELECT rowbranch.drop_branch('sale');
```

The first `SELECT` on `main` still shows tea at 4. `diff` shows what the branch changed, and after the merge `main` has it. `psql -q -A -t` prints this, besides empty lines:

```text
coffee|5
tea|4
{"item": "tea"}|update|{"item": "tea", "price": 3}
1
coffee|5
tea|3
```

## Does it fit?

What you get: branches of rows inside one database, to any depth. Making one copies no rows. A session on a branch uses ordinary SQL, and the table's [constraints, foreign keys and triggers](docs/constraints-and-triggers.md) and its [row-level security](docs/roles.md#row-level-security) apply to what it reads and writes there. Each page below says where that differs from a plain table.

What decides against it:

- It needs PostgreSQL 18 or 19, a library in `shared_preload_libraries`, and a superuser to create the extension. See [Installation](#installation)
- A table needs a primary key. A partitioned table, a partition and a table with inheritance children cannot have branches. See [Tables that enable refuses](docs/enabling-tables.md#tables-that-enable-refuses)
- Rows have branches, the schema has none: an `ALTER TABLE` reaches every branch and tag. See [Schema changes and migrations](docs/schema-changes.md)
- A sequence and a table that is not enabled are the same for every branch. See [What every branch shares](docs/reading-and-writing.md#what-every-branch-shares)
- A merge compares values: two sides that each add 10 to one balance end with one 10, unless the column has the rule `'sum'`. See [Columns that add up](docs/merging.md#columns-that-add-up)
- A merge looks for conflicts row by row: two branches that each change another row can together break a rule that no constraint holds. See [Rules over several rows](docs/merging.md#rules-over-several-rows)
- A merge does not fire the table's triggers for the rows it carries over. See [Triggers and rules in merge, merge_from and resolve](docs/constraints-and-triggers.md#triggers-and-rules-in-merge-merge_from-and-resolve)
- A tag cannot be written, and no branch can be made from one. See [Tags](docs/tags-and-history.md#tags)
- A write of many rows takes longer than on a plain table, on `main` too, and a read of one row by its key on a branch takes about 0.1 milliseconds longer. A read of a branch that has changed most of a table can take many times as long as on a plain one. See [How fast it is](docs/performance.md)
- `pg_dump` and `pg_upgrade` do not carry branches and tags, and logical replication carries the rows of `main`. `pg_basebackup` and a standby carry all of them. See [Backup, upgrade and replication](docs/operations.md)

## Where to find what

| What you are doing | Page |
|---|---|
| Installing it | [Installation](#installation) |
| Trying it once from beginning to end | [Walkthrough](#walkthrough) |
| Looking up a function or an error code | [Reference](#reference) |
| Making a table ready for branches, or a plain one again | [Enabling tables](docs/enabling-tables.md) |
| Working on a branch every day: statements, locks, several sessions | [Reading and writing on a branch](docs/reading-and-writing.md) |
| Looking at changes, deciding conflicts, merging | [Changes, conflicts and merging](docs/merging.md) |
| Keeping an old state, seeing a row over time, deleting old versions | [Tags, history and old versions](docs/tags-and-history.md) |
| Changing the schema, running migrations, using Alembic | [Schema changes and migrations](docs/schema-changes.md) |
| Holding a program to one branch, granting rights, row-level security | [Roles, privileges and row-level security](docs/roles.md) |
| Checking what a constraint, a foreign key or a trigger does on a branch | [Constraints, foreign keys and triggers](docs/constraints-and-triggers.md) |
| Dumping, upgrading, replicating, partitions | [Backup, upgrade and replication](docs/operations.md) |
| Finding out what it costs | [How fast it is](docs/performance.md) |

An error code in backticks, such as `40001`, is the SQLSTATE of the error. Searching the `docs` folder for it finds what raises it.

## Installation

### Docker

```sh
docker run -d --name rowbranch -e POSTGRES_PASSWORD=test joonghyuk/pg_rowbranch:pg18
docker exec -it rowbranch psql -U postgres
```

This is the [official PostgreSQL image](https://hub.docker.com/_/postgres), for amd64 and arm64, with the extension installed and its library loaded at start. `CREATE EXTENSION pg_rowbranch` then makes the calls in a database. `pg18` and `pg19` follow the newest release of pg_rowbranch, and a tag such as `0.3.0-pg18` names one release. A data directory that another image made needs the `shared_preload_libraries` line below.

### Homebrew

On macOS, for the PostgreSQL 18 of Homebrew:

```sh
brew install postgresql@18 JoongHyuk-Shin/tap/pg_rowbranch
```

Then add the `shared_preload_libraries` line below and restart the server.

### From source

pg_rowbranch needs PostgreSQL 18 or 19 with its server headers (on Debian and Ubuntu, the `postgresql-server-dev-18` or `postgresql-server-dev-19` package) and a C compiler. `make` uses the `pg_config` found on `PATH`, or the one that `PG_CONFIG` names:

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

Name it ahead of `pg_stat_statements`, which otherwise lists the extension's own statements as the session's. What happens on a server that does not load it is under [A server that does not preload the library](docs/operations.md#a-server-that-does-not-preload-the-library).

Then, in each database that should have branches:

```sql
CREATE EXTENSION pg_rowbranch;
```

0.2 is a rewrite with a new storage structure: a trigger records the history of each enabled table, a branch is a point in that history plus a layer of the rows it changed, and the planner hook routes a session's statements to its branch. A database that uses 0.1 cannot be upgraded to it. [CHANGELOG.md](CHANGELOG.md) names the steps to take before installing it.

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

[Migrations](docs/schema-changes.md#migrations) and [A role that writes on one branch](docs/roles.md#a-role-that-writes-on-one-branch) go on from here with examples of the same kind.

## Reference

`rowbranch.branch` is the branch or tag whose rows the session reads and writes. Empty, the default, it means `main`. Any role may set it.

All functions are in schema `rowbranch`.

### Functions

| Function | Returns | What it does |
|---|---|---|
| `enable(tbl regclass)` | `void` | Lets a table have branches. It keeps its name and its rows, which are those of `main`. It needs a primary key, and it cannot be a partition or have inheritance children. See [Enabling tables](docs/enabling-tables.md) |
| `disable(tbl regclass)` | `void` | Takes that back, once there is no branch and no tag |
| `prune(tbl regclass)` | `bigint` | Deletes the versions of rows of an enabled table that no branch and no tag reads any more, and says how many. See [prune](docs/tags-and-history.md#prune) |
| `prune()` | `bigint` | The same for every enabled table the role owns |
| `create_branch(branch text, source text DEFAULT 'main')` | `void` | Makes a branch of the rows that `source` holds now. No rows are copied |
| `drop_branch(branch text)` | `void` | Drops a branch with the rows it changed |
| `branches()` | `TABLE (name text, parent text)` | The branches, `main` included, and the branch each was made from |
| `diff(branch text)` | `TABLE (tbl regclass, pk jsonb, op text, old_row jsonb, new_row jsonb)` | The rows that a branch changed, with the row [the two branches last had in common](docs/merging.md#what-diff-shows) as `old_row` |
| `merge(branch text)` | `bigint` | Applies a branch's changes to the branch it was made from. See [Changes, conflicts and merging](docs/merging.md) |
| `conflicts(branch text)` | `TABLE (tbl regclass, pk jsonb, base_row jsonb, branch_row jsonb, parent_row jsonb, columns text[])` | The rows that both sides of that merge changed differently |
| `merge_from(branch text)` | `bigint` | Takes the changes of `branch` into the session's branch |
| `conflicts_from(branch text)` | `TABLE (tbl regclass, pk jsonb, base_row jsonb, session_row jsonb, branch_row jsonb, columns text[])` | The rows in conflict between the session's branch and `branch` |
| `decided_from(branch text)` | the same and `decision text` | The rows that `'mine'` or `'refused'` keeps out of the next merge, and which of the two |
| `resolve(branch text, tbl regclass, pk jsonb, keep text)` | `void` | Decides a row in conflict: `'mine'`, `'theirs'`, `'refused'` or `'undecided'`. `'refused'` leaves the whole row out of the merge, also one that `branch` alone changed. See [Deciding conflicts](docs/merging.md#deciding-conflicts) and [Refusing a change](docs/merging.md#refusing-a-change) |
| `resolve(branch text, tbl regclass, pk jsonb, keep text, session_row jsonb, branch_row jsonb)` | `void` | The same, if the two rows are still those that `conflicts_from` listed |
| `resolve_rows(branch text, tbl regclass, pks jsonb[], keep text)` | `bigint` | Does for many rows of a table what `resolve` does for one, for all of them or for none. See [Deciding many rows of a table](docs/merging.md#deciding-many-rows-of-a-table) |
| `resolve(branch text, keep text)` | `bigint` | Decides every row that `conflicts_from` still lists. `'refused'` refuses every row that `branch` changed. `'undecided'` is taken for single rows and in `resolve_rows` only. See [Deciding all of them at once](docs/merging.md#deciding-all-of-them-at-once) |
| `set_merge_rule(tbl regclass, column_name name, rule text)` | `void` | `'mine'` [takes a column out of conflicts](docs/merging.md#columns-that-never-clash), `'sum'` [adds up what both sides changed in it](docs/merging.md#columns-that-add-up), and NULL takes the rule back |
| `merge_rules()` | `TABLE (tbl regclass, column_name name, rule text)` | The columns that have a rule |
| `bind_role(role regrole, branch text)` | `void` | Lets a role write enabled tables on that branch only. See [A role that writes on one branch](docs/roles.md#a-role-that-writes-on-one-branch) |
| `unbind_role(role regrole)` | `void` | Takes that back |
| `unbind_role_by_name(role name)` | `void` | Takes back a binding that goes by a name, also while no role has it. The name is written as `bound_roles()` shows it, without quoting |
| `bound_roles()` | `TABLE (role name, branch text, goes_by_name boolean)` | The roles that are bound, each with its branch. `goes_by_name` is true where only the name is known, see [When the role is renamed or dropped](docs/roles.md#when-the-role-is-renamed-or-dropped) |
| `create_tag(tag text)`, `drop_tag(tag text)` | `void` | Names what `main` holds now, and drops such a name |
| `tags()` | `TABLE (name text, taken_at timestamptz, taken_by name)` | The tags |
| `history(tbl regclass, pk jsonb)` | `TABLE (tag text, taken_at timestamptz, taken_by name, row_seen jsonb)` | One row as each tag saw it and as `main` has it now |

### Errors

| Error | Meaning |
|---|---|
| `RB400` | The call is not allowed in the current state or for these arguments, such as `enable` of a table without a primary key |
| `RB404` | There is no branch or tag of that name |
| `RB409` | The merge stopped because both sides changed the same rows differently, or one changed a row again that the other had refused. It changed nothing |
| `RB412` | `resolve` was given rows that are not the ones in conflict now. It changed nothing |

## Running the tests

```sh
PG_CONFIG=/path/to/postgresql-18/bin/pg_config bash test/run.sh
```

[CONTRIBUTING.md](CONTRIBUTING.md) describes the tests.
