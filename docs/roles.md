# Roles, privileges and row-level security

How to hold a role to one branch, what a role has to be granted, what row-level security does to the calls, and which functions need a `search_path` of their own.

- [A role that writes on one branch](#a-role-that-writes-on-one-branch)
- [Privileges](#privileges)
- [Row-level security](#row-level-security)
- [Writes of a role under row-level security](#writes-of-a-role-under-row-level-security)
- [Writes with the rights of another role](#writes-with-the-rights-of-another-role)

## A role that writes on one branch

`rowbranch.branch` is a setting any role may change. `bind_role` holds a role to one branch whatever it is set to, so that a program writes there and another role decides what is merged. The blocks go on from the [walkthrough](../README.md#walkthrough), in the same way.

```sql
SELECT rowbranch.enable('accounts');
SELECT rowbranch.create_branch('agent1');
CREATE ROLE agent LOGIN;
GRANT SELECT, INSERT, UPDATE, DELETE ON accounts TO agent;
SELECT rowbranch.bind_role('agent', 'agent1');
ALTER ROLE agent SET rowbranch.branch = 'agent1';
```

The last line is where the sessions of `agent` start. It binds nothing.

```sql
SET ROLE agent;
SET rowbranch.branch = 'agent1';
UPDATE accounts SET balance = 0 WHERE id = 3;
SET rowbranch.branch = 'main';
UPDATE accounts SET balance = 0 WHERE id = 1;
SELECT * FROM accounts ORDER BY id;
```

```text
ERROR:  42501
1|Ana|90
3|cy|75
```

```sql
SELECT pk, op, new_row FROM rowbranch.diff('agent1');
SELECT rowbranch.merge('agent1');
```

```text
{"id": 3}|update|{"id": 3, "owner": "cy", "balance": 0}
1
```

### Functions for a bound role

A bound role needs no function to read and write its branch. To see its changes, take those of `main` and decide conflicts by itself, it needs these:

```sql
GRANT USAGE ON SCHEMA rowbranch TO agent;
GRANT EXECUTE ON FUNCTION rowbranch.diff(text), rowbranch.merge_from(text), rowbranch.conflicts_from(text),
  rowbranch.decided_from(text), rowbranch.resolve(text, regclass, jsonb, text), rowbranch.resolve_rows(text, regclass, jsonb[], text) TO agent;
```

`merge_from` asks for the right to write every table that `main` changed. A role that may only read one of them, such as [a log](constraints-and-triggers.md#a-log-that-a-trigger-writes) that a `SECURITY DEFINER` trigger fills, gets `42501`, and another role has to call `merge_from` in a session on that branch.

### What a bound role cannot do

These raise `42501` for a bound role and change nothing:

- A statement that needs `INSERT`, `UPDATE`, `DELETE` or `TRUNCATE` on an enabled table, on any other branch. `SELECT ... FOR UPDATE` and the other row locks, `COPY ... FROM` and `EXPLAIN` of such a statement are included. What counts is the branch the statement was planned for, which is where it writes, also when it changes `rowbranch.branch` while it runs
- An `UPDATE`, a `DELETE`, a `MERGE` that does either or a row lock of a table that is not enabled and has an enabled table as an inheritance child, without `ONLY`: it reaches the rows of the child on `main`
- A write to a table that the extension keeps in the schemas `rowbranch` and `rowbranch_storage`, `TRUNCATE` included, on every branch
- A write to a table that is not enabled, on any branch, when it deletes a row, or changes its key, and the action of a foreign key (`CASCADE`, `SET NULL` or `SET DEFAULT`) then goes to an enabled table, directly or through rows of other tables, whether or not a row there references it: such an action writes on `main`
- `merge`, `drop_branch`, `create_branch`, `create_tag`, `drop_tag`, `prune`, `bind_role`, `unbind_role` and `unbind_role_by_name`, also with `EXECUTE` on them, and `merge_from`, `resolve` and `resolve_rows` in a session on another branch

### What a bound role can still do

- It reads every branch and tag as before
- `LOCK TABLE` goes through as it is granted
- The functions that only read work as they are granted
- It writes live data in the ways [listed below](#ways-to-live-data-that-stay-open)
- A bound role that owns an enabled table can alter or drop it and set its merge rules, for all branches. With `USAGE` on schema `rowbranch_storage` it can change what the extension keeps for the table. Bind a role that owns none

### Which role a write counts for

The binding counts for the role that is asked for the right to write.

- A role with the privileges of a bound role, as a member that inherits them, is held too
- One that has the privileges of two roles bound to different branches writes on none
- A view, a rule or a `SECURITY DEFINER` function of another role writes with that role's rights and is held by that role's binding only
- So is a statement after `SET ROLE` to a role that the bound one is a member of
- A superuser is not held and cannot be bound

### Foreign key actions, triggers and rules of a bound role

The action of a foreign key is asked as the statement that set it off, through any number of tables and whoever owns them.

The triggers and rules that run for the rows it changes have the rights of the owner of the table and are asked as that role, and as the statement too where another role gave it. The statement of a rule is asked whether or not it finds a row. So a delete by any role is refused when it reaches a table of a bound role and a trigger there writes on another branch.

A view or a `SECURITY DEFINER` function that a trigger uses there writes with the rights of its owner, as elsewhere.

Triggers that are deferred are told apart by the owner of the table only. Once such an action of a bound role has changed a row of a table whose owner is another role, every deferred trigger that runs as that owner in the same transaction is asked as the bound role too, also one set off by a `SECURITY DEFINER` function.

About the action of a foreign key the statement is asked as a whole. A delete through a view of another role, which goes through alone, is refused when the same statement also writes a table with the rights of the bound role. So is a delete by any role, when a rule on a table of the bound role that it reaches writes a table that a foreign key references, and a later action or trigger of the same statement writes on `main`.

### Ways to live data that stay open

In these ways a bound role can still change what sessions on `main` read:

- A write to a table that is not enabled goes through on every branch, but for [those that reach an enabled one](#what-a-bound-role-cannot-do), also by a trigger or a rule of an enabled table, as one that keeps a log. A table that a migration made is such a table until `enable` is called for it
- `setval` and `nextval` change a sequence for every branch
- A large object that the role may write changes for every branch
- `REFRESH MATERIALIZED VIEW` in a session on the branch stores the rows of the branch in the view, for every session. It takes `MAINTAIN` on the view
- After `SET ROLE` to a role that the bound one is a member of, the binding of that role counts. `GRANT app TO agent WITH SET FALSE` keeps the bound role from it
- In a session on `main`, a view, a rule or a `SECURITY DEFINER` function of another role writes there with the rights of that role
- In a restored database each table is an ordinary one [until `enable` is called for it again](#when-the-branch-is-dropped-or-the-database-restored): call it before the role connects
- `TRIGGER` on a table lets a role run its code in the statements of other roles, and no binding holds it there: do not grant it to a bound role
- `REFERENCES` on a table of another role does so too, where the bound role may create a table and a type. A foreign key that is `INITIALLY DEFERRED` runs a cast function of the bound role at the commit with the rights of the referenced table's owner, and what it writes goes to `main`
- What a subscription applies is not asked: one with `run_as_owner = true` that a bound role owns writes to `main`
- A role that owns an enabled table can alter or drop it
- On a server that does not preload the library a bound role can still lock rows on `main` with `SELECT ... FOR UPDATE`, and a role that was granted `DELETE` or `TRUNCATE` on `rowbranch.role_bindings` can empty it

This lists the tables that are not enabled and that `agent` has a privilege to write. One that it writes through a view or a function of another role is not in the list:

```sql
SELECT c.oid::regclass
  FROM pg_class c
 WHERE c.relkind IN ('r', 'p', 'f') AND c.oid NOT IN (SELECT relid FROM rowbranch.enabled)
   AND c.relnamespace NOT IN ('pg_catalog'::regnamespace, 'information_schema'::regnamespace, 'rowbranch'::regnamespace, 'rowbranch_storage'::regnamespace)
   AND (has_any_column_privilege('agent', c.oid, 'INSERT, UPDATE') OR has_table_privilege('agent', c.oid, 'DELETE, TRUNCATE'));
```

### Binding and unbinding

`bind_role`, `unbind_role` and `unbind_role_by_name` are for superusers and roles that were granted `EXECUTE` on them. `bound_roles()` shows the bindings to every role that is granted it.

A second `bind_role` replaces the first.

All three count for every statement that starts after they commit, in sessions, transactions and prepared statements that are open already too. A statement that is running, and a cursor that is open, go on, and a trigger that an earlier action of a foreign key left deferred is asked as the owner of its table alone.

### When the branch is dropped or the database restored

A binding names the branch. After `drop_branch` the role writes nowhere, until a branch of that name is made or the role is bound to another.

`pg_dump` carries the bindings and not the branches, so the role writes on no enabled table of the restored database until then. A restored table is an ordinary one until `enable` is called for it again, and the role can write it meanwhile.

### When the role is renamed or dropped

A binding follows its role when that is renamed, also from another database.

When the role is dropped, or does not exist where the dump is restored, the binding goes by a name, which `bound_roles()` shows in `goes_by_name`, and holds whatever role has that name. So a role that is dropped and made again under that name is still bound. Call `bind_role` for that role then: a binding that goes by a name is lost to a role that is renamed.

The name is the one the role had when `bind_role` was last called, for this role or another, and not the one it was dropped under. So when a bound role is renamed and dropped, a role made under its last name is not bound, and one that has or takes its old name is, though nobody bound it: `goes_by_name` shows that too. Call `bind_role` for a bound role after it is renamed, and its binding goes by the new name.

`unbind_role_by_name` takes a binding that goes by a name back, and leaves one that holds a role of the same name.

## Privileges

A role that is no superuser needs `USAGE` on schema `rowbranch`, which lets it call `enable`, `disable`, `prune` and `set_merge_rule` for a table it owns, and `EXECUTE` on each of the other functions it calls:

```sql
GRANT USAGE ON SCHEMA rowbranch TO dev;
GRANT EXECUTE ON FUNCTION rowbranch.create_branch(text, text), rowbranch.drop_branch(text), rowbranch.branches(),
  rowbranch.diff(text), rowbranch.conflicts(text), rowbranch.merge(text), rowbranch.conflicts_from(text), rowbranch.merge_from(text),
  rowbranch.decided_from(text), rowbranch.resolve(text, regclass, jsonb, text), rowbranch.resolve(text, regclass, jsonb, text, jsonb, jsonb), rowbranch.resolve(text, text),
  rowbranch.resolve_rows(text, regclass, jsonb[], text),
  rowbranch.create_tag(text), rowbranch.drop_tag(text), rowbranch.tags(),
  rowbranch.history(regclass, jsonb), rowbranch.merge_rules() TO dev;
```

`SELECT relid FROM rowbranch.enabled`, which [lists the enabled tables](enabling-tables.md), needs `GRANT SELECT (relid) ON rowbranch.enabled TO dev` besides.

### Rights on the tables

Plain SQL on a branch needs no grant besides those on the table. The rows are read there as the table's owner, so an owner who revokes their own `SELECT` on the table makes it unreadable on branches for every role.

The functions ask for the role's own rights on the tables whose rows they read or write, for a branch those of which it holds changed rows. Where the role may not read every column of a table, they ask also when the branch holds only rows equal to those it was made from: the answer would otherwise tell whether a value written there is the one the role may not read.

- `merge` needs `SELECT` on a table besides the rights for what it writes there: it compares the branch's rows with the rows it merges into
- `merge_from` of the branch the session's branch was made from needs the rights the same writes would need on the branch
- An insert under a foreign key puts the row it references on the branch. So a role that merges such inserts needs `SELECT` on the referenced table too, and one that drops the branch needs `SELECT` or `DELETE` there
- `conflicts_from`, `decided_from` and `conflicts` need `SELECT` also on the tables whose rows reference a row in conflict that one side deleted, where they list those rows

### Rights that are not asked for

For a branch that holds no changed row there is no table to ask about: a role with `EXECUTE` and nothing else can drop such a branch, whoever made it, and move it to the rows of now with `merge`.

`drop_tag` asks for no right on a table, so with `EXECUTE` on it a role can drop any tag.

### The role that creates the extension

The role that creates the extension has to stay a superuser. If it loses that, reads and writes on a branch, `create_branch`, `diff`, `merge` and `drop_branch` go on working. `enable`, `disable`, `ALTER TABLE ... ADD COLUMN` and `CREATE INDEX` of a table of another role raise `must be owner of table` until it is a superuser again.

The extension runs PL/pgSQL bodies of its own as this role, and the functions of its DDL event triggers run in the session of whichever role runs the statement. So the role is to be trusted as a superuser is, whether or not it still holds that. A role that is made the owner of schema `rowbranch` is to be trusted the same.

### Who can reach the storage

The history and the layers of an enabled table belong to the table's owner and are kept in schema `rowbranch_storage`, which no role is granted. `ANALYZE`, `VACUUM` and `REINDEX` run the code of the table's types with the owner's rights, and the owner cannot add triggers or indexes of its own to them.

A role with `pg_read_all_data` or `pg_write_all_data` reaches these tables directly, where the policies of the enabled table do not apply.

## Row-level security

Row-level security and table privileges hold for reads and writes on a branch.

A policy that reads `rowbranch.branch` does not hold a role to a branch. The policy is computed while the statement runs, and the statement writes on the branch it was planned for. So a statement that changes the setting as it runs satisfies the policy and writes on the other branch. [`bind_role`](#a-role-that-writes-on-one-branch) holds a role to one.

The rest of this section is about calls of a role that row-level security applies to.

### What the calls show

`diff`, `conflicts`, `conflicts_from` and `decided_from` leave out a row when the role's policies hide one of the versions they would show, and `history` shows such a version as NULL.

A policy that reads another enabled table reads it on the session's branch in `diff`, `conflicts`, `conflicts_from`, `decided_from`, `history` and `resolve`, on the branch that is written, as it was before the call, in `merge` and `merge_from`, and on the dropped branch in `drop_branch`. So a permission that was withdrawn on `main` goes on counting for `diff` and `history` in a session on an older branch, also for rows written after that.

`diff`, `conflicts`, `conflicts_from` and `history` do not say that they left rows out: that would tell the role about rows its policies hide. With `SET row_security = off` they raise `42501` instead, where a policy applies to the role on a table they would show rows of, so a call that answers has left out nothing.

A role that can write over a row its `SELECT` policies hide, by its `UPDATE` policies or by those for `DELETE` and `INSERT`, can still learn whether the row already held the values it wrote: a row written on a branch with the values it had is no change, and the answer of `merge`, `merge_from` or `drop_branch` shows that.

### A policy for the role that reviews

A role that reviews and merges a branch needs policies that show it every row. One that looks for the parent of a row does not, though the role may see every parent:

```sql
CREATE POLICY of_an_order ON lines USING (EXISTS (SELECT FROM orders WHERE orders.id = order_id));
```

A branch inserts order 3 with a line and deletes order 2 with its line. In a session on `main` the policy finds no order 3, and on the branch no order 2:

- `diff` leaves out the line of order 3 in the first session, and that of order 2 in the second
- `merge` raises `42501`
- a line that both sides changed, and whose order one of them deleted, is not listed by `conflicts_from`, and `merge` raises `RB409` also after every listed row is decided
- a merge that a line without its order stops says that there is one, and not which

Give the role a policy of its own beside it:

```sql
CREATE POLICY reviewed ON lines TO reviewer USING (true);
```

### When merge, merge_from and resolve go through

`merge`, `merge_from` and `resolve` raise `42501` and change nothing where the role's policies would refuse its own `INSERT`, `UPDATE` or `DELETE` of one of the rows. `merge` and `merge_from` ask the policies about every row before they write the first, and act on that one answer.

So a policy that looks for the parent of a row refuses one whose parent comes with the same call: the role can insert an order and then its line, and cannot merge a branch that did. [A policy for the role that reviews](#a-policy-for-the-role-that-reviews) lets it.

A branch on which the role deleted a row that hidden rows reference cannot be merged by it, although its own `DELETE` does the same on `main`: the call raises `42501` for the rows that `ON DELETE` changed on the branch, and `23503` for ones inserted on `main` since.

`merge`, and `merge_from` of a branch, raise `42501` for a row inserted on the branch that the role could insert but not read, where the table has a generated column, a `CHECK` constraint, or an index with an expression or a predicate: writing the row would compute these from hidden values.

`merge`, and `merge_from` of a branch, raise `40001` and change nothing where another transaction changes one of the rows during the call. Run again, they ask the policies about the row as it is then.

`merge_from` of the branch the session's branch was made from computes the expressions and predicates of unique indexes under the search path `pg_catalog, pg_temp`, so a function in one of them that finds another function or a type through the search path raises an error. In a session with temporary tables or types, the call raises `0A000` for a table with such an index that uses a function, an operator or a domain that is not built in.

### Conflicts in rows the role cannot see

A row that both sides changed raises `RB409` when the policies hide one of its versions, also where the two sides are equal or could be combined, so that the answer says nothing about the hidden values. The row is not listed, and is no row in conflict for `resolve`, whatever rows it is given. The `HINT` says that there is such a row, and not which or how many. What another role decided about it does not count for this one. One that both sides deleted is no conflict, and is not counted.

A row that one side alone changed and another role [refused](merging.md#refusing-a-change) stays out of this role's merges too, and is listed nowhere for it. Once it changed again, `merge` and `merge_from` raise `RB409`.

In the same way a merge that keeps a row one side deleted raises `RB409` for a role that cannot see one of the rows that were deleted or changed with it: a role that sees them has to decide them and merge.

### Decisions

`resolve` with `'mine'` or `'refused'` writes nothing to the table, so it goes through for a row of `b` that only the `WITH CHECK` of an `UPDATE` policy would keep from the role, where `'theirs'` raises `42501`.

`'undecided'` takes a decision back only while the row is in conflict, or changed where it was refused: once that has ended it raises `RB400`, where a role without policies can still take the decision back.

### drop_branch

`drop_branch` raises `42501` unless the role has `DELETE` on every table the branch changed, and its `DELETE` policies reach every row the branch inserted or updated there, and where the role may not read every column of the table also every row a foreign key locked on the branch. `SELECT` policies and rows the branch deleted are not asked about.

### Policies and key types that the calls refuse

`history`, `diff`, `conflicts`, `conflicts_from`, `decided_from`, `resolve`, `merge`, `merge_from` and `drop_branch` raise an error for a role whose policies on a table they read or write name a system column of it, such as `tableoid`.

`history`, `diff`, `conflicts`, `conflicts_from`, `decided_from`, `resolve` and `drop_branch` raise an error for a role whose policies on a table they read have a subquery with `FOR UPDATE` or another row lock.

`history`, `diff`, `conflicts`, `conflicts_from`, `decided_from`, `resolve`, `merge`, `merge_from` and `drop_branch` raise an error where both of these hold for a table they read or write:

- row-level security applies to the role on it, or the role lacks `SELECT`, `INSERT`, `UPDATE` or `DELETE` on it
- its primary key has a type that is compared, ordered or hashed by a function in a language other than C and `internal`, such as SQL or PL/pgSQL, in any of its operator classes that share its `=`. So has an array, a composite type, a range or a domain with such a type inside

The function could call one that the role made, and hand it keys the role may not read. A superuser, and a role with the four rights to which no policy applies, can make the calls.

A foreign key can take `merge`, `merge_from` and `resolve` to such a table too, and they are refused before they write:

- one that deletes a row or changes its referenced columns, where the key of the other table has an `ON DELETE` or `ON UPDATE` action, through any number of tables, or is itself the reference
- one that writes a row that references the key

## Writes of a role under row-level security

An `INSERT ... ON CONFLICT ... DO UPDATE` on a branch of a key that a deleted row had there asks the `WITH CHECK` of the role's `UPDATE` policies of the new row besides that of its `INSERT` policies, and raises `42501` where the two differ and the row fails the first.

An `INSERT ... ON CONFLICT ... DO UPDATE` on a branch asks the `UPDATE` policies twice about a row it inherits and meets, and raises `42501` where either answer refuses it. Where a function in a policy changes or deletes that row while it is asked, or a `BEFORE INSERT` trigger writes a row that references it, the statement raises `21000`, `23505` or `42501` and changes nothing.

An `INSERT ... ON CONFLICT ... DO NOTHING` on a branch of a key that a hidden row has takes longer each time a transaction repeats it for the same key: the time of all of them grows with the square of their number. It does not where the keys differ, or where each statement is a transaction of its own.

### Functions that are handed hidden values

Where a write on a branch, by `merge` and `merge_from` of a branch too, gives a row a value that a hidden row has under a unique index or an exclusion constraint, it computes the expressions and the predicate of that index for the hidden row, with the `search_path` of the caller. It computes them for no other hidden row.

A function in such an index should set its own `search_path`, with `pg_temp` last, or it can call a function that the caller made and hand it that row.

Where a function in it is in SQL or PL/pgSQL and has no such path, a statement of a role that may not read every row is kept from handing it the rows it does not read:

- On a branch, an `UPDATE` or `DELETE` that names no column to read raises `0A000` where the role lacks `SELECT` on the table, or where a policy of the table is for one command only. A `MERGE` that names none raises it also beside a policy for every command, as PostgreSQL lets such a `MERGE` meet the rows that the policy hides. With a column in the `WHERE` it goes through, but for the roles of the next item. Through a view with the rights of another role it raises `0A000` either way, and so does an `INSERT ... ON CONFLICT` or a `MERGE` that can insert
- On a branch, an `UPDATE`, a `DELETE`, a `MERGE`, an `INSERT ... ON CONFLICT` or a `SELECT` that locks rows raises `0A000` for a role that lacks `SELECT` on a column such an index computes from, whichever columns it names. It goes through once the function has a `search_path` that ends in `pg_temp`
- On `main` the same statements go through, and so do a `TRUNCATE`, the action of a foreign key and a `SECURITY DEFINER` function without a path of its own. The history then keeps the rows they change without their values in that index. So it does for every `UPDATE` and `DELETE` on `main`, with a column in the `WHERE` or without, of a role that lacks `SELECT` on a column the index computes from, and for every one through a view with the rights of another role

As long as it holds such rows, a write on a branch under that index raises `0A000` for a role that may not read every row, and for any other role it [reads the history from end to end](performance.md#functions-without-a-search_path). Either of these ends that:

- give the function a `search_path` that ends in `pg_temp`, drop the index and make it again. For a constraint, drop and add it
- drop every branch. The next `create_branch` that no other writing transaction runs beside starts anew

So can the functions that compare, order or hash the type of a column under a unique index or a foreign key that is not part of the primary key, where they are written in SQL or PL/pgSQL: `merge`, `merge_from` and `resolve` are not refused for such a column.

## Writes with the rights of another role

On a branch, a statement that writes or locks rows with the rights of another role than the session's raises `0A000` where the table has a function without a `search_path` of its own, or with one that names `pg_temp` before its end, in one of these places:

- the expression or predicate of a unique index
- an exclusion constraint
- a stored generated column
- a `CHECK` that is enforced
- the `CHECK` of a domain that a column or one of these expressions uses

The error names the function.

### Which writes have such rights

- the action of a foreign key and the triggers it fires
- an `INSERT` or `UPDATE` of the role's own table whose foreign key references a table of another role, as it locks the row there
- a `SECURITY DEFINER` function

`merge`, `merge_from` and `resolve` called with such rights raise the same, on `main` too: `merge` and `resolve` for a table they insert or update rows of, `merge_from` for a table that the branch has changed.

So does a session's own write under a `search_path` that a third role set, which the session had with `SET ROLE` before or which left it behind with `set_config` in a `SECURITY DEFINER` function, but not its own `merge`, `merge_from` or `resolve`.

A `TRUNCATE` computes none of these and is not refused.

### How to mend it

`ALTER FUNCTION ... SET search_path = ..., pg_temp` on the function that such an error names mends it.

Where that function has no clause, so does the same clause, with the path that the table's functions need, on the function that writes or merges, if that one runs as the role the write runs as and no constraint of the table is left to the commit, which asks it under the session's path. It does not for the action of a foreign key.

A path set by `set_config` or `SET` in a function's body does not count.

### Which functions are asked for a path

- Functions in C and those that come with PostgreSQL are not asked for a path
- The body of a `BEGIN ATOMIC` function, and of an aggregate, is asked for the functions it uses and for the policies of row-level security that its reads ask
- Where an expression or such a body gives a value to a built-in function that looks up a cast by itself, to `json` as `to_json`, `json_agg` and `JSON_OBJECT` do, or to `text` as `quote_literal` and `||` do, the function of that cast is asked too. So is that of every cast to `json` in the database where the value can come from a function that has a `search_path` of its own or is not `BEGIN ATOMIC` and that gives out a `record` without naming its columns or a polymorphic type
- Any other function in SQL or PL/pgSQL is refused whatever its body names

### Functions that this does not cover

- A function that is declared `IMMUTABLE` although it looks a name up under the `search_path` in force, as a `BEGIN ATOMIC` function with `to_regclass` does, is computed for a unique index or a stored generated column under `pg_catalog, pg_temp` in a write with the rights of another role. So it can give another value there than in the session's own writes, and an index scan can miss the row
- A name inside a text that a built-in function reads is not looked at. A query given to `ts_rewrite` in a `BEGIN ATOMIC` function, or a type given to `pg_input_is_valid`, should name its schemas, or it can find a temporary object of the session in a write with the rights of another role
- Nor are the policies of a table that a built-in function reads by its name or `regclass`, as `table_to_xml` does: their functions need a `search_path` of their own
- The functions that compare, order or hash the type of a column in a key, or of values that an expression compares inside an array or a row or with `GREATEST` or `LEAST`, are not asked for a `search_path`, and look names up under the session's in a write with the rights of another role. The superuser who makes such an operator class should give each of them that is in SQL or PL/pgSQL a `SET search_path` clause that ends in `pg_temp`

An enabled table calls the comparison functions of its primary key where a plain table calls none, on `main` too. The action of a foreign key that deletes or changes a row of the table calls them with the rights of the table's owner, so an unqualified name in them can find a function of the session's role, which then runs with those rights. The check of a foreign key calls the functions that compare its columns with the rights of the owner of the table it looks in, for a row that is only inserted too, on a plain table as on a branch.

### How a search_path clause is read on a branch

On a branch, and inside a `merge`, `merge_from` or `resolve`, a `search_path` in the `SET` clause of a function that runs with the rights of another role than the session's is read with `pg_temp` at its end where it does not name `pg_temp`. So a temporary table or type does not hide one of the same name in the schemas of the clause.

A function called on `main` keeps its clause as written, also when it then sets `rowbranch.branch` or calls `merge`: to count for the entries above, its clause has to end in `pg_temp`. So does a function that an `ALTER TABLE` calls, which runs on `main` from every session.
