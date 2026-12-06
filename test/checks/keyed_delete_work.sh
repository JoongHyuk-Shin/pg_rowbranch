#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_keyed_delete_work.py keyed_delete_work
