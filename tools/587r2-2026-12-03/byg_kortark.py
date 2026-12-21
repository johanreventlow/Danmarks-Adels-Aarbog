"""Bygger kortarket for #587 runde 2 (Claus 935) som lokal, selvstændig HTML. Kør: python3 -I byg_kortark.py"""
import hashlib, html, json, pathlib

D = pathlib.Path(__file__).resolve().parent
manifest_bytes = (D / "kortmanifest.jsonl").read_bytes()
msha = hashlib.sha256(manifest_bytes).hexdigest()
m = json.loads(manifest_bytes.decode("utf-8"))
foldet = (D / "foldet.txt").read_text("utf-8").strip()
bog = (D / "bog-s498-499.txt").read_text("utf-8")
assert msha == "9f2b275ea7e27a0279787866637c7bc33138f957c6390056e305860c2416a4af", msha
assert m["person_id"] == 935 and m["alias_person_id"] == 13 and m["kort"] == "K1"

e = html.escape
pl = m["placement"]
HALE = "Reventlow og Otto Reventlow. — Sønner: IV C."

side = f"""<!doctype html>
<html lang="da"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>#587 runde 2 · kort K1 · Claus (935)</title>
<style>
body{{font:15px/1.5 -apple-system,system-ui,sans-serif;max-width:1100px;margin:24px auto;padding:0 16px;color:#222;background:#fafaf7}}
h1{{font-size:20px;margin:0 0 4px}} h2{{font-size:16px;margin:22px 0 8px}}
.lille{{color:#666;font-size:13px}} .kasse{{background:#fff;border:1px solid #ddd;border-radius:6px;padding:12px 14px}}
.to{{display:grid;grid-template-columns:1fr 1fr;gap:14px}}
pre{{white-space:pre-wrap;font:13px/1.45 ui-monospace,Menlo,monospace;margin:0}}
mark{{background:#ffe48a}} .mangler{{background:#ffd6d6;padding:1px 3px}}
table{{border-collapse:collapse;width:100%}} td,th{{border-bottom:1px solid #eee;padding:4px 6px;text-align:left;vertical-align:top}}
.spm{{border:2px solid #446;border-radius:6px;padding:12px 14px;margin:12px 0;background:#fff}}
.spm label{{display:inline-block;margin-right:18px;font-weight:600}} .ok{{color:#185;font-weight:600}} .nej{{color:#a22;font-weight:600}}
button{{font-size:15px;padding:6px 14px;margin-right:8px}} button:disabled{{opacity:.45}}
textarea{{width:100%;height:90px;font:13px ui-monospace,Menlo,monospace}}
</style></head><body>
<h1>Kort K1 · Claus [Reventlow] (935) · DAA 1939 s. 499</h1>
<div class="lille">#587 runde 2 · record_persona · manifest sha256 <code>{msha}</code> · intet er forvalgt</div>

<h2>Hvad der sker, hvis du svarer J til begge</h2>
<div class="kasse">Claus' egen post på s. 499 bindes til person 935 (som er samme person som 2018-20's Nicolaus, 13), får en
placering i stamtavlen og bliver en <b>kladde</b>, som kun du ser. Teksten bliver først synlig for læserne, når du
retter og publicerer kladden i Redaktion. Placeringen (side og slægtled) bliver synlig for læserne med det samme.
Et N stopper ceremonien, før noget skrives.</div>

<h2>Bogens tekst (raw OCR, s. 498-499) og kladdens tekst</h2>
<div class="to">
<div class="kasse"><div class="lille">Bogen (råtekst, linjeskift som trykt; Claus' post er markeret)</div>
<pre>{e(bog).replace("Hr. C l a u s", "<mark>Hr. C l a u s", 1).replace(e(HALE), '<span class="mangler">' + e(HALE) + "</span></mark>", 1)}</pre></div>
<div class="kasse"><div class="lille">Kladden, som ceremonien skriver (kildens post, foldet; OCR-fejl ikke rettet)</div>
<pre>{e(foldet)}<span class="mangler"> … [mangler: {e(HALE)}]</span></pre>
<p class="lille"><b>Tab:</b> kildens post slutter ved »Hr. Henrik«. Bogens sidste linje, »{e(HALE)}«, ligger ikke i nogen
post (hullet før overskriften »IV A.«). Tilføj den i Redaktion, når du retter OCR-fejlene mod bogen: »Johan Ill« →
»Johan III«, »r. 1ven« → »Hr. Iven«, »Hr. lven« → »Hr. Iven«, »1335-36 beseglede« → »1335—36, beseglede« og
»'Nicolaus … armigeri« → »»Nicolaus … armigeri««.</p></div>
</div>

<h2>Spørgsmål 1 · Identitet (obligatorisk)</h2>
<div class="spm">Er posten »Hr. Claus, var 1320 Foged …« på s. 499 person <b>935 Claus [Reventlow] (Nicolaus)</b>?
<table>
<tr><th></th><th>1939: person 935</th><th>2018-20: person 13 (samme_som)</th></tr>
<tr><td>Navn</td><td>Claus [Reventlow] (Nicolaus), »Hr.«</td><td>Nicolaus, ridder</td></tr>
<tr><td>Død</td><td>var død 1353 (23. April)</td><td>† 1342/1353</td></tr>
<tr><td>Familie</td><td>ingen familie i 1939-data</td><td>Sønner: Nicolaus (46), Johann (47), Augustin (49), Hinrich (50)</td></tr>
<tr><td>Bogen</td><td colspan="2">»… var død 1353 (23 April), da <i>Nicolaus, Johannes, Augustinus et Henricus fratres dicti de
Reventlow</i> … solgte …« — samme fire sønner som i 2018-20</td></tr>
<tr><td>Nu</td><td colspan="2">935 har ingen 1939-tekst; et ubundet fragment (604, »Medgift, staaende i Techelsdorf …«, Henriks
hale) står ved ham uden publicering og vises ikke for læserne. Det røres ikke.</td></tr>
</table>
<p><label><input type="radio" name="identitet" value="J"> J · ja, det er 935</label>
<label><input type="radio" name="identitet" value="N"> N · nej / i tvivl (stopper)</label></p></div>

<h2>Spørgsmål 2 · Placering (obligatorisk)</h2>
<div class="spm">Skal posten stå i stamtavlen som foreslået?
<table>
<tr><th>Felt</th><th>Forslag for Claus</th><th>Samme som</th></tr>
<tr><td>Linje</td><td>»Den holstenske Linje.« (s. 496)</td><td rowspan="3">Henrik 934 (§32), Volrad 932, 931 og 1761 — alle
under »III.«. Claus står i bogen lige efter Henrik under »Til samme Generation, ikke Brødre, hørte:«, som ikke er en
overskrift.</td></tr>
<tr><td>Slægtled</td><td>»III.« (s. 497), generation {e(str(pl['generation_local']))}, label »{e(pl['generation_label_raw'])}«</td></tr>
<tr><td>Kuld / nummer</td><td>intet kuld, intet trykt nummer</td></tr>
</table>
<p><label><input type="radio" name="placement" value="J"> J · ja, som foreslået</label>
<label><input type="radio" name="placement" value="N"> N · nej / i tvivl (stopper)</label></p></div>

<h2>Gem svar</h2>
<div class="kasse"><div id="status" class="lille">Besvar begge spørgsmål.</div>
<p><button id="gem" disabled>Gem svarfil (587r2-kort-svar.txt)</button><button id="kopi" disabled>Kopiér</button></p>
<textarea id="svar" readonly></textarea>
<p class="lille">Filen skal ligge som <code>~/Downloads/587r2-kort-svar.txt</code> (præcis det navn); wrapperens
<code>--proeve</code> henter den derfra. Hedder den »… (1).txt«, så slet den gamle og gem igen.</p></div>

<script>
const MSHA = "{msha}";
const KEY = "587r2-kort-K1";
const r = () => ({{i: (document.querySelector('input[name=identitet]:checked')||{{}}).value,
                  p: (document.querySelector('input[name=placement]:checked')||{{}}).value}});
function tekst(a) {{
  return "# manifest_sha256=" + MSHA + " kortark=kortark-claus-935.html\\n" +
         "K1-identitet " + a.i + "\\n" + "K1-placement " + a.p + "\\n";
}}
function opdater() {{
  const a = r(); localStorage.setItem(KEY, JSON.stringify(a));
  const klar = a.i && a.p;
  document.getElementById('gem').disabled = !klar; document.getElementById('kopi').disabled = !klar;
  document.getElementById('svar').value = klar ? tekst(a) : "";
  const s = document.getElementById('status');
  if (!klar) {{ s.textContent = "Besvar begge spørgsmål."; s.className = "lille"; }}
  else if (a.i === "J" && a.p === "J") {{ s.textContent = "Klar: begge J."; s.className = "ok"; }}
  else {{ s.textContent = "Et N stopper ceremonien, før noget skrives (det er et gyldigt valg)."; s.className = "nej"; }}
}}
try {{ const g = JSON.parse(localStorage.getItem(KEY) || "{{}}");
  for (const [n, v] of [["identitet", g.i], ["placement", g.p]]) if (v) {{
    const el = document.querySelector('input[name=' + n + '][value=' + v + ']'); if (el) el.checked = true; }}
}} catch (e) {{}}
document.querySelectorAll('input[type=radio]').forEach(el => el.addEventListener('change', opdater));
document.getElementById('gem').onclick = () => {{
  const b = new Blob([tekst(r())], {{type: "text/plain;charset=utf-8"}});
  const a = document.createElement('a'); a.href = URL.createObjectURL(b); a.download = "587r2-kort-svar.txt";
  document.body.appendChild(a); a.click(); a.remove();
}};
document.getElementById('kopi').onclick = () => navigator.clipboard.writeText(tekst(r()));
opdater();
</script>
</body></html>
"""
ud = D / "kortark-claus-935.html"
ud.write_text(side, "utf-8")
print("KORTARK", ud, hashlib.sha256(ud.read_bytes()).hexdigest())
