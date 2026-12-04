#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w30.py volatile_set_once
