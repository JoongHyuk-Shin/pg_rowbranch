#include "postgres.h"

#include "executor/spi.h"
#include "fmgr.h"
#include "utils/builtins.h"

PG_MODULE_MAGIC;

PG_FUNCTION_INFO_V1(run_stopped_after);

Datum
run_stopped_after(PG_FUNCTION_ARGS)
{
	char	   *statement = text_to_cstring(PG_GETARG_TEXT_PP(0));
	int64		rows_processed;

	if (SPI_connect() != SPI_OK_CONNECT)
		elog(ERROR, "SPI_connect failed");
	if (SPI_execute(statement, false, PG_GETARG_INT32(1)) < 0)
		elog(ERROR, "could not run \"%s\"", statement);
	rows_processed = SPI_processed;
	SPI_finish();
	PG_RETURN_INT64(rows_processed);
}
