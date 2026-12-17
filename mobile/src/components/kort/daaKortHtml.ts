import { KORT_LAG } from '@daa/core';
import { daaKortStil, KLYNGE_MAX_ZOOM, KLYNGE_RADIUS_PX, KORT_SKRIFTER, protomapsKilde, SKYGGE_ID, skyggeLag } from '@daa/map-style';
import { Colors, NavigationSize } from '../../theme/tokens';
import {
  indlejr, KORT_FORKLARING, KORT_FORKLARING_SKYGGE, KORT_GLYPHS, MAPLIBRE_TAGS, MINITEGN_OFFSET, seglRegistreringJs, traeRegistreringJs,
} from '../geoMapHtml';
import { DANMARK_BBOX, KLYNGE_LOFT_ZOOM } from './daaKortProtokol';

export function daaKortHtml(noegle?: string): string {
  const stil = daaKortStil({ kilde: protomapsKilde(noegle), glyphs: KORT_GLYPHS });
  return `<!DOCTYPE html><html><head><meta name="viewport" content="width=device-width,initial-scale=1,user-scalable=no">
${MAPLIBRE_TAGS}
<style>
html,body,#map{margin:0;padding:0;height:100%;width:100%;background:${Colors.surfaceGround}}
.maplibregl-ctrl.maplibregl-ctrl-attrib{background:${Colors.surfaceRaised};color:${Colors.inkSecondary};font-size:11px}
.maplibregl-ctrl-attrib .maplibregl-ctrl-attrib-button{width:${NavigationSize.pressTarget}px;height:${NavigationSize.pressTarget}px}
.maplibregl-ctrl.maplibregl-ctrl-attrib.maplibregl-compact{min-height:${NavigationSize.pressTarget}px;padding-right:${NavigationSize.pressTarget}px}
.maplibregl-ctrl-attrib a{color:${Colors.inkSecondary}}
#forklaring{display:none;position:absolute;left:8px;bottom:6px;z-index:3;pointer-events:none;background:rgba(248,243,230,0.82);color:${Colors.inkSecondary};font-family:Georgia,serif;font-size:11px;line-height:1.4;padding:0 6px}
</style>
</head><body><div id="map"></div><div id="forklaring">${KORT_FORKLARING}</div><script>
  const VARIGHED = 650;
  const UDSNIT_INTERVAL = 250;
  const TRYKMAAL = ${NavigationSize.pressTarget};
  const KLYNGE_LOFT_ZOOM = ${KLYNGE_LOFT_ZOOM};
  // Klyngernes sidste udfoldning: zoom lige over klyngeindekset (KLYNGE_MAX_ZOOM). KLYNGE_LOFT_ZOOM er kortets
  // indflyvning til et valgt sted og er ikke bundet til klyngerne.
  const KLYNGE_SIDSTE_ZOOM = ${KLYNGE_MAX_ZOOM + 1};
  const kortskrift = { 'text-font': ${indlejr(KORT_SKRIFTER.normal)}, 'text-size': 11 };
  const MINITEGN_OFFSET = ${indlejr(MINITEGN_OFFSET)};
  const KORT_LAG = ${indlejr(KORT_LAG)};
  const KORT_FORKLARING = ${indlejr(KORT_FORKLARING)};
  const KORT_FORKLARING_SKYGGE = ${indlejr(KORT_FORKLARING_SKYGGE)};
  const OVERLAP = { 'icon-allow-overlap': true, 'text-allow-overlap': true, 'icon-ignore-placement': true };
  const klyngeTekst = (visTal) => visTal ? ['to-string', ['get', 'sum']] : '';
  const seglBillede = ['concat', 'segl-', ['get', 'art'], '-', ['get', 'variant']];
  const erSamlet = ['==', ['get', 'art'], 'samlet'];
  // Tal i midten af det samlede segl; ved siden af et enkelt segl, når flere personer/godser deler stedet.
  const talTekst = ['case', ['all', ['get', 'visTal'], ['any', erSamlet, ['>', ['get', 'antal'], 1]]], ['to-string', ['get', 'antal']], ''];
  const talOffset = ['case', erSamlet, ['literal', [0, 0]], ['literal', [1.5, 0]]];
  // Som web/kortTalStil.ts: hvidt på fyldt samlet segl, ellers bordeaux (grå: inkMuted) med papirhalo.
  const variant = ['get', 'variant'];
  const fyldtSamlet = ['all', erSamlet, ['any', ['==', variant, 'fuld'], ['==', variant, 'graa']]];
  const erGraa = ['any', ['==', variant, 'graa'], ['==', variant, 'graa-hul']];
  const talPaint = {
    'text-color': ['case', fyldtSamlet, '#fff', erGraa, '${Colors.inkMuted}', '${Colors.bordeaux}'],
    'text-halo-color': ['case', fyldtSamlet, 'rgba(0,0,0,0)', 'rgba(248,243,230,0.9)'],
    'text-halo-width': 1.5,
  };
  const tekstfarve = { 'text-color': '${Colors.ink}', 'text-halo-color': '${Colors.surfaceRaised}', 'text-halo-width': 1.5 };

  const map = new maplibregl.Map({
    container: 'map',
    style: ${indlejr(stil)},
    bounds: ${indlejr(DANMARK_BBOX)},
    fitBoundsOptions: { padding: 24 },
    attributionControl: { compact: true },
  });
  ${traeRegistreringJs()}
  ${seglRegistreringJs()}

  const send = (besked) => window.ReactNativeWebView?.postMessage(JSON.stringify(besked));
  const geojson = (features = []) => ({ type: 'FeatureCollection', features });
  const valgtFilter = (noegle) => ['==', ['get', 'noegle'], noegle ?? ''];
  const storrelseMedValg = (noegle) => ['case', valgtFilter(noegle), 1.25, 1];
  let stederVersion = -1;
  let bundPadding = 0;
  let sidsteUdsnit = -Infinity;
  let udsnitTimer;
  let brugerFlytter = false;

  function sendUdsnit(bruger = false, straks = false) {
    clearTimeout(udsnitTimer);
    const nu = Date.now();
    const vent = sidsteUdsnit + UDSNIT_INTERVAL - nu;
    if (!straks && vent > 0) {
      udsnitTimer = setTimeout(() => sendUdsnit(bruger), vent);
      return;
    }
    sidsteUdsnit = nu;
    const [vestsyd, oestnord] = map.getBounds().toArray();
    const { lng, lat } = map.getCenter();
    send({ t: 'udsnit', bbox: [...vestsyd, ...oestnord], center: [lng, lat], zoom: map.getZoom(), bruger });
  }

  // Forklaringen følger arkets højde og skjules, når arket ikke levner kort nedenunder.
  let forklaringOnsket = false;
  function opdaterForklaring() {
    const el = document.getElementById('forklaring');
    const arkDaekker = bundPadding >= map.getCanvas().clientHeight - 1;
    el.style.bottom = (bundPadding + 6) + 'px';
    el.style.display = forklaringOnsket && !arkDaekker ? 'block' : 'none';
  }

  const paddingMangler = () => map.getPadding().bottom !== bundPadding;
  function anvendPadding() {
    if (map.isMoving() || !paddingMangler()) return;
    map.easeTo({ padding: { bottom: bundPadding }, duration: 200 });
  }

  function placeringGeojson(her) {
    if (!her) return geojson();
    const { lon, lat, noejagtighedM } = her;
    const prik = { type: 'Feature', properties: {}, geometry: { type: 'Point', coordinates: [lon, lat] } };
    if (!(noejagtighedM > 0)) return geojson([prik]);

    // Beregn cirklen i meter, så den følger kortets skala ved zoom og forskellig breddegrad.
    const rad = Math.PI / 180;
    const bredde = lat * rad;
    const afstand = noejagtighedM / 6371000;
    const ring = Array.from({ length: 48 }, (_, i) => {
      const retning = -i * 2 * Math.PI / 48;
      const nyBredde = Math.asin(Math.sin(bredde) * Math.cos(afstand) +
        Math.cos(bredde) * Math.sin(afstand) * Math.cos(retning));
      const deltaLon = Math.atan2(Math.sin(retning) * Math.sin(afstand) * Math.cos(bredde),
        Math.cos(afstand) - Math.sin(bredde) * Math.sin(nyBredde));
      return [lon + deltaLon / rad, nyBredde / rad];
    });
    ring.push(ring[0]);
    return geojson([prik, { type: 'Feature', properties: {}, geometry: { type: 'Polygon', coordinates: [ring] } }]);
  }

  function modtag(e) {
    if (e.origin || typeof e.data !== 'string') return;
    let besked;
    try { besked = JSON.parse(e.data); } catch { return; }
    switch (besked?.t) {
      case 'steder': {
        if (besked.v < stederVersion) return;
        stederVersion = besked.v;
        const almindelige = [];
        const graa = [];
        for (const sted of besked.steder) {
          const features = sted.graa ? graa : almindelige;
          features.push({
            type: 'Feature', properties: sted, geometry: { type: 'Point', coordinates: [sted.lon, sted.lat] },
          });
        }
        // Klyngetallet er layout, ikke data: følg visTal i hver besked.
        if (map.getLayer('kort-klynger')) map.setLayoutProperty('kort-klynger', 'text-field', klyngeTekst(besked.visTal !== false));
        forklaringOnsket = !!besked.forklaring || !!besked.skyggeForklaring;
        document.getElementById('forklaring').textContent = besked.skyggeForklaring ? KORT_FORKLARING_SKYGGE : KORT_FORKLARING;
        const skygger = Array.isArray(besked.skygger) ? besked.skygger : [];
        map.getSource('${SKYGGE_ID}').setData(geojson(skygger.map((s) => ({
          type: 'Feature', properties: { r22: s.r22 }, geometry: { type: 'Point', coordinates: [s.lon, s.lat] },
        }))));
        opdaterForklaring();
        map.getSource('kort-steder').setData(geojson(almindelige));
        map.getSource('kort-graa').setData(geojson(graa));
        break;
      }
      case 'valgt':
        for (const lag of ['kort-steder', 'kort-graa']) {
          map.setLayoutProperty(lag, 'icon-size', storrelseMedValg(besked.noegle));
        }
        for (const lag of ['kort-stednavn', 'kort-stednavn-graa']) {
          map.setFilter(lag, valgtFilter(besked.noegle));
        }
        break;
      case 'placering':
        map.getSource('placering').setData(placeringGeojson(besked.her));
        break;
      case 'padding':
        bundPadding = Math.max(0, Math.min(besked.bund, map.getCanvas().clientHeight - 1));
        opdaterForklaring();
        anvendPadding();
        break;
      case 'flyvTil':
        map.flyTo({ center: [besked.lon, besked.lat], zoom: besked.zoom ?? map.getZoom(), duration: VARIGHED });
        break;
      case 'visUdsnit': {
        // Arkets endelige bundafstand sendes med, så tilpasningen ikke regner med en forældet afstand.
        if (typeof besked.bund === 'number' && Number.isFinite(besked.bund)) {
          bundPadding = Math.max(0, Math.min(besked.bund, map.getCanvas().clientHeight - 1));
          map.setPadding({ top: 0, right: 0, left: 0, bottom: bundPadding });
          opdaterForklaring();
        }
        const plads = map.getCanvas().clientHeight - bundPadding;
        const kant = Math.max(0, Math.min(24, (plads - 1) / 2));
        map.fitBounds(besked.bbox, { padding: kant, maxZoom: KLYNGE_LOFT_ZOOM, duration: VARIGHED });
        break;
      }
      case 'gendan':
        map.jumpTo({ center: besked.center, zoom: besked.zoom, padding: { bottom: bundPadding } });
        break;
    }
  }

  function overlapperVedLoftet(blade) {
    // Klyngeindekset stopper ved KLYNGE_MAX_ZOOM. Ved sidste udfoldning kan punkterne stadig være for tætte at trykke på.
    const verdenPx = 512 * 2 ** KLYNGE_SIDSTE_ZOOM;
    const punkter = blade.map(blad => maplibregl.MercatorCoordinate.fromLngLat(blad.geometry.coordinates));
    return punkter.some((a, i) => punkter.slice(0, i).some(b => {
      const dx = Math.abs(a.x - b.x) % 1;
      return Math.hypot(Math.min(dx, 1 - dx), a.y - b.y) * verdenPx < TRYKMAAL;
    }));
  }

  let senesteTryk = 0;
  async function tryk(e) {
    const trykNr = ++senesteTryk;
    const lag = [];
    if (map.isSourceLoaded('kort-steder')) lag.push('kort-steder', 'kort-klynger', ...KORT_LAG.map((l) => 'kort-minitegn-' + l));
    if (map.isSourceLoaded('kort-graa')) lag.push('kort-graa');
    if (lag.length === 0) return;
    const { x, y } = e.point;
    const halv = TRYKMAAL / 2;
    const fund = map.queryRenderedFeatures([[x - halv, y - halv], [x + halv, y + halv]], { layers: lag });
    const afstandTilFinger = (feature) => {
      const [lon, lat] = feature.geometry.coordinates;
      const fingerLon = e.lngLat?.lng ?? lon;
      const punkt = map.project([lon + 360 * Math.round((fingerLon - lon) / 360), lat]);
      return Math.hypot(punkt.x - x, punkt.y - y);
    };
    // Synlige steder og klynger går forud for grå: et gråt sted under en klynge må ikke vinde trykket.
    const graa = (feature) => feature.layer?.id === 'kort-graa' ? 1 : 0;
    const f = fund.sort((a, b) => graa(a) - graa(b) || afstandTilFinger(a) - afstandTilFinger(b))[0];
    if (!f) return;
    const { cluster_id, point_count, noegle } = f.properties;
    if (typeof noegle === 'string') {
      send({ t: 'stedTryk', noegle });
      return;
    }

    const kilde = map.getSource('kort-steder');
    const version = stederVersion;
    const erAktuelt = () => version === stederVersion && trykNr === senesteTryk;
    let zoom;
    let blade;
    try {
      zoom = await kilde.getClusterExpansionZoom(cluster_id);
      if (!erAktuelt()) return;
      if (zoom >= KLYNGE_SIDSTE_ZOOM) blade = await kilde.getClusterLeaves(cluster_id, point_count, 0);
    } catch {
      return; // Klynge-id'et kan være udløbet under et filterskift.
    }
    if (!erAktuelt()) return;
    if (blade && (zoom > KLYNGE_SIDSTE_ZOOM || overlapperVedLoftet(blade))) {
      send({ t: 'klyngeTryk', noegler: blade.map(blad => blad.properties.noegle) });
    } else {
      map.easeTo({ center: f.geometry.coordinates, zoom, duration: VARIGHED });
    }
  }

  map.on('load', () => {
    map.addSource('kort-steder', {
      type: 'geojson', data: geojson(), cluster: true, clusterRadius: ${KLYNGE_RADIUS_PX}, clusterMaxZoom: ${KLYNGE_MAX_ZOOM},
      clusterProperties: { sum: ['+', ['get', 'antal']] },
    });
    map.addSource('kort-graa', { type: 'geojson', data: geojson(), cluster: false });
    map.addSource('placering', { type: 'geojson', data: geojson() });
    map.addSource('${SKYGGE_ID}', { type: 'geojson', data: geojson(), cluster: false });
    // Bløde skygger under usikre steder, under alle andre lag og ikke i trykkets lagliste.
    map.addLayer(${indlejr(skyggeLag(Colors.bordeaux))});
    map.addLayer({ id: 'noejagtighed', type: 'fill', source: 'placering',
      filter: ['==', ['geometry-type'], 'Polygon'],
      paint: { 'fill-color': '${Colors.gold}', 'fill-opacity': 0.16 } });
    // Grå steder under klynger og steder, så et gråt sted aldrig skygger for et synligt.
    map.addLayer({ id: 'kort-graa', type: 'symbol', source: 'kort-graa',
      layout: { 'icon-image': seglBillede, 'icon-size': storrelseMedValg(null), 'text-field': talTekst,
        'text-offset': talOffset, ...kortskrift, 'text-size': 12, ...OVERLAP },
      paint: talPaint });
    map.addLayer({ id: 'kort-klynger', type: 'symbol', source: 'kort-steder', filter: ['has', 'point_count'],
      layout: { 'icon-image': 'segl-samlet-fuld', 'text-field': klyngeTekst(true), ...kortskrift, 'text-size': 12, ...OVERLAP },
      paint: { 'text-color': '#fff' } });
    map.addLayer({ id: 'kort-steder', type: 'symbol', source: 'kort-steder', filter: ['!', ['has', 'point_count']],
      layout: { 'icon-image': seglBillede, 'icon-size': storrelseMedValg(null), 'text-field': talTekst,
        'text-offset': talOffset, ...kortskrift, 'text-size': 12, ...OVERLAP },
      paint: talPaint });
    for (const lag of KORT_LAG) {
      map.addLayer({ id: 'kort-minitegn-' + lag, type: 'symbol', source: 'kort-steder',
        filter: ['all', ['==', ['get', 'art'], 'samlet'], ['get', 'l_' + lag]],
        layout: { 'icon-image': 'minitegn-' + lag, 'icon-offset': MINITEGN_OFFSET[lag], ...OVERLAP } });
    }
    for (const [id, source] of [['kort-stednavn', 'kort-steder'], ['kort-stednavn-graa', 'kort-graa']]) {
      map.addLayer({ id, type: 'symbol', source, filter: valgtFilter(null),
        layout: { ...kortskrift, 'text-field': '{navn}', 'text-anchor': 'bottom', 'text-size': 14, 'text-allow-overlap': true,
          'text-offset': ['case', erSamlet, ['literal', [0, -2.6]], ['literal', [0, -1.6]]] },
        paint: tekstfarve });
    }
    // Egen placering øverst og i guld og blæk, ikke stedernes bordeaux, så den ikke kan forveksles med et sted.
    map.addLayer({ id: 'egen-placering-glorie', type: 'circle', source: 'placering',
      filter: ['==', ['geometry-type'], 'Point'],
      paint: { 'circle-radius': 16, 'circle-color': '${Colors.gold}', 'circle-opacity': 0.28 } });
    map.addLayer({ id: 'egen-placering', type: 'circle', source: 'placering',
      filter: ['==', ['geometry-type'], 'Point'],
      paint: { 'circle-radius': 6, 'circle-color': '${Colors.ink}',
        'circle-stroke-width': 3, 'circle-stroke-color': '${Colors.gold}' } });

    // WKWebView sender på window, Android WebView på document.
    window.addEventListener('message', modtag);
    document.addEventListener('message', modtag);
    map.on('click', tryk);
    map.on('move', (e) => {
      if (!e.originalEvent || brugerFlytter) return;
      brugerFlytter = true;
      // Meld bevægelsen nu, så startplaceringen ikke overtager midt i en gestus.
      sendUdsnit(true, true);
    });
    map.on('moveend', (e) => {
      brugerFlytter = false;
      sendUdsnit(Boolean(e.originalEvent));
      // moveend kan også komme synkront, når næste kamerakommando afbryder den forrige.
      if (paddingMangler()) setTimeout(anvendPadding, 0);
    });
    send({ t: 'klar' });
    sendUdsnit();
  });
</script></body></html>`;
}
