#!/usr/bin/env bash
# Den store prøvebase: seks opdigtede slægter i en rigtig, lokal database, som web og app kan hente fra (README.md).
#   tools/proevebase/proevebase.sh start | stop
set -euo pipefail
cd "$(dirname "$0")/../.."
her=tools/proevebase; mappe=${PROEVEBASE_MAPPE:-/tmp/daa-proevebase}
port=54321; pgport=55433; pgrst=54322
export PATH="/opt/mm/envs/daa/bin:$mappe:$PATH"
# Aldrig den rigtige database: alle indstillinger fra omgivelserne fjernes, og der bruges kun en fil på denne maskine.
for v in $(compgen -e PG || true); do unset "$v"; done
export PGHOST=$mappe PGPORT=$pgport PGUSER=postgres
fejl() { echo "PROEVEBASE: $*" >&2; exit 1; }
# I skyen er man root, og PostgreSQL vil ikke startes af root.
som() { if [ "$(id -u)" = 0 ]; then runuser -u ci -- env PATH="$PATH" "$@"; else "$@"; fi; }

stop() {
  for p in server pgrst; do [ -f "$mappe/$p.pid" ] && kill "$(cat "$mappe/$p.pid")" 2>/dev/null || true; rm -f "$mappe/$p.pid"; done
  [ -f "$mappe/db/postmaster.pid" ] && som pg_ctl -D "$mappe/db" -m immediate stop > /dev/null || true
}

hent_postgrest() {
  command -v postgrest > /dev/null && return
  [ "$(uname -sm)" = "Linux x86_64" ] || fejl "postgrest mangler. På en Mac: brew install postgrest"
  curl -fsSL -o "$mappe/p.tar.xz" https://github.com/PostgREST/postgrest/releases/download/v12.2.3/postgrest-v12.2.3-linux-static-x64.tar.xz
  echo "9f71269e61ac3a940281e93ff415760f5957e430e475ba4c3889f3ede7d5527c  $mappe/p.tar.xz" | sha256sum -c --quiet || fejl "postgrest har en forkert kontrolsum"
  tar -xJf "$mappe/p.tar.xz" -C "$mappe"
}

start() {
  command -v initdb > /dev/null || fejl "PostgreSQL 17 mangler. På en Mac: brew install postgresql@17"
  stop
  mkdir -p "$mappe"; rm -rf "$mappe/db"
  if [ "$(id -u)" = 0 ]; then id ci > /dev/null 2>&1 || useradd -m ci; chown ci "$mappe"; fi
  hent_postgrest
  som initdb -D "$mappe/db" -U postgres -A trust --locale=C.UTF-8 > /dev/null
  som pg_ctl -D "$mappe/db" -l "$mappe/db.log" -w -o "-p $pgport -k $mappe -c listen_addresses=" start > /dev/null
  createdb proeve
  for f in tests/sql/evidence-promotion-bootstrap.sql schema.sql db-rls.sql db-migrations.sql db-rls.sql; do
    psql -Xq -v ON_ERROR_STOP=1 -d proeve -f "$f" > /dev/null 2> "$mappe/sql.log" || { tail -5 "$mappe/sql.log" >&2; fejl "$f"; }
  done
  python3 "$her/lav_data.py" > "$mappe/data.sql" 2> "$mappe/antal.txt"
  psql -Xq -d proeve -v data="$mappe/data.sql" -f "$her/indlaes.sql" > /dev/null
  hemmelighed=$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')
  PGRST_DB_URI="postgresql://postgres@/proeve?host=$mappe&port=$pgport" PGRST_DB_SCHEMAS=public PGRST_DB_ANON_ROLE=anon PGRST_DB_MAX_ROWS=1000 \
    PGRST_JWT_SECRET=$hemmelighed PGRST_SERVER_HOST=127.0.0.1 PGRST_SERVER_PORT=$pgrst nohup postgrest > "$mappe/pgrst.log" 2>&1 & echo $! > "$mappe/pgrst.pid"
  nohup node "$her/server.mjs" $port $pgrst "$hemmelighed" > "$mappe/server.log" 2>&1 & echo $! > "$mappe/server.pid"
  for _ in $(seq 50); do curl -fs "http://127.0.0.1:$port/rest/v1/slaegt?select=id" > /dev/null && break; sleep 0.2; done
  curl -fs "http://127.0.0.1:$port/rest/v1/slaegt?select=navn" || fejl "svarer ikke; se $mappe/pgrst.log"
  cat "$mappe/antal.txt"
  cat <<TEKST
Klar. Stop den igen med: $her/proevebase.sh stop
  Hjemmesiden:  (cd web && VITE_SUPABASE_URL=http://localhost:$port VITE_SUPABASE_ANON_KEY=proeve npm run dev)
  Prøverne:     (cd web && npx playwright test -c playwright.proevebase.config.ts)
  Redaktør:     redaktoer@proeve.invalid / proeve
TEKST
}

case "${1:-}" in start) start ;; stop) stop ;; *) fejl "brug: proevebase.sh start | stop" ;; esac
