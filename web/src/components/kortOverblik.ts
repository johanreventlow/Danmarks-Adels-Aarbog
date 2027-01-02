// Det fælles korts rolige overblik og våbnene (decisions.md 2027-01-02): på afstand ét tal pr. landsdel, derefter godserne i få store
// klynger og først helt tæt på alle steder. Samme opbygning som mobilens daaKortHtml.
import type { Feature, FeatureCollection } from 'geojson';
import maplibregl, { type ExpressionSpecification } from 'maplibre-gl';
import { GODSER_MAX_ZOOM, KORT_LAG, LANDSDEL_MAX_ZOOM, MAKS_KORTSLAEGTER } from '@daa/core';
import { KORT_SKRIFTER } from '@daa/map-style';
import { seglId } from '@daa/map-style/tegn';
import { T } from '../theme';

/** valgt: den landsdel, læseren er gået ind i. Så tegnes kun dens steder, og de andre landsdele står som ét tal. */
export type KortOverblik = { kunGodser: boolean; valgt: string | null; steder: ReadonlySet<string> | null; landsdele: { id: string; navn: string; udland: boolean; lat: number; lon: number; antal: number }[] };
export type KortVaaben = { slug: string; navn: string; url: string | null };

const OVERLAP = { 'icon-allow-overlap': true, 'text-allow-overlap': true, 'icon-ignore-placement': true } as const;
const OVERBLIK_RADIUS_PX = 45; // som i den godkendte prøve: en landsdel deles i omkring 15 klynger
const ALT_LAG = ['kort-graa', 'kort-klynger', 'kort-steder', ...KORT_LAG.map((l) => `kort-minitegn-${l}`)];
export const OVERBLIK_KLIKLAG = ['kort-mellem-klynger', 'kort-mellem', 'kort-graa-mellem', 'kort-vaaben-klynger'];
const samling = (features: Feature[]): FeatureCollection => ({ type: 'FeatureCollection', features });

export function tilfoejOverblik(map: maplibregl.Map, segl: ExpressionSpecification) {
  map.addSource('kort-mellem', { type: 'geojson', data: samling([]), cluster: true, clusterRadius: OVERBLIK_RADIUS_PX, clusterMaxZoom: Math.floor(GODSER_MAX_ZOOM) });
  const skrift = { 'text-font': [...KORT_SKRIFTER.normal] };
  const mellem = { type: 'symbol', minzoom: LANDSDEL_MAX_ZOOM, maxzoom: GODSER_MAX_ZOOM } as const;
  map.addLayer({ id: 'kort-graa-mellem', source: 'kort-graa', ...mellem, filter: ['literal', false], layout: { 'icon-image': segl, ...OVERLAP } });
  map.addLayer({ id: 'kort-mellem-klynger', source: 'kort-mellem', ...mellem, filter: ['has', 'point_count'],
    layout: { 'icon-image': seglId('samlet', 'fuld'), 'text-field': ['to-string', ['get', 'point_count']], ...skrift, 'text-size': 12, ...OVERLAP }, paint: { 'text-color': '#fff' } });
  map.addLayer({ id: 'kort-mellem', source: 'kort-mellem', ...mellem, filter: ['!', ['has', 'point_count']], layout: { 'icon-image': segl, ...OVERLAP } });
}

export function saetOverblik(map: maplibregl.Map, overblik: KortOverblik | null, steder: Feature[]) {
  const med = (f: Feature) => (!overblik?.kunGodser || f.properties?.l_gods) && (!overblik?.steder || overblik.steder.has(f.properties?.noegle));
  (map.getSource('kort-mellem') as maplibregl.GeoJSONSource).setData(samling(overblik ? steder.filter(med) : []));
  const slags: ExpressionSpecification = overblik?.kunGodser ? ['get', 'l_gods'] : ['has', 'noegle'];
  map.setFilter('kort-graa-mellem', !overblik ? ['literal', false] : overblik.steder ? ['all', slags, ['in', ['get', 'noegle'], ['literal', [...overblik.steder]]]] : slags);
  for (const lag of ALT_LAG) map.setLayerZoomRange(lag, overblik ? GODSER_MAX_ZOOM : 0, 24);
}

// ---- Mærker med navn: landsdelenes tal og de få steder, der er løftet frem. Knapper, så de også kan nås med tastatur. ----
/** Et sted, der står med navn: en landsdels bedst belyste godser, eller dér, hvor de valgte slægter mødes. */
export type LoeftetSted = { noegle: string; navn: string; lat: number; lon: number; omtrentlig: boolean; vaaben: readonly KortVaaben[] };
// Mærker, der ville dække hinanden: det første står helt, og de andre bliver en prik uden navn.
type Felt = { x0: number; x1: number; y: number };
const LINJE = 28;
const rammer = (a: Felt) => (b: Felt) => a.x0 < b.x1 && b.x0 < a.x1 && Math.abs(a.y - b.y) < LINJE;

const knap = (klasse: string, navn: string, tal: string | null, onTryk: () => void) => {
  const el = document.createElement('button');
  el.type = 'button'; el.className = klasse;
  const b = document.createElement('b'), span = document.createElement('span');
  b.textContent = tal;
  span.textContent = navn; // navne kommer fra databasen: aldrig som HTML
  el.append(b, span);
  el.addEventListener('click', (e) => { e.stopPropagation(); onTryk(); });
  return { el, b };
};

/** Tegner mærkerne og svarer med en oprydning. Landsdelene viger for klyngerne, når man zoomer ind uden at have valgt en. */
export function tegnMaerker(map: maplibregl.Map, overblik: KortOverblik | null, loeftede: readonly LoeftetSted[], smal: boolean, onLandsdel: (id: string) => void, onSted: (noegle: string) => void): () => void {
  const flest = Math.max(1, ...(overblik?.landsdele ?? []).map((l) => l.antal));
  const landsdele = (overblik?.landsdele ?? []).filter((l) => l.id !== overblik!.valgt).map((l) => {
    const nabo = l.udland || overblik!.valgt !== null;
    const { el, b } = knap(`ks-egn${nabo ? ' nabo' : ''}`, l.navn, String(l.antal), () => onLandsdel(l.id));
    el.setAttribute('aria-label', `${l.navn}, ${l.antal} steder. Vis landsdelen`);
    const d = nabo ? 34 : (smal ? 28 : 38) + Math.sqrt(l.antal / flest) * (smal ? 14 : 30);
    b.style.minWidth = b.style.height = `${d}px`;
    // Ankeret er cirklens midte. Navnet står under den, men Nordsjællands over, hvor der er vand og ikke Sjællands tal.
    const over = l.id === 'nordsjaelland';
    el.classList.toggle('over', over);
    return { el, maerke: new maplibregl.Marker({ element: el, anchor: over ? 'bottom' : 'top', offset: [0, over ? d / 2 : -d / 2] }).setLngLat([l.lon, l.lat]).addTo(map) };
  });
  const steder = loeftede.map((s) => {
    const { el, b } = knap(`ks-loeftet${s.vaaben.length ? ' moede' : ''}${s.omtrentlig ? ' omtrentlig' : ''}`, s.navn, null, () => onSted(s.noegle));
    el.setAttribute('aria-label', s.navn);
    for (const { navn, url } of s.vaaben) {
      const img = document.createElement(url ? 'img' : 'i');
      if (url) { (img as HTMLImageElement).src = url; (img as HTMLImageElement).alt = ''; } else img.textContent = navn[0] ?? '?';
      b.append(img);
    }
    const ind = s.vaaben.length ? -10 - 9 * s.vaaben.length : -8;
    const maerke = new maplibregl.Marker({ element: el, anchor: 'left', offset: [ind, 0] }).setLngLat([s.lon, s.lat]).addTo(map);
    const navn = el.querySelector('span')!;
    return { el, maerke, s, navn, ind, bred: b.offsetWidth, navnBred: navn.offsetWidth };
  });
  const ret = () => {
    const z = map.getZoom();
    for (const { el } of landsdele) el.hidden = z >= (overblik!.valgt === null ? LANDSDEL_MAX_ZOOM : GODSER_MAX_ZOOM);
    const optaget: Felt[] = []; // et sted uden synligt navn har det stadig i knappens etiket
    const plads = steder.map(({ el, s, maerke, ind, bred }) => {
      const { x, y } = map.project([s.lon, s.lat]);
      const felt = { x0: x + ind, x1: x + ind + bred, y };
      const prik = optaget.some(rammer(felt));
      el.classList.toggle('prik', prik);
      maerke.setOffset([prik ? -8 : ind, 0]);
      optaget.push(prik ? { x0: x - 8, x1: x + 8, y } : felt);
      return { prik, x0: felt.x1 + 4, y };
    });
    steder.forEach(({ navn, navnBred }, i) => {
      const felt = { x0: plads[i].x0, x1: plads[i].x0 + navnBred, y: plads[i].y };
      navn.hidden = plads[i].prik || optaget.some(rammer(felt));
      if (!navn.hidden) optaget.push(felt);
    });
  };
  ret();
  map.on('zoom', ret);
  return () => { map.off('zoom', ret); for (const m of [...landsdele, ...steder]) m.maerke.remove(); };
}

// ---- Våbnene over stederne: billedets navn er »vaaben-<version>-« og ét tegn pr. plads, så slægter på samme sted står side om side. ----
const PLADSER = Array.from({ length: MAKS_KORTSLAEGTER }, (_, i) => `v${i}`);
const PX = 44; // 22 px på kortet, tegnet i dobbelt opløsning
/** Kildens klyngeegenskaber: en klynge bærer våbnene for alle sine steder. */
export const VAABEN_KLYNGE = Object.fromEntries(PLADSER.map((p) => [p, ['any', ['boolean', ['get', p], false]]]));
export const vaabenEgenskaber = (slugs: readonly string[], vaaben: readonly KortVaaben[]) =>
  Object.fromEntries(vaaben.flatMap(({ slug }, i) => (slugs.includes(slug) ? [[PLADSER[i], true]] : [])));
const har = (p: string, ja: string | number, nej: string | number): ExpressionSpecification => ['case', ['boolean', ['get', p], false], ja, nej];
const billednavn = (v: number, art = 'vaaben'): ExpressionSpecification => ['concat', `${art}-${v}-`, ...PLADSER.map((p) => har(p, '1', '0'))];
const antal: ExpressionSpecification = ['+', ...PLADSER.map((p) => har(p, 1, 0))] as ExpressionSpecification;

const KLYNGE: ExpressionSpecification = ['has', 'point_count'];
export const VAABEN_KLYNGELAG = 'kort-vaaben-klynger';
const PILLE = { v: 20, tal: 34, h: 30 }; // plads pr. våben, til tallet, og højden, i pixels

/** Laget ligger under stedernes tegn (`foer`), så et våben aldrig dækker naboens tal. Svaret sætter slægterne. */
export function tilfoejVaaben(map: maplibregl.Map, foer: string): (vaaben: readonly KortVaaben[]) => void {
  let version = 0;
  let valgte: { navn: string; billede: Promise<HTMLImageElement | null> }[] = [];
  map.addLayer({ id: 'kort-vaaben', type: 'symbol', source: 'kort-steder', filter: ['all', ['!', KLYNGE], ['>', antal, 0]],
    layout: { visibility: 'none', 'icon-image': billednavn(0), 'icon-anchor': 'bottom', 'icon-offset': [0, -13],
      // Steder, hvor flere slægter mødes, er større og kommer først, når pladsen er trang.
      'symbol-sort-key': ['-', antal], 'icon-size': ['case', ['>', antal, 1], 1.2, 1] } }, foer);
  // En klynge er en lys pille: våbnene og antallet af steder.
  map.addLayer({ id: VAABEN_KLYNGELAG, type: 'symbol', source: 'kort-steder', filter: ['all', KLYNGE, ['>', antal, 0]],
    layout: { visibility: 'none', 'icon-image': billednavn(0, 'pille'), 'text-field': ['to-string', ['get', 'point_count']], 'text-font': [...KORT_SKRIFTER.halvfed], 'text-size': 15,
      'text-offset': ['match', antal, ...Array.from({ length: MAKS_KORTSLAEGTER }, (_, i) => [i + 1, ['literal', [((i + 1) * PILLE.v) / 2 / 15, 0]]]).flat(), ['literal', [0, 0]]] as unknown as ExpressionSpecification,
      ...OVERLAP }, paint: { 'text-color': T.ink } });
  map.on('styleimagemissing', ({ id }) => {
    const [art, v, flag] = id.split('-');
    const pille = art === 'pille';
    const her = (pille || art === 'vaaben') && Number(v) === version ? valgte.filter((_, i) => flag[i] === '1') : [];
    if (!her.length) return;
    void Promise.all(her.map((x) => x.billede)).then((billeder) => {
      if (Number(v) !== version || !map.getLayer('kort-vaaben') || map.hasImage(id)) return;
      const c = document.createElement('canvas');
      c.width = pille ? 2 * (her.length * PILLE.v + PILLE.tal) : PX * her.length; c.height = pille ? 2 * PILLE.h : PX;
      const g = c.getContext('2d');
      if (!g) return;
      if (pille) {
        g.fillStyle = T.surfaceRaised; g.strokeStyle = T.lineStrong; g.lineWidth = 2;
        g.beginPath(); g.roundRect(1, 1, c.width - 2, c.height - 2, PILLE.h); g.fill(); g.stroke();
        g.translate(12, PILLE.h - 18); g.scale(36 / PX, 36 / PX); // våbnene er 18 px høje i pillen
      }
      billeder.forEach((img, i) => {
        if (img) {
          const skala = Math.min(PX / img.width, PX / img.height);
          g.drawImage(img, i * PX + (PX - img.width * skala) / 2, (PX - img.height * skala) / 2, img.width * skala, img.height * skala);
          return;
        }
        // Uden billede står slægtens begyndelsesbogstav.
        g.fillStyle = T.surfaceRaised; g.strokeStyle = T.bordeaux; g.lineWidth = 2;
        g.beginPath(); g.arc((i + 0.5) * PX, PX / 2, PX / 2 - 2, 0, 2 * Math.PI); g.fill(); g.stroke();
        g.fillStyle = T.ink; g.font = '24px Georgia, serif'; g.textAlign = 'center'; g.textBaseline = 'middle';
        g.fillText((her[i].navn || '?')[0], (i + 0.5) * PX, PX / 2 + 1);
      });
      map.addImage(id, g.getImageData(0, 0, c.width, c.height), { pixelRatio: 2 });
    });
  });
  // crossOrigin: uden den må billedet ikke læses tilbage fra lærredet.
  const hent = (url: string | null) => (url ? new Promise<HTMLImageElement | null>((klar) => {
    const img = new Image();
    img.crossOrigin = 'anonymous';
    img.onload = () => klar(img.width && img.height ? img : null);
    img.onerror = () => klar(null);
    img.src = url;
  }) : Promise.resolve(null));
  return (vaaben) => {
    valgte = vaaben.slice(0, PLADSER.length).map(({ navn, url }) => ({ navn, billede: hent(url) }));
    version += 1;
    for (const [lag, art] of [['kort-vaaben', 'vaaben'], [VAABEN_KLYNGELAG, 'pille']] as const) {
      map.setLayoutProperty(lag, 'icon-image', billednavn(version, art));
      map.setLayoutProperty(lag, 'visibility', valgte.length ? 'visible' : 'none');
    }
    map.setFilter('kort-klynger', valgte.length ? ['all', KLYNGE, ['==', antal, 0]] : KLYNGE); // pillen står i stedet for cirklen
  };
}
