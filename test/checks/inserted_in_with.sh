#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w15b.py inserted_in_with
