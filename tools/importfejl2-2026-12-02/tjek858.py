"""Hold ændringssæt 858's mor-valg op mod 1939-bogens egen overskrift for barnets gruppe."""
import json, re, sys, unicodedata

W = '/Users/johanreventlow/TypeScript/danmarksadelsaarbog/work_1939_stamtavle/'
def load(fn):
    d = json.load(open(W + fn, encoding='utf-8'))
    return d if isinstance(d, list) else (d.get('posts') or d.get('records') or list(d.values())[0])

def norm(s):
    s = unicodedata.normalize('NFKD', s or '').lower()
    s = ''.join(c for c in s if not unicodedata.combining(c))
    return re.sub(r'[^a-z ]', ' ', s.replace('von ', ' ').replace('vom ', ' ').replace('der ', ' '))

clean = {x.get('record_key'): x for x in load('clean_1939_v3.json')}
v2 = {p['lokal_id']: p for p in load('posts_1939_v2.json')}
rows = json.load(open(sys.argv[1], encoding='utf-8'))
for r in rows:
    c = clean.get(r['record_key'])
    if not c:
        print(r['pid'], r['barn'], 'INGEN clean_v3-record'); continue
    p = v2.get(c.get('_v2_lokal_id')) or {}
    note = (c.get('_ctx') or {}).get('foraeldre_note') or ''
    kontekst = p.get('aegteskab_kontekst') or ''
    afsnit = p.get('afsnit') or ''
    kilde = ' / '.join(x for x in (str(kontekst), note, str(afsnit)) if x)
    mor = norm(r['mor_858']).split()
    tekst = norm(kilde)
    # efternavn + første fornavn af 858's mor skal stå i overskriften
    efternavn = mor[-1] if mor else ''
    fornavn = mor[0] if mor else ''
    ok = efternavn in tekst.split() and fornavn in tekst.split()
    nr = p.get('nr') or c.get('_orig_nr')
    flere = bool(re.search(r'(andet|2\.|anden|tredje) .*(gteskab)|(gteskab).*(andet|2\.)', kilde, re.I))
    print(('OK   ' if ok and not flere else 'TJEK '), r['pid'], r['barn'][:22], f'nr={nr}', '| 858:', r['mor_858'], '| 1939:', kilde[:300])
