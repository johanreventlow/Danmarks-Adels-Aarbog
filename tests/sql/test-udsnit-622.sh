#!/usr/bin/env bash
# #622 punkt 1b, trin 1: udsnit af registret (én slægt, to personers aner, navnelisten, besiddelsernes slægter).
#   bash tests/sql/test-udsnit-622.sh <databasepræfiks>
# Bygger <præfiks>_u (person-kreds-622-data.sql og udsnit-622-data.sql) og <præfiks>_a (adgangsregel-622-data.sql med bogplaceringer) og henter for
# gæst, medlem og redaktør de rækker, kalderen selv kan læse. udsnit_622_facit.py regner det ventede svar af dem. Først prøves facittet selv: mod svar
# skrevet i hånden og ved at slå én regel fra ad gangen. Derefter databasens funktioner. De findes ikke endnu (planens opgave 3-6), så til da ender
# scriptet rødt med UDSNIT_MANGLER. Baserne slettes til sidst; scriptet nægter at køre, hvis en af dem findes i forvejen.
set -euo pipefail
cd "$(dirname "$0")/../.."
pfx=${1:?brug: test-udsnit-622.sh <databasepræfiks>}
[[ $pfx =~ ^[a-z][a-z0-9_]{0,40}$ ]] || { echo "UDSNIT_FEJL: ugyldigt præfiks" >&2; exit 1; }
dbu="${pfx}_u"; dba="${pfx}_a"; tmp=$(mktemp -d); oprettet=()
fail() { echo "UDSNIT_FEJL: $*" >&2; exit 1; }
cleanup() { rc=$?; wait 2>/dev/null || true; for d in ${oprettet[@]+"${oprettet[@]}"}; do dropdb "$d" 2>/dev/null || true; done; rm -rf "$tmp"; exit $rc; }
trap cleanup EXIT
p() { local d=$1; shift; env -u PGOPTIONS psql -Xq -v ON_ERROR_STOP=1 -d "$d" "$@"; }
fil() { p "$1" "${@:3}" -f "$2" > /dev/null 2> "$tmp/err" || { grep -v NOTICE "$tmp/err" | tail -5 >&2; fail "$2"; }; }
createdb "$dbu" || fail "basen $dbu kan ikke oprettes"; oprettet+=("$dbu")
for f in tests/sql/evidence-promotion-bootstrap.sql schema.sql db-rls.sql; do fil "$dbu" "$f"; done
createdb -T "$dbu" "$dba" || fail "basen $dba kan ikke oprettes"; oprettet+=("$dba")
fil "$dbu" tests/sql/fixtures/person-kreds-622-data.sql
fil "$dbu" tests/sql/fixtures/udsnit-622-data.sql
fil "$dba" tests/sql/fixtures/adgangsregel-622-data.sql -v n=300
fil "$dba" tests/sql/fixtures/koordinat-gemt-data.sql
red=a1500000-0000-0000-0000-000000000150
# 150-fixturen har oprettet redaktøren i den ene base; den anden får den samme.
p "$dbu" -c "INSERT INTO auth.users(id,email) VALUES ('$red','redaktion@proeve.invalid')" -c "INSERT INTO profiles(id,rolle,email) VALUES ('$red','redaktion','redaktion@proeve.invalid')"
fil "$dbu" tests/sql/fixtures/pk-fuld.sql; fil "$dba" tests/sql/fixtures/pk-fuld.sql

# hent <base> <rolle> <fil>: det, kalderen selv kan læse, og medlemskaberne hentet som ejer.
hent() {
  local r=anon uid=''; case $2 in medlem) r=authenticated;; redaktion) r=authenticated; uid=$red;; esac
  p "$1" -At > "$3" 2> "$3.err" <<SQL || { tail -3 "$3.err" >&2; fail "$1 som $2"; }
BEGIN;
SELECT 'redaktion|'||('$2'='redaktion');
SELECT 'skjulte|'||CASE WHEN '$2'='redaktion' THEN '[]' ELSE (SELECT coalesce(jsonb_agg(id),'[]')::text FROM person WHERE NOT entitet_offentlig('person',id)) END;
SELECT 'medlemskaber|'||(SELECT coalesce(jsonb_agg(jsonb_build_object('person_id',m.person_id,'slaegt_id',m.slaegt_id,'art',m.membership_kind,
  'linjers',ARRAY(SELECT l.slaegt_id FROM person_lineage_membership pl JOIN lineage l ON l.id=pl.lineage_id WHERE pl.person_id=m.person_id))
  ORDER BY m.person_id,m.slaegt_id),'[]')::text FROM person_slaegt_membership m);
SELECT 'slaegter|'||(SELECT coalesce(jsonb_agg(jsonb_build_object('id',id,'status',status) ORDER BY id),'[]')::text FROM slaegt);
SELECT set_config('request.jwt.claim.sub','$uid',true) \g /dev/null
SET LOCAL ROLE $r;
SELECT 'fuld|'||pk.fuld()::text;
SELECT 'godser|'||(SELECT coalesce(jsonb_agg(id ORDER BY id),'[]')::text FROM public.estate);
SELECT 'ejere|'||(SELECT coalesce(jsonb_agg(jsonb_build_object('estate_id',objekt_id,'person_id',subjekt_id,'rolle',rolle) ORDER BY id),'[]')::text
  FROM public.relation WHERE subjekt_type='person' AND objekt_type='estate');
ROLLBACK;
SQL
}
for d in "$dbu" "$dba"; do for r in gaest medlem redaktion; do hent "$d" $r "$tmp/${d##*_}-$r"; done; done

PYTHONDONTWRITEBYTECODE=1 PYTHONPATH=tests/sql python3 - "$tmp" <<'PY' || fail "facittet"
import json, sys
from udsnit_622_facit import DEL, REGLER, Facit, ider

def laes(navn):
    d = {}
    for linje in open(f'{sys.argv[1]}/{navn}', encoding='utf-8'):
        k, _, v = linje.rstrip('\n').partition('|'); d[k] = json.loads(v)
    for k in ('personer', 'familiemedlemmer', 'koordinater'): d['fuld'][k] = d['fuld'][k] or []
    return d

def alt(d, uden=None):
    """Alle svar på alle spørgsmål."""
    f = Facit(d, uden); s = f.synlige
    return {**{('slægt', x['id']): f.udsnit(slaegt=x['id']) for x in d['slaegter']}, **{('person', x): f.udsnit(person=x) for x in s},
            **{('aner', x): f.ane_kreds([x]) for x in s}, **{('navne', n): f.navneliste(n) for n in sorted({x // DEL for x in s} | {1})}, 'besiddelser': f.besiddelser()}

def ens(hvad, fik, ventede):
    if fik != ventede: sys.exit(f'{hvad}: {fik}, ventede {ventede}')

data = {(b, r): laes(f'{b}-{r}') for b in 'ua' for r in ('gaest', 'medlem', 'redaktion')}
for (b, r), d in data.items():
    svar = alt(d); skjulte = set(d['skjulte'])
    if r != 'redaktion' and not skjulte: sys.exit(f'{b} {r}: ingen skjulte i testdata')
    for k, v in svar.items():
        if ider(v if isinstance(v, dict) else None) & skjulte: sys.exit(f'{b} {r}: {k} nævner en skjult')
    f = Facit(d)
    for x in f.synlige:  # vises personen under præcis én slægt, er han i dens udsnit; ellers ville han få et træ uden sig selv
        if x not in {q['id'] for q in f.udsnit(person=x)['personer']}: sys.exit(f'{b} {r}: {x} mangler i sit eget udsnit')
    print(f'OK facit {b} {r}: {len(svar)} svar, {len(skjulte)} skjulte')
for b in 'ua': ens(f'{b}: medlem = gæst', alt(data[b, 'medlem']) == alt(data[b, 'gaest']), True)

# Svarene skrevet ud i hånden efter stamtræerne i fixtures/udsnit-622-data.sql. Tal under 1000 er 920000 + tallet.
N, A, B, C = 920000, 920101, 920102, 920103
g, red = Facit(data['u', 'gaest']), Facit(data['u', 'redaktion'])
kort = lambda l: sorted(x - N for x in l)
def delt(svar): alle, kant = {p['id'] for p in svar['personer']}, set(svar['kant']); return kort(alle - kant), kort(kant)
r = lambda *par: [x for a, b in par for x in range(a, b + 1)]
a_kerne = r((1, 5), (20, 26), (33, 33), (40, 42), (44, 45), (48, 48), (50, 62), (64, 69), (80, 83), (90, 93), (100, 101), (110, 112), (114, 115))
a_kant = r((6, 12), (14, 14), (84, 87), (94, 97))
ens('A for gæst', delt(g.udsnit(slaegt=A)), (a_kerne, a_kant))
ens('A for redaktør', delt(red.udsnit(slaegt=A)), (sorted(set(a_kerne) - {42, 44, 45} | {34, 35, 36, 37}), sorted(a_kant + [42])))
b_kerne = r((1, 15), (20, 26), (50, 54), (60, 62), (64, 65), (80, 87), (90, 97), (110, 112), (116, 116))
ens('B for gæst', delt(g.udsnit(slaegt=B)), (b_kerne, []))
ens('C', (g.udsnit(slaegt=C), delt(red.udsnit(slaegt=C))[0]), (None, [40, 41, 42, 44, 45]))
ens('ukendt slægt, skjult og ukendt person', (g.udsnit(slaegt=N + 999), g.udsnit(person=N + 34), g.udsnit(person=N + 999)), (None, None, None))
ens('slægter for gæst', {n: g.slaegter(N + n) for n in (1, 2, 20, 21, 25, 30, 35, 41, 44, 51, 53, 57, 59, 60, 66, 68, 82, 101, 110, 113, 114)},
    {1: [A], 2: [A, B], 20: [A, B], 21: [A, B], 25: [A, B], 30: [], 35: [], 41: [A], 44: [A], 51: [B], 53: [B], 57: [A], 59: [A], 60: [B], 66: [A], 68: [A], 82: [B],
     101: [A], 110: [A], 113: [], 114: []})
ens('slægter for redaktør', {n: red.slaegter(N + n) for n in (35, 41, 44)}, {35: [A], 41: [C], 44: [C]})
ens('person med én slægt får slægtens udsnit', g.udsnit(person=N + 59) == g.udsnit(slaegt=A), True)
ens('person med to slægter', [delt(g.udsnit(person=N + n)) for n in (25, 2, 20)], [([25, 26], []), ([1, 2, 3, 4, 5], [6, 7, 8, 9, 10, 11, 12, 14]), ([20, 21, 22, 23, 24], [])])
ens('person uden slægt', [delt(g.udsnit(person=N + n)) for n in (30, 113, 35)], [([30, 31, 32], []), ([113], []), ([35, 36, 37], [])])
u = g.udsnit(slaegt=A)
ens('stifterne', [kort({k['person_id'] for k in u['koordinater']}).count(n) for n in (1, 8, 116)], [1, 1, 1])
ens('evidens i A', [[f['subjekt_id'] - N for f in u[k]['fakta']] for k in ('skilsmisser', 'foedenavne', 'foraeldre_ukendt')], [[1, 5], [2, 11], [10]])
ens('henvisninger i A', [h['assertion_id'] for h in u['foraeldre_ukendt']['henvisninger']], [920107])
ens('postmarkeringer i A', [(m['subjekt_id'] - N, m['objekt_id'] - N) for m in u['postmarkeringer']], [(4, 2), (5, 3)])
ens('ugifte familier i A', [x - N for x in u['ugifte_familier']], [2, 26])
ens('uden linje i A', ([x['person_id'] - N for x in u['slaegter_uden_linje']], [x['person_id'] - N for x in red.udsnit(slaegt=A)['slaegter_uden_linje']]), ([67], [41, 67]))
aner = lambda *n: (lambda s: s and kort(p['id'] for p in s['personer']))(g.ane_kreds([N + x for x in n]))
ens('anekredse', [aner(1), aner(1, 30), aner(80), aner(90), aner(57), aner(100), aner(114), aner(1, 34)],
    [[1, 2, 3, 4, 8, 9, 10, 11], [1, 2, 3, 4, 8, 9, 10, 11, 30, 31], r((80, 87)), r((90, 97)), [55, 56, 57, 58], [100, 101], [114], None])
kontrol = {}
for m in g.navneliste(0)['kontrolraekker']:
    if m['family_id'] > N: kontrol.setdefault(m['family_id'] - N, []).append(m['person_id'] - N)
ens('kontrolrækker', kontrol, {9: [21, 24], 21: [57, 58], 28: [70, 71, 72], 29: [80, 82], 30: [81, 83], 31: [82, 84], 32: [83, 85], 33: [84, 86], 34: [85, 87],
                               35: [90, 92], 36: [91, 93], 37: [92, 94], 38: [93, 95], 39: [94, 96], 40: [95, 97]})
ens('navnelistens dele', (g.navneliste(0)['dele'], g.navneliste(1)['personer'], g.navneliste(1)['koordinater'], 'dele' in g.navneliste(230)), (231, [], [], False))
ens('navnelistens personer', sorted(p['id'] for n in range(231) for p in g.navneliste(n)['personer']), sorted(g.synlige))
ens('er_barn', [n for n in (1, 2, 114) if {p['id']: p['er_barn'] for p in g.navneliste(230)['personer']}[N + n]], [2, 114])
bes = lambda f: {b['estate_id'] - N: b['slaegter'] for b in f.besiddelser()['besiddelser'] if b['estate_id'] > N}
ens('besiddelser', bes(g), {1: [B], 2: [A], 3: [], 4: [], 5: [A, B], 6: [], 7: [], 8: [B]})
ens('redaktørens besiddelse med en levende ejer', bes(red)[3], [A])
print('OK svarene i hånden')

# Slås én regel fra, skal svaret ændre sig. Ellers rummer testdata ikke tilfældet, og en funktion uden reglen ville bestå.
rigtig = alt(data['u', 'gaest'])
blinde = [x for x in REGLER if alt(data['u', 'gaest'], x) == rigtig]
if blinde: sys.exit(f'testdata opdager ikke, hvis reglen mangler: {blinde}')
print(f'OK {len(REGLER)} regler slået fra én ad gangen')
PY

# Databasens funktioner. Planens opgave 3-6 føjer dem til og sammenligner dem her med facit.
mangler=$(p "$dbu" -At <<'SQL'
SELECT string_agg(f,', ') FROM unnest(ARRAY['public.public_slaegt_udsnit(bigint,bigint)','public.public_ane_kreds(bigint[])','public.public_navneliste(integer)',
  'public.public_besiddelse_slaegter()']) f WHERE to_regprocedure(f) IS NULL;
SQL
)
[ -z "$mangler" ] || { echo "UDSNIT_MANGLER: funktionen findes ikke: $mangler" >&2; exit 1; }
fail "funktionerne findes, men sammenlignes ikke endnu"
