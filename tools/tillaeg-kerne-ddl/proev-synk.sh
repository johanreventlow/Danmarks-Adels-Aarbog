#!/usr/bin/env bash
# Tillægskernen (#883): kan synk.py se, at prod har ændret noget, blokken bygger på? Kaldes af trin 0 i tests/sql/test-tillaeg-kerne-upgrade.sh og kan køres alene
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
cp docs/runbooks/2026-12-28-tillaeg-kerne-ddl-fortryd.sql $r/docs/runbooks/
cp schema.sql db-migrations.sql db-rls.sql db-verify.sql $r/
g() { env -u GIT_DIR -u GIT_WORK_TREE -u GIT_INDEX_FILE git -C "$r" -c user.name=proeve -c user.email=proeve@example.invalid -c commit.gpgsign=false -c core.hooksPath=/dev/null "$@"; }
g init -q
echo "$objekter" > $r/.git/objects/info/alternates
synk() { python3 $r/$ddl/synk.py "$@" > $t/ud 2>&1; }
nej() {  # <ventet tekst> <argumenter…>
  local tekst=$1
  shift
  if synk "$@"; then fail "synk.py $* sagde ja; ventede »$tekst«"; fi
  grep -qF -- "$tekst" $t/ud || { tail -20 $t/ud >&2; fail "synk.py $* nævner ikke »$tekst«"; }
}
ja() { synk "$@" || { tail -20 $t/ud >&2; fail "synk.py $* sagde nej"; }; }
# Et nyt PROD_SQL: prods filer med en rettelse, som en anden blok kunne have lavet den.
prod() {  # <fil> <python-udtryk, der ændrer teksten t>
  python3 -I - "$r" "$1" "$2" <<'PY'
import sys
from pathlib import Path
def ind(t, navn, linje):   # linjen lige efter funktionens BEGIN
    i = t.index("\nBEGIN\n", t.index(f"CREATE OR REPLACE FUNCTION {navn}(")) + 7
    return t[:i] + f"  {linje}\n" + t[i:]
p = Path(sys.argv[1]) / "prod" / sys.argv[2]
t = p.read_text(encoding="utf-8")
ny = eval(sys.argv[3])
assert ny != t, "rettelsen ramte ikke"
p.write_text(ny, encoding="utf-8")
PY
  g --work-tree="$r/prod" add -A; g --work-tree="$r/prod" commit -qm "$1"
  sed -i.bak "s/^PROD_SQL=.*/PROD_SQL=$(g rev-parse HEAD)/" $r/$ddl/udgangspunkt.sh
}
mkdir $r/prod
for f in schema.sql db-migrations.sql db-rls.sql; do git show "$PROD_SQL:$f" > $r/prod/$f; done
ja --tjek
# 1. En anden blok retter en funktion, blokken også erstatter. schema.sql og blokken er stadig enige, så kun summen af prods gamle krop kan se det.
prod schema.sql "ind(t, 'private.check_import_regel', \"PERFORM 'en anden bloks nye regel';\")"
nej "private.check_import_regel(uuid,bigint,integer,text,jsonb): prods udgave er ændret" --tjek
grep -qF "1 af prods nye linjer står IKKE i blokkens udgave" $t/ud && [ "$(grep -cF "PERFORM 'en anden bloks nye regel';" $t/ud)" = 2 ] || fail "synk.py viser ikke den nye regel"
nej "prods udgave er ændret"
# 2. To på én gang bekræftes hver for sig, og kun dem, der venter på det.
prod schema.sql "ind(t, 'public.red_genaabn_import', \"PERFORM 'endnu en regel';\")"
nej "public.red_genaabn_import(uuid): prods udgave er ændret" --tjek
cp $r/$ddl/byggegrundlag.txt $t/grundlag
for a in '' alle 'private.%' '*'; do nej '' --bekraeft "$a"; done
nej 'Brug: ' --bekraeft
nej 'Brug: ' --bekraeft private.check_import_regel public.red_genaabn_import
nej 'der er intet at bekræfte' --bekraeft private.import_daekning
nej 'er ikke præcis én af de funktioner, blokken erstatter' --bekraeft private.tillaeg_trin
cmp -s $t/grundlag $r/$ddl/byggegrundlag.txt || fail "en afvist bekræftelse skrev noget"
ja --bekraeft private.check_import_regel
grep -qF "PERFORM 'en anden bloks nye regel';" $t/ud || fail "bekræftelsen viser ikke, hvad der bekræftes"
[ "$(diff $t/grundlag $r/$ddl/byggegrundlag.txt | grep -c '^>')" = 1 ] || fail "bekræftelsen ændrede mere end én linje"
nej "public.red_genaabn_import(uuid): prods udgave er ændret" --tjek
! grep -qF 'private.check_import_regel' $t/ud || fail "den bekræftede funktion nævnes stadig"
ja --bekraeft 'public.red_genaabn_import(uuid)'
# 3. Så er det tilstanden, der er læst af det gamle PROD_SQL.
nej 'den er læst af et andet PROD_SQL' --tjek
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
# 5. En erstattet funktion uden linje i byggegrundlaget, en glemt sum i db-verify.sql og en godkendt afvigelse uden begrundelse.
cp $ddl/udgangspunkt.sh $ddl/byggegrundlag.txt $r/$ddl/
ja --tjek
grep -v '^private.import_daekning(' $ddl/byggegrundlag.txt > $r/$ddl/byggegrundlag.txt
nej 'private.import_daekning(uuid): står ikke i' --tjek
cp $ddl/byggegrundlag.txt $r/$ddl/
sed -i.bak "s/'$(python3 -c "import re;t=open('$ddl/foer-tillaeg-kerne.sql').read();print(re.search(r\"private.begin_import_kerne\([^']*', '([0-9a-f]{32})\",t)[1])")'/'00000000000000000000000000000000'/" $r/db-verify.sql
nej 'summer i db-verify.sql, der skal rettes i hånden' --tjek
grep -qF 'private.begin_import_kerne(uuid,uuid,text,text,boolean) har 00000000000000000000000000000000' $t/ud || fail "synk.py viser ikke den forældede sum"
cp db-verify.sql $r/
echo 'foer|private.creation_import|0123456789abcdef|-|' >> $r/$ddl/kendte-afvigelser.txt
nej 'begrundelsen skal være skrevet' --tjek
echo "OK proev-synk: en ny regel i prod, en glemt blok, en forældet sum og en ubegrundet afvigelse stopper synk.py, og funktioner bekræftes én ad gangen"
