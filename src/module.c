#include "postgres.h"

#include "fmgr.h"
#include "miscadmin.h"

#include "rowbranch.h"

PG_MODULE_MAGIC;

void		_PG_init(void);

void
_PG_init(void)
{
	if (process_shared_preload_libraries_in_progress)
	{
		rowbranch_install_shared_memory_hooks();
		rowbranch_watch_functions_with_settings();
	}
	rowbranch_install_routing();
	rowbranch_install_recheck_nodes();
	rowbranch_install_copy_routing();
	rowbranch_install_bindings();
	rowbranch_install_asking();
	rowbranch_follow_catalog_changes();
}
