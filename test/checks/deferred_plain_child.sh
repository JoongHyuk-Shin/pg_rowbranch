#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_w22k.py deferred_plain_child
