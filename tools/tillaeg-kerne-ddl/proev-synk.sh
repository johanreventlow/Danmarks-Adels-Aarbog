#!/usr/bin/env bash
# Nye personer i et tillæg (#883): kan synk.py se, at prod har ændret noget, blokken bygger på? Kaldes af trin 0 i tests/sql/test-tillaeg-nye-personer-upgrade.sh og kan køres alene
# fra repo-roden: bash tools/tillaeg-kerne-ddl/proev-synk.sh. Arbejder i en midlertidig kopi med et opdigtet PROD_SQL; rører hverken checkoutet eller en database.
set -euo pipefail
fail() { echo "PROEV_SYNK_FEJL: $1" >&2; exit 1; }
ddl=tools/tillaeg-kerne-ddl
[ -f $ddl/synk.py ] || fail "kør fra repo-roden"
# shellcheck source=udgangspunkt.sh
. $ddl/udgangspunkt.sh
t=$(mktemp -d); trap 'rm -rf "$t"' EXIT
objekter=$(cd "$(git rev-parse --git-common-dir)" && pwd)/objects
r=$t/repo
mkdir -p $r/$ddl $r/tools/bogtekst-sletning-ddl $r/docs/runbooks
cp $ddl/*.* $r/$ddl/
cp tools/bogtekst-sletning-ddl/synk.py $r/tools/bogtekst-sletning-ddl/
cp docs/runbooks/2026-12-28-tillaeg-kerne-ddl-fortryd.sql docs/runbooks/2026-12-28-tillaeg-nye-personer-ddl-fortryd.sql $r/docs/runbooks/
cp schema.sql db-migrations.sql db-rls.sql db-verify.sql $r/
g() { env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE git -C "$r" -c user.name=proeve -c user.email=proeve@example.invalid -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
g init -q
echo "$objekter" > $r/.git/objects/info/alternates
synk() { python3 $r/$ddl/synk.py "$@" > $t/ud 2>&1; }
nej() {  # <ventet tekst> <argumenter…>
  local tekst=$1
  shift
  if synk "$@"; then fail "synk.py $* sagde ja; ventede »${tekst}«"; fi
  grep -qF -- "$tekst" $t/ud || { tail -20 $t/ud >&2; fail "synk.py $* nævner ikke »${tekst}«"; }
}
ja() { synk "$@" || { tail -20 $t/ud >&2; fail "synk.py $* sagde nej"; }; }
# Et nyt PROD_SQL: prods filer med en rettelse, som en anden blok kunne have lavet den.
prod() {  # <fil> <python-udtryk, der ændrer teksten t> [flettet: ret også checkoutets fil]
  python3 -I - "$r" "$1" "$2" "${3:-}" <<'PY'
import re, sys
from pathlib import Path
def ind(t, navn, linje):   # den første linje i funktionens krop
    m = re.compile(r"\bAS \$\w*\$\n").search(t, t.index(f"CREATE OR REPLACE FUNCTION {navn}("))
    return t[:m.end()] + f"  {linje}\n" + t[m.end():]
p = Path(sys.argv[1]) / "prod" / sys.argv[2]
t = p.read_text(encoding="utf-8")
ny = eval(sys.argv[3])   # kun de faste udtryk, denne prøve selv giver nedenfor
assert ny != t, "rettelsen ramte ikke"
p.write_text(ny, encoding="utf-8")
if sys.argv[4]:   # main er flettet ind, så checkoutet har ændringen med
    p = Path(sys.argv[1]) / sys.argv[2]
    t = p.read_text(encoding="utf-8")
    p.write_text(eval(sys.argv[3]), encoding="utf-8")
PY
  g --work-tree="$r/prod" add -A; g --work-tree="$r/prod" commit -qm "$1"
  sed -i.bak "s/^PROD_SQL=.*/PROD_SQL=$(g rev-parse HEAD)/" $r/$ddl/udgangspunkt.sh
}
mkdir -p $r/prod/$ddl $r/prod/docs/runbooks
for f in schema.sql db-migrations.sql db-rls.sql $ddl/foer-tillaeg-kerne.sql docs/runbooks/2026-12-28-tillaeg-kerne-ddl-fortryd.sql; do git show "$PROD_SQL:$f" > $r/prod/$f; done
ja --tjek
# 1. En anden blok retter en funktion, blokken også erstatter. Er main ikke flettet ind, har checkoutet ikke rettelsen; er den, er det blokken, der mangler den.
regel="ind(t, 'private.person_purge_kontrol', '-- en anden bloks nye regel')"
prod schema.sql "$regel"
nej 'funktioner i schema.sql er hverken prods eller i blokken: private.person_purge_kontrol' --tjek
nej 'er hverken prods eller i blokken'
python3 -I - "$r/schema.sql" <<'PY'
import re, sys
from pathlib import Path
p = Path(sys.argv[1]); t = p.read_text(encoding="utf-8")
m = re.compile(r"\bAS \$\w*\$\n").search(t, t.index("CREATE OR REPLACE FUNCTION private.person_purge_kontrol("))
p.write_text(t[:m.end()] + "  -- en anden bloks nye regel\n" + t[m.end():], encoding="utf-8")
PY
nej 'tillaeg-nye-personer er ikke bygget på de nuværende udgaver' --tjek
grep -qE '^  private.person_purge_kontrol\(.*\)[|][0-9a-f]{32}$' $t/ud && [ "$(grep -cE '[|][0-9a-f]{32}$' $t/ud)" = 1 ] || fail "synk.py nævner ikke netop den ene funktion"
# 2. Linjen er rettet, efter at blokken er set efter: så er det tilstanden, der er læst af det gamle PROD_SQL. Ingen kaldt funktion er ændret.
sed -i.bak "s/^\(private.person_purge_kontrol(.*\)|.*/\1|$(sed -n 's/^  private.person_purge_kontrol(.*|//p' $t/ud)/" $r/$ddl/byggegrundlag-nye-personer.txt
nej 'den er læst af et andet PROD_SQL' --tjek
grep -qF 'Ingen af de funktioner, blokken kun kalder, er ændret' $t/ud || fail "synk.py nævner en kaldt funktion, der ikke er ændret"
# 3. En funktion, blokken kun kalder, er ændret, en anden har fået en navnefælle: begge nævnes.
prod schema.sql "t.replace(\"RAISE EXCEPTION 'REIMPORT_WRITER_ROLE_FORBIDDEN'\", \"RAISE EXCEPTION 'PROEVE_ANDEN_KODE'\", 1) + 'CREATE OR REPLACE FUNCTION private.require_reimport_writer_editor(x integer) RETURNS uuid LANGUAGE sql AS \$\$ SELECT NULL::uuid \$\$;'" flettet
nej 'private.require_reimport_writer_editor(): er ændret i prod' --tjek
grep -qF 'private.require_reimport_writer_editor(x integer): er ny i prod' $t/ud && grep -qE '^    [+].*PROEVE_ANDEN_KODE' $t/ud || fail "synk.py viser ikke, hvad der er ændret i de kaldte funktioner"
# 4. En ny blok i prod uden sin linje i TIDLIGERE, og en, der ikke står øverst.
prod db-migrations.sql 't + "-- BEGIN proeve-blok\n-- END proeve-blok\n"'
nej 'TIDLIGERE i udgangspunkt.sh mangler en linje for: proeve-blok' --tjek
python3 -I - "$r/$ddl/udgangspunkt.sh" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1]); t = p.read_text(encoding="utf-8").rstrip("\n")
assert t.endswith("'")
p.write_text(t[:-1] + "\nproeve-blok|x|y|z'\n", encoding="utf-8")
PY
nej 'den nyeste blok i prod er proeve-blok' --tjek
# 5. En glemt sum i db-verify.sql ses i trin 6. Her: tillaeg-kerne er i prod og må ikke rettes, og en godkendt afvigelse skal have en begrundelse.
cp $ddl/udgangspunkt.sh $ddl/byggegrundlag-nye-personer.txt $r/$ddl/; cp schema.sql $r/
ja --tjek
for f in $ddl/foer-tillaeg-kerne.sql docs/runbooks/2026-12-28-tillaeg-kerne-ddl-fortryd.sql; do
  echo '-- en linje mere' >> $r/$f
  nej "tillaeg-kerne er i prod og må ikke rettes: $f" --tjek; nej "tillaeg-kerne er i prod og må ikke rettes: $f"
  cp $f $r/$f
done
sed -i.bak 's/^-- END tillaeg-kerne$/-- en linje mere\
&/' $r/db-migrations.sql
nej 'tillaeg-kerne er i prod og må ikke rettes: blokken tillaeg-kerne' --tjek
cp db-migrations.sql $r/
for b in '' 'prod: ' 'prod: for kort'; do
  cp $ddl/kendte-afvigelser.txt $r/$ddl/; echo "foer|private.creation_import|0123456789abcdef|-|$b" >> $r/$ddl/kendte-afvigelser.txt
  nej 'begrundelsen skal være skrevet' --tjek
done
# 6. Blokken selv: en funktion uden linje i byggegrundlaget; en funktion, der ikke er ens; andet end funktioner; en sum, der ikke er fulgt med.
cp $ddl/kendte-afvigelser.txt $r/$ddl/
ja --tjek
nye_nej() {  # <ventet tekst> <fil> <python-udtryk, der ændrer teksten t>; filen lægges tilbage
  python3 -I - "$r/$2" "$3" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1]); t = p.read_text(encoding="utf-8")
m = "\n-- BEGIN tillaeg-nye-personer\n"
ny = eval(sys.argv[2])   # kun de faste udtryk nedenfor
assert ny != t, "rettelsen ramte ikke"
p.write_text(ny, encoding="utf-8")
PY
  nej "$1" --tjek
  cp $2 $r/$2
}
nye_nej 'tillaeg-nye-personer er ikke bygget på de nuværende udgaver' $ddl/byggegrundlag-nye-personer.txt "''.join(l for l in t.splitlines(True) if not l.startswith('private.tillaeg_trin()'))"
nye_nej 'har linjer for funktioner, blokken ikke erstatter' $ddl/byggegrundlag-nye-personer.txt "t + 'private.tillaeg_ny(uuid,text)|' + '0' * 32 + '\n'"
nye_nej 'er ikke ens med sin sektion i schema.sql' schema.sql "t[:t.index(m)] + t[t.index(m):].replace('TILLAEG_NY_LOES', 'TILLAEG_NY_LØS')"
nye_nej 'er hverken prods eller i blokken: private.tillaeg_ny' schema.sql "t + 'CREATE OR REPLACE FUNCTION private.tillaeg_ny(p_import_id uuid,p_persona_key text)\nRETURNS jsonb LANGUAGE sql AS \$\$ SELECT NULL::jsonb \$\$;\n'"
nye_nej 'må kun have funktioner og deres rettigheder' db-migrations.sql "t.replace(m, m + 'ALTER TABLE person ADD proeve text;\n')"
nye_nej "skal have summen" db-verify.sql "t[:t.index('\n-- BEGIN-VERIFY tillaeg-nye-personer')] + t[t.index('\n-- BEGIN-VERIFY tillaeg-nye-personer'):].replace(\"('private.tillaeg_ny(uuid,text)','\", \"('private.tillaeg_ny(uuid,text)','0\")"
# Den første funktionslinje med to summer; inventarets egen sum står før den og er ikke en funktions.
nye_nej 'en ældre enhed har' db-verify.sql "t.replace(\"ELSE '\" + t.split(\"',CASE WHEN to_regprocedure('private.tillaeg_ny(uuid,text)') IS NULL THEN '\")[1].split(\"ELSE '\")[1][:32], \"ELSE '\" + '0' * 32, 1)"
ja --tjek
# 7. Dens før-kontrol, tilbagerulning og summer er skrevet af synk.py: en rettelse i hånden og en ændret kontrol ses, og en ny kørsel giver filerne igen.
nf=$ddl/foer-tillaeg-nye-personer.sql nr=docs/runbooks/2026-12-28-tillaeg-nye-personer-ddl-fortryd.sql
nye_nej "$nr" $nr "t.replace('DROP FUNCTION IF EXISTS private.tillaeg_ny(uuid,text);\n', '')"                       # en ny funktion ville blive liggende
nye_nej "$nr" $nr "t.replace('CREATE OR REPLACE FUNCTION private.tillaeg_trin()', 'CREATE OR REPLACE FUNCTION private.tillaeg_trin ()')"   # ikke prods krop, ordret
nye_nej "$nr" $nr "t.replace(\"    ('private.tillaeg_ny(uuid,text)', '\", \"    ('private.tillaeg_ny(uuid,text)', '0\")"
nye_nej "$nf" $nf "t.replace(\"'TN_FOER_TILSTAND\", \"'TK_FOER_TILSTAND\")"                                               # kontrollen er kernens egen
nye_nej "$nf" $nf "t.replace(\"    'private.tillaeg_ny',\n\", '')"
nye_nej "$ddl/koer-blok.zsh" $nr "t + '-- en linje mere\n'"                                                              # kun summen kan se det, der står uden for listerne
nye_nej "$ddl/koer-blok.zsh" $ddl/efter-tillaeg-nye-personer.sql "t + '-- en linje mere\n'"
nye_nej "$ddl/koer-blok.zsh" $ddl/koer-blok.zsh "t.replace('ANTAL_NYE=', 'ANTAL_NYE=1')"
nye_nej 'den er læst af et andet PROD_SQL' $nf "t.replace('PROD_SQL $PROD_SQL\n', 'PROD_SQL ' + '0' * 40 + '\n')"
nye_nej 'kaldt: mangler private.import_personer; for meget intet' $nf "''.join(l for l in t.splitlines(True) if not l.startswith(\"    ('kaldt', 'private.import_personer(\"))"
nye_nej 'kroppen er en anden nu: private.import_personer(uuid)' $nf "t.replace(\"    ('kaldt', 'private.import_personer(uuid)', '\", \"    ('kaldt', 'private.import_personer(uuid)', '00000000\").replace(\"'\" + '00000000' + t.split(\"('kaldt', 'private.import_personer(uuid)', '\")[1][:32], \"'\" + '00000000' + t.split(\"('kaldt', 'private.import_personer(uuid)', '\")[1][8:32])"
# Blokken gør en funktion, den erstatter, VOLATILE. Så er kroppen ikke hele forskellen, og driftkontrollen ville sige nej til enten den nye eller den gamle.
hoved="t[:t.index(m)] + t[t.index(m):].replace('LANGUAGE sql STABLE SET search_path=pg_catalog,private AS \$tillaeg_trin\$', 'LANGUAGE sql VOLATILE SET search_path=pg_catalog,private AS \$tillaeg_trin\$')"
python3 -I - "$r/db-migrations.sql" "$hoved" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1]); t = p.read_text(encoding="utf-8"); p.write_text(eval(sys.argv[2], {"t": t, "m": "\n-- BEGIN tillaeg-nye-personer\n"}), encoding="utf-8")
PY
sed -i.bak "/^-- BEGIN-VERIFY tillaeg-nye-personer/,/^-- END-VERIFY tillaeg-nye-personer/s/^\(    ('private.tillaeg_trin()','[0-9a-f]*'\),'s'/\1,'v'/" $r/db-verify.sql
nye_nej 'skifter mere end kroppen på private.tillaeg_trin()' schema.sql "$hoved"
cp db-migrations.sql db-verify.sql $r/
# Uden --tjek skriver synk.py det rigtige igen, og kernens filer bliver, som de er.
sed -i.bak -e '/^DROP FUNCTION IF EXISTS private.tillaeg_ny(/d' $r/$nr
sed -i.bak -e 's/^SHA_NYE_BLOK=.*/SHA_NYE_BLOK=-/' $r/$ddl/koer-blok.zsh
ja
for f in $nf $nr $ddl/koer-blok.zsh $ddl/foer-tillaeg-kerne.sql docs/runbooks/2026-12-28-tillaeg-kerne-ddl-fortryd.sql; do cmp $f $r/$f >&2 || fail "synk.py skrev ikke $f, som den er"; done
echo "OK proev-synk: en ny regel i prod, en glemt blok, en forældet sum, en rettelse i kernen og en ubegrundet afvigelse stopper synk.py, og tillaeg-nye-personers filer følger med"
