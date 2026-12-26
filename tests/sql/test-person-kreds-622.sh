#!/usr/bin/env bash
# #622 trin 4: personens kreds og de to kald med hele slægten svarer præcis som de tabeller, kalderen selv kan læse, hverken mere eller mindre.
#   bash tests/sql/test-person-kreds-622.sh <databasepræfiks> [--skriv]
# Bygger <præfiks>_k (fixtures/person-kreds-622-data.sql) og <præfiks>_a (fixtures/adgangsregel-622-data.sql med bogplaceringer) og henter for gæst,
# medlem og redaktør dels rækkerne fra tabellerne (loadModel, web/src/data/model.ts), dels hele slægten samlet, dels kredsen for hver person i basen. python3 regner
# det ventede svar ud af loadModels rækker alene og sammenligner felt for felt, også rækkefølgen. Det samme gentages, mens tabellen med slægtled
# venter på at blive bygget om. Svarene for gæst og medlem i <præfiks>_k skal desuden være dem i tests/fixtures/person-kreds-622.json, som
# webtesten bygger begge modeller af; --skriv skriver filen på ny. Baserne slettes til sidst; scriptet nægter at køre, hvis en af dem findes i forvejen.
set -euo pipefail
cd "$(dirname "$0")/../.."
pfx=${1:?brug: test-person-kreds-622.sh <databasepræfiks> [--skriv]}; skriv=${2:-}
[[ $pfx =~ ^[a-z][a-z0-9_]{0,40}$ ]] || { echo "PERSON_KREDS_FEJL: ugyldigt præfiks" >&2; exit 1; }
[[ -z $skriv || $skriv = --skriv ]] || { echo "PERSON_KREDS_FEJL: ukendt argument $skriv" >&2; exit 1; }
dbk="${pfx}_k"; dba="${pfx}_a"; tmp=$(mktemp -d); oprettet=()
fail() { echo "PERSON_KREDS_FEJL: $*" >&2; exit 1; }
cleanup() { rc=$?; wait 2>/dev/null || true; for d in ${oprettet[@]+"${oprettet[@]}"}; do dropdb "$d" 2>/dev/null || true; done; rm -rf "$tmp"; exit $rc; }
trap cleanup EXIT
p() { local d=$1; shift; env -u PGOPTIONS psql -Xq -v ON_ERROR_STOP=1 -d "$d" "$@"; }
a() { p "$1" -At -c "$2"; }
fil() { p "$1" "${@:3}" -f "$2" > /dev/null 2> "$tmp/err" || { grep -v NOTICE "$tmp/err" | tail -5 >&2; fail "$2"; }; }
createdb "$dbk" || fail "basen $dbk kan ikke oprettes"; oprettet+=("$dbk")
for f in tests/sql/evidence-promotion-bootstrap.sql schema.sql db-rls.sql; do fil "$dbk" "$f"; done
createdb -T "$dbk" "$dba" || fail "basen $dba kan ikke oprettes"; oprettet+=("$dba")
fil "$dbk" tests/sql/fixtures/person-kreds-622-data.sql
fil "$dba" tests/sql/fixtures/adgangsregel-622-data.sql -v n=300
fil "$dba" tests/sql/fixtures/koordinat-gemt-data.sql
red=a1500000-0000-0000-0000-000000000150
# 150-fixturen har oprettet redaktøren i den ene base; den anden får den samme.
p "$dbk" -c "INSERT INTO auth.users(id,email) VALUES ('$red','redaktion@proeve.invalid')" -c "INSERT INTO profiles(id,rolle,email) VALUES ('$red','redaktion','redaktion@proeve.invalid')"

# De rækker, loadModel henter i dag, med samme SELECT, filter og orden.
cat > "$tmp/fuld.sql" <<'SQL'
CREATE SCHEMA pk; GRANT USAGE ON SCHEMA pk TO anon,authenticated;
CREATE FUNCTION pk.evidens(p_type text,p_fakta text,p_status boolean,p_dato boolean) RETURNS jsonb LANGUAGE sql STABLE AS $$
  WITH f AS (SELECT id,subjekt_id FROM public.fact WHERE subjekt_type=p_type AND faktatype=p_fakta),
  c AS (SELECT id,target_id,valgt_assertion_id,status FROM public.conclusion WHERE target_type='fact' AND status='afklaret' AND target_id IN (SELECT id FROM f)),
  a AS (SELECT id,date_min,date_max,vaerdi_tekst FROM public.assertion WHERE id IN (SELECT valgt_assertion_id FROM c))
  SELECT jsonb_build_object('fakta',(SELECT coalesce(jsonb_agg(to_jsonb(f) ORDER BY id),'[]') FROM f),
    'konklusioner',(SELECT coalesce(jsonb_agg(to_jsonb(c)-'id'-CASE WHEN p_status THEN '' ELSE 'status' END ORDER BY id),'[]') FROM c),
    'paastande',(SELECT coalesce(jsonb_agg(CASE WHEN p_dato THEN to_jsonb(a)-'vaerdi_tekst' ELSE to_jsonb(a)-'date_min'-'date_max' END ORDER BY id),'[]') FROM a)) $$;
CREATE FUNCTION pk.fuld() RETURNS jsonb LANGUAGE sql STABLE AS $$ SELECT jsonb_build_object(
 'personer',(SELECT jsonb_agg(to_jsonb(x)) FROM (SELECT id,visning_navn,visning_fuldt_navn,visning_foedt,visning_doed,visning_floruit,visning_titel,koen,privat,levende FROM public.person ORDER BY id) x),
 'familiemedlemmer',(SELECT jsonb_agg(to_jsonb(x)) FROM (SELECT family_id,person_id,rolle,ordinal,konfidens FROM public.family_member ORDER BY family_id,person_id,rolle) x),
 'ugifte_familier',(SELECT coalesce(jsonb_agg(id ORDER BY id),'[]') FROM public.family WHERE type='ugift union'),
 'samme_som',(SELECT coalesce(jsonb_agg(jsonb_build_object('alias',subjekt_id,'canonical',objekt_id) ORDER BY id),'[]') FROM public.relation WHERE rolle='samme_som' AND subjekt_type='person'
    AND objekt_type='person' AND id IN (SELECT target_id FROM public.conclusion WHERE target_type='relation' AND status='afklaret')),
 'koordinater',(SELECT jsonb_agg(to_jsonb(x)) FROM (SELECT * FROM public.public_person_source_coordinates()) x),
 'postmarkeringer',(SELECT coalesce(jsonb_agg(to_jsonb(x)-'id'),'[]') FROM (SELECT id,subjekt_id,objekt_id,rolle FROM public.relation WHERE subjekt_type='person' AND objekt_type='person'
    AND rolle IN ('henviser_til','fejlpost_af') ORDER BY id) x),
 'skilsmisser',pk.evidens('family','skilsmisse',true,true),'foedenavne',pk.evidens('person','fødenavn',false,false),'adelsnavne',pk.evidens('lineage','adelsnavn',false,false),
 'foraeldre_ukendt',pk.evidens('person','forældre_ukendt',false,false)||jsonb_build_object('henvisninger',(SELECT coalesce(jsonb_agg(to_jsonb(x)-'id'),'[]') FROM (
    SELECT t.id,t.assertion_id,t.citat_tekst,t.source_id,t.side_trykt,(SELECT to_jsonb(s) FROM (SELECT udgave,titel FROM public.source WHERE id=t.source_id) s) AS source
      FROM public.citation t WHERE t.assertion_id IN (SELECT valgt_assertion_id FROM public.conclusion WHERE target_type='fact' AND status='afklaret'
       AND target_id IN (SELECT id FROM public.fact WHERE subjekt_type='person' AND faktatype='forældre_ukendt')) ORDER BY t.id) x)),
 'linjer',(SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]') FROM (SELECT id,source_id,kode,navn,canonical_label,slaegt_id,slaegtsnavn,parent_lineage_id FROM public.lineage ORDER BY id) x),
 'skemaer',(SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]') FROM (SELECT id,slaegt_id,source_id,kind FROM public.lineage_scheme ORDER BY id) x),
 'skemaindgange',(SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]') FROM (SELECT id,scheme_id,code,label FROM public.lineage_scheme_entry ORDER BY id) x),
 'skemalinjer',(SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]') FROM (SELECT entry_id,lineage_id,relation_kind FROM public.lineage_scheme_entry_lineage ORDER BY entry_id,lineage_id,relation_kind) x),
 'kilder',(SELECT coalesce(jsonb_agg(to_jsonb(x)),'[]') FROM (SELECT id,slags,titel,udgave,aar,ekstern FROM public.source ORDER BY id) x)) $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA pk TO anon,authenticated;
SQL

# Det ventede svar for hver person, regnet ud af loadModels rækker. Hver regel står her én gang til, uafhængigt af databasens krop.
cat > "$tmp/facit.py" <<'PY'
import json, sys
BARN = {'barn', 'adopteret_barn', 'plejebarn', 'stedbarn'}
HELE = ['linjer', 'skemaer', 'skemaindgange', 'skemalinjer', 'kilder', 'adelsnavne']

def laes(sti):
    d = {'kredse': {}}
    for linje in open(sti, encoding='utf-8'):
        noegle, _, v = linje.rstrip('\n').partition('|')
        v = json.loads(v) if v else None
        if noegle in ('medlemskaber', 'fuld', 'slaegt', 'uindekseret', 'skjulte', 'tom', 'forfra', 'liste'): d[noegle] = v
        else: d['kredse'][int(noegle)] = v
    if 'medlemskaber' in d:  # kalderen kan ikke selv læse medlemstabellerne; de er hentet som ejer, og reglen står her
        red, kendt = '-redaktion-' in sti, {p['id'] for p in d['fuld']['personer']}
        d['fuld']['slaegter_uden_linje'] = [{'person_id': m['person_id'], 'slaegt_id': m['slaegt_id']} for m in d['medlemskaber']
            if m['art'] in ('agnatic', 'editorial') and m['slaegt_id'] not in m['linjers'] and m['person_id'] in kendt and (red or m['status'] in ('active', 'historical'))]
    return d

def hoved(k):  # compareLineHead + person_id
    g, n = k['generation_local'], k['printed_number']
    return (g is None, g or 0, n is not None, n or 0, k['printed_number_label'] if k['printed_number_label'] is not None else '' if n is None else str(n), k['person_id'])

def stiftere(koord):
    bedst = {}
    for k in koord:
        if k['legacy_line_code']:
            n = (k['source_id'], k['legacy_line_code'])
            if n not in bedst or hoved(k) < hoved(bedst[n]): bedst[n] = k
    return [(k['person_id'], k['source_id']) for k in bedst.values()]

def koordinater(fuld, ids):
    st = set(stiftere(fuld['koordinater']))
    return [k for k in fuld['koordinater'] if k['person_id'] in ids or (k['person_id'], k['source_id']) in st]

def ventet(fuld, pid):
    if pid not in {p['id'] for p in fuld['personer']}: return None
    medl, rolle = fuld['familiemedlemmer'], lambda m: m['rolle'].lower()
    def poster(ids):
        ids, voks = set(ids), True
        while voks:
            nye = {y for e in fuld['samme_som'] for x, y in ((e['alias'], e['canonical']), (e['canonical'], e['alias'])) if x in ids} - ids
            ids |= nye; voks = bool(nye)
        return ids
    fam = lambda ids, r: {m['family_id'] for m in medl if m['person_id'] in ids and rolle(m) == r}
    foraeldre = lambda familier: {m['person_id'] for m in medl if m['family_id'] in familier and rolle(m) == 'partner'}
    en = poster({pid})
    aegteskaber = fam(en, 'partner')
    to = poster(en | {m['person_id'] for m in medl if m['family_id'] in aegteskaber} | foraeldre(fam(en, 'barn')))
    foedt = fam(to, 'barn')
    tre = poster(to | foraeldre(foedt))
    alle = poster(tre | {y for r in fuld['postmarkeringer'] for x, y in ((r['subjekt_id'], r['objekt_id']), (r['objekt_id'], r['subjekt_id'])) if x in tre})
    familier = aegteskaber | foedt
    boern = {m['person_id'] for m in medl if rolle(m) in BARN}
    def evidens(navn, ids):
        e = fuld[navn]; f = [x for x in e['fakta'] if x['subjekt_id'] in ids]; fid = {x['id'] for x in f}
        c = [x for x in e['konklusioner'] if x['target_id'] in fid]; aid = {x['valgt_assertion_id'] for x in c}
        return {'fakta': f, 'konklusioner': c, 'paastande': [x for x in e['paastande'] if x['id'] in aid]}
    return {'version': 1, 'person_id': pid,
            'personer': [{**p, 'er_barn': p['id'] in boern} for p in fuld['personer'] if p['id'] in alle],
            'familiemedlemmer': [m for m in medl if m['family_id'] in familier and
                                 (m['family_id'] in aegteskaber or rolle(m) == 'partner' or m['person_id'] in alle)],
            'ugifte_familier': [f for f in fuld['ugifte_familier'] if f in familier],
            'samme_som': [e for e in fuld['samme_som'] if e['alias'] in alle or e['canonical'] in alle],
            'koordinater': koordinater(fuld, alle),
            'postmarkeringer': [r for r in fuld['postmarkeringer'] if r['subjekt_id'] in alle and r['objekt_id'] in alle],
            'skilsmisser': evidens('skilsmisser', familier), 'foedenavne': evidens('foedenavne', alle),
            'slaegter_uden_linje': [u for u in fuld['slaegter_uden_linje'] if u['person_id'] in alle],
            **{k: fuld[k] for k in HELE}}

SLAEGT = ['familiemedlemmer', 'ugifte_familier', 'samme_som', 'postmarkeringer', 'skilsmisser', 'foedenavne', 'adelsnavne', 'foraeldre_ukendt']

def hele_slaegten(navn, d):  # public_slaegt_personer og public_slaegt_familier er tabellernes rækker, også i orden
    fuld, (personer, familier) = d['fuld'], d['slaegt']
    if personer != {'version': 1, **{k: fuld[k] for k in ('personer', 'slaegter_uden_linje')}}: sys.exit(f'{navn}: hele slægtens personer afviger')
    ventede = {'version': 1, **{k: fuld[k] for k in SLAEGT}}
    if familier != ventede: sys.exit(f'{navn}: hele slægtens familier afviger i {sorted(k for k in {**ventede, **familier} if ventede.get(k) != familier.get(k))}')
    if d['uindekseret'] != d['slaegt']: sys.exit(f'{navn}: hele slægtens orden afviger uden indeks')
    nummer = {p['id'] for p in personer['personer']} | {u['person_id'] for u in personer['slaegter_uden_linje']} | {m['person_id'] for m in familier['familiemedlemmer']} | {x for e in familier['samme_som'] for x in e.values()} \
        | {r[k] for r in familier['postmarkeringer'] for k in ('subjekt_id', 'objekt_id')} | {f['subjekt_id'] for n in ('foedenavne', 'foraeldre_ukendt') for f in familier[n]['fakta']}
    if nummer & set(d['skjulte']): sys.exit(f'{navn}: hele slægten nævner {sorted(nummer & set(d["skjulte"]))}')

def kontrol(navn, d):
    hele_slaegten(navn, d)
    fuld, skjulte, antal = d['fuld'], set(d['skjulte']), 0
    if d['tom'] != koordinater(fuld, set()): sys.exit(f'{navn}: stifterne afviger')
    if d['liste'] != koordinater(fuld, {p for p in d['kredse'] if p % 3 == 0}): sys.exit(f'{navn}: koordinaterne for en id-liste afviger')
    for pid, svar in d['kredse'].items():
        v = ventet(fuld, pid)
        if svar != v:
            felter = [k for k in {**(v or {}), **(svar or {})} if (v or {}).get(k) != (svar or {}).get(k)]
            sys.exit(f'{navn}: kredsen for {pid} afviger i {sorted(felter)}')
        if svar is None: continue
        antal += 1
        if skjulte:
            nummer = {p['id'] for p in svar['personer']} | {u['person_id'] for u in svar['slaegter_uden_linje']} | {k['person_id'] for k in svar['koordinater']} | {m['person_id'] for m in svar['familiemedlemmer']} \
                | {x for e in svar['samme_som'] for x in e.values()} | {r[k] for r in svar['postmarkeringer'] for k in ('subjekt_id', 'objekt_id')} \
                | {f['subjekt_id'] for f in svar['foedenavne']['fakta']}
            if nummer & skjulte: sys.exit(f'{navn}: kredsen for {pid} nævner {sorted(nummer & skjulte)}')
    if antal < 30: sys.exit(f'{navn}: kun {antal} personer prøvet')
    return antal
PY

ids() { a "$1" "SELECT string_agg(i::text,',') FROM (SELECT id AS i FROM person UNION ALL SELECT max(id)+7 FROM person) x"; }
# hent <base> <rolle> <fil> [sql før rolleskiftet, i samme transaktion]
hent() {
  local r=anon uid=''; case $2 in medlem) r=authenticated;; redaktion) r=authenticated; uid=$red;; esac
  p "$1" -At > "$3" 2> "$3.err" <<SQL || { tail -3 "$3.err" >&2; fail "$1 som $2"; }
\set ids '$(ids "$1")'
BEGIN; ${4:-}
SELECT 'skjulte|'||CASE WHEN '$2'='redaktion' THEN '[]' ELSE (SELECT coalesce(jsonb_agg(id),'[]')::text FROM person WHERE NOT entitet_offentlig('person',id)) END;
SELECT 'medlemskaber|'||(SELECT coalesce(jsonb_agg(jsonb_build_object('person_id',m.person_id,'slaegt_id',m.slaegt_id,'art',m.membership_kind,
  'status',(SELECT status FROM slaegt WHERE id=m.slaegt_id),'linjers',ARRAY(SELECT l.slaegt_id FROM person_lineage_membership pl JOIN lineage l ON l.id=pl.lineage_id
    WHERE pl.person_id=m.person_id)) ORDER BY m.person_id,m.slaegt_id),'[]')::text FROM person_slaegt_membership m);
SELECT set_config('request.jwt.claim.sub','$uid',true) \g /dev/null
SET LOCAL ROLE $r;
SELECT 'fuld|'||pk.fuld()::text;
SELECT 'slaegt|'||jsonb_build_array(public.public_slaegt_personer(),public.public_slaegt_familier())::text;
-- Uden indeks, så rækkernes orden ikke kommer af sig selv. De gemte planer fra kaldet ovenfor smides ud først.
DISCARD PLANS;
SET LOCAL enable_indexscan=off; SET LOCAL enable_indexonlyscan=off; SET LOCAL enable_bitmapscan=off;
SELECT 'uindekseret|'||jsonb_build_array(public.public_slaegt_personer(),public.public_slaegt_familier())::text;
SET LOCAL enable_indexscan=on; SET LOCAL enable_indexonlyscan=on; SET LOCAL enable_bitmapscan=on;
DISCARD PLANS;
SELECT 'tom|'||coalesce((SELECT jsonb_agg(to_jsonb(k)) FROM (SELECT * FROM public.public_person_koordinater_for('{}')) k)::text,'[]');
SELECT 'liste|'||coalesce((SELECT jsonb_agg(to_jsonb(k)) FROM (SELECT * FROM public.public_person_koordinater_for(
  (SELECT array_agg(i)||array_agg(i)||NULL::bigint FROM unnest(ARRAY[:ids]::bigint[]) i WHERE i%3=0))) k)::text,'[]');
SELECT i||'|'||coalesce(public.public_person_kreds(i)::text,'') FROM unnest(ARRAY[:ids]::bigint[]) i;
ROLLBACK;
SQL
}
# Tabellen venter på ombygning: et mærke står, og den gemte tabel er bevidst forkert, så et svar derfra ville blive opdaget.
venter="INSERT INTO private.koordinat_foraeldet DEFAULT VALUES; UPDATE private.person_kilde_koordinat SET printed_number=777777,generation_local=NULL;"
proev() {  # <base>: alle roller i begge tilstande
  local r
  for r in gaest medlem redaktion; do hent "$1" $r "$tmp/$1-$r-gemt"; hent "$1" $r "$tmp/$1-$r-venter" "$venter"; done
}
p "$dbk" -f "$tmp/fuld.sql"; p "$dba" -f "$tmp/fuld.sql"
proev "$dbk" & p1=$!; proev "$dba" & p2=$!
wait $p1 || fail "$dbk"; wait $p2 || fail "$dba"
( cd "$tmp"; PYTHONDONTWRITEBYTECODE=1 python3 - "$dbk" "$dba" <<'PY'
import sys; sys.path.insert(0, '.')
from facit import *
k, a = sys.argv[1:]
d = {(b, r, t): laes(f'{b}-{r}-{t}') for b in (k, a) for r in ('gaest', 'medlem', 'redaktion') for t in ('gemt', 'venter')}
for (b, r, t), v in d.items(): print(f'OK {b[-1]} {r} {t}: {kontrol(f"{b} {r} {t}", v)} kredse')
for b in (k, a):
    for t in ('gemt', 'venter'):
        if len(d[b, 'redaktion', t]['fuld']['personer']) <= len(d[b, 'gaest', t]['fuld']['personer']): sys.exit('redaktøren ser ikke flere end gæsten')
        if '777777' in str(d[b, 'gaest', t]): sys.exit('svaret kom fra den gemte tabel, mens den ventede')
# Data skal bide: tilfældene fra planen, skrevet ud i hånden.
g = d[k, 'gaest', 'gemt']; kr = g['kredse']; ider = lambda i: [p['id'] for p in kr[i]['personer']]
def ens(hvad, fik, ventede):
    if fik != ventede: sys.exit(f'{hvad}: {fik}, ventede {ventede}')
ens('kredsen for 1', ider(1), [1, 2, 3, 5, 6, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 22, 23, 24, 27, 28, 29])
ens('kredsen er den samme for alle poster', [ider(2), ider(3)], [ider(1), ider(1)])
ens('kredsen for 72', ider(72), [72])
ens('kredsen for 42 uden den skjulte far', ider(42), [5, 6, 7, 8, 42])
ens('fejlpost uden for familien', ider(50), [50, 51])
ens('ring', ider(56), [56, 57, 58])
ens('roller med stort', ider(35), [31, 32, 33, 35])
ens('barn uden navn i yderste ring', [(p['er_barn'], p['visning_navn']) for p in kr[1]['personer'] if p['id'] == 19], [(True, None)])
ens('barn, hvis rolle er skrevet med stort', [p['er_barn'] for p in kr[34]['personer'] if p['id'] == 34], [True])
ens('familierne for 1', sorted({m['family_id'] for m in kr[1]['familiemedlemmer']}), [1, 2, 3, 4, 5, 6, 8])
ens('skilsmisserne for 1', [f['id'] for f in kr[1]['skilsmisser']['fakta']], [301, 302, 306, 308])
ens('ugifte familier for 1, 33 og alle', (kr[1]['ugifte_familier'], kr[33]['ugifte_familier'], g['slaegt'][1]['ugifte_familier']), ([4, 5], [10], [4, 5, 10]))
ens('redaktørens ugifte familier', d[k, 'redaktion', 'gemt']['slaegt'][1]['ugifte_familier'], [4, 5, 10])
ens('uafklaret skilsmisse', (len(kr[31]['skilsmisser']['fakta']), kr[31]['skilsmisser']['konklusioner']), (1, []))
ens('stifterne', [(x['person_id'], x['source_id']) for x in g['tom']], [(5, 2), (8, 1), (61, 5), (62, 3), (71, 2)])
ens('redaktørens stifter i linje I og III', [(x['person_id'], x['source_id']) for x in d[k, 'redaktion', 'gemt']['tom']], [(8, 1), (47, 2), (61, 5), (62, 3), (70, 2), (71, 2)])
ens('skjulte giver intet svar', [i for i in g['skjulte'] if kr[i] is not None], [])
ens('uden linje', [(u['person_id'], u['slaegt_id']) for u in g['fuld']['slaegter_uden_linje']], [(2, 1), (15, 2), (25, 2), (62, 1), (72, 2)])
ens('redaktørens uden linje', [(u['person_id'], u['slaegt_id']) for u in d[k, 'redaktion', 'gemt']['fuld']['slaegter_uden_linje']],
    [(2, 1), (15, 2), (25, 2), (40, 2), (41, 2), (43, 2), (44, 2), (45, 2), (48, 2), (50, 3), (62, 1), (72, 2)])
ens('uden linje i kredsen for 1', [u['person_id'] for u in kr[1]['slaegter_uden_linje']], [2, 15])
fu = lambda r: d[k, r, 'gemt']['slaegt'][1]['foraeldre_ukendt']
ens('forældre ukendt', ([f['subjekt_id'] for f in fu('gaest')['fakta']], [c['target_id'] for c in fu('gaest')['konklusioner']], [p['id'] for p in fu('gaest')['paastande']]),
    ([54, 35, 18, 50], [351, 352, 353], [451, 452, 453]))
ens('henvisninger', [(h['assertion_id'], h['side_trykt'], h['source'] and h['source']['udgave']) for h in fu('gaest')['henvisninger']],
    [(451, '11', 'Prøve 1901'), (451, '112', 'Prøve 2001'), (452, None, None)])
ens('redaktørens forældre ukendt', [f['subjekt_id'] for f in fu('redaktion')['fakta']], [54, 35, 18, 40, 41, 50])
ens('de skjulte', sorted(g['skjulte']), [40, 41, 43, 44, 45, 47, 48, 70])
# Facitfilen: gæst og medlem får det samme. De lister, der er ens for alle, står kun i fuld (HELE).
def facit(x): return {'fuld': x['fuld'], 'faelles': HELE, 'kredse': {str(i): s and {n: v for n, v in s.items() if n not in HELE} for i, s in sorted(x['kredse'].items())}}
ens('medlem = gæst', facit(d[k, 'medlem', 'gemt']) == facit(g), True)
with open('facit.json', 'w', encoding='utf-8') as f:
    x = facit(g); j = lambda v: json.dumps(v, ensure_ascii=False, sort_keys=True, separators=(',', ':'))
    f.write('{"fuld":{\n' + ',\n'.join(f'{j(n)}:{j(v)}' for n, v in sorted(x['fuld'].items())) + '},\n"faelles":' + j(HELE) + ',\n"kredse":{\n')
    f.write(',\n'.join(f'{j(n)}:{j(v)}' for n, v in x['kredse'].items()) + '}}\n')
PY
) || fail "svaret afviger"
facit=tests/fixtures/person-kreds-622.json
if [ "$skriv" = --skriv ]; then cp "$tmp/facit.json" "$facit"; echo "SKREVET $facit"; fi
cmp -s "$tmp/facit.json" "$facit" || { diff "$tmp/facit.json" "$facit" | cut -c1-300 | head -6 >&2 || true; fail "databasen svarer ikke som $facit; er ændringen tilsigtet, så kør med --skriv"; }
echo "OK svaret er det i $facit"

# Stifterordenen på 12 tilfældige sæt numre til 400 poster: samme valg som compareLineHead, med skjulte forrest i flere linjer.
# Først fra den gemte tabel, så når der regnes forfra: beregningen byttes ud med én, der giver de samme rækker, og den gemte tabel, der nu er
# fra en anden version, gøres forkert.
for n in 1 2 3 4 5 6 7 8 9 10 11 12; do p "$dba" -At -v n=$n > "$tmp/orden$n" <<'SQL'; done
BEGIN; SELECT setseed(:n/100.0) \g /dev/null
UPDATE private.person_kilde_koordinat SET legacy_line_code=(ARRAY['I','II','III','IV',NULL,''])[1+floor(random()*6)::int],
  generation_local=(ARRAY[NULL,1,1,2])[1+floor(random()*4)::int],printed_number=(ARRAY[NULL,NULL,9,15,15,16])[1+floor(random()*6)::int];
UPDATE private.person_kilde_koordinat SET printed_number_label=CASE WHEN random()<0.3 THEN NULL WHEN printed_number IS NULL THEN (ARRAY['b','a','B',''])[1+floor(random()*4)::int]
  WHEN random()<0.2 THEN '' ELSE printed_number||(ARRAY['','a','b','B'])[1+floor(random()*4)::int] END;
SELECT set_config('request.jwt.claim.sub','',true) \g /dev/null
SET LOCAL ROLE anon;
SELECT 'fuld|'||jsonb_build_object('koordinater',(SELECT jsonb_agg(to_jsonb(k)) FROM (SELECT * FROM public.public_person_source_coordinates()) k))::text;
SELECT 'tom|'||(SELECT jsonb_agg(to_jsonb(k)) FROM (SELECT * FROM public.public_person_koordinater_for('{}')) k)::text;
RESET ROLE;
CREATE TABLE pk.orden AS TABLE private.person_kilde_koordinat;
CREATE OR REPLACE FUNCTION private.person_kilde_koordinat_beregn() RETURNS TABLE(person_id bigint,source_id bigint,legacy_line_code text,printed_number integer,
  printed_number_label text,generation_local integer,generation_global integer,kuld_label text,provenance_kind text,printed_page text)
  LANGUAGE sql STABLE SECURITY DEFINER SET search_path=pg_catalog AS 'SELECT * FROM pk.orden';
UPDATE private.person_kilde_koordinat SET printed_number=777777,generation_local=NULL;
SET LOCAL ROLE anon;
SELECT 'forfra|'||(SELECT jsonb_agg(to_jsonb(k)) FROM (SELECT * FROM public.public_person_koordinater_for('{}')) k)::text;
ROLLBACK;
SQL
( cd "$tmp"; PYTHONDONTWRITEBYTECODE=1 python3 -c "
import sys; sys.path.insert(0,'.')
from facit import *
for n in range(1,13):
    d=laes(f'orden{n}'); assert len(d['tom'])>=30, len(d['tom'])
    assert d['tom']==koordinater(d['fuld'],set()), f'gemt, sæt {n}'
    assert d['forfra']==d['tom'], f'regnet forfra, sæt {n}'" ) || fail "stifterordenen"
echo "OK stifterordenen, gemt og regnet forfra"

# Lofterne, på begge sider af grænsen. Ruller tilbage.
p "$dba" > /dev/null <<'SQL'
CREATE FUNCTION pk.fejl(p_sql text) RETURNS text LANGUAGE plpgsql AS $$ BEGIN EXECUTE p_sql; RETURN 'ingen fejl'; EXCEPTION WHEN invalid_parameter_value THEN RETURN SQLERRM; END $$;
CREATE FUNCTION pk.kraev(p_navn text,p_sql text,p_ventet text) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v text:=pk.fejl(p_sql); BEGIN IF v IS DISTINCT FROM p_ventet THEN RAISE EXCEPTION 'TEST_FAILED %: %, ventede %',p_navn,v,p_ventet; END IF; END $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA pk TO anon;
BEGIN; SET LOCAL session_replication_role=replica;
INSERT INTO person(id,visning_navn) SELECT 900000+i,'Prøve Kæde '||i FROM generate_series(0,11) i;
INSERT INTO relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) SELECT 900000+i,'person',900000+i,'person',899999+i,'samme_som' FROM generate_series(1,11) i;
INSERT INTO conclusion(target_type,target_id,status) SELECT 'relation',900000+i,'afklaret' FROM generate_series(1,11) i;
INSERT INTO family(id) VALUES (900001),(900002);
INSERT INTO person(id,visning_navn) SELECT 910000+i,'Prøve Barn '||i FROM generate_series(1,601) i;
INSERT INTO family_member(family_id,person_id,rolle) SELECT 900001,910000+i,CASE WHEN i=1 THEN 'partner' ELSE 'barn' END FROM generate_series(1,600) i;
SELECT set_config('request.jwt.claim.sub','',true); SET LOCAL ROLE anon;
SELECT pk.kraev('11 led fra den ene ende','SELECT public.public_person_kreds(900000)','PERSON_KREDS_LED');
SELECT pk.kraev('11 led fra den anden ende','SELECT public.public_person_kreds(900011)','PERSON_KREDS_LED');
SELECT pk.kraev('10 led','SELECT public.public_person_kreds(900001)','ingen fejl');
SELECT pk.kraev('600 personer','SELECT public.public_person_kreds(910001)','ingen fejl');
DO $$ BEGIN IF jsonb_array_length(public.public_person_kreds(910001)->'personer')<>600 OR jsonb_array_length(public.public_person_kreds(900001)->'personer')<>12 THEN
  RAISE EXCEPTION 'TEST_FAILED: svaret er afkortet'; END IF; END $$;
RESET ROLE; INSERT INTO family_member(family_id,person_id,rolle) VALUES (900001,910601,'barn'); SET LOCAL ROLE anon;
SELECT pk.kraev('601 personer','SELECT public.public_person_kreds(910001)','PERSON_KREDS_STOR');
-- Et barn i den store familie har kun forældrene med, ikke søskende.
SELECT pk.kraev('barn i en stor familie','SELECT public.public_person_kreds(910002)','ingen fejl');
SELECT pk.kraev('600 id''er','SELECT * FROM public.public_person_koordinater_for(array_fill(1::bigint,ARRAY[600]))','ingen fejl');
SELECT pk.kraev('601 id''er','SELECT * FROM public.public_person_koordinater_for(array_fill(1::bigint,ARRAY[601]))','PERSON_KREDS_STOR');
DO $$ BEGIN IF public.public_person_kreds(NULL) IS NOT NULL OR public.public_person_kreds(-1) IS NOT NULL THEN RAISE EXCEPTION 'TEST_FAILED: ukendt person'; END IF;
  IF (SELECT count(*) FROM public.public_person_koordinater_for(NULL))<>(SELECT count(*) FROM public.public_person_koordinater_for('{}')) THEN
    RAISE EXCEPTION 'TEST_FAILED: NULL som liste'; END IF; END $$;
ROLLBACK;
SQL
echo "OK lofter"

# En person, der markeres levende, er væk af kredsen i samme transaktion, og tallet for stifteren går videre til den næste.
p "$dbk" > /dev/null <<'SQL'
BEGIN; UPDATE person SET levende=true WHERE id IN (5,25);
SELECT set_config('request.jwt.claim.sub','',true); SET LOCAL ROLE anon;
DO $$ DECLARE v jsonb:=public.public_person_kreds(1); BEGIN
  IF v->'personer' @> '[{"id":5}]' OR v->'familiemedlemmer' @> '[{"person_id":5}]' OR v->'koordinater' @> '[{"person_id":5}]' THEN RAISE EXCEPTION 'TEST_FAILED: skjult person'; END IF;
  IF (SELECT string_agg(k.person_id::text,',') FROM public.public_person_koordinater_for('{}') k WHERE k.source_id=2 AND k.legacy_line_code='I') IS DISTINCT FROM '1' THEN
    RAISE EXCEPTION 'TEST_FAILED: næste stifter'; END IF;
  IF public.public_slaegt_personer()->'slaegter_uden_linje' @> '[{"person_id":25}]' OR NOT public.public_slaegt_personer()->'slaegter_uden_linje' @> '[{"person_id":15}]'
     OR public.public_person_kreds(10)->'slaegter_uden_linje' @> '[{"person_id":25}]' THEN RAISE EXCEPTION 'TEST_FAILED: skjult medlem uden linje'; END IF;
END $$; ROLLBACK;
SQL
echo "OK synligheden afgøres ved hvert kald"

# Uden en eneste række er hver liste tom, ikke null.
p "$dbk" > /dev/null <<'SQL'
BEGIN; SET LOCAL session_replication_role=replica;
DELETE FROM person; DELETE FROM person_slaegt_membership; DELETE FROM family_member; DELETE FROM family; DELETE FROM relation; DELETE FROM fact;
SELECT set_config('request.jwt.claim.sub','',true); SET LOCAL ROLE anon;
DO $$ DECLARE t jsonb:='{"fakta":[],"konklusioner":[],"paastande":[]}'; BEGIN
  IF public.public_slaegt_personer()<>'{"version":1,"personer":[],"slaegter_uden_linje":[]}' OR public.public_slaegt_familier()<>jsonb_build_object('version',1,'familiemedlemmer','[]'::jsonb,'ugifte_familier','[]'::jsonb,
       'samme_som','[]'::jsonb,'postmarkeringer','[]'::jsonb,'skilsmisser',t,'foedenavne',t,'adelsnavne',t,'foraeldre_ukendt',t||'{"henvisninger":[]}') THEN
    RAISE EXCEPTION 'TEST_FAILED: tom base'; END IF; END $$; ROLLBACK;
SQL
echo "OK tomme lister"
echo PERSON_KREDS_OK
