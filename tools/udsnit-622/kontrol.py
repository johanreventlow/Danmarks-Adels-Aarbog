#!/usr/bin/env python3
"""Kontrollerer og måler slægtsudsnittet på en lokal kopi. Skriver kun antal, tider og størrelser, aldrig navne eller id'er.

  python3 tools/udsnit-622/kontrol.py <kopi>

Facit regnes her af de rækker, gæsten får fra dagens kald under tabellernes egne regler. Funktionerne tages fra schema.sql
og oprettes i en transaktion, der rulles tilbage. Til sidst måles dagens tre kald og udsnittene skiftevis, ni runder i samme kørsel. Anden runde gør personer
levende i samme transaktion og prøver igen. Alt rulles tilbage.
"""
import collections, gzip, json, pathlib, subprocess, sys, time

HER = pathlib.Path(__file__).resolve().parent
SKEMA = (HER.parents[1] / 'schema.sql').read_text()
TIL = 'GRANT EXECUTE ON FUNCTION public.public_slaegt_udsnit_grundlag(bigint,bigint),public.public_slaegt_udsnit(bigint,bigint) TO anon,authenticated;\n'
BLOK = SKEMA[SKEMA.index('CREATE OR REPLACE FUNCTION private.udsnit_poster'):SKEMA.index(TIL)] + TIL
BASE = sys.argv[1]
RAEKKER = ('personer', 'familiemedlemmer', 'ugifte_familier', 'samme_som', 'postmarkeringer', 'skilsmisser', 'foedenavne', 'adelsnavne',
           'foraeldre_ukendt', 'koordinater', 'slaegter_uden_linje', 'kant')
PSQL = ['psql', '-h', '/tmp', '-d', BASE, '-XAtq', '-v', 'ON_ERROR_STOP=1']
PROD = "SET jit=off; SET random_page_cost=1.1; SET work_mem='2184kB'; SET max_parallel_workers_per_gather=0;\n"
HENT = r"""
SELECT 'medlemmer '||(coalesce(jsonb_agg(jsonb_build_array(person_id,slaegt_id)),'[]'))::text FROM public.person_slaegt_membership WHERE membership_kind IN ('agnatic','editorial');
SET LOCAL ROLE anon;
SELECT 'p '||public.public_slaegt_personer()::text; SELECT 'f '||public.public_slaegt_familier()::text; SELECT 'k '||public.public_person_source_coordinates_samlet()::text;
SELECT 'linjer '||jsonb_agg(jsonb_build_array(source_id,kode,slaegt_id,id))::text FROM public.lineage;
SELECT 'skemaer '||(coalesce(jsonb_agg(jsonb_build_array(s.source_id,e.code,s.slaegt_id,(SELECT count(DISTINCT x.lineage_id) FROM public.lineage_scheme_entry_lineage x
  WHERE x.entry_id=e.id AND x.relation_kind='canonical'))),'[]'))::text FROM public.lineage_scheme s JOIN public.lineage_scheme_entry e ON e.scheme_id=s.id WHERE s.kind='stamtavle';
SELECT 'slaegter '||jsonb_agg(jsonb_build_array(id,slug))::text FROM public.slaegt WHERE status IN ('active','historical');
SELECT 'udsnit '||public.public_slaegt_udsnit(id)::text FROM public.slaegt WHERE status IN ('active','historical') ORDER BY id;
RESET ROLE;
"""


def koer(sql):
    r = subprocess.run(PSQL, input=sql, capture_output=True, text=True, cwd=HER)
    if r.returncode:
        sys.exit('psql: ' + r.stderr.splitlines()[0][:200])
    return r.stdout.splitlines()


def laes(linjer):
    d = {'udsnit': []}
    for l in linjer:
        navn, _, v = l.partition(' ')
        d['udsnit'].append(json.loads(v)) if navn == 'udsnit' else d.__setitem__(navn, json.loads(v))
    return d


def facit(d):
    synlig = {p['id'] for p in d['p']['personer']}
    udgivet = {s for s, _ in d['slaegter']}
    fam, af = collections.defaultdict(list), collections.defaultdict(list)
    for m in d['f']['familiemedlemmer']:
        fam[m['family_id']].append(m); af[m['person_id']].append(m)
    nabo = collections.defaultdict(set)
    for e in d['f']['samme_som']:
        nabo[e['alias']].add(e['canonical']); nabo[e['canonical']].add(e['alias'])
    kode = {(s, k): sl for s, k, sl, _ in d['linjer'] if k and sl}
    kode.update({(s, k): sl for s, k, sl, n in d['skemaer'] if n == 1})
    har = collections.defaultdict(set)
    for q in d['k']:
        sl = kode.get((q['source_id'], q['legacy_line_code']))
        if sl in udgivet: har[q['person_id']].add(sl)
    iLinje = {p: set(s) for p, s in har.items()}
    for u in d['p']['slaegter_uden_linje']: har[u['person_id']].add(u['slaegt_id'])

    def poster(v):
        ud, koe = set(), [x for x in v if x in synlig]
        while koe:
            x = koe.pop()
            if x not in ud: ud.add(x); koe += nabo[x]
        return ud
    familie = lambda v: {m['person_id'] for x in v for r in af[x] for m in fam[r['family_id']]}
    foraeldre = lambda v: {m['person_id'] for x in v for r in af[x] if r['rolle'].lower() == 'barn'
                           for m in fam[r['family_id']] if m['rolle'].lower() == 'partner'}
    orden = lambda q: (q['generation_local'] is None, q['generation_local'] or 0, q['printed_number'] is not None, q['printed_number'] or 0,
                       q['printed_number_label'] or (str(q['printed_number']) if q['printed_number'] is not None else ''), q['person_id'])
    ud = {}
    for s in udgivet:
        kerne = poster({p for p, v in har.items() if s in v} | {p for p, x in d['medlemmer'] if x == s}); nye = kerne
        while nye:
            nye = poster(familie(nye) - kerne) - kerne; kerne = kerne | nye; nye = {x for x in nye if not har[x]}
        alle = kerne | poster(familie(kerne)); nye = alle
        while nye:
            nye = poster(foraeldre(nye) - alle) - alle; alle = alle | nye
        # Appens egen regel (slaegtensPersoner) på hele personer: den må aldrig finde nogen, der ikke er i kernen.
        gruppe = {}
        for x in synlig:
            if x not in gruppe:
                g = poster({x})
                for y in g: gruppe[y] = min(g)
        gHar = collections.defaultdict(set)
        for x in list(har): gHar[gruppe[x]] |= har[x]
        gPost = collections.defaultdict(set)
        for x, g in gruppe.items(): gPost[g].add(x)
        app = {g for g, v in gHar.items() if s in v}; koe = list(app)
        while koe:
            for n in {gruppe[y] for y in familie(gPost[koe.pop()])} - app:
                app.add(n)
                if not gHar[n]: koe.append(n)
        familier = {m['family_id'] for x in alle for m in af[x]}
        brugt = {(q['source_id'], q['legacy_line_code']) for q in d['k'] if q['legacy_line_code']}  # alle linjer, ikke kun udsnittets
        stiftere = {(q['person_id'], q['source_id']) for q in (min((q for q in d['k'] if (q['source_id'], q['legacy_line_code']) == l), key=orden) for l in brugt)}
        par = lambda n, a, b: [r for r in d['f'][n] if r[a] in alle and r[b] in alle]

        def evidens(n, emner):
            f = d['f'][n]; fakta = [x for x in f['fakta'] if emner is None or x['subjekt_id'] in emner]; ids = {x['id'] for x in fakta}
            konk = [x for x in f['konklusioner'] if x['target_id'] in ids]; valgt = {x['valgt_assertion_id'] for x in konk}
            r = {'fakta': fakta, 'konklusioner': konk, 'paastande': [x for x in f['paastande'] if x['id'] in valgt]}
            if 'henvisninger' in f: r['henvisninger'] = [x for x in f['henvisninger'] if x['assertion_id'] in valgt]
            return r
        ud[s] = dict(alle=alle, kerne=kerne, app={y for g in app for y in gPost[g]},
            kant=sorted(alle - kerne), personer=[p for p in d['p']['personer'] if p['id'] in alle],
            familiemedlemmer=[m for m in d['f']['familiemedlemmer'] if m['person_id'] in alle],
            ugifte_familier=[x for x in d['f']['ugifte_familier'] if x in familier],
            samme_som=par('samme_som', 'alias', 'canonical'), postmarkeringer=par('postmarkeringer', 'subjekt_id', 'objekt_id'),
            skilsmisser=evidens('skilsmisser', familier), foedenavne=evidens('foedenavne', alle), adelsnavne=evidens('adelsnavne', None),
            foraeldre_ukendt=evidens('foraeldre_ukendt', alle),
            koordinater=[q for q in d['k'] if q['person_id'] in alle or (q['person_id'], q['source_id']) in stiftere],
            slaegter_uden_linje=[u for u in d['p']['slaegter_uden_linje'] if u['person_id'] in alle])
    return ud


def sammenlign(d, navn):
    slug, fejl = dict(d['slaegter']), 0
    for u, (s, f) in zip(d['udsnit'], sorted(facit(d).items())):
        assert u['slaegter'] == [s]
        forkert = [n for n in RAEKKER if u[n] != f[n]]; mangler = len(f['app'] - f['kerne']); fejl += len(forkert) + (mangler > 0)
        kb = len(gzip.compress(json.dumps(u, ensure_ascii=False, separators=(',', ':')).encode())) / 1000
        print(f"{navn} {slug[s]:12} kerne {len(f['kerne']):5} kant {len(f['kant']):4} appens regel {len(f['app']):5} mangler {mangler} "
              f"skilsmisser {len(u['skilsmisser']['fakta']):3} {kb:6.1f} kB  forskelle: {', '.join(forkert) or 'ingen'}")
    return fejl


proto = 'BEGIN;\n' + BLOK
d = laes(koer(PROD + proto + HENT + 'ROLLBACK;\n'))
fejl = sammenlign(d, 'som nu ')
i_dag = sum(len(gzip.compress(json.dumps(d[x], ensure_ascii=False, separators=(',', ':')).encode())) for x in 'pfk') / 1000
print(f'i dag, tre kald: {i_dag:.1f} kB')

# Hver 25. i kerne og kant for hver slægt bliver levende.
valgt = sorted({x for u in d['udsnit'] for l in (u['kant'], [p['id'] for p in u['personer']]) for x in l[::25]})
d2 = laes(koer(PROD + proto + 'UPDATE public.person SET levende=true WHERE id=ANY(ARRAY[%s]::bigint[]);\n' % ','.join(map(str, valgt)) + HENT + 'ROLLBACK;\n'))
skjulte = {p['id'] for p in d['p']['personer']} - {p['id'] for p in d2['p']['personer']}
fejl += sammenlign(d2, 'skjulte')
laek = 0
for u in d2['udsnit']:
    laek += len(skjulte & ({p['id'] for p in u['personer']} | set(u['kant']) | {m['person_id'] for m in u['familiemedlemmer']} | {q['person_id'] for q in u['koordinater']}))
print(f'gjort levende: {len(valgt)}, skjult for gæsten i alt: {len(skjulte)}, fundet i udsnittene: {laek}')

# Første kald på en ny forbindelse, bedste og værste af fem.
KALD = {'i dag, tre kald': 'public.public_slaegt_personer(),public.public_slaegt_familier(),public.public_person_source_coordinates_samlet()'}
KALD.update({slug: f'public.public_slaegt_udsnit({s})' for s, slug in d['slaegter']})
for navn, k in KALD.items():
    t = []
    for _ in range(5):
        l = koer(PROD + proto + "SET LOCAL ROLE anon;\nSELECT extract(epoch FROM clock_timestamp()) AS a \\gset\n"
                 + f"SELECT length(concat({k}))>0;\nSELECT (extract(epoch FROM clock_timestamp())-:a)*1000;\nROLLBACK;\n")
        t.append(float(l[-1]))
    print(f'første kald {navn:16} {min(t):6.0f}-{max(t):.0f} ms')
MAAL = '''CREATE TEMP TABLE maaling(orden int,navn text,ms numeric); GRANT ALL ON maaling TO anon; SET LOCAL ROLE anon;
DO $$ DECLARE s record; f text; t timestamptz; j jsonb; samlet numeric; m numeric; BEGIN FOR i IN 1..9 LOOP
  samlet:=0;
  FOREACH f IN ARRAY ARRAY['public_slaegt_personer','public_slaegt_familier','public_person_source_coordinates_samlet'] LOOP
    t:=clock_timestamp(); EXECUTE 'SELECT public.'||f||'()' INTO j; samlet:=samlet+extract(epoch FROM clock_timestamp()-t)*1000; END LOOP;
  INSERT INTO maaling VALUES (0,'i dag, tre kald',samlet);
  FOR s IN SELECT id,slug FROM public.slaegt WHERE status IN ('active','historical') LOOP
    t:=clock_timestamp(); j:=public.public_slaegt_udsnit(s.id); INSERT INTO maaling VALUES (1,s.slug,extract(epoch FROM clock_timestamp()-t)*1000); END LOOP;
END LOOP; END $$;
SELECT rpad(navn,16)||lpad(round(min(ms),1)::text,7)||' ms, midterste '||round((percentile_cont(0.5) WITHIN GROUP (ORDER BY ms))::numeric,1)||', '
  ||round(100*min(ms)/(SELECT min(ms) FROM maaling WHERE orden=0))||' % af i dag' FROM maaling GROUP BY orden,navn ORDER BY orden,min(ms) DESC;
'''
print('\n'.join(koer(PROD + proto + MAAL + 'ROLLBACK;\n')))
print('ALT ENS' if not fejl and not laek else f'FEJL: {fejl} forskelle, {laek} skjulte fundet')
sys.exit(bool(fejl or laek))
