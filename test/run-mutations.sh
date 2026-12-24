#!/bin/bash
set -uo pipefail
tree=$(cd "$(dirname "$0")/.." && pwd)
kept=${KEEP_RESULTS:-/tmp/rowbranch-mutations}
stamp=$(date +%Y%m%d-%H%M)
mkdir -p "$kept"
for mutation in "$@"; do
  copy=$(mktemp -d /tmp/rowbranch-mutation.XXXXXX)
  out="$kept/mutation-$mutation-$stamp.txt"
  if SOURCE_TREE="$tree" BUILD_TREE="$copy/tree" MUTATION="$mutation" MUTATE_ONLY=1 bash "$tree/test/build.sh" > "$out" 2>&1; then
    ROUNDS=3 WRITER_SECS=1 bash "$copy/tree/test/run.sh" >> "$out" 2>&1
  else
    echo "the mutation was not applied, nothing was checked" >> "$out"
  fi
  rm -rf "$copy"
  echo "$mutation: $(grep -m1 'nothing was checked' "$out" || tail -1 "$out") lines_of_difference=$(grep -c '^[+-][^+-]' "$out") file=$out"
done
