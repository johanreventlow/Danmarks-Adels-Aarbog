"""Bygger kørslen for håndrettelsen (#409, 2/12) fra svar-JSON + plan + grænser. Fail-closed."""
import hashlib, json, sys

d = sys.argv[1]
svarfil = sys.argv[2]
rows_raw = open(f'{d}/rows.json', 'rb').read()
rows = {r['aid']: r for r in json.loads(rows_raw)}
svar = json.load(open(svarfil, encoding='utf-8'))
assert svar['sha'] == hashlib.sha256(rows_raw).hexdigest(), 'svar hører ikke til arket'
assert {x['aid'] for x in svar['svar']} == set(rows), 'svar dækker ikke arket'
plan = {p['aid']: p for p in json.load(open(f'{d}/plan.json', encoding='utf-8'))}
graenser = {}
for linje in open(f'{d}/graenser.txt', encoding='utf-8'):
    pid, mn, mx = linje.split()
    graenser[int(pid)] = (mn, mx)

# 1300 »25 April 186l« er en læsefejl: rettes af projektejeren med »Ret læsefejl« (retter bogens påstand), ikke her.
UDELADT = {12816}
plan = {k: v for k, v in plan.items() if k not in UDELADT}
valgte = [x for x in svar['svar'] if x['valg'] in ('bud', 'anden') and x['aid'] not in UDELADT]
assert all(x['valg'] == 'bud' for x in valgte), 'egne datoer kræver ny grænseberegning'
assert {x['aid'] for x in valgte} == set(plan), (sorted({x['aid'] for x in valgte} ^ set(plan)))
for x in svar['svar']:
    if x['valg'] == 'ikke':
        assert x['aid'] not in plan

def q(v):
    return 'NULL::text' if v is None else "'" + v.replace("'", "''") + "'"

ud = []
ud.append(f"""-- #409 håndrettelse 2/12: {len(valgte)} fødsels-/dødsdatoer uden eget år får en rettet læsning (ny påstand med grænser).
-- Genereret af scratchpad haand409/runbook.py fra arket (rows.json sha256 {svar['sha']}) og projektejerens svar
-- ({svar['tidspunkt']}: {len(valgte)} »brug buddet«, {len(svar['svar']) - len(valgte)} »ret ikke«). Ret ikke i hånden.
-- Skrivevej: red_edit_oplysning som i redaktionen (ny egen påstand, bogens ord, samme kilde og side; konklusionen flyttes).
-- Bogens oprindelige påstand bevares uændret. Ét ændringssæt pr. person (summary »haandrettelse-409: …«), så det kan
-- fortrydes i personens historik eller med skriptets --fortryd.
SET lock_timeout = '10s';
SET statement_timeout = '110s';
BEGIN;
LOCK TABLE public.assertion, public.conclusion, public.citation IN SHARE ROW EXCLUSIVE MODE;
SELECT set_config('request.jwt.claim.sub',
       (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion' ORDER BY p.id LIMIT 1), true) IS NOT NULL AS aktoer;
SELECT set_config('app.change_set_id', '', true) = '' AS nulstillet;
DO $h$ BEGIN
  IF public.current_rolle() IS DISTINCT FROM 'redaktion' THEN RAISE EXCEPTION 'H409_AKTOER: aktøren er ikke redaktion'; END IF;
  IF EXISTS (SELECT 1 FROM public.change_set WHERE summary LIKE 'haandrettelse-409:%') THEN
    RAISE EXCEPTION 'H409_ALLEREDE: kørslen har allerede været kørt (ændringssæt findes) — intet skrevet';
  END IF;
END $h$;
CREATE TEMP TABLE h409 (nr int PRIMARY KEY, aid bigint NOT NULL, ny bigint NOT NULL, cs bigint NOT NULL,
                        mn date, mx date) ON COMMIT DROP;
""")

nr = 0
for x in svar['svar']:
    if x['aid'] not in plan:
        continue
    nr += 1
    p = plan[x['aid']]
    r = rows[x['aid']]
    assert r['pid'] == p['pid'] and r['bogen'] == p['raw'], (p, r['bogen'])
    dato = r['bud']
    assert x['dato'] == dato
    mn, mx = graenser[p['pid']]
    # Som redaktionen: værdien er datoteksten; har bogens værdi også et sted, skiftes kun det relative led ud
    # (projektejeren 2/12: »dato + sted«).
    vaerdi = p['ny_vaerdi'] if p['vaerdi'] is not None else dato
    summ = f"haandrettelse-409: {p['type']} person {p['pid']} »{p['raw']}« → »{dato}«"
    ud.append(f"""
-- {nr}/{len(valgte)} person {p['pid']} {p['type']}: »{p['raw']}« → »{dato}« ({mn}–{mx})
DO $h$
DECLARE v_cs bigint; v_r jsonb; v_ny bigint;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM public.assertion a JOIN public.fact f ON f.id = a.target_id AND a.target_type = 'fact'
      JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = f.id
      JOIN public.person pe ON pe.id = f.subjekt_id
     WHERE a.id = {p['aid']} AND f.id = {p['fact']} AND f.subjekt_type = 'person' AND f.subjekt_id = {p['pid']}
       AND f.faktatype = {q(p['type'])} AND a.uforanderlig IS TRUE
       AND a.date_raw IS NOT DISTINCT FROM {q(p['raw'])} AND a.vaerdi_tekst IS NOT DISTINCT FROM {q(p['vaerdi'])}
       AND a.date_min IS NULL AND a.date_max IS NULL AND c.valgt_assertion_id = {p['aid']}
       AND pe.levende IS FALSE AND pe.privat IS FALSE
       AND ARRAY(SELECT DISTINCT ci.source_id FROM public.citation ci WHERE ci.assertion_id = a.id ORDER BY 1) = ARRAY[{p['src']}]::bigint[]) THEN
    RAISE EXCEPTION 'H409_FORUDSAETNING: påstand {p['aid']} (person {p['pid']}) står ikke som planen — intet skrevet';
  END IF;
  v_cs := public.begin_change_set('red_edit_oplysning', {q(summ)}, 'person', {p['pid']});
  SET LOCAL ROLE authenticated;
  v_r := public.red_edit_oplysning({p['aid']}, {q(vaerdi)}, {q(dato)}, NULL::text, {p['src']}::bigint, {q(p['side'])}, true,
                                   '{mn}'::date, '{mx}'::date, NULL::text);
  RESET ROLE;
  v_ny := (v_r->>'ny_assertion_id')::bigint;
  IF current_setting('app.change_set_id', true) IS DISTINCT FROM v_cs::text THEN
    RAISE EXCEPTION 'H409_SAET: påstand {p['aid']} skrev ikke i personens ændringssæt';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.assertion a JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id
                  WHERE a.id = v_ny AND a.target_id = {p['fact']} AND c.valgt_assertion_id = v_ny AND a.uforanderlig IS FALSE
                    AND a.date_raw = {q(dato)} AND a.vaerdi_tekst = {q(vaerdi)} AND a.date_min = '{mn}'::date AND a.date_max = '{mx}'::date) THEN
    RAISE EXCEPTION 'H409_RESULTAT: ny påstand for {p['aid']} har ikke de forventede grænser eller er ikke valgt';
  END IF;
  INSERT INTO pg_temp.h409 VALUES ({nr}, {p['aid']}, v_ny, v_cs, '{mn}'::date, '{mx}'::date);
  PERFORM set_config('app.change_set_id', '', true);
END $h$;""")

ud.append(f"""
-- Slutkontrol: præcis {len(valgte)} nye påstande og sæt; de gamle påstande uændrede; ingen levende/private.
DO $h$
DECLARE v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM pg_temp.h409;
  IF v_n <> {len(valgte)} THEN RAISE EXCEPTION 'H409_KONTROL: % rækker, forventet {len(valgte)}', v_n; END IF;
  SELECT count(DISTINCT cs) INTO v_n FROM pg_temp.h409;
  IF v_n <> {len(valgte)} THEN RAISE EXCEPTION 'H409_KONTROL: % ændringssæt, forventet {len(valgte)}', v_n; END IF;
  SELECT count(*) INTO v_n FROM public.assertion a JOIN pg_temp.h409 h ON h.aid = a.id
   WHERE a.date_min IS NULL AND a.date_max IS NULL AND a.uforanderlig IS TRUE;
  IF v_n <> {len(valgte)} THEN RAISE EXCEPTION 'H409_KONTROL: % gamle påstande uændrede, forventet {len(valgte)}', v_n; END IF;
END $h$;
SELECT h.nr, h.aid AS gammel, h.ny, h.cs AS aendringssaet, h.mn, h.mx FROM pg_temp.h409 h ORDER BY h.nr;
""")

body = ''.join(ud)
fortryd = f"""
-- Fortryd-test (kun i prøven): hvert sæt fortrydes baglæns; bagefter er den gamle påstand valgt igen og den nye væk.
DO $f$
DECLARE v_h record; v_n int;
BEGIN
  FOR v_h IN SELECT * FROM pg_temp.h409 ORDER BY nr DESC LOOP
    PERFORM set_config('app.change_set_id', '', true);
    SET LOCAL ROLE authenticated;
    PERFORM public.red_fortryd_change_set(v_h.cs, false);
    RESET ROLE;
  END LOOP;
  SELECT count(*) INTO v_n FROM pg_temp.h409 h JOIN public.assertion a ON a.id = h.aid
    JOIN public.conclusion c ON c.target_type = 'fact' AND c.target_id = a.target_id AND c.valgt_assertion_id = h.aid
   WHERE NOT EXISTS (SELECT 1 FROM public.assertion x WHERE x.id = h.ny);
  IF v_n <> {len(valgte)} THEN RAISE EXCEPTION 'H409_FORTRYD: % af {len(valgte)} rettelser fortrudt rent', v_n; END IF;
  RAISE NOTICE 'FORTRYD_TEST_OK: alle {len(valgte)} rettelser kan fortrydes';
END $f$;
"""
open(f'{d}/fortryd-test.sql', 'w', encoding='utf-8').write(fortryd)
print('fortryd-test sha256', hashlib.sha256(fortryd.encode()).hexdigest())
open(f'{d}/haandrettelse-409.sql', 'w', encoding='utf-8').write(body)
print('poster', len(valgte), 'sha256', hashlib.sha256(body.encode()).hexdigest())
