#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w15.py unique_text_casts
