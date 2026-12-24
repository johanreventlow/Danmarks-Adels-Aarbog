#!/usr/bin/env bash
# Hele sikkerhedskopien fra ende til anden med rigtige programmer (pg_dump, pg_restore, psql, age, sftp) på LOKALE, opdigtede data.
# Aldrig mod prod, en server ude på nettet eller brugerens nøgler og mapper. Fra repo-roden:
#   bash tools/sikkerhedskopi/proev-lokalt.sh
# Kræver macOS, age, PostgreSQL 17 og en lokal superbruger over unix-socket. Kører ikke i CI.
# Alt ligger i en ny mktemp-mappe. To baser, sk_test_<tilfældigt>_a og _b, oprettes og fjernes igen; andre baser røres ikke.
set -euo pipefail
umask 077

stop() { echo "STOP PROEV: $1" >&2; exit 1; }

# Kun den lokale socket: intet fra miljøet må pege et andet sted hen.
for v in $(compgen -e | grep '^PG' || true); do unset "$v"; done

B=/opt/homebrew/bin
for p in $B/python3 $B/psql $B/createdb $B/dropdb $B/pg_dump $B/pg_restore $B/age $B/age-keygen /usr/bin/sftp \
         /usr/libexec/sftp-server /usr/bin/tmutil /usr/bin/caffeinate /bin/zsh; do
  [ -x "$p" ] || stop "$p mangler"
done
$B/python3 -I -c 'import sys; sys.exit(sys.version_info < (3, 11))' || stop "$B/python3 er ældre end 3.11"

REPO=$(cd "$(dirname "$0")/../.." && pwd -P)
SK=$REPO/tools/sikkerhedskopi/sikkerhedskopi.zsh
[ -f "$SK" ] && [ -f "$REPO/schema.sql" ] || stop "scriptet ligger ikke i et checkout af repoet"

T=''; BASE_A=''; BASE_B=''; SERVER_PID=''; KOPI_PID=''
ryd() {
  local rest=0 base
  trap '' INT TERM HUP
  [ -z "$KOPI_PID" ] || kill -9 "$KOPI_PID" 2>/dev/null || true
  [ -z "$SERVER_PID" ] || { kill "$SERVER_PID" 2>/dev/null || true; wait "$SERVER_PID" 2>/dev/null || true; }
  for base in $BASE_A $BASE_B; do  # kun navne, denne kørsel selv har oprettet
    $B/dropdb --force "$base" || { echo "HUSK: basen $base ligger stadig; fjern den med: dropdb $base" >&2; rest=1; }
  done
  [ -z "$T" ] || rm -rf "$T" || rest=1
  KOPI_PID=''; SERVER_PID=''; BASE_A=''; BASE_B=''; T=''
  return $rest
}
trap 'ryd || true' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

T=$(mktemp -d "${TMPDIR:-/tmp}/sk-proev.XXXXXX")
T=$(cd "$T" && pwd -P)
mkdir "$T/hjem" "$T/server" "$T/storage"
export HOME=$T/hjem  # psql og zsh må ikke læse brugerens egne filer

q() { $B/psql -X -q -w -At -v ON_ERROR_STOP=1 -d "$1" "${@:2}"; }
[ "$(q postgres -c 'SELECT inet_server_addr() IS NULL')" = t ] || stop "forbindelsen er ikke en lokal socket"
[ "$(q postgres -c 'SELECT rolsuper FROM pg_roles WHERE rolname = current_user')" = t ] || stop "der kræves en lokal superbruger"

# ---------- Baser ----------
tilfaeldig=$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n')
a=sk_test_${tilfaeldig}_a
b=sk_test_${tilfaeldig}_b
[ "$(q postgres -c "SELECT count(*) FROM pg_database WHERE datname IN ('$a', '$b')")" = 0 ] || stop "$a eller $b findes allerede"
$B/createdb "$a"; BASE_A=$a
for f in tests/sql/evidence-promotion-bootstrap.sql schema.sql; do
  q "$a" -f "$REPO/$f" > "$T/skema.txt" 2>&1 || { tail -5 "$T/skema.txt" >&2; stop "$f kunne ikke indlæses"; }
done

# ---------- Opdigtede data og Storage-attrap ----------
# To bøtter, der kun adskiller sig ved store og små bogstaver; ét klart medie mangler sin fil; én fil har intet medie.
cat > "$T/data.py" <<'PY'
import hashlib
import json
import sys
from pathlib import Path

mappe = Path(sys.argv[1])
filer = [("media", "portraet et.jpg"), ("media", "æøå/portraet to.jpg"), ("media", "thumb/et.jpg"),
         ("Media", "portraet tre.jpg"), ("Media", "uden medie.jpg"),
         *(("media", f"flere/{i}.jpg") for i in range(12))]  # så det ene medie uden fil er under 10 % af de klare
manifest = []
for nr, (boette, sti) in enumerate(filer):
    indhold = f"opdigtet billede {nr}\n".encode() * (1000 + nr)
    (mappe / "storage" / str(nr)).write_bytes(indhold)
    manifest.append({"boette": boette, "sti": sti, "fil": str(nr)})
(mappe / "manifest.json").write_text(json.dumps(manifest, ensure_ascii=False))


def medie(nr, boette, sti, status="klar"):
    fil = mappe / "storage" / str(nr)
    stoerrelse = fil.stat().st_size if status == "klar" else "NULL"
    sha = f"'{hashlib.sha256(fil.read_bytes()).hexdigest()}'" if status == "klar" and fil.exists() else "NULL"
    return (f"INSERT INTO media(id, slags, titel, bucket, storage_path, byte_size, sha256, upload_status) "
            f"VALUES ({nr + 1}, 'portræt', 'Opdigtet billede', '{boette}', '{sti}', {stoerrelse}, {sha}, '{status}');")


sql = ["INSERT INTO auth.users(id, email) VALUES ('00000000-0000-0000-0000-000000000001', 'opdigtet@example.invalid');",
       "INSERT INTO person(visning_navn) SELECT 'Opdigtet Person ' || g FROM generate_series(1, 40) g;",
       "INSERT INTO fact(subjekt_type, subjekt_id, faktatype) SELECT 'person', id, f FROM person, unnest(ARRAY['navn', 'fødsel']) f;",
       "INSERT INTO storage.buckets(id, name) VALUES ('Media', 'Media');",
       *(f"INSERT INTO storage.objects(bucket_id, name) VALUES ('{boette}', '{sti}');" for boette, sti in filer),
       "CREATE TABLE auth.identities(id uuid PRIMARY KEY, user_id uuid REFERENCES auth.users(id));",
       "INSERT INTO auth.identities SELECT gen_random_uuid(), id FROM auth.users;",
       medie(0, *filer[0]), medie(1, *filer[1]), medie(3, *filer[3]),
       *(medie(nr, *filer[nr]) for nr in range(5, 17)),
       "INSERT INTO media(id, slags, bucket, storage_path, byte_size, upload_status) VALUES (50, 'portræt', 'media', 'mangler.jpg', 1, 'klar'), "
       "(51, 'portræt', 'media', 'kladde.jpg', NULL, 'kladde');",
       f"INSERT INTO media_variant(media_id, tier, storage_path, byte_size) VALUES (1, 'thumb', 'thumb/et.jpg', "
       f"{(mappe / 'storage' / '2').stat().st_size});",
       "INSERT INTO change_set(operation) SELECT 'opdigtet' FROM generate_series(1, 3);",
       "INSERT INTO change_event(change_set_id, seq, tabel, row_pk, op) "
       "SELECT id, 1, 'person', jsonb_build_object('id', id), 'UPDATE' FROM change_set;"]
(mappe / "data.sql").write_text("\n".join(sql) + "\n")
PY
$B/python3 -I "$T/data.py" "$T"
q "$a" -1 -f "$T/data.sql" > "$T/data.txt" 2>&1 || { tail -5 "$T/data.txt" >&2; stop "de opdigtede data kunne ikke indlæses"; }

# Kun de tre kald, sikkerhedskopien bruger. Findes filen »langsom«, venter en filhentning, og »venter« viser det.
cat > "$T/attrap_storage.py" <<'PY'
import json
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import unquote

mappe = Path(sys.argv[1])
manifest = json.loads((mappe / "manifest.json").read_text())


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *a):
        pass

    def svar(self, status, krop):
        self.send_response(status)
        self.send_header("Content-Length", str(len(krop)))
        self.end_headers()
        self.wfile.write(krop)

    def do_GET(self):
        if self.path == "/storage/v1/bucket":
            return self.svar(200, json.dumps([{"id": b} for b in sorted({f["boette"] for f in manifest})]).encode())
        boette, sti = unquote(self.path).removeprefix("/storage/v1/object/").split("/", 1)
        while (mappe / "langsom").exists():
            (mappe / "venter").touch()
            time.sleep(0.1)
        for f in manifest:
            if (f["boette"], f["sti"]) == (boette, sti):
                return self.svar(200, (mappe / "storage" / f["fil"]).read_bytes())
        self.svar(404, b"{}")

    def do_POST(self):
        self.rfile.read(int(self.headers["Content-Length"]))
        boette = unquote(self.path).rsplit("/", 1)[1]
        navne = [{"name": f["sti"]} for f in manifest if f["boette"] == boette]
        self.svar(200, json.dumps({"objects": navne, "hasNext": False}).encode())


server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
server.handle_error = lambda *a: None  # den dræbte kopi lukker forbindelsen
(mappe / "port.ny").write_text(str(server.server_port))
(mappe / "port.ny").rename(mappe / "port")
server.serve_forever()
PY
$B/python3 -I "$T/attrap_storage.py" "$T" 2> "$T/storage.fejl" &
SERVER_PID=$!
for _ in $(seq 600); do [ -f "$T/port" ] && break; sleep 0.1; done
[ -f "$T/port" ] || { cat "$T/storage.fejl" >&2; stop "Storage-attrappen startede ikke"; }

$B/age-keygen -o "$T/age.key" 2> /dev/null
MILJOE=(HOME="$T/hjem" PATH=/usr/bin:/bin SIKKERHEDSKOPI_TEST=1 SIKKERHEDSKOPI_ROD="$T/rod" PGDATABASE="$a"
        SUPABASE_URL="http://127.0.0.1:$(cat "$T/port")" SUPABASE_SERVICE_ROLE=opdigtet-noegle
        SFTP_HOST=127.0.0.1 SFTP_USER=proeve SFTP_DIR="$T/server" SFTP_KEY="$T/ingen-ssh-noegle"
        SIKKERHEDSKOPI_AGE_NOEGLE="$T/age.key" SIKKERHEDSKOPI_AGE_MODTAGER="$($B/age-keygen -y "$T/age.key")")
LOKAL=$T/rod/kopier
FJERN=$T/server/sikkerhedskopi

# <forventet exit> <forventet tekst> <kommando …>. Hver linje skal have en kendt form og må ikke rumme data.
n=0; UD=''; START=(/bin/zsh "$SK")
sk() {
  local kode=$1 tekst=$2 rc=0
  shift 2
  n=$((n + 1)); UD=$T/ud-$n.txt
  env -i "${MILJOE[@]}" "${START[@]}" "$@" > "$UD" 2>&1 || rc=$?
  sed "s|$T|<mappe>|g; s/^/    /" "$UD"
  [ "$rc" = "$kode" ] || stop "»$1« gav exit $rc, forventede $kode"
  grep -qF -- "$tekst" "$UD" || stop "»$1« skrev ikke »$tekst«"
  ! grep -qvE '^(OK|ANTAL|BEMÆRK|STOP|SLETTET)[ :]' "$UD" || stop "»$1« skrev en linje med en ukendt form"
  ! grep -qE 'Opdigtet|portraet|opdigtet-noegle|\.jpg' "$UD" || stop "»$1« skrev data eller en hemmelighed"
}
ok() { echo "OK $1"; }
navn_i() { grep -oE 'daa-kopi-[0-9]{8}T[0-9]{6}Z\.tar\.age' "$UD" | tail -1; }  # STOP-linjen står sidst; før den kan den forrige kopi være nævnt
sha() { shasum -a 256 "$1" | cut -d' ' -f1; }
hel() {  # <navn> <sha256>: kopien og kvitteringen er der begge steder, og indholdet er uændret
  [ "$(sha "$LOKAL/$1")" = "$2" ] && [ "$(sha "$FJERN/$1")" = "$2" ] || stop "kopien $1 er væk eller ændret"
  cmp -s "$LOKAL/$1.json" "$FJERN/$1.json" || stop "kvitteringerne til $1 er ikke ens"
}
ingen_klartekst() { [ -z "$(find "$T/rod/arbejde" -mindepth 1 2>/dev/null)" ] || stop "der ligger rester i arbejde/"; }
taelling() {  # <base>: antal rækker i hver tabel i public og private
  q "$1" <<'SQL'
SELECT format('SELECT %L || '' '' || count(*) FROM %I.%I', n.nspname || '.' || c.relname, n.nspname, c.relname)
  FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
 WHERE n.nspname IN ('public', 'private') AND c.relkind IN ('r', 'p') ORDER BY n.nspname, c.relname \gexec
SQL
}

# ---------- To kopier, status og kraev-frisk ----------
sk 1 'STOP INGEN_KOPI' status
q "$a" -c "INSERT INTO storage.objects(bucket_id, name) VALUES ('media', 'udeladt.jpg')"
sk 1 'STOP FILER: listen fra Storage mangler 1 ' kopi
[ -z "$(ls -A "$LOKAL" "$FJERN" | grep daa-kopi)" ] || stop "en afkortet liste gav en kopi"
q "$a" -c "DELETE FROM storage.objects WHERE name = 'udeladt.jpg'"
ok "en liste fra Storage, der mangler en fil, giver ingen kopi"
sleep 1
sk 0 'BEMÆRK MANGLER_I_STORAGE: 1' kopi
k1=$(navn_i); s1=$(sha "$LOKAL/$k1")
hel "$k1" "$s1"; ingen_klartekst
sleep 1
sk 0 'OK kopi: daa-kopi-' kopi
k2=$(navn_i); s2=$(sha "$LOKAL/$k2")
[ "$k1" != "$k2" ] || stop "de to kopier har samme navn"
hel "$k1" "$s1"; hel "$k2" "$s2"; ingen_klartekst
sk 0 "OK nyeste: $k2" status
grep -qx 'ANTAL lokalt 2' "$UD" && grep -qx 'ANTAL server 2' "$UD" || stop "status tæller ikke to kopier begge steder"
sk 0 'OK kopi_frisk: ' kraev-frisk
ok "to kopier, status og kraev-frisk"

# ---------- Den faste rytme uden launchd (i testtilstand skrives beskeder og dialoger som BEMÆRK-linjer) ----------
sk 0 'OK tjek' tjek
! grep -qE 'BESKED|DIALOG' "$UD" || stop "tjek sagde til, selv om kopien er frisk"
[ "$(ls -A "$LOKAL" | wc -l | tr -d ' ')" = 4 ] || stop "tjek tog en kopi, selv om den nyeste er frisk"
mkdir -p "$T/rod/arbejde/draebt"; echo klartekst > "$T/rod/arbejde/draebt/db.dump"
sk 0 'OK tjek' tjek
ingen_klartekst
sk 0 'OK proeve' proeve
grep -q '^BEMÆRK BESKED: Prøve' "$UD" || stop "proeve viste ingen besked"
[ -z "$(ls -A "$FJERN" | grep '\.del$')" ] || stop "proeve efterlod en fil på serveren"
ingen_klartekst
# Som launchd starter dem: gennem vagten i plisten, og med en udgave, der er skadet, mangler eller ikke har en Python.
# Uden den rigtige osascript: heller ikke en fejl i vagten må kunne vise en dialog.
VAGT=$($B/python3 -I -B -c 'import sys; sys.path.insert(0, sys.argv[1]); import attrap, planlaeg; print(*attrap.uden_osascript([planlaeg.VAGT]))' "$REPO/tools/sikkerhedskopi")
vagten() { START=(/usr/bin/env -u SSH_AUTH_SOCK /bin/sh -c "$VAGT" sikkerhedskopi "$1"); }
vagten "$SK"
sk 0 'OK tjek' tjek
sk 0 'OK proeve' proeve
mkdir "$T/skadet"
sed 's|^python=.*|python=/findes/ikke|' "$SK" > "$T/skadet/uden-python.zsh"
cp "$SK" "$REPO/tools/sikkerhedskopi/cli.py" "$T/skadet"; chmod 700 "$T/skadet/"*.zsh
KAN_IKKE='BEMÆRK DIALOG: Sikkerhedskopien kan ikke starte'
vagten "$T/skadet/uden-python.zsh"; sk 1 "$KAN_IKKE" tjek
grep -q '^STOP PYTHON: ' "$UD" || stop "det fremgår ikke, at Python mangler"
vagten "$T/skadet/sikkerhedskopi.zsh"; sk 1 "$KAN_IKKE" ugentlig
grep -qx 'STOP SKADET: ModuleNotFoundError' "$UD" || stop "en skadet udgave skrev ikke kun fejltypen"
vagten "$T/skadet/findes-ikke.zsh"; sk 127 "$KAN_IKKE" ugentlig
: > "$T/skadet/cli.py"
vagten "$T/skadet/sikkerhedskopi.zsh"; sk 1 "$KAN_IKKE" tjek
grep -qx 'STOP SKADET: cli.py er ikke hel' "$UD" || stop "en tom cli.py blev taget for en kørsel"
START=(/bin/zsh "$SK")
hel "$k1" "$s1"; hel "$k2" "$s2"
ok "tjek på en frisk kopi, tjek rydder rester, proeve og vagten"

# ---------- Udpakning og gendannelse ----------
sk 0 "OK udpak: $k2" udpak "$k2" "$T/udpak"
cat > "$T/tjek_udpak.py" <<'PY'
import json
import sys
from pathlib import Path

mappe, udpak = Path(sys.argv[1]), Path(sys.argv[2])
manifest = {(f["boette"], f["sti"]): (mappe / "storage" / f["fil"]).read_bytes()
            for f in json.loads((mappe / "manifest.json").read_text())}
pakket = {(f["boette"], f["sti"]): (udpak / "filer" / f["boette"] / nr).read_bytes()
          for nr, f in json.loads((udpak / "indhold.json").read_text())["filer"].items()}
sys.exit(pakket != manifest)
PY
$B/python3 -I "$T/tjek_udpak.py" "$T" "$T/udpak" || stop "de udpakkede filer er ikke dem, der ligger i Storage"
# Som i runbooken: logningen slås fra på den nye base, før der kommer data i den.
$B/createdb "$b"; BASE_B=$b
for g in log_min_messages=panic log_min_error_statement=panic log_statement=none log_min_duration_statement=-1 \
         log_min_duration_sample=-1 log_duration=off log_transaction_sample_rate=0 log_parameter_max_length_on_error=0; do
  q "$b" -c "ALTER DATABASE $b SET ${g%%=*} = '${g#*=}'"
done
[ "$(q "$b" -c "SELECT current_setting('log_min_messages') || current_setting('log_min_error_statement') || current_setting('log_statement')")" = panicpanicnone ] \
  || stop "logningen kunne ikke slås fra"
rc=0
LC_ALL=C $B/pg_restore --no-owner -d "$b" "$T/udpak/db.dump" > /dev/null 2> "$T/restore.fejl" || rc=$?
(( rc == 0 )) || { (( rc == 1 )) && grep -q '^pg_restore: warning: errors ignored on restore: ' "$T/restore.fejl"; } \
  || stop "pg_restore nåede ikke til ende, exit $rc"
! grep -qE '(^|[^A-Za-z0-9_])"?(public|private)"?\."?[a-z_]' "$T/restore.fejl" || stop "gendannelsen ramte fejl i public eller private"
! grep -qE 'COPY failed|Command was: COPY' "$T/restore.fejl" || stop "en tabel fik ikke sine rækker"
echo "ANTAL restore_fejl $(grep -c '^pg_restore: error:' "$T/restore.fejl" || true)"
taelling "$a" > "$T/antal_a"
taelling "$b" > "$T/antal_b"
diff "$T/antal_a" "$T/antal_b" || stop "antallet af rækker er ikke det samme efter gendannelsen"
[ "$(wc -l < "$T/antal_a")" -gt 50 ] && grep -qx 'public.person 40' "$T/antal_a" && grep -qx 'public.fact 80' "$T/antal_a" \
  || stop "tællingen dækker ikke de forventede tabeller"
[ "$(q "$b" -c 'SELECT count(*) FROM auth.users')" = 1 ] || stop "kontoen kom ikke med"
[ "$(q "$b" -c 'SELECT count(*) FROM auth.identities')" = 1 ] || stop "login-identiteten kom ikke med"
[ "$($B/pg_restore -a -n auth -t identities -f - "$T/udpak/db.dump" | awk '/^COPY /{i=1; next} /^\\\.$/{i=0} i' | wc -l | tr -d ' ')" = 1 ] \
  || stop "runbookens optælling af login-identiteter i dumpet passer ikke"
# Runbookens kontrol skal se begge slags tab: rækker, der ikke kan lægges ind, og en tabel, der aldrig blev oprettet.
oedelagt() {  # <tabel i auth>
  rc=0
  LC_ALL=C $B/pg_restore -a -n auth -t "$1" -d "$b" "$T/udpak/db.dump" > /dev/null 2> "$T/oedelagt.fejl" || rc=$?
  [ "$rc" = 1 ] && [ "$(grep -cE 'COPY failed|Command was: COPY' "$T/oedelagt.fejl")" = 1 ]
}
oedelagt users || stop "kontrollen ser ikke rækker, der ikke kunne lægges ind"
q "$b" -c 'DROP TABLE auth.identities'
oedelagt identities || stop "kontrollen ser ikke en tabel, der mangler"
ok "gendannet: $(wc -l < "$T/antal_b" | tr -d ' ') tabeller i public og private har samme antal rækker"
rm -rf "$T/udpak"

q "$a" -c "INSERT INTO change_set(operation) VALUES ('opdigtet')"
sk 1 'STOP KOPI_NYE_DATA' kraev-frisk
ok "kraev-frisk ser nye ændringer"

# ---------- launchd stopper opgaven midt i en kopi ----------
vent_paa_billeder() {
  for _ in $(seq 600); do
    [ -f "$T/venter" ] && return
    kill -0 "$KOPI_PID" 2>/dev/null || stop "kopien sluttede, før den kunne stoppes"
    sleep 0.2
  done
  stop "kopien nåede ikke til billederne"
}
sleep 1
touch "$T/langsom"
vagten "$SK"
env -i "${MILJOE[@]}" "${START[@]}" ugentlig > "$T/ud-stoppet.txt" 2>&1 &
KOPI_PID=$!
START=(/bin/zsh "$SK")
vent_paa_billeder
kill -TERM "$KOPI_PID"
rc=0; wait "$KOPI_PID" 2>/dev/null || rc=$?
KOPI_PID=''
rm "$T/langsom" "$T/venter"
[ "$rc" = 1 ] && grep -q '^STOP AFBRUDT: ' "$T/ud-stoppet.txt" || stop "signalet nåede ikke frem til kopien"
! grep -q DIALOG "$T/ud-stoppet.txt" || stop "en stoppet opgave viste en dialog"
ingen_klartekst
hel "$k1" "$s1"; hel "$k2" "$s2"
ok "en opgave, launchd stopper, rydder sin klartekst"

# ---------- kill -9 midt i en kopi ----------
sleep 1
touch "$T/langsom"
env -i "${MILJOE[@]}" /bin/zsh "$SK" kopi > "$T/ud-draebt.txt" 2>&1 &
KOPI_PID=$!
vent_paa_billeder
kill -9 "$KOPI_PID"
wait "$KOPI_PID" 2>/dev/null || true
KOPI_PID=''
rm "$T/langsom"
[ -n "$(find "$T/rod/arbejde" -name db.dump)" ] || stop "der lå ingen klartekst efter kill -9, så prøven viser intet"
hel "$k1" "$s1"; hel "$k2" "$s2"
ok "efter kill -9 ligger der klartekst, og begge kopier er hele"
# En opdigtet kopi på 200 dage begge steder, så der er noget at slette.
gammel=$(/opt/homebrew/bin/python3 -I -B - "$REPO/tools/sikkerhedskopi" "$T/age.key" "$LOKAL" "$FJERN" "$k2" <<'PY'
import json, shutil, sys
from datetime import datetime, timedelta
from pathlib import Path
kode, noegle, lokal, fjern, navn = sys.argv[1:]
sys.path.insert(0, kode)
import kopi
k = json.loads((Path(lokal) / (navn + ".json")).read_bytes())
tid = datetime.fromisoformat(k["tid"]) - timedelta(days=200)
k.update(navn=kopi.kopi_navn(tid), tid=tid.isoformat())
k["segl"] = kopi.segl(Path(noegle), k)
for mappe in (Path(lokal), Path(fjern)):
    shutil.copyfile(mappe / navn, mappe / k["navn"])
    (mappe / (k["navn"] + ".json")).write_bytes(kopi.kvittering_tekst(k))
print(k["navn"])
PY
)
sk 0 'SLETTET server: 1' kopi
k3=$(navn_i); s3=$(sha "$LOKAL/$k3")
ingen_klartekst
# Sletteregel: kun kopien på 200 dage fjernes; alle under 30 dage bliver, også flere fra samme dag.
grep -qx 'SLETTET lokalt: 1' "$UD" || stop "den lokale oprydning skete ikke"
hel "$k1" "$s1"; hel "$k2" "$s2"; hel "$k3" "$s3"
[ ! -e "$LOKAL/$gammel" ] && [ ! -e "$FJERN/$gammel" ] || stop "kopien på 200 dage ligger der stadig"
diff <(ls -A "$LOKAL") <(ls -A "$FJERN") || stop "der ligger forskellige filer de to steder"
ok "næste kørsel ryddede klarteksten væk og beholdt de kopier, reglen siger"

# ---------- Fald og godkend (serverens rename skal overskrive kvitteringen) ----------
q "$a" -c "DELETE FROM fact WHERE faktatype = 'fødsel'"
sleep 1
sk 1 'STOP FALD: fact' kopi
k4=$(navn_i); s4=$(sha "$LOKAL/$k4")
hel "$k4" "$s4"; hel "$k1" "$s1"; hel "$k3" "$s3"; ingen_klartekst
grep -qx "BEMÆRK FORRIGE: $k3" "$UD" && grep -qx 'ANTAL fact 40' "$UD" && grep -qx 'ANTAL forrige_fact 80' "$UD" \
  || stop "tallene til sammenligning stod ikke før STOP"
sk 0 "BEMÆRK IKKE_GODKENDT: $k4" status
sk 0 "BEMÆRK DIALOG: Den nyeste kopi, $k4" tjek
hel "$k4" "$s4"; [ "$(ls -A "$LOKAL" | wc -l | tr -d ' ')" = 8 ] || stop "tjek tog en ny kopi, mens en venter på et ja"
sk 0 "OK godkend: $k4 er godkendt begge steder" godkend "$k4"
hel "$k4" "$s4"
grep -q '"godkendt": true' "$FJERN/$k4.json" || stop "serverens kvittering blev ikke overskrevet"
sk 0 "OK nyeste: $k4" status
ok "godkend har overskrevet kvitteringen begge steder"

# ---------- Godkend på en server, der ikke vil omdøbe oven i en fil ----------
cat > "$T/sftp-uden-overskriv" <<'SH'
#!/bin/bash
exec /usr/bin/sftp "${@:1:$#-1}" "/usr/libexec/sftp-server -P posix-rename"
SH
chmod 700 "$T/sftp-uden-overskriv"
cat > "$T/uden_overskriv.py" <<'PY'
import runpy
import sys

mappe, sftp, *arg = sys.argv[1:]
sys.path.insert(0, mappe)
import programmer  # noqa: E402
programmer.PROGRAMMER["sftp"] = [sftp]
sys.argv = ["cli.py", *arg]
runpy.run_path(mappe + "/cli.py", run_name="__main__")
PY
echo x > "$T/server/x"; echo y > "$T/server/y"
rc=0
printf 'rename "%s" "%s"\n' "$T/server/x" "$T/server/y" | "$T/sftp-uden-overskriv" -b - -D egal > /dev/null 2>&1 || rc=$?
[ "$rc" = 1 ] && [ "$(cat "$T/server/y")" = y ] || stop "prøveserveren overskriver, så prøven viser intet"
q "$a" -c "DELETE FROM fact WHERE subjekt_id > 20"
sleep 1
START=($B/python3 -I -B "$T/uden_overskriv.py" "$REPO/tools/sikkerhedskopi" "$T/sftp-uden-overskriv")
sk 1 'STOP FALD: fact' kopi
k5=$(navn_i); s5=$(sha "$LOKAL/$k5")
sk 0 "OK godkend: $k5 er godkendt begge steder" godkend "$k5"
hel "$k5" "$s5"; hel "$k4" "$s4"; hel "$k1" "$s1"; hel "$k3" "$s3"
grep -q '"godkendt": true' "$FJERN/$k5.json" || stop "serverens kvittering blev ikke erstattet"
[ -z "$(ls -A "$FJERN" | grep '\.del$')" ] || stop "der ligger en midlertidig fil på serveren"
rm "$FJERN/$k5.json"  # som efter en godkendelse, der blev afbrudt midt i skiftet
sk 0 "OK godkend: $k5 er godkendt begge steder" godkend "$k5"
hel "$k5" "$s5"
START=(/bin/zsh "$SK")
ok "godkend erstatter kvitteringen, også når serveren ikke overskriver"

# ---------- Ny Mac: tom rod, ingen SUPABASE_-indstillinger, kopien findes kun på serveren ----------
FULD=("${MILJOE[@]}"); MILJOE=()
for v in "${FULD[@]}"; do [[ $v == SUPABASE_* ]] || MILJOE+=("$v"); done
MILJOE+=(SIKKERHEDSKOPI_ROD="$T/ny-rod")  # den sidste værdi vinder
sk 1 'STOP IKKE_LOKAL' kopi
sk 0 'BEMÆRK KUN_SERVERENS_KVITTERING: 1' udpak "$k4" "$T/udpak-ny"
[ "$(sha "$FJERN/$k4")" = "$s4" ] || stop "serverens kopi er ændret"
$B/pg_restore -f /dev/null "$T/udpak-ny/db.dump" || stop "dumpet fra serveren kan ikke læses"
ok "udpakning alene fra serveren, uden SUPABASE_-indstillinger"

# En fremmed på serveren bytter pakken ud og retter kvitteringen, så størrelse og sha256 passer.
cp -R "$T/server" "$T/server-falsk"
F=$T/server-falsk/sikkerhedskopi/$k4
echo falsk | $B/age -r "$($B/age-keygen -y "$T/age.key")" -o "$F.ny"
mv "$F.ny" "$F"
$B/python3 -I - "$F.json" "$(sha "$F")" "$(wc -c < "$F" | tr -d ' ')" <<'PY'
import json
import sys
from pathlib import Path

fil = Path(sys.argv[1])
fil.write_text(json.dumps({**json.loads(fil.read_text()), "sha256": sys.argv[2], "bytes": int(sys.argv[3])}))
PY
MILJOE+=(SFTP_DIR="$T/server-falsk")
sk 1 'STOP KVITTERING_FALSK' udpak "$k4" "$T/udpak-falsk"
[ ! -e "$T/udpak-falsk" ] || stop "den ombyttede kopi blev pakket ud"
ok "en pakke, serveren har byttet ud, bliver ikke låst op"

ryd || stop "oprydningen blev ikke færdig"
trap - EXIT
echo "OK proev-lokalt"
