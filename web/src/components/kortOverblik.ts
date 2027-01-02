// Det fælles korts rolige overblik og våbnene (decisions.md 2027-01-02): på afstand ét tal pr. landsdel, derefter godserne i få store
// klynger og først helt tæt på alle steder. Samme opbygning som mobilens daaKortHtml.
import type { Feature, FeatureCollection } from 'geojson';
import type maplibregl from 'maplibre-gl';
import type { ExpressionSpecification } from 'maplibre-gl';
import { GODSER_MAX_ZOOM, KORT_LAG, LANDSDEL_MAX_ZOOM, MAKS_KORTSLAEGTER } from '@daa/core';
import { KORT_SKRIFTER, SKYGGE_ID } from '@daa/map-style';
import { seglId } from '@daa/map-style/tegn';
import { T } from '../theme';

export type KortOverblik = { kunGodser: boolean; landsdele: { id: string; navn: string; lat: number; lon: number; antal: number }[] };
export type KortVaaben = { slug: string; navn: string; url: string | null };

const OVERLAP = { 'icon-allow-overlap': true, 'text-allow-overlap': true, 'icon-ignore-placement': true } as const;
const OVERBLIK_RADIUS_PX = 70;
const ALT_LAG = [SKYGGE_ID, 'kort-graa', 'kort-klynger', 'kort-steder', ...KORT_LAG.map((l) => `kort-minitegn-${l}`)];
export const OVERBLIK_KLIKLAG = ['kort-landsdele', 'kort-mellem-klynger', 'kort-mellem', 'kort-graa-mellem'];
const samling = (features: Feature[]): FeatureCollection => ({ type: 'FeatureCollection', features });

export function tilfoejOverblik(map: maplibregl.Map, segl: ExpressionSpecification) {
  map.addSource('kort-landsdele', { type: 'geojson', data: samling([]) });
  map.addSource('kort-mellem', { type: 'geojson', data: samling([]), cluster: true, clusterRadius: OVERBLIK_RADIUS_PX, clusterMaxZoom: Math.floor(GODSER_MAX_ZOOM) });
  const skrift = { 'text-font': [...KORT_SKRIFTER.normal] };
  const mellem = { type: 'symbol', minzoom: LANDSDEL_MAX_ZOOM, maxzoom: GODSER_MAX_ZOOM } as const;
  map.addLayer({ id: 'kort-graa-mellem', source: 'kort-graa', ...mellem, filter: ['literal', false], layout: { 'icon-image': segl, ...OVERLAP } });
  map.addLayer({ id: 'kort-mellem-klynger', source: 'kort-mellem', ...mellem, filter: ['has', 'point_count'],
    layout: { 'icon-image': seglId('samlet', 'fuld'), 'text-field': ['to-string', ['get', 'point_count']], ...skrift, 'text-size': 12, ...OVERLAP }, paint: { 'text-color': '#fff' } });
  map.addLayer({ id: 'kort-mellem', source: 'kort-mellem', ...mellem, filter: ['!', ['has', 'point_count']], layout: { 'icon-image': segl, ...OVERLAP } });
  // Navnet står under tallet, men Nordsjællands over det, så det ikke dækker Sjællands tal.
  const nord: ExpressionSpecification = ['==', ['get', 'id'], 'nordsjaelland'];
  map.addLayer({ id: 'kort-landsdelsnavne', type: 'symbol', source: 'kort-landsdele', maxzoom: LANDSDEL_MAX_ZOOM,
    layout: { ...skrift, 'text-field': ['get', 'navn'], 'text-size': 13, 'text-max-width': 8, 'text-anchor': ['case', nord, 'bottom', 'top'],
      'text-offset': ['case', nord, ['literal', [0, -1.5]], ['literal', [0, 1.5]]] },
    paint: { 'text-color': T.ink, 'text-halo-color': T.surfaceRaised, 'text-halo-width': 1.5 } });
  map.addLayer({ id: 'kort-landsdele', type: 'symbol', source: 'kort-landsdele', maxzoom: LANDSDEL_MAX_ZOOM,
    layout: { 'icon-image': seglId('samlet', 'fuld'), 'icon-size': 1.3, 'text-field': ['to-string', ['get', 'antal']], ...skrift, 'text-size': 13, ...OVERLAP }, paint: { 'text-color': '#fff' } });
}

export function saetOverblik(map: maplibregl.Map, overblik: KortOverblik | null, steder: Feature[]) {
  const landsdele = overblik?.landsdele ?? [];
  (map.getSource('kort-landsdele') as maplibregl.GeoJSONSource).setData(samling(landsdele.map(({ lat, lon, ...properties }) => (
    { type: 'Feature', properties, geometry: { type: 'Point', coordinates: [lon, lat] } }))));
  (map.getSource('kort-mellem') as maplibregl.GeoJSONSource).setData(samling(!overblik ? [] : overblik.kunGodser ? steder.filter((f) => f.properties?.l_gods) : steder));
  map.setFilter('kort-graa-mellem', overblik ? (overblik.kunGodser ? ['get', 'l_gods'] : ['has', 'noegle']) : ['literal', false]);
  for (const lag of ALT_LAG) map.setLayerZoomRange(lag, overblik ? GODSER_MAX_ZOOM : 0, 24);
}

// ---- Våbnene over stederne: billedets navn er »vaaben-<version>-« og ét tegn pr. plads, så slægter på samme sted står side om side. ----
const PLADSER = Array.from({ length: MAKS_KORTSLAEGTER }, (_, i) => `v${i}`);
const PX = 44; // 22 px på kortet, tegnet i dobbelt opløsning
/** Kildens klyngeegenskaber: en klynge bærer våbnene for alle sine steder. */
export const VAABEN_KLYNGE = Object.fromEntries(PLADSER.map((p) => [p, ['any', ['boolean', ['get', p], false]]]));
export const vaabenEgenskaber = (slugs: readonly string[], vaaben: readonly KortVaaben[]) =>
  Object.fromEntries(vaaben.flatMap(({ slug }, i) => (slugs.includes(slug) ? [[PLADSER[i], true]] : [])));
const har = (p: string, ja: string | number, nej: string | number): ExpressionSpecification => ['case', ['boolean', ['get', p], false], ja, nej];
const billednavn = (v: number): ExpressionSpecification => ['concat', `vaaben-${v}-`, ...PLADSER.map((p) => har(p, '1', '0'))];
const antal: ExpressionSpecification = ['+', ...PLADSER.map((p) => har(p, 1, 0))] as ExpressionSpecification;

/** Laget ligger under stedernes tegn (`foer`), så et våben aldrig dækker naboens tal. Svaret sætter slægterne. */
export function tilfoejVaaben(map: maplibregl.Map, foer: string): (vaaben: readonly KortVaaben[]) => void {
  let version = 0;
  let valgte: { navn: string; billede: Promise<HTMLImageElement | null> }[] = [];
  map.addLayer({ id: 'kort-vaaben', type: 'symbol', source: 'kort-steder', filter: ['>', antal, 0],
    layout: { visibility: 'none', 'icon-image': billednavn(0), 'icon-anchor': 'bottom', 'icon-offset': [0, -13],
      // Steder, hvor flere slægter mødes, er større og kommer først, når pladsen er trang.
      'symbol-sort-key': ['-', antal], 'icon-size': ['case', ['>', antal, 1], 1.2, 1] } }, foer);
  map.on('styleimagemissing', ({ id }) => {
    const [art, v, flag] = id.split('-');
    const her = art === 'vaaben' && Number(v) === version ? valgte.filter((_, i) => flag[i] === '1') : [];
    if (!her.length) return;
    void Promise.all(her.map((x) => x.billede)).then((billeder) => {
      if (Number(v) !== version || !map.getLayer('kort-vaaben') || map.hasImage(id)) return;
      const c = document.createElement('canvas');
      c.width = PX * her.length; c.height = PX;
      const g = c.getContext('2d');
      if (!g) return;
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
      map.addImage(id, g.getImageData(0, 0, c.width, PX), { pixelRatio: 2 });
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
    map.setLayoutProperty('kort-vaaben', 'icon-image', billednavn(version));
    map.setLayoutProperty('kort-vaaben', 'visibility', valgte.length ? 'visible' : 'none');
  };
}
