\set VERBOSITY sqlstate
SET client_min_messages = warning;
\pset format unaligned
\pset footer off
CREATE EXTENSION pg_rowbranch VERSION '0.1';
CREATE ROLE rb_keeper;
CREATE ROLE rb_other;
GRANT EXECUTE ON FUNCTION rowbranch.enable(regclass) TO rb_keeper;
SELECT has_function_privilege('public', 'rowbranch.enable(regclass)', 'EXECUTE') AS public_may_enable, has_function_privilege('public', 'rowbranch.disable(regclass)', 'EXECUTE') AS public_may_disable;
ALTER EXTENSION pg_rowbranch UPDATE;
SELECT extversion <> '0.1' AS updated FROM pg_extension WHERE extname = 'pg_rowbranch';
SELECT has_function_privilege('public', 'rowbranch.enable(regclass)', 'EXECUTE') AS public_may_enable, has_function_privilege('public', 'rowbranch.disable(regclass)', 'EXECUTE') AS public_may_disable;
SELECT has_function_privilege('rb_keeper', 'rowbranch.enable(regclass)', 'EXECUTE') AS granted_before_may_enable, has_function_privilege('rb_keeper', 'rowbranch.disable(regclass)', 'EXECUTE') AS granted_before_may_disable, has_function_privilege('rb_other', 'rowbranch.enable(regclass)', 'EXECUTE') AS not_granted_may_enable;
DROP EXTENSION pg_rowbranch;
DROP SCHEMA rowbranch;
DROP ROLE rb_keeper;
DROP ROLE rb_other;
