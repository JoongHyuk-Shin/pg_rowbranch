#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_storage_size.py storage_size
