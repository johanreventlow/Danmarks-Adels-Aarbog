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
import sys
from pathlib import Path
def ind(t, navn, linje):   # linjen lige efter funktionens BEGIN
    i = t.index("\nBEGIN\n", t.index(f"CREATE OR REPLACE FUNCTION {navn}(")) + 7
    return t[:i] + f"  {linje}\n" + t[i:]
def ud(t, navn, linje):   # den første linje i funktionen, der kun rummer dette
    i = t.index(linje, t.index(f"CREATE OR REPLACE FUNCTION {navn}("))
    a, b = t.rindex("\n", 0, i), t.index("\n", i)
    assert t[a:b].strip() == linje, t[a:b]
    return t[:a] + t[b:]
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
mkdir $r/prod
for f in schema.sql db-migrations.sql db-rls.sql; do git show "$PROD_SQL:$f" > $r/prod/$f; done
ja --tjek
# 1. En anden blok retter en funktion, blokken også erstatter. schema.sql og blokken er stadig enige, så kun summen af prods gamle krop kan se det.
prod schema.sql "ind(t, 'private.check_import_regel', \"PERFORM 'en anden bloks nye regel';\")"
nej "private.check_import_regel(uuid,bigint,integer,text,jsonb): prods udgave er ændret" --tjek
grep -qF "1 af prods nye linjer står IKKE i blokkens udgave" $t/ud && [ "$(grep -cF "PERFORM 'en anden bloks nye regel';" $t/ud)" = 2 ] || fail "synk.py viser ikke den nye regel"
nej "prods udgave er ændret"
! grep -qF 'prod har FJERNET' $t/ud || fail "synk.py nævner en fjernet linje, der ikke er nogen af"
# 2. To på én gang bekræftes hver for sig, og kun dem, der venter på det.
# Den anden rettelse fjerner også en linje, som blokkens udgave har endnu.
prod schema.sql "ud(ind(t, 'public.red_genaabn_import', \"PERFORM 'endnu en regel';\"), 'public.red_genaabn_import', \"IF NOT FOUND THEN RAISE EXCEPTION 'IMPORT_GENAABN_IMPORT_UKENDT'; END IF;\")"
nej "public.red_genaabn_import(uuid): prods udgave er ændret" --tjek
grep -qF '1 af de linjer, prod har FJERNET, står stadig i blokkens udgave:' $t/ud || fail "synk.py viser ikke den linje, prod har fjernet"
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
grep -qF 'Ingen af de funktioner, blokken kun kalder, er ændret' $t/ud || fail "synk.py nævner en kaldt funktion, der ikke er ændret"
# En funktion, blokken kun kalder, er ændret, en anden har fået en navnefælle: begge nævnes.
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
# 5. En erstattet funktion uden linje i byggegrundlaget, en glemt sum i db-verify.sql og en godkendt afvigelse uden begrundelse.
cp $ddl/udgangspunkt.sh $ddl/byggegrundlag.txt $r/$ddl/; cp schema.sql $r/
ja --tjek
grep -v '^private.import_daekning(' $ddl/byggegrundlag.txt > $r/$ddl/byggegrundlag.txt
nej 'private.import_daekning(uuid): står ikke i' --tjek
cp $ddl/byggegrundlag.txt $r/$ddl/
sed -i.bak "s/'$(python3 -c "import re;t=open('$ddl/foer-tillaeg-kerne.sql').read();print(re.search(r\"private.begin_import_kerne\([^']*', '([0-9a-f]{32})\",t)[1])")'/'00000000000000000000000000000000'/" $r/db-verify.sql
nej 'summer i db-verify.sql, der skal rettes i hånden' --tjek
grep -qF 'private.begin_import_kerne(uuid,uuid,text,text,boolean) har 00000000000000000000000000000000' $t/ud || fail "synk.py viser ikke den forældede sum"
cp db-verify.sql $r/
for b in '' 'prod: ' 'prod: for kort'; do
  cp $ddl/kendte-afvigelser.txt $r/$ddl/; echo "foer|private.creation_import|0123456789abcdef|-|$b" >> $r/$ddl/kendte-afvigelser.txt
  nej 'begrundelsen skal være skrevet' --tjek
done
# 6. Blokken, der lægges på efter kernen: en ny regel i den udgave, den erstatter; en funktion, der ikke er ens; andet end funktioner; en sum, der ikke er fulgt med.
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
regel="t.replace(\"RAISE EXCEPTION 'TILLAEG_PERSON_DOBBELT'\", \"RAISE EXCEPTION 'TILLAEG_PERSON_AFVIGER'\", 1)"
python3 -I - "$r/db-migrations.sql" "$regel" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1]); p.write_text(eval(sys.argv[2], {"t": p.read_text(encoding="utf-8")}), encoding="utf-8")
PY
nye_nej 'tillaeg-nye-personer er ikke bygget på de nuværende udgaver' schema.sql "$regel"
cp db-migrations.sql $r/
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
nye_nej "$nr" $nr "t.replace('CREATE OR REPLACE FUNCTION private.tillaeg_trin()', 'CREATE OR REPLACE FUNCTION private.tillaeg_trin ()')"   # ikke kernens krop, ordret
nye_nej "$nr" $nr "t.replace(\"    ('private.tillaeg_ny(uuid,text)', '\", \"    ('private.tillaeg_ny(uuid,text)', '0\")"
nye_nej "$nf" $nf "t.replace(\"'TN_FOER_TILSTAND\", \"'TK_FOER_TILSTAND\")"                                               # kontrollen er kernens egen
nye_nej "$nf" $nf "t.replace(\"    'private.tillaeg_ny',\n\", '')"
nye_nej "$ddl/koer-blok.zsh" $nr "t + '-- en linje mere\n'"                                                              # kun summen kan se det, der står uden for listerne
nye_nej "$ddl/koer-blok.zsh" $ddl/efter-tillaeg-nye-personer.sql "t + '-- en linje mere\n'"
nye_nej "$ddl/koer-blok.zsh" $ddl/koer-blok.zsh "t.replace('ANTAL_NYE=', 'ANTAL_NYE=1')"
nye_nej 'den er læst af et andet PROD_SQL' $nf "t.replace(' med blokken tillaeg-kerne\n', '\n')"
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
# Uden --tjek skriver synk.py det rigtige igen, og kernens filer og summer bliver, som de er.
sed -i.bak -e '/^DROP FUNCTION IF EXISTS private.tillaeg_ny(/d' $r/$nr
sed -i.bak -e 's/^SHA_NYE_BLOK=.*/SHA_NYE_BLOK=-/' $r/$ddl/koer-blok.zsh
ja
for f in $nf $nr $ddl/koer-blok.zsh $ddl/foer-tillaeg-kerne.sql docs/runbooks/2026-12-28-tillaeg-kerne-ddl-fortryd.sql; do cmp $f $r/$f >&2 || fail "synk.py skrev ikke $f, som den er"; done
echo "OK proev-synk: en ny regel i prod, en glemt blok, en forældet sum og en ubegrundet afvigelse stopper synk.py, funktioner bekræftes én ad gangen, og tillaeg-nye-personers filer følger med"
