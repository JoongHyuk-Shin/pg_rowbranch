#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_keyed.py keyed_reads
