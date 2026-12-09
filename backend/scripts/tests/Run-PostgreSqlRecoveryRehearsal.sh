#!/usr/bin/env bash
# Private, new PostgreSQL 18 cluster only. No connection strings are accepted.
set -euo pipefail
umask 077
[[ $(uname -s) == Linux && $(id -u) != 0 ]] || { echo 'Linux non-root runner required.' >&2; exit 1; }
[[ ! -v NEXORA_PG_TEST_CONNECTION && ! -v PGPASSWORD ]] || { echo 'Remove legacy PostgreSQL opt-in variables.' >&2; exit 1; }
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.."
bin=${PGBIN:-/usr/lib/postgresql/18/bin}
command -v python3 >/dev/null
for f in initdb pg_ctl postgres psql createdb pg_dump pg_restore; do
  [[ -x "$bin/$f" ]] || { echo "Missing PostgreSQL 18 tool: $f" >&2; exit 1; }
done
"$bin/postgres" --version | grep -Eq 'PostgreSQL\) 18\.'
while IFS='=' read -r name _; do
  [[ "$name" != PG* ]] || unset "$name"
done < <(env)
root=$(mktemp -d /tmp/suvddent-pg18.XXXXXXXX)
mkdir "$root/socket"
cleanup() {
  if [[ -f "$root/data/postmaster.pid" ]]; then
    "$bin/pg_ctl" -D "$root/data" -w -m fast stop >/dev/null || return 1
  fi
  rm -rf -- "$root"
}
trap cleanup EXIT
"$bin/initdb" -D "$root/data" -U suvddent_rehearsal --auth-local=trust --auth-host=reject --no-locale -E UTF8 > "$root/init.log"
if ! "$bin/pg_ctl" -D "$root/data" -w -l "$root/server.log" \
  -o "-c listen_addresses='' -c unix_socket_directories=$root/socket -c unix_socket_permissions=0700" start; then
  grep -E 'could not create (Unix|any Unix)|Operation not permitted|FATAL:' "$root/server.log" >&2 || true
  exit 1
fi

export SUVDDENT_REHEARSAL_SOCKET="$root/socket" SUVDDENT_REHEARSAL_PGBIN="$bin"
export SUVDDENT_REHEARSAL_MARKER
SUVDDENT_REHEARSAL_MARKER=$(tr -d '-' </proc/sys/kernel/random/uuid)
for db in rehearsal_upgrade rehearsal_pre_restore rehearsal_post_restore; do
  "$bin/createdb" -h "$root/socket" -U suvddent_rehearsal "$db"
  "$bin/psql" -X -h "$root/socket" -U suvddent_rehearsal -d postgres -v ON_ERROR_STOP=1 \
    -c "ALTER DATABASE $db SET suvddent.rehearsal_marker = '$SUVDDENT_REHEARSAL_MARKER'" >/dev/null
done
dotnet test backend/DentalApi.IntegrationTests -c Release --filter 'Category=DisposablePostgreSqlRecovery' \
  --results-directory "$root/results" --logger 'trx;LogFileName=rehearsal.trx' \
  --logger 'console;verbosity=detailed' "$@"
python3 - "$root/results/rehearsal.trx" <<'PYTRX'
import sys
import xml.etree.ElementTree as ET
results = ET.parse(sys.argv[1]).findall(".//{*}UnitTestResult")
if len(results) != 1 or results[0].get("outcome") != "Passed":
    raise SystemExit("Expected exactly one executed and passed PostgreSQL 18 rehearsal test.")
PYTRX
