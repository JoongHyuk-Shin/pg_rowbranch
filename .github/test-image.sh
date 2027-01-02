#!/bin/bash
set -euo pipefail
image=${1:?usage: test-image.sh <image>}
tree=$(cd "$(dirname "$0")/.." && pwd)
server=$(docker run -d -e POSTGRES_PASSWORD=test "$image")
trap 'docker rm -fv "$server" > /dev/null' EXIT

waited=0
until docker exec "$server" pg_isready -q -h 127.0.0.1 -U postgres; do
  waited=$((waited + 1))
  [ "$waited" -lt 60 ] || { docker logs "$server"; echo "the server of $image does not answer"; exit 1; }
  sleep 1
done
docker exec -u postgres "$server" psql -X -A -t -c "SELECT version()"
preloaded=$(docker exec -u postgres "$server" psql -X -A -t -c "SHOW shared_preload_libraries")
[ "$preloaded" = pg_rowbranch ] || { echo "the server of $image preloads '$preloaded'"; exit 1; }
docker exec "$server" mkdir /pg_rowbranch
tar -C "$tree" -c README.md docs test/checks | docker exec -i "$server" tar -C /pg_rowbranch -x --no-same-owner
docker exec -u postgres -w /pg_rowbranch "$server" bash test/checks/walkthrough.sh \
  README.md docs/schema-changes.md docs/roles.md docs/merging.md docs/tags-and-history.md
