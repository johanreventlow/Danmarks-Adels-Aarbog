import hashlib, html, json, sys

d = sys.argv[1]
raw = open(f'{d}/rows.json', 'rb').read()
rows = json.loads(raw)
sha = hashlib.sha256(raw).hexdigest()

# Grænserne fra web-læseren (datoGraenserFor), målt 2/12 — kun til visning af »forstås som«.
graenser = {}
for linje in open(f'{d}/graenser.txt', encoding='utf-8'):
    pid, mn, mx = linje.split()
    graenser[int(pid)] = (mn, mx)
for r in rows:
    g = graenser.get(r['pid'])
    if not r['bud']:
        r['forstaaet'] = ''
    elif g[0] == g[1]:
        r['forstaaet'] = f'dagen {g[0]}'
    elif g[0][5:] == '01-01' and g[1][5:] == '12-31' and g[0][:4] == g[1][:4]:
        r['forstaaet'] = f'år {g[0][:4]}' + (' (måneden kan læseren ikke gemme uden dag)' if any(m in r['bud'] for m in ('maj', 'febr')) and not r['bud'][0].isdigit() else '')
    else:
        r['forstaaet'] = f'{g[0]} – {g[1]}'

data = json.dumps({'sha': sha, 'rows': rows}, ensure_ascii=False).replace('</', '<\\/')
tpl = open(f'{d}/ark.tpl.html', encoding='utf-8').read()
out = tpl.replace('/*DATA*/null', data)
open(f'{d}/haandrettelse-409.html', 'w', encoding='utf-8').write(out)
print(len(rows), 'poster', sha[:12])
