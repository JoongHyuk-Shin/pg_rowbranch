#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb_tail.py late_sequences
