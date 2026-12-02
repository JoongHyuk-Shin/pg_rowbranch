#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w15.py referencing_in_with
