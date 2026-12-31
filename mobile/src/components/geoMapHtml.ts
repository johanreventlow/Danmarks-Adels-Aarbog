// HTML til GeoMap's WebView (ren funktion, ingen RN-import — kan testes i node).
// Klynge-/marker-logikken er BEVIDST duplikeret fra web (vanilla JS i en statisk HTML-streng
// kan ikke importere web's TS-modul).
import { boundsOf, kortSkygger, kortStedEgenskaber, KORT_LAG, samlKortSteder, stedsnoegle } from '@daa/core';
import { daaKortStil, KLYNGE_MAX_ZOOM, KLYNGE_RADIUS_PX, protomapsKilde, SKYGGE_ID, skyggeLag, TRAE_MOENSTRE, KORT_SKRIFTER, MINI_MAX_ZOOM } from '@daa/map-style';
import { minitegnId, minitegnSvg, SEGL_ARTER, SEGL_VARIANTER, seglId, seglSvg } from '@daa/map-style/tegn';
import { Colors } from '../theme/tokens';
import type { GeoPoint } from '../data/types';

// Giver WebView'et en rigtig origin (nøglens domæneliste hos Protomaps) og gør skriften same-origin.
export const KORT_ORIGIN = 'https://danmarks-adels-aarbog.vercel.app';

/** Navigation i WebView'et: kun den første indlæsning må ske i kortet; alle andre http(s)-links
 *  (kildeangivelsen) åbnes i systemets browser. */
export function skalAabnesEksternt(url: string): boolean {
  if (url === KORT_ORIGIN || url.startsWith(KORT_ORIGIN + '/')) return false;
  return /^https?:\/\//i.test(url);
}

// Som web/GeoMap.tsx: de små tegn står i en række over det samlede segl, ét fast felt pr. lag.
export const MINITEGN_OFFSET: Record<(typeof KORT_LAG)[number], [number, number]> = {
  foedsel: [-26, -26], vielse: [-13, -26], doed: [0, -26], begravelse: [13, -26], gods: [26, -26],
};

/** Beskeden fra kortet, når det er oprettet; alle andre beskeder er et GeoPoint. */
export const KORT_KLAR = 'klar';

export const KORT_FORKLARING = 'Hult punkt = omtrentlig placering';
export const KORT_FORKLARING_SKYGGE = 'Hult punkt = omtrentlig placering · skygge = et sted i området';

export const KORT_GLYPHS = KORT_ORIGIN + '/kortfiler/glyphs-v1/{fontstack}/{range}.pbf';

// Matcher web/package.json's maplibre-gl-version. SRI-hashes beregnet lokalt via
// `curl -sL https://unpkg.com/maplibre-gl@X.Y.Z/dist/maplibre-gl.js | openssl dgst -sha384 -binary | openssl base64 -A`
// (samme for .css) — genberegn begge ved enhver version-bump, ellers fejler CDN-loadet stille.
const MAPLIBRE_VERSION = '5.24.0';
const MAPLIBRE_JS_SRI = 'sha384-5+cfbwT0iiub6VsQAdn6yz16nr6sDiQoHx6tm4O8OVYXHYOxcffFmCJBL0dgdvGp';
const MAPLIBRE_CSS_SRI = 'sha384-uTttxo/aOKbdE5RlD/SPzSDoDmNvGlUYPjONi2MN/b7c9HPSvW07OIuyP7uL6jxK';

export const MAPLIBRE_TAGS = `<script src="https://unpkg.com/maplibre-gl@${MAPLIBRE_VERSION}/dist/maplibre-gl.js" integrity="${MAPLIBRE_JS_SRI}" crossorigin="anonymous"></script>
<link href="https://unpkg.com/maplibre-gl@${MAPLIBRE_VERSION}/dist/maplibre-gl.css" integrity="${MAPLIBRE_CSS_SRI}" crossorigin="anonymous" rel="stylesheet" />`;

// Escape </script>-breakout + linjeseparatorer i WebView-HTML (review 27 S1).
// Escape-sekvenser (ikke literale tegn) i regex'en: U+2028/2029 i TS-kilde giver TS-fejl.
export const indlejr = (v: unknown): string =>
  JSON.stringify(v).replace(/</g, '\\u003c').replace(/\u2028/g, '\\u2028').replace(/\u2029/g, '\\u2029');

export function traeRegistreringJs(): string {
  const traeMoenstre = Object.fromEntries(TRAE_MOENSTRE.map(({ navn, svg, pixelRatio }) => [navn, { svg, pixelRatio }]));
  return `const TRAER = ${indlejr(traeMoenstre)};
  // Hvert træmønster indlæses første gang stilen beder om det (som web/traeMoenster.ts).
  const indlaeses = Object.create(null);
  map.on('styleimagemissing', ({ id }) => {
    if (!Object.prototype.hasOwnProperty.call(TRAER, id) || indlaeses[id] || map.hasImage(id)) return;
    const { svg, pixelRatio } = TRAER[id];
    const img = new Image();
    indlaeses[id] = true;
    img.onload = () => {
      delete indlaeses[id];
      if (!map.hasImage(id)) map.addImage(id, img, { pixelRatio });
    };
    img.onerror = () => { delete indlaeses[id]; };
    img.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg);
  });`;
}

/** Kortets segl og minitegn (som web/kortSeglBilleder.ts): hvert billede indlæses første gang stilen beder om det.
 *  Egne navne (SEGL, seglIndlaeses), så de ikke støder ind i traeRegistreringJs' const'er i samme scope. */
export function seglRegistreringJs(): string {
  const billeder: Record<string, string> = {};
  for (const art of SEGL_ARTER) {
    for (const variant of SEGL_VARIANTER) billeder[seglId(art, variant)] = seglSvg(art, variant);
  }
  for (const lag of KORT_LAG) billeder[minitegnId(lag)] = minitegnSvg(lag);
  return `const SEGL = ${indlejr(billeder)};
  const seglIndlaeses = Object.create(null);
  map.on('styleimagemissing', ({ id }) => {
    if (!Object.prototype.hasOwnProperty.call(SEGL, id) || seglIndlaeses[id] || map.hasImage(id)) return;
    const img = new Image();
    seglIndlaeses[id] = true;
    img.onload = () => {
      delete seglIndlaeses[id];
      // SVG'erne er tegnet i dobbelt opløsning, derfor pixelRatio 2.
      if (!map.hasImage(id)) map.addImage(id, img, { pixelRatio: 2 });
    };
    img.onerror = () => { delete seglIndlaeses[id]; };
    img.src = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(SEGL[id]);
  });`;
}

/** opts.tilpasMaxZoom: loft for den automatiske tilpasning til punkterne (ikke for brugerens zoom); udeladt = minikortets
 *  loft i mini, 15 i explorer. opts.visTal: tal på seglene og klyngesummen; minikortet viser aldrig tal. */
export function geoMapHtml(
  points: GeoPoint[], mode: 'mini' | 'explorer', noegle?: string,
  opts?: { tilpasMaxZoom?: number; visTal?: boolean },
): string {
  const bounds = boundsOf(points);
  const fitBounds = bounds
    ? `[[${bounds.minLon},${bounds.minLat}],[${bounds.maxLon},${bounds.maxLat}]]`
    : null;
  const interactive = mode === 'explorer';
  const visTal = interactive && (opts?.visTal ?? true);
  const tilpasMaxZoom = opts?.tilpasMaxZoom ?? (mode === 'mini' ? MINI_MAX_ZOOM : 15);
  // Fast forklaring af de hule punkter (PE 3/12, valg c): kun når mindst ét punkt er omtrentlig/lånt, og ikke i
  // minikortet. Teksten er en konstant (ingen data fra punkterne), så den kan stå som HTML.
  const samling = samlKortSteder(points, {});
  const harSkygge = samling.steder.some((s) => s.skyggeM != null);
  const forklaring = interactive && (harSkygge || points.some((p) => p.omtrentlig === true))
    ? `<div id="forklaring">${harSkygge ? KORT_FORKLARING_SKYGGE : KORT_FORKLARING}</div>`
    : '';
  // Bløde skygger under usikre steder (som web/GeoMap.tsx): ét Point pr. skygge; størrelsen er fast i laget.
  const skygger = kortSkygger(samling.steder).map((k) => ({
    type: 'Feature' as const,
    geometry: { type: 'Point' as const, coordinates: [k.lon, k.lat] },
    properties: {},
  }));
  // Ét segl pr. sted (som web). pointJson er stedets første ORIGINALE punkt, så et tryk giver det oprindelige GeoPoint.
  const foerste = new Map<string, GeoPoint>();
  for (const p of points) {
    const k = stedsnoegle(p);
    if (!foerste.has(k)) foerste.set(k, p);
  }
  const features = samling.steder.map((s) => ({
    type: 'Feature' as const,
    geometry: { type: 'Point' as const, coordinates: [s.lon, s.lat] },
    properties: { ...kortStedEgenskaber(s, false, visTal), pointJson: JSON.stringify(foerste.get(s.noegle)) },
  }));
  const style = daaKortStil({ kilde: protomapsKilde(noegle), glyphs: KORT_GLYPHS });
  const skrift = [...KORT_SKRIFTER.normal];
  // Pinned nøjagtig samme version som web's npm-installerede maplibre-gl (package.json) +
  // Subresource Integrity — undgår at et kompromitteret CDN kan injicere kode (sikkerhedsreview).
  return `<!DOCTYPE html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no">
${MAPLIBRE_TAGS}
<style>html,body,#map{margin:0;padding:0;height:100%;width:100%;background:${Colors.surfaceGround}}
.maplibregl-ctrl.maplibregl-ctrl-attrib{background:rgba(248,243,230,0.82);color:#3d382f;font-family:Georgia,serif;font-size:11px;line-height:1.4;padding:0 6px}
.maplibregl-ctrl.maplibregl-ctrl-attrib.maplibregl-compact{min-height:18px;padding:1px 24px 1px 6px}
.maplibregl-ctrl-attrib a{color:#3d382f}
.maplibregl-ctrl-attrib .maplibregl-ctrl-attrib-button{background-color:transparent;width:18px;height:18px}
#forklaring{position:absolute;left:8px;bottom:6px;z-index:3;pointer-events:none;background:rgba(248,243,230,0.82);color:${Colors.inkSecondary};font-family:Georgia,serif;font-size:11px;line-height:1.4;padding:0 6px}</style>
</head><body><div id="map"></div>${forklaring}<script>
  const FEATURES = ${indlejr(features)};
  const SKYGGER = ${indlejr(skygger)};
  const KORT_LAG = ${indlejr(KORT_LAG)};
  const MINITEGN_OFFSET = ${indlejr(MINITEGN_OFFSET)};
  const STYLE = ${indlejr(style)};
  const map = new maplibregl.Map({
    container: 'map', style: STYLE, center: [10, 55.5], zoom: 5,
    interactive: ${interactive}, attributionControl:{compact:${mode === 'mini'}},
  });
  // Baggrundskortets kilde kunne ikke hentes (en enkelt flise tæller ikke): så meldes kortet ikke klar nedenfor.
  let kildeFejl = false;
  map.on('error', (e) => { if (e.sourceId && !e.tile) kildeFejl = true; });
  ${traeRegistreringJs()}
  ${seglRegistreringJs()}
  ${interactive ? "map.addControl(new maplibregl.NavigationControl({showCompass:false}),'top-right');" : ''}
  // Kort spor 2: usikre punkter (omtrentlig eller lånt fra et overordnet sted) tegnes hule. Ingen kildelinje for
  // koordinaterne (Wikidata er CC0; projektejeren 4/12). Mobilen har ingen hover; det hule punkt bærer usikkerheden.
  map.on('load', () => {
    map.addSource('kort-steder', {
      type: 'geojson', data: { type: 'FeatureCollection', features: FEATURES },
      cluster: ${interactive}, clusterRadius: ${KLYNGE_RADIUS_PX}, clusterMaxZoom: ${KLYNGE_MAX_ZOOM},
      clusterProperties: { sum: ['+', ['get', 'antal']] },
    });
    map.addSource('${SKYGGE_ID}', { type: 'geojson', data: { type: 'FeatureCollection', features: SKYGGER }, cluster: false });
    // Skyggelaget først, så det ligger under seglene.
    map.addLayer(${indlejr(skyggeLag(Colors.bordeaux))});
    const seglBillede = ['concat', 'segl-', ['get', 'art'], '-', ['get', 'variant']];
    const erSamlet = ['==', ['get', 'art'], 'samlet'];
    // Tal kun når visTal (aldrig i minikortet; fra i Livsrejse-fuldskærmen): midt i det samlede segl, ellers ved siden af.
    const talTekst = ['case', ['all', ['get', 'visTal'], ['any', erSamlet, ['>', ['get', 'antal'], 1]]], ['to-string', ['get', 'antal']], ''];
    const talOffset = ['case', erSamlet, ['literal', [0, 0]], ['literal', [1.5, 0]]];
    const variant = ['get', 'variant'];
    const fyldtSamlet = ['all', erSamlet, ['any', ['==', variant, 'fuld'], ['==', variant, 'graa']]];
    const OVERLAP = { 'icon-allow-overlap': true, 'text-allow-overlap': true, 'icon-ignore-placement': true };
    ${interactive ? `map.addLayer({ id: 'kort-klynger', type: 'symbol', source: 'kort-steder', filter: ['has', 'point_count'],
      layout: { 'icon-image': 'segl-samlet-fuld', 'text-field': ${visTal ? "['to-string', ['get', 'sum']]" : "''"}, 'text-size': 12, 'text-font': ${indlejr(skrift)}, ...OVERLAP },
      paint: { 'text-color': '#fff' } });` : ''}
    map.addLayer({ id: 'kort-steder', type: 'symbol', source: 'kort-steder', filter: ['!', ['has', 'point_count']],
      layout: { 'icon-image': seglBillede, 'text-field': talTekst, 'text-offset': talOffset, 'text-size': 12,
        'text-font': ${indlejr(skrift)}, ...OVERLAP },
      paint: { 'text-color': ['case', fyldtSamlet, '#fff', '${Colors.bordeaux}'],
        'text-halo-color': ['case', fyldtSamlet, 'rgba(0,0,0,0)', 'rgba(248,243,230,0.9)'], 'text-halo-width': 1.5 } });
    for (const lag of KORT_LAG) {
      map.addLayer({ id: 'kort-minitegn-' + lag, type: 'symbol', source: 'kort-steder',
        filter: ['all', erSamlet, ['get', 'l_' + lag]],
        layout: { 'icon-image': 'minitegn-' + lag, 'icon-offset': MINITEGN_OFFSET[lag], ...OVERLAP } });
    }
    ${interactive ? `map.on('click', 'kort-klynger', (e) => {
      const f = e.features[0]; const id = f.properties.cluster_id;
      map.getSource('kort-steder').getClusterExpansionZoom(id).then((zoom) => {
        map.easeTo({ center: f.geometry.coordinates, zoom });
      });
    });` : ''}
    // Minitegnene bærer samme egenskaber som seglet under dem, så et tryk på dem åbner samme sted.
    for (const lag of ['kort-steder', ...KORT_LAG.map((l) => 'kort-minitegn-' + l)]) {
      map.on('click', lag, (e) => {
        const raw = e.features[0]?.properties?.pointJson;
        if (raw && window.ReactNativeWebView) window.ReactNativeWebView.postMessage(raw);
      });
    }
    ${fitBounds ? `map.fitBounds(${fitBounds}, { padding: ${mode === 'mini' ? 24 : 60}, maxZoom: ${tilpasMaxZoom}, duration: 0 });` : ''}
    // Kortet er fremme med sine punkter; ellers viser GeoMap »Prøv igen« (R39-44).
    if (!kildeFejl && window.ReactNativeWebView) window.ReactNativeWebView.postMessage(${indlejr(JSON.stringify(KORT_KLAR))});
  });
  ${mode === 'mini' ? 'map.scrollZoom.disable(); map.dragPan.disable(); map.dragRotate.disable(); map.doubleClickZoom.disable(); map.touchZoomRotate.disable();' : ''}
</script></body></html>`;
}
