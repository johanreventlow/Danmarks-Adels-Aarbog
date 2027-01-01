#!/usr/bin/env python3
"""Kontrollerer og måler public_ane_kreds, public_navneliste og public_besiddelse_slaegter som gæst på en lokal kopi. Skriver kun antal, tider og størrelser, aldrig navne eller id'er.

  python3 tools/udsnit-622/kontrol_gaest.py <kopi>

Facit er tests/sql/udsnit_622_facit.py på de rækker, gæsten selv kan læse. Funktionerne tages fra schema.sql og oprettes sammen med facittets
hjælpere i en transaktion, der rulles tilbage. Anden runde gør hver 20. af de fundne personer levende i samme transaktion.
"""
import gzip, json, pathlib, subprocess, sys

ROD = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROD / 'tests/sql')); sys.dont_write_bytecode = True
from udsnit_622_facit import Facit, ider

SKEMA = (ROD / 'schema.sql').read_text()
TIL = 'GRANT EXECUTE ON FUNCTION public.public_besiddelse_slaegter() TO anon,authenticated;\n'
START = ("SET jit=off; SET random_page_cost=1.1; SET work_mem='2184kB'; SET max_parallel_workers_per_gather=0;\nBEGIN;\n"
         + SKEMA[SKEMA.index('CREATE OR REPLACE FUNCTION private.udsnit_poster'):SKEMA.index(TIL)] + TIL + (ROD / 'tests/sql/fixtures/pk-fuld.sql').read_text())
DATA = r"""
SELECT 'medlemskaber|'||(SELECT coalesce(jsonb_agg(jsonb_build_object('person_id',m.person_id,'slaegt_id',m.slaegt_id,'art',m.membership_kind,
  'linjers',ARRAY(SELECT l.slaegt_id FROM person_lineage_membership pl JOIN lineage l ON l.id=pl.lineage_id WHERE pl.person_id=m.person_id))),'[]')::text FROM person_slaegt_membership m);
SELECT 'slaegter|'||(SELECT jsonb_agg(jsonb_build_object('id',id,'status',status) ORDER BY id)::text FROM slaegt);
SET LOCAL ROLE anon;
SELECT 'fuld|'||pk.fuld()::text;
SELECT 'godser|'||(SELECT coalesce(jsonb_agg(id ORDER BY id),'[]')::text FROM public.estate);
SELECT 'ejere|'||(SELECT coalesce(jsonb_agg(jsonb_build_object('estate_id',objekt_id,'person_id',subjekt_id,'rolle',rolle)),'[]')::text FROM public.relation WHERE subjekt_type='person' AND objekt_type='estate');
SELECT 'besiddelser|'||public.public_besiddelse_slaegter()::text;
"""


def koer(sql):
    r = subprocess.run(['psql', '-h', '/tmp', '-d', sys.argv[1], '-XAtq', '-v', 'ON_ERROR_STOP=1'], input=START + sql + 'ROLLBACK;\n', capture_output=True, text=True)
    if r.returncode: sys.exit('psql: ' + r.stderr.splitlines()[0][:200])
    return dict(l.split('|', 1) for l in r.stdout.splitlines())


def runde(foer, navn, par, skjulte=frozenset()):
    v = ','.join(f'({a},{b})' for a, b in par)
    d = koer(foer + DATA + f"SELECT a||' '||b||'|'||coalesce(public.public_ane_kreds(ARRAY[a,b])::text,'null') FROM (VALUES {v}) v(a,b);\n"
             "SELECT 'del '||n||'|'||public.public_navneliste(n)::text FROM generate_series(0,(public.public_navneliste(0)->>'dele')::int+1) n;\n")
    f = Facit({**{n: json.loads(d.pop(n)) for n in ('medlemskaber', 'slaegter', 'fuld', 'ejere', 'godser')}, 'redaktion': False})
    b = json.loads(d.pop('besiddelser')); v = f.besiddelser(); bes = sum(x != y for x, y in zip(b['besiddelser'], v['besiddelser'])) + (len(b['besiddelser']) != len(v['besiddelser']))
    print(f"{navn}: {len(v['besiddelser'])} godser, {bes} afviger; {sum(not x['slaegter'] for x in v['besiddelser'])} uden slægt, {sum(len(x['slaegter']) > 1 for x in v['besiddelser'])} med flere", flush=True)
    dele = {int(n[4:]): json.loads(d.pop(n)) for n in list(d) if n.startswith('del ')}
    skaeve = sum(s != f.navneliste(n) for n, s in dele.items()); set_ = sum(len(ider(s) & skjulte) for s in dele.values())
    samlet = [p['id'] for n in sorted(dele) if n for p in dele[n]['personer']]; skaeve += samlet != sorted(f.kendt)
    pakket = [len(gzip.compress(json.dumps(s, ensure_ascii=False, separators=(',', ':')).encode())) / 1000 for s in dele.values()]
    print(f"{navn}: navnelisten har {dele[0]['dele']} dele og {len(samlet)} personer, {skaeve} afvigelser, {set_} skjulte; pakket "
          + ' + '.join(f'{x:.1f}' for x in pakket) + f" kB, heraf {len(dele[0]['kontrolraekker'])} kontrolrækker", flush=True)
    forkert = laek = tomme = 0; fundne, kb = set(), []
    for n, s in d.items():
        s = json.loads(s); forkert += s != f.ane_kreds([int(x) for x in n.split()]); tomme += s is None
        if s: fundne |= ider(s); laek += bool(ider(s) & skjulte); kb.append(len(gzip.compress(json.dumps(s, ensure_ascii=False, separators=(',', ':')).encode())) / 1000)
    print(f'{navn}: {len(d)} par, {tomme} uden svar, {forkert} afviger fra facit, {laek} med skjulte; pakket {sorted(kb)[len(kb) // 2]:.1f} kB midterst, {max(kb):.1f} størst', flush=True)
    return f, fundne, forkert + laek + skaeve + set_ + bes


alle = [int(x) for x in subprocess.run(['psql', '-h', '/tmp', '-d', sys.argv[1], '-XAtqc', 'SELECT id FROM person ORDER BY id'], capture_output=True, text=True, check=True).stdout.split()]
par = [(alle[(i * 7919) % len(alle)], alle[(i * 104729 + 31) % len(alle)]) for i in range(400)]
f, fundne, fejl = runde('', 'som nu ', [p for p in par if p[0] != p[1]])
personer = sorted(fundne & f.kendt); levende = personer[::20]
foer = 'UPDATE public.person SET levende=true WHERE id=ANY(ARRAY[%s]::bigint[]);\nSET CONSTRAINTS ALL IMMEDIATE;\n' % ','.join(map(str, levende))
synlige = {int(x) for x in koer(foer + "SET LOCAL ROLE anon;\nSELECT 's|'||string_agg(id::text,',') FROM public.person;\n")['s'].split(',')}
_, _, n = runde(foer, 'skjulte', [p for p in par if p[0] != p[1]], f.kendt - synlige); fejl += n
print(f'gjort levende: {len(levende)}, skjult for gæsten i alt: {len(f.kendt - synlige)}')

# Hver person ejer sit eget gods: slægterne for alle personer på én gang.
ALLE = """INSERT INTO estate(id,navn) OVERRIDING SYSTEM VALUE SELECT 5000000+id,'Prøve' FROM person;
INSERT INTO relation(id,subjekt_type,subjekt_id,objekt_type,objekt_id,rolle) OVERRIDING SYSTEM VALUE SELECT 50000000+id,'person',id,'estate',5000000+id,'ejer' FROM person;
"""
_, _, n = runde('SET LOCAL session_replication_role=replica;\n' + ALLE, 'alle ejer', par[:2]); fejl += n

# Hver eneste synlig person alene: ingen må ramme et loft.
MAAL = """SET LOCAL ROLE anon;
CREATE FUNCTION pg_temp.m() RETURNS text LANGUAGE plpgsql AS $$ DECLARE r record; t timestamptz; a numeric[]:='{}'; n int:=0; s int; BEGIN
  FOR r IN SELECT id FROM public.person ORDER BY id LOOP t:=clock_timestamp(); s:=jsonb_array_length(public.public_ane_kreds(ARRAY[r.id])->'personer');
    a:=a||(extract(epoch FROM clock_timestamp()-t)*1000)::numeric; n:=greatest(n,s); END LOOP;
  RETURN array_to_string(a,',')||';'||n; END $$;
SELECT 'm|'||pg_temp.m();
"""
tider, stoerst = koer(MAAL)['m'].split(';')
ms = sorted(float(x) for x in tider.split(','))
print(f'{len(ms)} personer én ad gangen: midterst {ms[len(ms) // 2]:.1f} ms, 99 % under {ms[int(len(ms) * .99)]:.1f}, langsomst {ms[-1]:.1f}; største kreds {stoerst} poster')
# Navnelistens dele skiftevis med dagens tre kald, 12 runder; også mens slægtleddene venter på ombygning (4 runder).
TID = """CREATE TEMP TABLE r(o int,n text,ms numeric); GRANT ALL ON r TO anon; SET LOCAL ROLE anon;
CREATE FUNCTION pg_temp.gods(n int) RETURNS SETOF numeric LANGUAGE plpgsql AS $$ DECLARE t timestamptz; BEGIN FOR i IN 1..n LOOP t:=clock_timestamp();
  PERFORM public.public_besiddelse_slaegter(); RETURN NEXT extract(epoch FROM clock_timestamp()-t)*1000; END LOOP; END $$;
DO $$ DECLARE t timestamptz; j jsonb; k text[]:=ARRAY['public_slaegt_personer()','public_slaegt_familier()','public_person_source_coordinates_samlet()']
  ||ARRAY(SELECT 'public_navneliste('||d||')' FROM generate_series(0,(public.public_navneliste(0)->>'dele')::int) d); BEGIN
  FOR i IN 1..RUNDER LOOP FOR n IN 1..cardinality(k) LOOP t:=clock_timestamp(); EXECUTE 'SELECT public.'||k[n] INTO j;
    INSERT INTO r VALUES (n,k[n],extract(epoch FROM clock_timestamp()-t)*1000); END LOOP; END LOOP; END $$;
INSERT INTO r SELECT 99,'public_besiddelse_slaegter()',ms FROM pg_temp.gods(RUNDER) ms;
SELECT 't'||o||'|'||rpad(n,44)||'bedst '||round(min(ms))||' ms, midterst '||round(percentile_cont(0.5) WITHIN GROUP (ORDER BY ms)) FROM r GROUP BY o,n ORDER BY o;
SELECT 'u'||(o>3)::int||'|'||CASE WHEN o>3 THEN 'hele navnelisten' ELSE 'i dag, tre kald' END||': '||round(sum(m))||' ms i alt' FROM (SELECT o,min(ms) m FROM r WHERE o<99 GROUP BY o) x GROUP BY o>3 ORDER BY o>3;
"""
for navn, foer, runder in (('gemt', '', 12), ('venter', 'INSERT INTO private.koordinat_foraeldet DEFAULT VALUES;\n', 4)):
    print(f'slægtled {navn}:', *koer(foer + TID.replace('RUNDER', str(runder))).values(), sep='\n  ', flush=True)
print('ALT ENS' if not fejl else f'FEJL: {fejl}'); sys.exit(bool(fejl))
