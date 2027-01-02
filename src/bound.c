#include "postgres.h"

#include "access/genam.h"
#include "access/htup_details.h"
#include "access/table.h"
#include "catalog/dependency.h"
#include "catalog/namespace.h"
#include "catalog/pg_class.h"
#include "catalog/pg_inherits.h"
#include "commands/extension.h"
#include "commands/trigger.h"
#include "executor/executor.h"
#include "fmgr.h"
#include "miscadmin.h"
#include "parser/parse_relation.h"
#include "parser/parsetree.h"
#include "utils/acl.h"
#include "utils/builtins.h"
#include "utils/inval.h"
#include "utils/lsyscache.h"
#include "utils/memutils.h"
#include "utils/rel.h"
#include "utils/syscache.h"

#include "rowbranch.h"

PG_FUNCTION_INFO_V1(rowbranch_forget_bindings);
PG_FUNCTION_INFO_V1(rowbranch_bound_role_in);
PG_FUNCTION_INFO_V1(rowbranch_bound_role_out);
PG_FUNCTION_INFO_V1(rowbranch_as_bound_role);
PG_FUNCTION_INFO_V1(rowbranch_role_of);
PG_FUNCTION_INFO_V1(rowbranch_goes_by_name);

#define ROLE_BINDINGS_ROLE 1
#define ROLE_BINDINGS_BRANCH 2

typedef struct BoundRole
{
	int32		length;
	Oid			role;
	char		name_when_written[FLEXIBLE_ARRAY_MEMBER];
} BoundRole;

typedef struct RoleBinding
{
	BoundRole  *bound;
	char	   *branch;
} RoleBinding;

static ExecutorCheckPerms_hook_type previous_check_permissions_hook = NULL;
static MemoryContext bindings_context = NULL;
static List *bindings = NIL;
static Oid	bindings_read_from = InvalidOid;
static bool bindings_are_current = false;
static uint64 bindings_generation = 0;
static bool is_told_of_changes = false;
static RowbranchKeyStatement key_statement = NO_KEY_STATEMENT;

static const char *const calls_kept_from_bound_roles[] = {"merge", "drop_branch", "create_branch", "create_tag", "drop_tag", "prune", "bind_role", "unbind_role", "unbind_role_by_name"};
static const char *const calls_that_write_the_session_branch[] = {"merge_from", "resolve", "resolve_rows"};

static bool ask_the_bindings(List *range_table, List *permissions, bool raises);
static bool is_lookup_of_a_key(List *range_table);
static bool is_any_role_bound(void);
static bool is_the_extension_at_work(Oid user, Oid written_oid);
static const RoleBinding *binding_broken_by(RangeTblEntry *reference, RTEPermissionInfo *permission, Oid asked_role, Oid *written_oid);
static Oid	enabled_table_under(Oid table_oid);
static const RoleBinding *binding_broken_on(Oid asked_role, Oid written_oid, const char *branch);
static bool is_referenced_by_a_key(Oid table_oid);
static const RoleBinding *binding_that_keeps(Oid asked_role, const char *branch);
static void bring_bindings_up_to_date(void);
static bool is_of_the_extension(Oid relation_oid);
static List *read_bindings(Oid list_oid, MemoryContext context);
static BoundRole *make_bound_role(Oid role, const char *name);
static Oid	role_bound_by(const BoundRole *bound);
static bool goes_by_name(const BoundRole *bound);
static void forget_bindings(Datum argument, Oid relation_oid);
static bool is_one_of(const char *name, const char *const *names, int count);
static void refuse_the_write(const RoleBinding *binding, Oid asked_role, Oid written_oid, const char *branch, bool is_by_a_key);
static void refuse_the_call(const RoleBinding *binding, Oid asked_role, const char *function_name, bool writes_the_session_branch);
static char *why_it_is_held(Oid asked_role, bool *is_by_a_name);
static int	hint_at_a_binding_by_name(void);

void
rowbranch_install_bindings(void)
{
	previous_check_permissions_hook = ExecutorCheckPerms_hook;
	ExecutorCheckPerms_hook = ask_the_bindings;
}

static bool
ask_the_bindings(List *range_table, List *permissions, bool raises)
{
	bool		is_a_role_bound = false;
	RowbranchKeyStatement asked_about = key_statement;

	key_statement = NO_KEY_STATEMENT;
	if (previous_check_permissions_hook && !previous_check_permissions_hook(range_table, permissions, raises))
		return false;
	if (asked_about == STATEMENT_OF_THE_KEY || is_lookup_of_a_key(range_table) || rowbranch_rows_are_truncated)
		return true;
	foreach_node(RangeTblEntry, reference, range_table)
	{
		RTEPermissionInfo *permission;
		bool		has_the_rights_of_the_rule;
		List	   *asked_roles;

		if (reference->perminfoindex == 0)
			continue;
		permission = getRTEPermissionInfo(permissions, reference);
		if ((permission->requiredPerms & RIGHTS_TO_WRITE) == 0)
			continue;
		if (!is_a_role_bound && !is_any_role_bound())
			return true;
		is_a_role_bound = true;
		if (is_the_extension_at_work(OidIsValid(permission->checkAsUser) ? permission->checkAsUser : GetUserId(), permission->relid))
			continue;
		has_the_rights_of_the_rule = asked_about == STATEMENT_OF_A_RULE && permission->checkAsUser == GetUserId();
		asked_roles = OidIsValid(permission->checkAsUser) && !has_the_rights_of_the_rule ? list_make1_oid(permission->checkAsUser) : rowbranch_roles_asked();
		foreach_oid(asked_role, asked_roles)
		{
			Oid			written_oid;
			const RoleBinding *binding = binding_broken_by(reference, permission, asked_role, &written_oid);

			if (binding != NULL && raises)
				refuse_the_write(binding, asked_role, written_oid, rowbranch_branch_planned_for(reference), false);
			if (binding != NULL)
				return false;
		}
	}
	return true;
}

static bool
is_lookup_of_a_key(List *range_table)
{
	return InNoForceRLSOperation() && list_length(range_table) == 1 && linitial_node(RangeTblEntry, range_table)->eref == NULL;
}

static bool
is_any_role_bound(void)
{
	AcceptInvalidationMessages();
	bring_bindings_up_to_date();
	return bindings != NIL;
}

static bool
is_the_extension_at_work(Oid user, Oid written_oid)
{
	return rowbranch_is_kept_by_the_extension(written_oid) && user == rowbranch_owner_of_relation(written_oid);
}

static const RoleBinding *
binding_broken_by(RangeTblEntry *reference, RTEPermissionInfo *permission, Oid asked_role, Oid *written_oid)
{
	bool		reaches_heirs = reference->inh && (permission->requiredPerms & (ACL_UPDATE | ACL_DELETE)) != 0;

	if (binding_that_keeps(asked_role, NULL) == NULL)
		return NULL;
	*written_oid = reaches_heirs ? enabled_table_under(permission->relid) : permission->relid;
	return binding_broken_on(asked_role, *written_oid, rowbranch_branch_planned_for(reference));
}

static Oid
enabled_table_under(Oid table_oid)
{
	if (!has_subclass(table_oid))
		return table_oid;
	foreach_oid(heir_oid, find_all_inheritors(table_oid, NoLock, NULL))
	{
		if (rowbranch_is_enabled_table(heir_oid))
			return heir_oid;
	}
	return table_oid;
}

static const RoleBinding *
binding_broken_on(Oid asked_role, Oid written_oid, const char *branch)
{
	if (rowbranch_is_kept_by_the_extension(written_oid))
		return binding_that_keeps(asked_role, NULL);
	return rowbranch_is_enabled_table(written_oid) ? binding_that_keeps(asked_role, branch) : NULL;
}

bool
rowbranch_is_kept_by_the_extension(Oid relation_oid)
{
	Oid			schema = get_rel_namespace(relation_oid);

	return schema == get_namespace_oid("rowbranch_storage", true) || schema == get_namespace_oid("rowbranch", true);
}

void
rowbranch_ask_the_bindings_about_a_truncate(Oid table_oid, const char *branch)
{
	if (!is_any_role_bound() || is_the_extension_at_work(GetUserId(), table_oid))
		return;
	foreach_oid(asked_role, rowbranch_roles_asked())
	{
		const RoleBinding *binding = binding_broken_on(asked_role, table_oid, branch);

		if (binding != NULL)
			refuse_the_write(binding, asked_role, table_oid, branch, false);
	}
}

void
rowbranch_ask_the_bindings_about_a_call(const char *function_name)
{
	const char *branch = rowbranch_branch_of_the_session();
	bool		writes_the_session_branch = is_one_of(function_name, calls_that_write_the_session_branch, lengthof(calls_that_write_the_session_branch));

	if (!writes_the_session_branch && !is_one_of(function_name, calls_kept_from_bound_roles, lengthof(calls_kept_from_bound_roles)))
		return;
	if (!is_any_role_bound())
		return;
	foreach_oid(asked_role, rowbranch_roles_asked())
	{
		const RoleBinding *binding = binding_that_keeps(asked_role, !writes_the_session_branch ? NULL : branch != NULL ? branch : "main");

		if (binding != NULL)
			refuse_the_call(binding, asked_role, function_name, writes_the_session_branch);
	}
}

void
rowbranch_note_start_of_a_key_statement(RowbranchKeyStatement starting)
{
	key_statement = starting;
}

RowbranchKeyStatement
rowbranch_kind_of_key_statement(PlannedStmt *statement)
{
	foreach_node(RTEPermissionInfo, permission, statement->permInfos)
	{
		if (OidIsValid(permission->checkAsUser) && (permission->requiredPerms & RIGHTS_TO_WRITE) != 0 && !is_the_extension_at_work(permission->checkAsUser, permission->relid))
			return STATEMENT_OF_A_RULE;
	}
	return STATEMENT_OF_THE_KEY;
}

void
rowbranch_ask_the_bindings_about_a_key_action(PlannedStmt *action, RowbranchKeyStatement kind)
{
	if (bindings == NIL)
		return;
	foreach_oid(asked_role, rowbranch_roles_asked_about_a_key_action())
	{
		const RoleBinding *binding = binding_that_keeps(asked_role, "main");

		if (binding_that_keeps(asked_role, NULL) != NULL)
			rowbranch_note_who_is_asked(asked_role);
		foreach_int(written_index, rowbranch_relations_written_by(action))
		{
			Oid			written_oid = rt_fetch(written_index, action->rtable)->relid;

			if (binding != NULL && kind == STATEMENT_OF_THE_KEY && rowbranch_is_enabled_table(written_oid))
				refuse_the_write(binding, asked_role, written_oid, "main", true);
		}
	}
	foreach_int(written_index, rowbranch_relations_written_by(action))
	{
		if (kind == STATEMENT_OF_A_RULE && is_referenced_by_a_key(rt_fetch(written_index, action->rtable)->relid))
			rowbranch_note_who_writes_by_a_rule(action);
	}
}

static bool
is_referenced_by_a_key(Oid table_oid)
{
	Relation	table = table_open(table_oid, NoLock);
	TriggerDesc *triggers = table->trigdesc;
	bool		is_referenced = false;

	for (int nth = 0; triggers != NULL && nth < triggers->numtriggers; nth++)
		is_referenced |= RI_FKey_trigger_type(triggers->triggers[nth].tgfoid) == RI_TRIGGER_PK;
	table_close(table, NoLock);
	return is_referenced;
}

static const RoleBinding *
binding_that_keeps(Oid asked_role, const char *branch)
{
	if (superuser_arg(asked_role))
		return NULL;
	foreach_ptr(RoleBinding, binding, bindings)
	{
		Oid			bound_role;

		if (branch != NULL && strcmp(binding->branch, branch) == 0)
			continue;
		bound_role = role_bound_by(binding->bound);
		if (OidIsValid(bound_role) && has_privs_of_role(asked_role, bound_role))
			return binding;
	}
	return NULL;
}

static void
bring_bindings_up_to_date(void)
{
	Oid			list_oid;
	uint64		generation_before;
	MemoryContext context;
	List	   *read;

	if (bindings_are_current)
		return;
	if (!is_told_of_changes)
		CacheRegisterRelcacheCallback(forget_bindings, (Datum) 0);
	is_told_of_changes = true;
	generation_before = bindings_generation;
	bindings_read_from = InvalidOid;
	list_oid = get_relname_relid("role_bindings", get_namespace_oid("rowbranch", true));
	if (OidIsValid(list_oid) && is_of_the_extension(list_oid))
		bindings_read_from = list_oid;
	context = AllocSetContextCreate(CurrentMemoryContext, "pg_rowbranch role bindings", ALLOCSET_SMALL_SIZES);
	read = OidIsValid(bindings_read_from) ? read_bindings(bindings_read_from, context) : NIL;
	MemoryContextSetParent(context, TopMemoryContext);
	if (bindings_context != NULL)
		MemoryContextDelete(bindings_context);
	bindings_context = context;
	bindings = read;
	bindings_are_current = bindings_generation == generation_before;
}

static bool
is_of_the_extension(Oid relation_oid)
{
	Oid			extension = get_extension_oid("pg_rowbranch", true);

	return OidIsValid(extension) && getExtensionOfObject(RelationRelationId, relation_oid) == extension;
}

static List *
read_bindings(Oid list_oid, MemoryContext context)
{
	Relation	list = table_open(list_oid, AccessShareLock);
	SysScanDesc scan = systable_beginscan(list, InvalidOid, false, NULL, 0, NULL);
	List	   *read = NIL;
	HeapTuple	listed;

	while (HeapTupleIsValid(listed = systable_getnext(scan)))
	{
		MemoryContext caller_context = MemoryContextSwitchTo(context);
		RoleBinding *binding = palloc(sizeof(RoleBinding));
		bool		is_null;

		binding->bound = (BoundRole *) PG_DETOAST_DATUM_COPY(heap_getattr(listed, ROLE_BINDINGS_ROLE, RelationGetDescr(list), &is_null));
		binding->branch = TextDatumGetCString(heap_getattr(listed, ROLE_BINDINGS_BRANCH, RelationGetDescr(list), &is_null));
		read = lappend(read, binding);
		MemoryContextSwitchTo(caller_context);
	}
	systable_endscan(scan);
	table_close(list, AccessShareLock);
	return read;
}

Datum
rowbranch_bound_role_in(PG_FUNCTION_ARGS)
{
	char	   *name = PG_GETARG_CSTRING(0);

	PG_RETURN_POINTER(make_bound_role(get_role_oid(name, true), name));
}

Datum
rowbranch_bound_role_out(PG_FUNCTION_ARGS)
{
	BoundRole  *bound = (BoundRole *) PG_DETOAST_DATUM(PG_GETARG_DATUM(0));
	char	   *name_of_now = OidIsValid(bound->role) ? GetUserNameFromId(bound->role, true) : NULL;

	PG_RETURN_CSTRING(name_of_now != NULL ? name_of_now : pstrdup(bound->name_when_written));
}

Datum
rowbranch_as_bound_role(PG_FUNCTION_ARGS)
{
	Oid			role = PG_GETARG_OID(0);

	rowbranch_only_the_extension_body("as_bound_role");
	PG_RETURN_POINTER(make_bound_role(role, GetUserNameFromId(role, false)));
}

Datum
rowbranch_role_of(PG_FUNCTION_ARGS)
{
	Oid			role;

	rowbranch_only_the_extension_body("role_of");
	role = role_bound_by((BoundRole *) PG_DETOAST_DATUM(PG_GETARG_DATUM(0)));
	if (!OidIsValid(role))
		PG_RETURN_NULL();
	PG_RETURN_OID(role);
}

Datum
rowbranch_goes_by_name(PG_FUNCTION_ARGS)
{
	rowbranch_only_the_extension_body("goes_by_name");
	PG_RETURN_BOOL(goes_by_name((BoundRole *) PG_DETOAST_DATUM(PG_GETARG_DATUM(0))));
}

static BoundRole *
make_bound_role(Oid role, const char *name)
{
	Size		length = offsetof(BoundRole, name_when_written) + strlen(name) + 1;
	BoundRole  *bound = palloc0(length);

	SET_VARSIZE(bound, length);
	bound->role = role;
	strcpy(bound->name_when_written, name);
	return bound;
}

static Oid
role_bound_by(const BoundRole *bound)
{
	return goes_by_name(bound) ? get_role_oid(bound->name_when_written, true) : bound->role;
}

static bool
goes_by_name(const BoundRole *bound)
{
	return !SearchSysCacheExists1(AUTHOID, ObjectIdGetDatum(bound->role));
}

static void
forget_bindings(Datum argument, Oid relation_oid)
{
	if (OidIsValid(relation_oid) && OidIsValid(bindings_read_from) && relation_oid != bindings_read_from)
		return;
	bindings_are_current = false;
	bindings_generation++;
}

Datum
rowbranch_forget_bindings(PG_FUNCTION_ARGS)
{
	if (!CALLED_AS_TRIGGER(fcinfo))
		ereport(ERROR,
				(errcode(ERRCODE_E_R_I_E_TRIGGER_PROTOCOL_VIOLATED),
				 errmsg("rowbranch.forget_bindings() must be fired as a trigger")));
	CacheInvalidateRelcache(((TriggerData *) fcinfo->context)->tg_relation);
	PG_RETURN_POINTER(NULL);
}

static bool
is_one_of(const char *name, const char *const *names, int count)
{
	for (int nth = 0; nth < count; nth++)
	{
		if (strcmp(name, names[nth]) == 0)
			return true;
	}
	return false;
}

static void
refuse_the_write(const RoleBinding *binding, Oid asked_role, Oid written_oid, const char *branch, bool is_by_a_key)
{
	char	   *asked = GetUserNameFromId(asked_role, false);
	char	   *kept_to = pstrdup(binding->branch);
	char	   *written = get_rel_name(written_oid);
	char	   *would_write = rowbranch_is_kept_by_the_extension(written_oid) ? psprintf("The statement would write \"%s\", which the extension keeps.", written) :
		psprintf("The %s would write \"%s\" on \"%s\".", is_by_a_key ? "action of a foreign key" : "statement", written, branch);
	bool		is_by_a_name;
	char	   *why = why_it_is_held(asked_role, &is_by_a_name);

	ereport(ERROR,
			(errcode(ERRCODE_INSUFFICIENT_PRIVILEGE),
			 binding_that_keeps(asked_role, kept_to) == NULL ? errmsg("role \"%s\" can write on branch \"%s\" only", asked, kept_to) :
			 errmsg("role \"%s\" can write on no branch", asked),
			 why == NULL ? errdetail_internal("%s", would_write) : errdetail_internal("%s\n%s", would_write, why),
			 is_by_a_name ? hint_at_a_binding_by_name() : 0));
}

static void
refuse_the_call(const RoleBinding *binding, Oid asked_role, const char *function_name, bool writes_the_session_branch)
{
	char	   *asked = GetUserNameFromId(asked_role, false);
	char	   *kept_to = pstrdup(binding->branch);
	bool		is_by_a_name;
	char	   *why = why_it_is_held(asked_role, &is_by_a_name);
	bool		may_call = writes_the_session_branch && binding_that_keeps(asked_role, kept_to) == NULL;

	ereport(ERROR,
			(errcode(ERRCODE_INSUFFICIENT_PRIVILEGE),
			 may_call ? errmsg("role \"%s\" can call rowbranch.%s() in a session on branch \"%s\" only", asked, function_name, kept_to) :
			 why == NULL ? errmsg("role \"%s\", which is bound to branch \"%s\", cannot call rowbranch.%s()", asked, kept_to, function_name) :
			 errmsg("role \"%s\" cannot call rowbranch.%s()", asked, function_name),
			 why == NULL ? 0 : errdetail_internal("%s", why),
			 is_by_a_name ? hint_at_a_binding_by_name() : 0));
}

static char *
why_it_is_held(Oid asked_role, bool *is_by_a_name)
{
	bool		is_not_plain = false;
	StringInfoData why;

	*is_by_a_name = false;
	initStringInfo(&why);
	foreach_ptr(RoleBinding, binding, bindings)
	{
		Oid			bound_role = role_bound_by(binding->bound);
		bool		is_left_to_a_name = goes_by_name(binding->bound);

		if (!OidIsValid(bound_role) || !has_privs_of_role(asked_role, bound_role))
			continue;
		is_not_plain |= bound_role != asked_role || is_left_to_a_name;
		*is_by_a_name |= is_left_to_a_name;
		if (why.len > 0)
			appendStringInfoString(&why, ", and");
		if (bound_role != asked_role)
			appendStringInfo(&why, " has the privileges of role \"%s\", %s", GetUserNameFromId(bound_role, false), is_left_to_a_name ? "whose name is" : "which is");
		else
			appendStringInfoString(&why, is_left_to_a_name ? " has a name that is" : " is");
		appendStringInfo(&why, is_left_to_a_name ? " still bound to branch \"%s\" for a role that does not exist" : " bound to branch \"%s\"", binding->branch);
	}
	return is_not_plain ? psprintf("Role \"%s\"%s.", GetUserNameFromId(asked_role, false), why.data) : NULL;
}

static int
hint_at_a_binding_by_name(void)
{
	return errhint("rowbranch.unbind_role_by_name() takes back a binding that is left to a name.");
}
