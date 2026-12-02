#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_more.py dump_restore
