#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_deferred_child.py deferred_plain_child
