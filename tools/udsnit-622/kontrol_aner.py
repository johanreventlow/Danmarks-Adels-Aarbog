#!/usr/bin/env python3
"""Kontrollerer og måler public_ane_kreds på en lokal kopi. Skriver kun antal, tider og størrelser, aldrig navne eller id'er.

  python3 tools/udsnit-622/kontrol_aner.py <kopi>

Facit er tests/sql/udsnit_622_facit.py på de rækker, gæsten selv kan læse. Funktionen tages fra schema.sql og oprettes sammen med facittets
hjælpere i en transaktion, der rulles tilbage. Anden runde gør hver 20. af de fundne personer levende i samme transaktion.
"""
import concurrent.futures, gzip, json, pathlib, subprocess, sys

ROD = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROD / 'tests/sql')); sys.dont_write_bytecode = True
from udsnit_622_facit import Facit, ider

SKEMA = (ROD / 'schema.sql').read_text()
TIL = 'GRANT EXECUTE ON FUNCTION public.public_ane_kreds(bigint[]) TO anon,authenticated;\n'
START = ("SET jit=off; SET random_page_cost=1.1; SET work_mem='2184kB'; SET max_parallel_workers_per_gather=0;\nBEGIN;\n"
         + SKEMA[SKEMA.index('CREATE OR REPLACE FUNCTION public.public_ane_kreds'):SKEMA.index(TIL)] + TIL + (ROD / 'tests/sql/fixtures/pk-fuld.sql').read_text())
DATA = r"""
SELECT 'medlemskaber|'||(SELECT coalesce(jsonb_agg(jsonb_build_object('person_id',m.person_id,'slaegt_id',m.slaegt_id,'art',m.membership_kind,
  'linjers',ARRAY(SELECT l.slaegt_id FROM person_lineage_membership pl JOIN lineage l ON l.id=pl.lineage_id WHERE pl.person_id=m.person_id))),'[]')::text FROM person_slaegt_membership m);
SELECT 'slaegter|'||(SELECT jsonb_agg(jsonb_build_object('id',id,'status',status) ORDER BY id)::text FROM slaegt);
SET LOCAL ROLE anon;
SELECT 'fuld|'||pk.fuld()::text;
"""


def koer(sql):
    r = subprocess.run(['psql', '-h', '/tmp', '-d', sys.argv[1], '-XAtq', '-v', 'ON_ERROR_STOP=1'], input=START + sql + 'ROLLBACK;\n', capture_output=True, text=True)
    if r.returncode: sys.exit('psql: ' + r.stderr.splitlines()[0][:200])
    return dict(l.split('|', 1) for l in r.stdout.splitlines())


def runde(foer, navn, par, skjulte=frozenset()):
    v = ','.join(f'({a},{b})' for a, b in par)
    d = koer(foer + DATA + f"SELECT a||' '||b||'|'||coalesce(public.public_ane_kreds(ARRAY[a,b])::text,'null') FROM (VALUES {v}) v(a,b);\n")
    f = Facit({**{n: json.loads(d.pop(n)) for n in ('medlemskaber', 'slaegter', 'fuld')}, 'ejere': [], 'godser': [], 'redaktion': False})
    forkert = laek = tomme = 0; fundne, kb = set(), []
    for n, s in d.items():
        s = json.loads(s); forkert += s != f.ane_kreds([int(x) for x in n.split()]); tomme += s is None
        if s: fundne |= ider(s); laek += bool(ider(s) & skjulte); kb.append(len(gzip.compress(json.dumps(s, ensure_ascii=False, separators=(',', ':')).encode())) / 1000)
    print(f'{navn}: {len(d)} par, {tomme} uden svar, {forkert} afviger fra facit, {laek} med skjulte; pakket {sorted(kb)[len(kb) // 2]:.1f} kB midterst, {max(kb):.1f} størst', flush=True)
    return f, fundne, forkert + laek


alle = [int(x) for x in subprocess.run(['psql', '-h', '/tmp', '-d', sys.argv[1], '-XAtqc', 'SELECT id FROM person ORDER BY id'], capture_output=True, text=True, check=True).stdout.split()]
par = [(alle[(i * 7919) % len(alle)], alle[(i * 104729 + 31) % len(alle)]) for i in range(400)]
f, fundne, fejl = runde('', 'som nu ', [p for p in par if p[0] != p[1]])
personer = sorted(fundne & f.kendt); levende = personer[::20]
foer = 'UPDATE public.person SET levende=true WHERE id=ANY(ARRAY[%s]::bigint[]);\nSET CONSTRAINTS ALL IMMEDIATE;\n' % ','.join(map(str, levende))
synlige = {int(x) for x in koer(foer + "SET LOCAL ROLE anon;\nSELECT 's|'||string_agg(id::text,',') FROM public.person;\n")['s'].split(',')}
_, _, n = runde(foer, 'skjulte', [p for p in par if p[0] != p[1]], f.kendt - synlige); fejl += n
print(f'gjort levende: {len(levende)}, skjult for gæsten i alt: {len(f.kendt - synlige)}')

# Hver eneste synlig person alene: ingen må ramme et loft. Fire forbindelser, så tiderne er lidt højere end alene.
MAAL = """SET LOCAL ROLE anon;
CREATE FUNCTION pg_temp.m(d int) RETURNS text LANGUAGE plpgsql AS $$ DECLARE r record; t timestamptz; a numeric[]:='{}'; n int:=0; s int; BEGIN
  FOR r IN SELECT id FROM public.person WHERE id%4=d ORDER BY id LOOP t:=clock_timestamp(); s:=jsonb_array_length(public.public_ane_kreds(ARRAY[r.id])->'personer');
    a:=a||(extract(epoch FROM clock_timestamp()-t)*1000)::numeric; n:=greatest(n,s); END LOOP;
  RETURN array_to_string(a,',')||';'||n; END $$;
SELECT 'm|'||pg_temp.m(DEL);
"""
with concurrent.futures.ThreadPoolExecutor(4) as p:
    svar = [x['m'].split(';') for x in p.map(lambda i: koer(MAAL.replace('DEL', str(i))), range(4))]
ms = sorted(float(x) for t, _ in svar for x in t.split(','))
print(f'{len(ms)} personer én ad gangen: midterst {ms[len(ms) // 2]:.1f} ms, 99 % under {ms[int(len(ms) * .99)]:.1f}, langsomst {ms[-1]:.1f}; største kreds {max(int(n) for _, n in svar)} poster')
print('ALT ENS' if not fejl else f'FEJL: {fejl}'); sys.exit(bool(fejl))
