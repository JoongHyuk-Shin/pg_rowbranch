#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w8b.py plain_key_columns
