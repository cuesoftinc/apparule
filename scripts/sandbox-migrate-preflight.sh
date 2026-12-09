#!/usr/bin/env bash
# Read-only: prints applied against pending migrations for the database in
# DATABASE_URL and refuses (exit 3) when an applied migration's file differs
# from the copy at DEPLOYED_REF or no longer exists. Exit 1 means the script broke.
set -euo pipefail

DIR="${MIGRATIONS_DIR:-api/common/migrations}"
DEPLOYED_REF="${DEPLOYED_REF:-origin/main}"
: "${DATABASE_URL:?DATABASE_URL is not set (run through doppler run -p apparule -c stg --)}"

sha() { shasum -a 256 "$1" | cut -c1-12; }
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

if [ -n "${REF_DIR:-}" ]; then
  ref="$REF_DIR"
else
  ref="$tmp/ref"
  mkdir -p "$ref"
  git archive "$DEPLOYED_REF" "$DIR" | tar -x -C "$ref"
  ref="$ref/$DIR"
fi

url="$(printf '%s' "$DATABASE_URL" | sed -E 's/([?&])pool_max_conns=[^&]*&?/\1/; s/[?&]$//')"
# psql reads the password from PGPASSWORD, so it never sits in psql's arguments.
urldecode() { local s=${2//\\/\\\\}; printf -v "$1" '%b' "${s//%/\\x}"; }
[[ "$url" =~ ^([a-z][a-z0-9+.-]*://)(([^:@/?]*)(:([^@/?]*))?@)?(.*)$ ]] \
  || { echo "DATABASE_URL is not a postgres:// URL" >&2; exit 1; }
conninfo="${BASH_REMATCH[1]}${BASH_REMATCH[2]:+${BASH_REMATCH[3]}@}${BASH_REMATCH[6]}"
pgpass=${PGPASSWORD:-}
[ -z "${BASH_REMATCH[4]}" ] || urldecode pgpass "${BASH_REMATCH[5]}"
if [[ "$conninfo" =~ ^([^?]*\?(.*&)?)password=([^&]*)(&(.*))?$ ]]; then
  urldecode pgpass "${BASH_REMATCH[3]}"
  conninfo="${BASH_REMATCH[1]}${BASH_REMATCH[5]}"
  conninfo=${conninfo%[?&]}
fi
q() { PGPASSWORD="$pgpass" PGOPTIONS='-c default_transaction_read_only=on' psql "$conninfo" -X -A -t -v ON_ERROR_STOP=1 -c "$1"; }

if [ "$(q "select to_regclass('public.schema_migration') is not null")" = "t" ]; then
  q "select version from schema_migration" | LC_ALL=C sort > "$tmp/applied"
else
  : > "$tmp/applied"
fi
(cd "$DIR" && ls -- *.sql) | LC_ALL=C sort > "$tmp/files"

nfiles=$(wc -l < "$tmp/files" | tr -d ' ')
napplied=$(wc -l < "$tmp/applied" | tr -d ' ')
if [ "$nfiles" -eq 0 ]; then echo "preflight: read 0 migration files in $DIR" >&2; exit 1; fi

bad=0
echo "database: $(q "select current_database() || ' as ' || current_user")"
echo "reference: $DEPLOYED_REF"
echo
echo "APPLIED ($napplied)"
while IFS= read -r v; do
  [ -z "$v" ] && continue
  if [ ! -f "$DIR/$v" ]; then st="MISSING FILE"; bad=$((bad + 1))
  elif [ ! -f "$ref/$v" ]; then st="NOT IN REFERENCE"; bad=$((bad + 1))
  elif [ "$(sha "$DIR/$v")" != "$(sha "$ref/$v")" ]; then st="MISMATCH file=$(sha "$DIR/$v") ref=$(sha "$ref/$v")"; bad=$((bad + 1))
  else st="ok $(sha "$DIR/$v")"; fi
  echo "  $v  $st"
done < "$tmp/applied"

comm -23 "$tmp/files" "$tmp/applied" > "$tmp/pending"
npending=$(wc -l < "$tmp/pending" | tr -d ' ')
maxapplied=$(tail -n 1 "$tmp/applied")
echo
echo "PENDING ($npending)"
while IFS= read -r v; do
  [ -z "$v" ] && continue
  note=""
  if [ -n "$maxapplied" ] && [[ "$v" < "$maxapplied" ]]; then note="  (older than $maxapplied: the runner still applies it)"; fi
  echo "  $v$note"
done < "$tmp/pending"

echo
echo "files=$nfiles applied=$napplied pending=$npending refused=$bad"
if [ "$bad" -gt 0 ]; then echo "REFUSED: $bad applied migration(s) differ from $DEPLOYED_REF" >&2; exit 3; fi
echo "OK: every applied migration matches $DEPLOYED_REF"
