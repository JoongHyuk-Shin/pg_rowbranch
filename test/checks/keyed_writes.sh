#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_keyed_writes.py keyed_writes
