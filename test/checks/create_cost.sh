#!/bin/bash
set -euo pipefail
exec python3 -I test/checks/lib/rb.py create_cost
