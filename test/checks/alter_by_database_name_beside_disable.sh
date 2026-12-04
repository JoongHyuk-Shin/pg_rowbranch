#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w30.py alter_by_database_name_beside_disable
