#!/usr/bin/env bash
# Steder fase 3 (blok steder-navneform): REST-prøve mod en RIGTIG PostgREST (Review Focus 3), ikke kun SQL med SET ROLE.
# Starter `postgrest` mod en disponibel base (bootstrap + schema.sql + db-rls.sql), med db-anon-role anon, en tilfældig
# JWT-hemmelighed og egne HS256-tokens (python3 -I, kun stdlib) for et medlem (authenticated + profil 'medlem'), og prøver:
#   1) viewet fact_steddetalje som anon og medlem, to bidder af `fact_id=in.(…)` à 200 id'er (inkl. anons statement_timeout
#      på 3 s som i prod): offentlig død person, privat, levende, tom familie, blandet familie (vielse med en levende
#      partner) og offentlig familie — detaljen ses kun, hvor faktummet ses;
#   2) place_navneform?select=navneform (og place_id, *) afvises: anon 401, medlem 403, begge med SQLSTATE 42501.
# CI har INGEN PostgREST; scriptet kører lokalt og i generalprøven (tests/ikke-i-ci.txt). Mangler `postgrest` på PATH,
# skrives SPRINGER OVER, og scriptet afslutter med exit 0.
# Brug: test-steder-navneform-rest.sh <database-navn>   (fx sn_t9_rest). Eksempeldata er opdigtede.
# Basen droppes kun efter succes; postgrest dræbes altid ved exit.
set -euo pipefail

name=${1:?databasenavn}
fail() { echo "STEDER_NAVNEFORM_REST_FAIL: $1" >&2; exit 1; }
[[ "$name" =~ ^[a-z][a-z0-9_]*$ ]] || fail "databasenavn='$name' er ikke et rent basenavn"

if ! command -v postgrest >/dev/null 2>&1; then
  echo "SPRINGER OVER: postgrest mangler på PATH — REST-prøven af fact_steddetalje og place_navneform kører ikke (kør den lokalt eller i generalprøven)"
  exit 0
fi

D=tests/sql/import-kontrol
[ -f "$D/lokal-forbindelse.sh" ] || fail "$D/lokal-forbindelse.sh mangler (kør fra repo-roden)"
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
lokal_server postgres

tmp=$(mktemp -d)
pgpid=""
slut() { [ -z "$pgpid" ] || kill "$pgpid" 2>/dev/null || true; rm -rf "$tmp"; }
trap slut EXIT

q() { env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$name" "$@" >/dev/null; }
a() { env -u PGOPTIONS psql -X -Atq -v ON_ERROR_STOP=1 -d "$name" -c "$1"; }

createdb "$name"
q -f tests/sql/evidence-promotion-bootstrap.sql
q -f schema.sql
q -f db-rls.sql
# Supabases auth.uid() læser JWT-claims fra request.jwt.claims (PostgREST ≥ 11); bootstrap-shimmen læser kun den gamle enkeltclaim.
q -c "CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS \$\$
  SELECT coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''),
                  nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')::uuid \$\$"
# Prods anon-timeout (memory: anon 3 s), kun for denne base.
q -c "ALTER ROLE anon IN DATABASE $name SET statement_timeout = '3s'"

# Fixturen: Læsby med 400 offentlige døde personers koblede fakta (to bidder à 200) + de seks sagstyper.
a "
INSERT INTO auth.users(id,email) VALUES ('21000000-0000-0000-0000-00000000be02','rest-medlem@rest.invalid');
INSERT INTO profiles(id,rolle,email) VALUES ('21000000-0000-0000-0000-00000000be02','medlem','rest-medlem@rest.invalid');
" >/dev/null
a "
DO \$fix\$
DECLARE v_sted bigint; v_form bigint; v_form_c bigint; v_pd bigint; v_pd2 bigint; v_pp bigint; v_pl bigint; v_pl2 bigint;
        v_fam_bl bigint; v_fam_tom bigint; v_fam_pub bigint; v_f bigint; v_i int; v_bulk bigint[] := '{}';
        v_cases jsonb := '{}';
BEGIN
  INSERT INTO place(navn, type) VALUES ('Restby', 'by') RETURNING id INTO v_sted;
  INSERT INTO place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_sted, 'koret i Restby Kirke', 'koret', 'import') RETURNING id INTO v_form;
  INSERT INTO place_navneform(place_id, navneform, detalje, oprindelse) VALUES (v_sted, 'kapellet i Restby Kapel', 'kapellet', 'import') RETURNING id INTO v_form_c;
  INSERT INTO person(visning_navn, levende) VALUES ('Dorte Rest', false) RETURNING id INTO v_pd;
  INSERT INTO person(visning_navn, levende) VALUES ('Dorit Rest', false) RETURNING id INTO v_pd2;
  INSERT INTO person(visning_navn, levende, privat) VALUES ('Pia Privat', false, true) RETURNING id INTO v_pp;
  INSERT INTO person(visning_navn, levende) VALUES ('Lone Levende', true) RETURNING id INTO v_pl;
  INSERT INTO person(visning_navn, levende) VALUES ('Lars Levende', true) RETURNING id INTO v_pl2;
  INSERT INTO family(type) VALUES ('vielse') RETURNING id INTO v_fam_bl;
  INSERT INTO family_member(family_id, person_id, rolle, ordinal) VALUES (v_fam_bl, v_pd, 'partner', 1), (v_fam_bl, v_pl2, 'partner', 2);
  INSERT INTO family(type) VALUES ('vielse') RETURNING id INTO v_fam_tom;
  INSERT INTO family(type) VALUES ('vielse') RETURNING id INTO v_fam_pub;
  INSERT INTO family_member(family_id, person_id, rolle, ordinal) VALUES (v_fam_pub, v_pd, 'partner', 1), (v_fam_pub, v_pd2, 'partner', 2);

  FOR v_i IN 1..400 LOOP
    INSERT INTO fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_pd2, 'fødsel', v_sted) RETURNING id INTO v_f;
    INSERT INTO fact_stedform(fact_id, navneform_id) VALUES (v_f, v_form);
    v_bulk := v_bulk || v_f;
  END LOOP;
  -- sagerne (alle koblet til en form med detalje; offentlig = ses, øvrige skjules af fact's RLS)
  INSERT INTO fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_pd, 'død', v_sted) RETURNING id INTO v_f;
  INSERT INTO fact_stedform(fact_id, navneform_id) VALUES (v_f, v_form); v_cases := v_cases || jsonb_build_object('offentlig_doed', v_f);
  INSERT INTO fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_pp, 'død', v_sted) RETURNING id INTO v_f;
  INSERT INTO fact_stedform(fact_id, navneform_id) VALUES (v_f, v_form); v_cases := v_cases || jsonb_build_object('privat', v_f);
  INSERT INTO fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('person', v_pl, 'fødsel', v_sted) RETURNING id INTO v_f;
  INSERT INTO fact_stedform(fact_id, navneform_id) VALUES (v_f, v_form_c); v_cases := v_cases || jsonb_build_object('levende', v_f);
  INSERT INTO fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('family', v_fam_tom, 'vielse', v_sted) RETURNING id INTO v_f;
  INSERT INTO fact_stedform(fact_id, navneform_id) VALUES (v_f, v_form_c); v_cases := v_cases || jsonb_build_object('tom_familie', v_f);
  INSERT INTO fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('family', v_fam_bl, 'vielse', v_sted) RETURNING id INTO v_f;
  INSERT INTO fact_stedform(fact_id, navneform_id) VALUES (v_f, v_form_c); v_cases := v_cases || jsonb_build_object('blandet_familie', v_f);
  INSERT INTO fact(subjekt_type, subjekt_id, faktatype, sted_id) VALUES ('family', v_fam_pub, 'vielse', v_sted) RETURNING id INTO v_f;
  INSERT INTO fact_stedform(fact_id, navneform_id) VALUES (v_f, v_form_c); v_cases := v_cases || jsonb_build_object('offentlig_familie', v_f);
  PERFORM set_config('rest.fixtur', jsonb_build_object('bulk', to_jsonb(v_bulk), 'cases', v_cases)::text, false);
  CREATE TABLE public.rest_fixtur AS SELECT current_setting('rest.fixtur')::jsonb AS j;
END \$fix\$;
" >/dev/null
a "SELECT j::text FROM public.rest_fixtur" > "$tmp/fixtur.json"
a "DROP TABLE public.rest_fixtur" >/dev/null
[ -s "$tmp/fixtur.json" ] || fail "fixturen blev ikke oprettet"

# PostgREST
port=$(python3 -I -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1]); s.close()')
secret=$(python3 -I -c 'import secrets; print(secrets.token_hex(32))')
case "${PGHOST:-}" in
  ''|/*) dburi="postgresql://${PGUSER:-postgres}@/${name}?host=${PGHOST:-/tmp}&port=${PGPORT:-5432}" ;;
  *)     dburi="postgresql://${PGUSER:-postgres}:${PGPASSWORD:-}@${PGHOST}:${PGPORT:-5432}/${name}" ;;
esac
cat > "$tmp/postgrest.conf" <<CONF
db-uri = "$dburi"
db-schemas = "public"
db-anon-role = "anon"
jwt-secret = "$secret"
server-host = "127.0.0.1"
server-port = $port
db-pool = 4
log-level = "warn"
CONF
postgrest "$tmp/postgrest.conf" > "$tmp/postgrest.log" 2>&1 &
pgpid=$!

cat > "$tmp/prove.py" <<'PY'
import base64, hashlib, hmac, json, sys, time, urllib.error, urllib.request
port, secret, fixtur = sys.argv[1], sys.argv[2], json.load(open(sys.argv[3]))
BASE = 'http://127.0.0.1:%s' % port
def b64(b): return base64.urlsafe_b64encode(b).rstrip(b'=').decode()
def jwt(claims):
    h = b64(json.dumps({'alg': 'HS256', 'typ': 'JWT'}).encode()); p = b64(json.dumps(claims).encode())
    s = b64(hmac.new(secret.encode(), (h + '.' + p).encode(), hashlib.sha256).digest())
    return h + '.' + p + '.' + s
TOKENS = {'anon': None,
          'medlem': jwt({'role': 'authenticated', 'sub': '21000000-0000-0000-0000-00000000be02', 'exp': int(time.time()) + 600})}
def get(who, path):
    req = urllib.request.Request(BASE + path, headers={'Accept': 'application/json'})
    if TOKENS[who]: req.add_header('Authorization', 'Bearer ' + TOKENS[who])
    t = time.time()
    try:
        with urllib.request.urlopen(req, timeout=30) as r: code, body = r.status, r.read()
    except urllib.error.HTTPError as e: code, body = e.code, e.read()
    return code, json.loads(body or 'null'), time.time() - t
def fejl(msg): print('STEDER_NAVNEFORM_REST_FAIL: ' + msg, file=sys.stderr); sys.exit(1)
# Vent på, at PostgREST svarer (skemacachen er indlæst).
for _ in range(100):
    try:
        urllib.request.urlopen(BASE + '/', timeout=2).read(); break
    except Exception: time.sleep(0.3)
else: fejl('postgrest svarede ikke')

bulk, cases = fixtur['bulk'], fixtur['cases']
chunk_a = bulk[:200]
chunk_b = bulk[200:394] + [cases[k] for k in ('offentlig_doed', 'privat', 'levende', 'tom_familie', 'blandet_familie', 'offentlig_familie')]
assert len(chunk_a) == 200 and len(chunk_b) == 200
synlige_b = set(bulk[200:394]) | {cases['offentlig_doed'], cases['offentlig_familie']}
for who in ('anon', 'medlem'):
    for navn, ids, forventet in (('bid 1', chunk_a, set(chunk_a)), ('bid 2', chunk_b, synlige_b)):
        code, rows, sek = get(who, '/fact_steddetalje?select=fact_id,detalje&fact_id=in.(%s)' % ','.join(map(str, ids)))
        if code != 200: fejl('%s %s: HTTP %s %s' % (who, navn, code, rows))
        set_ = {r['fact_id'] for r in rows}
        if set_ != forventet or len(rows) != len(forventet):
            fejl('%s %s: %d rækker, forventede %d (forskel: %s)' % (who, navn, len(rows), len(forventet), sorted(set_ ^ forventet)[:6]))
        if any(set(r) != {'fact_id', 'detalje'} for r in rows): fejl('%s %s: uventede kolonner' % (who, navn))
        d = {r['fact_id']: r['detalje'] for r in rows}
        if navn == 'bid 2' and (d[cases['offentlig_doed']] != 'koret' or d[cases['offentlig_familie']] != 'kapellet'):
            fejl('%s: forkert detalje på de offentlige sager: %s' % (who, d))
        if sek > 3: fejl('%s %s: %.1f s (anons loft er 3 s)' % (who, navn, sek))
        print('OK %s fact_steddetalje %s: %d rækker (forventet %d), %.2f s' % (who, navn, len(rows), len(forventet), sek))
    # Enkeltsager: kun hvor faktummet må ses.
    forvent = {'offentlig_doed': 1, 'privat': 0, 'levende': 0, 'tom_familie': 0, 'blandet_familie': 0, 'offentlig_familie': 1}
    for k, n in forvent.items():
        code, rows, _ = get(who, '/fact_steddetalje?select=fact_id,detalje&fact_id=eq.%d' % cases[k])
        if code != 200 or len(rows) != n: fejl('%s sag %s: HTTP %s, %d rækker, forventede %d' % (who, k, code, len(rows) if isinstance(rows, list) else -1, n))
    print('OK %s sagerne: offentlig død/offentlig familie ses; privat, levende, tom og blandet familie skjules' % who)
# place_navneform: navneformen er aldrig udleveret (kolonne-SELECT kun på id + detalje).
for who, koder in (('anon', (401,)), ('medlem', (403,))):
    for sti in ('/place_navneform?select=navneform', '/place_navneform?select=place_id', '/place_navneform?select=*',
                '/place_navneform?select=id&place_id=eq.1'):
        code, body, _ = get(who, sti)
        if code not in koder or not isinstance(body, dict) or body.get('code') != '42501':
            fejl('%s GET %s: HTTP %s %s (forventet %s med 42501)' % (who, sti, code, str(body)[:200], koder))
    print('OK %s: place_navneform?select=navneform m.fl. afvises med HTTP %s (42501)' % (who, koder[0]))
# De udleverede kolonner virker (id + detalje), og koblingerne (fact_stedform: fact_id + navneform_id) følger faktummets RLS.
for who in ('anon', 'medlem'):
    code, rows, _ = get(who, '/place_navneform?select=id,detalje&limit=3')
    if code != 200: fejl('%s: select=id,detalje fik HTTP %s' % (who, code))
    alle = ','.join(str(cases[k]) for k in ('offentlig_doed', 'privat', 'levende', 'tom_familie', 'blandet_familie', 'offentlig_familie'))
    code, rows, _ = get(who, '/fact_stedform?select=fact_id,navneform_id&fact_id=in.(%s)' % alle)
    if code != 200 or {r['fact_id'] for r in rows} != {cases['offentlig_doed'], cases['offentlig_familie']}:
        fejl('%s: fact_stedform viser ikke præcis de offentlige sager (HTTP %s, %s)' % (who, code, str(rows)[:200]))
    code, body, _ = get(who, '/fact_stedform?select=place_id')
    if code not in (400, 401, 403): fejl('%s: fact_stedform?select=place_id fik HTTP %s (en ukendt kolonne forventes afvist)' % (who, code))
    print('OK %s: id+detalje og fact_stedform følger faktummets RLS' % who)
print('OK REST-prøve')
PY
python3 -I "$tmp/prove.py" "$port" "$secret" "$tmp/fixtur.json" || { tail -20 "$tmp/postgrest.log" >&2; fail "REST-prøven fejlede"; }
# postgrest holder forbindelser åbne til basen; stop den, før basen droppes.
kill "$pgpid" 2>/dev/null || true; wait "$pgpid" 2>/dev/null || true; pgpid=""
dropdb "$name"
echo "OK test-steder-navneform-rest"
