#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_sun.py view_upserts
