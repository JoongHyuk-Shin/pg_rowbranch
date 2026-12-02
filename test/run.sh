#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [ "${1:-}" = --list ]; then
  for check in test/checks/*.sh; do basename "$check" .sh; done
  exit 0
fi
if [ $# -eq 0 ]; then
  mapfile -t names < test/suite
else
  names=("$@")
fi
for name in "${names[@]}"; do
  if [ ! -f "test/checks/$name.sh" ]; then
    echo "no test named $name" >&2
    exit 2
  fi
  bash "test/checks/$name.sh"
done
