#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w14b.py view_upsert_sources
