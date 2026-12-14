# Changelog

All notable changes to pg_rowbranch are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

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
