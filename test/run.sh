#!/bin/bash
exec python3 -I "$(dirname "$0")/runner/run.py" "$@"
