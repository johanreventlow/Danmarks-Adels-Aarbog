// Engangs-spike, runde 5: ét stort »Slægtens kort« i fuldt 1700-tal med lagvælger (godser + begivenhedstyper),
// periodevælger (vindue) og samling pr. sted (tegn + tal). ALLE data er opdigtede eksempler.
import { namedFlavor, layers } from '@protomaps/basemaps';
import fs from 'node:fs';

const [, , outFile] = process.argv;
const GLYPHS = 'https://tiles.versatiles.org/assets/glyphs/{fontstack}/{range}.pbf';
const SERIF = ['libre_baskerville_regular'];
const SERIF_I = ['libre_baskerville_regular_italic'];
const DROP = /^(pois|address_label|roads_oneway|roads_shields|buildings|landuse_(hospital|school|industrial|zoo|aerodrome|runway|pier|pedestrian)|roads_(runway|taxiway|pier|tunnels_.*|minor_service.*|other|labels_minor|labels_major|bridges_(other|minor|link).*)|places_subplace)$/;
const ln = (id, layer, paint, filter) => ({ id, type: 'line', source: 'protomaps', 'source-layer': layer, ...(filter ? { filter } : {}), paint });

function byg(flavorOver) {
  const flavor = { ...namedFlavor('light'), ...flavorOver };
  let L = layers('protomaps', flavor, { lang: 'da' }).filter((l) => !DROP.test(l.id));
  L = L.map((l) => {
    if (l.type !== 'symbol') return l;
    const layout = { ...l.layout };
    delete layout['icon-image'];
    layout['text-font'] = SERIF_I;
    if (l.id === 'places_region' || l.id === 'places_country') { layout['text-font'] = SERIF; layout['text-transform'] = 'uppercase'; layout['text-letter-spacing'] = 0.25; }
    return { ...l, layout, paint: { ...l.paint, ...(/^water_/.test(l.id) ? { 'text-color': '#3d382f' } : {}) } };
  });
  L = L.map((l) => (l.id === 'water' ? { ...l, filter: ['all', l.filter, ['!=', 'kind', 'ocean']] } : l));
  // Administrative zoner (militære skydeområder, fredninger, nationalparker — ofte ude i havet) tegnes ikke:
  // de hører ikke hjemme på et kort i 1700-tals-stil og gav blågrå pletter i Kattegat og Isefjorden.
  L = L.map((l) => (l.id === 'landuse_park' ? { ...l, filter: ['in', 'kind', 'park', 'cemetery', 'forest', 'golf_course', 'wood', 'scrub', 'grassland', 'grass', 'sand'] } : l));
  // Moderne kommune-/regionsgrænser (lange lige streger hen over vandet) tegnes ikke; kun landegrænsen.
  L = L.filter((l) => l.id !== 'boundaries');
  // Byerne som en svagt mørkere, blækindrammet flade fra zoom 10 — gamle kort viste købstæder som en fyldt blok,
  // i stedet for at byen står tom, når bygningerne er fjernet.
  const pi = L.findIndex((l) => l.id === 'landuse_park');
  L.splice(pi, 0, { id: 'byflade', type: 'fill', minzoom: 10, source: 'protomaps', 'source-layer': 'landuse',
    filter: ['in', ['get', 'kind'], ['literal', ['residential', 'commercial', 'retail']]],
    paint: { 'fill-color': '#e9dec7', 'fill-outline-color': 'rgba(61,56,47,0.45)', 'fill-opacity': ['interpolate', ['linear'], ['zoom'], 10, 0.4, 12, 1] } });
  const ei = L.findIndex((l) => l.id === 'earth');
  L.splice(ei, 0, ...[{ b: 0.5, o: 3, a: 0.6 }, { b: 0.4, o: 6, a: 0.4 }, { b: 0.35, o: 10, a: 0.22 }]
    .flatMap((v, i) => [1, -1].map((s) => ln(`vl_${i}_${s}`, 'earth', { 'line-color': '#3d382f', 'line-width': v.b, 'line-opacity': v.a, 'line-offset': s * v.o }))));
  const wi = L.findIndex((l) => l.id === 'water') + 1;
  L.splice(wi, 0,
    { id: 'skov_traer', type: 'fill', minzoom: 7, source: 'protomaps', 'source-layer': 'landuse', filter: ['in', ['get', 'kind'], ['literal', ['forest', 'wood']]], paint: { 'fill-pattern': 'traer', 'fill-opacity': 0.9 } },
    ln('kyst_land', 'earth', { 'line-color': '#221f1a', 'line-width': 1.1 }),
    ln('kyst_soe', 'water', { 'line-color': '#221f1a', 'line-width': 0.8 }, ['in', ['get', 'kind_detail'], ['literal', ['lake', 'reservoir', 'pond']]]));
  return { version: 8, glyphs: GLYPHS, sources: { protomaps: { type: 'vector', tiles: ['__TILES__'], maxzoom: 14, attribution: '© OpenStreetMap · Protomaps' } }, layers: L };
}

const STYLE = byg({
  background: '#ebe4d2', earth: '#f8f3e6', water: '#ebe4d2',
  wood_a: '#efe8d6', wood_b: '#ebe3cf', park_a: '#f4eee0', park_b: '#efe8d6', scrub_a: '#f4eee0', scrub_b: '#efe8d6',
  sand: '#f3ecdb', beach: '#f3ecdb', glacier: '#f8f3e6',
  landcover: { grassland: '#f6f0e2', barren: '#f6f0e2', urban_area: '#eee6d4', farmland: '#f6f0e2', glacier: '#f8f3e6', scrub: '#f2ecdd', forest: '#ede6d3' },
  major: '#b9ad97', major_casing_early: '#b9ad97', major_casing_late: '#b9ad97', highway: '#8f826b', highway_casing_early: '#8f826b', highway_casing_late: '#8f826b',
  minor_a: '#f8f3e6', minor_b: '#f8f3e6', minor_casing: '#f8f3e6', link: '#b9ad97', link_casing: '#b9ad97',
  bridges_major: '#b9ad97', bridges_highway: '#8f826b', railway: '#a89c86',
  boundaries: '#3d382f', city_label: '#221f1a', city_label_halo: '#f8f3e6', state_label: '#3d382f', state_label_halo: '#f8f3e6',
  country_label: '#3d382f', ocean_label: '#3d382f', subplace_label: '#3d382f', subplace_label_halo: '#f8f3e6',
});

// ---- Opdigtede eksempeldata: steder (rigtige bykoordinater), begivenheder og godser med tidsdrift ----
let seed = 7;
const rnd = () => ((seed = (seed * 16807) % 2147483647) / 2147483647);
const STEDER = [
  ['København', 12.57, 55.68, 1550, 1950, 60], ['Slesvig', 9.57, 54.51, 1550, 1720, 18], ['Kiel', 10.13, 54.32, 1550, 1700, 12],
  ['Flensborg', 9.43, 54.79, 1580, 1740, 9], ['Haderslev', 9.49, 55.25, 1600, 1760, 6], ['Ribe', 8.76, 55.33, 1560, 1700, 5],
  ['Kolding', 9.47, 55.49, 1620, 1780, 6], ['Odense', 10.39, 55.40, 1650, 1900, 22], ['Faaborg', 10.24, 55.10, 1680, 1880, 9],
  ['Svendborg', 10.61, 55.06, 1680, 1900, 11], ['Rudkøbing', 10.71, 54.94, 1700, 1880, 7], ['Nakskov', 11.13, 54.83, 1700, 1900, 10],
  ['Maribo', 11.50, 54.78, 1700, 1920, 12], ['Nykøbing F.', 11.87, 54.77, 1720, 1920, 8], ['Næstved', 11.76, 55.23, 1740, 1940, 7],
  ['Sorø', 11.56, 55.43, 1700, 1900, 9], ['Roskilde', 12.08, 55.64, 1650, 1950, 10], ['Helsingør', 12.59, 56.03, 1700, 1950, 6],
  ['Holbæk', 11.72, 55.72, 1760, 1950, 5], ['Vejle', 9.53, 55.71, 1780, 1950, 5], ['Horsens', 9.85, 55.86, 1780, 1950, 6],
  ['Aarhus', 10.21, 56.16, 1800, 1950, 9], ['Randers', 10.04, 56.46, 1800, 1950, 5], ['Viborg', 9.40, 56.45, 1760, 1950, 5],
  ['Aalborg', 9.92, 57.05, 1820, 1950, 6],
];
const KINDS = [['foedsel', 0.34], ['vielse', 0.16], ['doed', 0.3], ['begravelse', 0.2]];
const pickKind = () => { let r = rnd(); for (const [k, w] of KINDS) { if ((r -= w) <= 0) return k; } return 'doed'; };
const BEGIVENHEDER = STEDER.flatMap(([navn, lon, lat, fra, til, n]) =>
  Array.from({ length: n }, () => ({ sted: navn, lon, lat, kind: pickKind(), aar: Math.round(fra + rnd() * (til - fra)) })));
const GODSER = [
  ['Eksempelgård I', 9.78, 54.42, 1550, 1680], ['Eksempelgård II', 10.48, 54.38, 1560, 1700], ['Eksempelgård III', 9.71, 55.38, 1640, 1760],
  ['Eksempelgård IV', 10.55, 55.15, 1680, 1880], ['Eksempelgård V', 10.27, 55.18, 1700, 1920], ['Eksempelgård VI', 11.35, 54.80, 1720, 1950],
  ['Eksempelgård VII', 11.05, 54.88, 1700, 1850], ['Eksempelgård VIII', 11.62, 55.38, 1750, 1950], ['Eksempelgård IX', 10.79, 55.28, 1690, 1830],
  ['Eksempelgård X', 9.95, 56.33, 1800, 1950], ['Eksempelgård XI', 10.655, 55.035, 1700, 1900], ['Eksempelgård XII', 10.52, 55.09, 1650, 1850],
].map(([navn, lon, lat, fra, til]) => ({ navn, lon, lat, fra, til }));

const KOMPAS = `<svg viewBox="-50 -50 100 100" width="70" height="70"><g fill="none" stroke="#3d382f" stroke-width="0.8"><circle r="30"/><circle r="27"/></g><g fill="#221f1a"><path d="M0,-44 L5,0 L0,6 L-5,0Z"/><path d="M0,44 L5,0 L0,-6 L-5,0Z" fill="#f8f3e6" stroke="#221f1a" stroke-width="0.8"/><path d="M-36,0 L0,4 L4,0 L0,-4Z" fill="#f8f3e6" stroke="#221f1a" stroke-width="0.8"/><path d="M36,0 L0,4 L-4,0 L0,-4Z"/></g><text y="-46" text-anchor="middle" font-family="Cormorant Garamond,serif" font-size="13" font-weight="600" fill="#221f1a">N</text></svg>`;

const html = `<!DOCTYPE html><html lang="da"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>DAA-kort: runde 5</title>
<link href="https://unpkg.com/maplibre-gl@5.24.0/dist/maplibre-gl.css" integrity="sha384-uTttxo/aOKbdE5RlD/SPzSDoDmNvGlUYPjONi2MN/b7c9HPSvW07OIuyP7uL6jxK" crossorigin="anonymous" rel="stylesheet">
<script src="https://unpkg.com/maplibre-gl@5.24.0/dist/maplibre-gl.js" integrity="sha384-5+cfbwT0iiub6VsQAdn6yz16nr6sDiQoHx6tm4O8OVYXHYOxcffFmCJBL0dgdvGp" crossorigin="anonymous"></script>
<link href="https://fonts.googleapis.com/css2?family=Cormorant+Garamond:ital,wght@0,500;0,600;1,500&family=Hanken+Grotesk:wght@400;600&display=swap" rel="stylesheet">
<style>
body{margin:0;background:#f4efe6;color:#221f1a;font-family:'Hanken Grotesk',sans-serif}
header{padding:22px 32px 6px} h1{font-family:'Cormorant Garamond',serif;font-weight:600;font-size:32px;margin:0}
.sub{color:#655d4f;font-size:14px;max-width:1000px;line-height:1.5;margin-top:4px}
.wrap{display:grid;grid-template-columns:270px 1fr;gap:18px;padding:12px 32px 30px}
.panel{background:#fbf8f1;border:1px solid rgba(34,31,26,.12);border-radius:14px;padding:16px 18px;align-self:start}
.panel h3{font-family:'Cormorant Garamond',serif;font-size:20px;margin:0 0 8px;color:#881a33}
.panel h4{font-size:11px;letter-spacing:.12em;text-transform:uppercase;color:#655d4f;margin:16px 0 6px;font-weight:600}
.lag{display:flex;align-items:center;gap:8px;font-size:14px;padding:4px 0;cursor:pointer}
.lag input{accent-color:#881a33;margin:0}
.lag canvas{width:22px;height:22px}
.lag .n{margin-left:auto;color:#655d4f;font-size:12px}
.periode{font-family:'Cormorant Garamond',serif;font-size:22px;font-weight:600;margin:4px 0 6px}
input[type=range]{width:100%;accent-color:#881a33}
.r-lbl{font-size:12px;color:#655d4f;display:flex;justify-content:space-between}
.knapper{display:flex;gap:6px;flex-wrap:wrap;margin-top:8px}
.knapper button{font:12px 'Hanken Grotesk';border:1px solid rgba(34,31,26,.18);background:#ece4d6;border-radius:999px;padding:4px 10px;cursor:pointer;color:#3d382f}
.kortflade{position:relative;height:720px;border-radius:14px;overflow:hidden;border:1px solid rgba(34,31,26,.12)}
.kartouche{position:absolute;left:14px;top:14px;z-index:3;background:#f8f3e6;border:1.5px solid #221f1a;padding:3px;pointer-events:none}
.k-indre{border:0.6px solid #3d382f;padding:7px 18px 8px;text-align:center;font-family:'Cormorant Garamond',serif}
.k-titel{font-size:23px;font-weight:600;font-style:italic;line-height:1.1;margin:2px 0}
.k-lille{font-size:10.5px;letter-spacing:.14em;text-transform:uppercase;color:#3d382f}
.kompas{position:absolute;left:16px;bottom:34px;z-index:3;pointer-events:none;opacity:.9}
.maplibregl-ctrl-scale{background:transparent;border:1.2px solid #221f1a;border-top:none;color:#221f1a;font-family:'Cormorant Garamond',serif;font-size:12px;font-style:italic}
.maplibregl-popup-content{background:#fbf8f1;border:1px solid #221f1a;border-radius:2px;font-family:'Hanken Grotesk';padding:10px 14px;box-shadow:0 3px 10px rgba(34,31,26,.2)}
.pop h5{font-family:'Cormorant Garamond',serif;font-size:19px;margin:0 0 4px}
.pop div{font-size:13px;display:flex;gap:8px;justify-content:space-between;min-width:170px}
.pop .lille{font-size:11.5px;color:#655d4f;margin-top:6px;display:block}
.note{font-size:12px;color:#655d4f;margin-top:14px;line-height:1.45}
</style></head><body>
<header><h1>Runde 6: tæt på (personside-zoom)</h1>
<div class="sub"><b>Detaljerede kortdata findes kun omkring Svendborg</b> (zoom 10-14) — zoomer du helt ind andre steder, bliver kortet tomt. Prøv at zoome mellem by-, landsby- og gadeniveau. Slå lag til og fra, træk i periodevælgeren, zoom ind og klik på et tegn. <b>Alle data er opdigtede</b> (rigtige byer, opdigtede begivenheder og »Eksempelgårde«) — de er lavet, så slægten »flytter« fra Holsten mod øerne og Jylland over tid.</div></header>
<div class="wrap">
<div class="panel">
  <h3>Vis på kortet</h3>
  <h4>Godser</h4>
  <label class="lag"><input type="checkbox" data-lag="gods" checked><canvas data-ikon="gods"></canvas>Godser<span class="n" id="n-gods"></span></label>
  <h4>Livsbegivenheder</h4>
  <label class="lag"><input type="checkbox" data-lag="foedsel" checked><canvas data-ikon="foedsel"></canvas>Fødsel og dåb<span class="n" id="n-foedsel"></span></label>
  <label class="lag"><input type="checkbox" data-lag="vielse" checked><canvas data-ikon="vielse"></canvas>Vielse<span class="n" id="n-vielse"></span></label>
  <label class="lag"><input type="checkbox" data-lag="doed" checked><canvas data-ikon="doed"></canvas>Død<span class="n" id="n-doed"></span></label>
  <label class="lag"><input type="checkbox" data-lag="begravelse" checked><canvas data-ikon="begravelse"></canvas>Begravelse og bisættelse<span class="n" id="n-begravelse"></span></label>
  <h4>Periode</h4>
  <div class="periode" id="periode"></div>
  <input type="range" id="fra" min="1550" max="1950" step="10" value="1550">
  <input type="range" id="til" min="1550" max="1950" step="10" value="1950">
  <div class="r-lbl"><span>1550</span><span>1950</span></div>
  <div class="knapper"><button data-p="1550,1950">Alt</button><button data-p="1550,1650">1550–1650</button><button data-p="1650,1750">1650–1750</button><button data-p="1750,1850">1750–1850</button><button data-p="1850,1950">1850–1950</button></div>
  <div class="note">Et sted med flere begivenheder vises som ét tegn med tal. Er der flere slags på samme sted, vises en lille ring. Zoomer man ud, samles nabosteder i en tal-cirkel.</div>
</div>
<div class="kortflade" id="kort"><div class="kartouche"><div class="k-indre"><div class="k-lille">Danmarks Adels Aarbog</div><div class="k-titel">Slægtens Kort</div><div class="k-lille">over Steder og Herregaarde</div></div></div><div class="kompas">${KOMPAS}</div></div>
</div>
<script>
const STYLE = ${JSON.stringify(STYLE)};
const BEG = ${JSON.stringify(BEGIVENHEDER)};
const GODS = ${JSON.stringify(GODSER)};
const NAVN = { foedsel: 'Fødsel og dåb', vielse: 'Vielse', doed: 'Død', begravelse: 'Begravelse og bisættelse' };
const TEGN = { foedsel: '✱', vielse: '⚭', doed: '†', begravelse: '†̲' };
const R = 2, BX = '#881a33', GULD = '#b9a06a', PAPIR = '#f8f3e6', BLAEK = '#221f1a';

function tegn(navn) {
  const s = navn === 'traer' ? 16 : 26; const c = document.createElement('canvas'); c.width = c.height = s * R;
  const g = c.getContext('2d'); g.scale(R, R); g.strokeStyle = BLAEK; g.lineJoin = 'round'; g.lineCap = 'round';
  const halo = () => { g.beginPath(); g.arc(13, 13, 9, 0, Math.PI * 2); g.fillStyle = 'rgba(248,243,230,0.88)'; g.fill(); };
  if (navn === 'gods') {
    g.beginPath(); g.moveTo(13, 14); g.lineTo(13, 2); g.lineWidth = 1.1; g.stroke();
    g.fillStyle = GULD; g.beginPath(); g.moveTo(13, 2); g.lineTo(20.5, 3.8); g.lineTo(13, 5.6); g.closePath(); g.fill(); g.lineWidth = 0.6; g.stroke();
    g.beginPath(); g.arc(13, 18, 5.2, 0, Math.PI * 2); g.fillStyle = BX; g.fill(); g.lineWidth = 1.8; g.strokeStyle = PAPIR; g.stroke();
    g.beginPath(); g.arc(13, 18, 6.3, 0, Math.PI * 2); g.lineWidth = 0.6; g.strokeStyle = BLAEK; g.stroke();
  } else if (navn === 'foedsel') {
    halo(); g.lineWidth = 1.5;
    for (let i = 0; i < 6; i++) { const a = (i * Math.PI) / 3 - Math.PI / 2; g.beginPath(); g.moveTo(13, 13); g.lineTo(13 + 6 * Math.cos(a), 13 + 6 * Math.sin(a)); g.stroke(); }
  } else if (navn === 'vielse') {
    halo(); g.lineWidth = 1.3; g.beginPath(); g.arc(10, 13, 4.2, 0, Math.PI * 2); g.stroke(); g.beginPath(); g.arc(16, 13, 4.2, 0, Math.PI * 2); g.stroke();
  } else if (navn === 'doed') {
    halo(); g.lineWidth = 1.6; g.beginPath(); g.moveTo(13, 5); g.lineTo(13, 21); g.moveTo(8.5, 10); g.lineTo(17.5, 10); g.stroke();
  } else if (navn === 'begravelse') {
    halo(); g.lineWidth = 1.5; g.beginPath(); g.moveTo(13, 4); g.lineTo(13, 17); g.moveTo(9, 8.5); g.lineTo(17, 8.5); g.stroke();
    g.lineWidth = 1.2; g.beginPath(); g.moveTo(6, 20.5); g.quadraticCurveTo(13, 15.5, 20, 20.5); g.stroke();
  } else if (navn === 'mix') {
    halo(); g.lineWidth = 1.4; g.beginPath(); g.arc(13, 13, 5.5, 0, Math.PI * 2); g.stroke(); g.beginPath(); g.arc(13, 13, 1.6, 0, Math.PI * 2); g.fillStyle = BLAEK; g.fill();
  } else if (navn === 'traer') {
    const trae = (x, y) => { g.beginPath(); g.moveTo(x, y + 2); g.lineTo(x, y + 5); g.stroke(); g.beginPath(); g.arc(x, y, 2.3, 0, Math.PI * 2); g.fillStyle = 'rgba(61,56,47,0.28)'; g.fill(); g.stroke(); };
    g.lineWidth = 0.7; trae(4, 3); trae(12, 11);
  }
  return g.getImageData(0, 0, s * R, s * R);
}
document.querySelectorAll('canvas[data-ikon]').forEach((cv) => {
  cv.width = cv.height = 44; const im = tegn(cv.dataset.ikon); const t = document.createElement('canvas'); t.width = im.width; t.height = im.height; t.getContext('2d').putImageData(im, 0, 0);
  cv.getContext('2d').drawImage(t, 0, 0, 44, 44);
});

const tilstand = { gods: true, foedsel: true, vielse: true, doed: true, begravelse: true, fra: 1550, til: 1950 };

function data() {
  const iVindue = (aar) => aar >= tilstand.fra && aar <= tilstand.til;
  const pr = {};
  const taelling = { foedsel: 0, vielse: 0, doed: 0, begravelse: 0 };
  for (const b of BEG) {
    if (!iVindue(b.aar)) continue;
    taelling[b.kind]++;
    if (!tilstand[b.kind]) continue;
    const p = (pr[b.sted] ||= { sted: b.sted, lon: b.lon, lat: b.lat, n: {} });
    p.n[b.kind] = (p.n[b.kind] || 0) + 1;
  }
  const steder = Object.values(pr).map((p) => {
    const slags = Object.keys(p.n); const total = slags.reduce((s, k) => s + p.n[k], 0);
    return { type: 'Feature', geometry: { type: 'Point', coordinates: [p.lon, p.lat] },
      properties: { sted: p.sted, ikon: slags.length === 1 ? slags[0] : 'mix', antal: total, fordeling: JSON.stringify(p.n) } };
  });
  const godsIVindue = GODS.filter((g) => g.fra <= tilstand.til && g.til >= tilstand.fra);
  const godser = (tilstand.gods ? godsIVindue : []).map((g) => ({ type: 'Feature', geometry: { type: 'Point', coordinates: [g.lon, g.lat] }, properties: { navn: g.navn, periode: g.fra + '–' + g.til } }));
  for (const k of Object.keys(taelling)) document.getElementById('n-' + k).textContent = taelling[k];
  document.getElementById('n-gods').textContent = godsIVindue.length;
  document.getElementById('periode').textContent = tilstand.fra === 1550 && tilstand.til === 1950 ? 'Hele perioden' : tilstand.fra + '–' + tilstand.til;
  return { steder: { type: 'FeatureCollection', features: steder }, godser: { type: 'FeatureCollection', features: godser } };
}

const style = JSON.parse(JSON.stringify(STYLE)); style.sources.protomaps.tiles = [location.origin + '/files/t-{z}-{x}-{y}.mvt'];
const map = new maplibregl.Map({ container: 'kort', style, center: [10.61, 55.06], zoom: 12.5, hash: true, attributionControl: { compact: true } });
map.addControl(new maplibregl.NavigationControl({ showCompass: false }), 'top-right');
map.addControl(new maplibregl.ScaleControl({ maxWidth: 120 }), 'bottom-right');
for (const n of ['gods', 'foedsel', 'vielse', 'doed', 'begravelse', 'mix', 'traer']) map.addImage(n, tegn(n), { pixelRatio: R });

map.on('load', () => {
  const d = data();
  map.addSource('steder', { type: 'geojson', data: d.steder, cluster: true, clusterRadius: 38, clusterMaxZoom: 7, clusterProperties: { sum: ['+', ['get', 'antal']] } });
  map.addSource('godser', { type: 'geojson', data: d.godser });
  map.addLayer({ id: 'klynge', type: 'circle', source: 'steder', filter: ['has', 'point_count'],
    paint: { 'circle-color': PAPIR, 'circle-stroke-color': BLAEK, 'circle-stroke-width': 1.3, 'circle-radius': ['step', ['get', 'sum'], 12, 15, 15, 40, 19] } });
  map.addLayer({ id: 'klynge-ring', type: 'circle', source: 'steder', filter: ['has', 'point_count'],
    paint: { 'circle-color': 'transparent', 'circle-stroke-color': BLAEK, 'circle-stroke-width': 0.5, 'circle-radius': ['step', ['get', 'sum'], 15, 15, 18, 40, 22] } });
  map.addLayer({ id: 'klynge-tal', type: 'symbol', source: 'steder', filter: ['has', 'point_count'],
    layout: { 'text-field': ['to-string', ['get', 'sum']], 'text-font': ${JSON.stringify(SERIF)}, 'text-size': 12, 'text-allow-overlap': true }, paint: { 'text-color': BLAEK } });
  map.addLayer({ id: 'sted', type: 'symbol', source: 'steder', filter: ['!', ['has', 'point_count']],
    layout: { 'icon-image': ['get', 'ikon'], 'icon-allow-overlap': true, 'icon-ignore-placement': true,
      'text-field': ['case', ['>', ['get', 'antal'], 1], ['to-string', ['get', 'antal']], ''], 'text-font': ${JSON.stringify(SERIF_I)}, 'text-size': 12,
      'text-anchor': 'left', 'text-offset': [0.95, 0], 'text-allow-overlap': true, 'text-ignore-placement': true },
    paint: { 'text-color': BLAEK, 'text-halo-color': PAPIR, 'text-halo-width': 1.5 } });
  map.addLayer({ id: 'gods', type: 'symbol', source: 'godser',
    layout: { 'icon-image': 'gods', 'icon-anchor': 'bottom', 'icon-size': ['interpolate', ['linear'], ['zoom'], 5, 0.85, 9, 1.15], 'icon-allow-overlap': true, 'icon-ignore-placement': true,
      'text-field': ['step', ['zoom'], '', 7.5, ['get', 'navn']], 'text-font': ${JSON.stringify(SERIF_I)}, 'text-size': 11.5, 'text-anchor': 'top', 'text-offset': [0, 0.2] },
    paint: { 'text-color': BX, 'text-halo-color': PAPIR, 'text-halo-width': 1.5 } });

  const opdater = () => { const d = data(); map.getSource('steder').setData(d.steder); map.getSource('godser').setData(d.godser); };
  document.querySelectorAll('input[data-lag]').forEach((i) => i.addEventListener('change', () => { tilstand[i.dataset.lag] = i.checked; opdater(); }));
  const fra = document.getElementById('fra'), til = document.getElementById('til');
  const saet = (a, b) => { tilstand.fra = Math.min(a, b); tilstand.til = Math.max(a, b); fra.value = tilstand.fra; til.value = tilstand.til; opdater(); };
  fra.addEventListener('input', () => saet(+fra.value, +til.value)); til.addEventListener('input', () => saet(+fra.value, +til.value));
  document.querySelectorAll('button[data-p]').forEach((b) => b.addEventListener('click', () => { const [a, c] = b.dataset.p.split(',').map(Number); saet(a, c); }));

  map.on('click', 'klynge', (e) => {
    const f = e.features[0];
    map.getSource('steder').getClusterExpansionZoom(f.properties.cluster_id).then((z) => map.easeTo({ center: f.geometry.coordinates, zoom: z + 0.3 }));
  });
  map.on('click', 'sted', (e) => {
    const p = e.features[0].properties; const n = JSON.parse(p.fordeling);
    const rk = Object.keys(n).map((k) => '<div><span>' + TEGN[k] + ' ' + NAVN[k] + '</span><b>' + n[k] + '</b></div>').join('');
    new maplibregl.Popup({ offset: 12 }).setLngLat(e.features[0].geometry.coordinates)
      .setHTML('<div class="pop"><h5>' + p.sted + '</h5>' + rk + '<span class="lille">→ her ville stedets side åbne, med hvem og hvornår</span></div>').addTo(map);
  });
  map.on('click', 'gods', (e) => {
    const p = e.features[0].properties;
    new maplibregl.Popup({ offset: 18 }).setLngLat(e.features[0].geometry.coordinates)
      .setHTML('<div class="pop"><h5>' + p.navn + '</h5><div><span>Ejet af slægten</span><b>' + p.periode + '</b></div><span class="lille">→ her ville godsets side åbne</span></div>').addTo(map);
  });
  for (const l of ['klynge', 'sted', 'gods']) { map.on('mouseenter', l, () => (map.getCanvas().style.cursor = 'pointer')); map.on('mouseleave', l, () => (map.getCanvas().style.cursor = '')); }
});
</script></body></html>`;
fs.writeFileSync(outFile, html);
console.log('skrevet', outFile, (html.length / 1024).toFixed(0) + ' KB', 'begivenheder:', BEGIVENHEDER.length);
