"""Find 1939-poster, hvis fakta er udtrukket af en anden posts tekst.

clean_1939_v3.json's `narrative` er den tekst, fakta blev udtrukket af (efterudtræk). posts_1939_v2.json's `raw_text`
er postens egen tekst fra segmenteringen. Lav overlap = fakta fra en anden tekst. Desuden: tekst, der passer bedre
til en ANDEN post, angives.
"""
import json, re, unicodedata, sys

W = '/Users/johanreventlow/TypeScript/danmarksadelsaarbog/work_1939_stamtavle/'

def load(fn):
    d = json.load(open(W + fn, encoding='utf-8'))
    return d if isinstance(d, list) else (d.get('posts') or d.get('records') or list(d.values())[0])

def norm(s):
    s = unicodedata.normalize('NFC', s or '').lower().replace('†', '+').replace('ſ', 's')
    return re.sub(r'[^a-z0-9æøåäöüé]', '', s)

def grams(s, k=5):
    return {s[i:i + k] for i in range(max(0, len(s) - k + 1))}

v2 = {p['lokal_id']: p for p in load('posts_1939_v2.json')}
v2g = {k: grams(norm(p.get('raw_text'))) for k, p in v2.items()}
ud = []
for x in load('clean_1939_v3.json'):
    lid = x.get('_v2_lokal_id')
    nar = x.get('narrative') or ''
    facts = [f for f in x.get('facts') or [] if f.get('date_raw')]
    if not lid or lid not in v2:
        continue
    g = grams(norm(nar))
    if not g:
        continue
    egen = len(g & v2g[lid]) / len(g)
    if egen >= 0.6:
        continue
    bedst, bk = 0, None
    for k, gg in v2g.items():
        if k == lid:
            continue
        o = len(g & gg) / len(g)
        if o > bedst:
            bedst, bk = o, k
    ud.append((round(egen, 2), round(bedst, 2), x.get('_id'), x.get('navn'), lid, bk,
               v2[bk]['raw_text'][:60] if bk else '', [f['faktatype'] + ' ' + f['date_raw'] for f in facts],
               [g.get('navn') for g in x.get('godser') or []],
               [a.get('aegtefaelle') or a.get('navn') or str(a)[:50] for a in x.get('aegteskaber') or []],
               [f['faktatype'] + ' ' + str(f.get('vaerdi') or f.get('vaerdi_tekst') or '') for f in x.get('facts') or [] if not f.get('date_raw')],
               nar[:80].replace('\n', ' ')))

ud.sort()
print('mistænkelige', len(ud))
for u in ud:
    print(u)
