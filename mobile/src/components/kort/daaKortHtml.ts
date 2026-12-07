import { daaKortStil, KORT_SKRIFTER, protomapsKilde } from '@daa/map-style';
import { Colors, NavigationSize } from '../../theme/tokens';
import { indlejr, KORT_GLYPHS, MAPLIBRE_TAGS, traeRegistreringJs } from '../geoMapHtml';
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
</style>
</head><body><div id="map"></div><script>
  const VARIGHED = 650;
  const UDSNIT_INTERVAL = 250;
  const TRYKMAAL = ${NavigationSize.pressTarget};
  const KLYNGE_LOFT_ZOOM = ${KLYNGE_LOFT_ZOOM};
  const kortskrift = { 'text-font': ${indlejr(KORT_SKRIFTER.normal)}, 'text-size': 11 };
  const stedfarve = ['case', ['==', ['get', 'slags'], 'gods'], '${Colors.bordeaux}', '${Colors.ink}'];
  const tekstfarve = { 'text-color': '${Colors.ink}', 'text-halo-color': '${Colors.surfaceRaised}', 'text-halo-width': 1.5 };
  const punktRadius = 7;

  const map = new maplibregl.Map({
    container: 'map',
    style: ${indlejr(stil)},
    bounds: ${indlejr(DANMARK_BBOX)},
    fitBoundsOptions: { padding: 24 },
    attributionControl: { compact: true },
  });
  ${traeRegistreringJs()}

  const send = (besked) => window.ReactNativeWebView?.postMessage(JSON.stringify(besked));
  const geojson = (features = []) => ({ type: 'FeatureCollection', features });
  const valgtFilter = (noegle) => ['==', ['get', 'noegle'], noegle ?? ''];
  const radiusMedValg = (noegle) => ['case', valgtFilter(noegle), punktRadius * 1.3, punktRadius];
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
        const daempede = [];
        for (const sted of besked.steder) {
          const features = sted.daempet ? daempede : almindelige;
          features.push({
            type: 'Feature', properties: sted, geometry: { type: 'Point', coordinates: [sted.lon, sted.lat] },
          });
        }
        map.getSource('steder').setData(geojson(almindelige));
        map.getSource('steder-daempede').setData(geojson(daempede));
        break;
      }
      case 'valgt':
        for (const lag of ['sted', 'sted-daempet']) {
          map.setPaintProperty(lag, 'circle-radius', radiusMedValg(besked.noegle));
        }
        for (const lag of ['stednavn', 'stednavn-daempet']) {
          map.setFilter(lag, valgtFilter(besked.noegle));
        }
        break;
      case 'placering':
        map.getSource('placering').setData(placeringGeojson(besked.her));
        break;
      case 'padding':
        bundPadding = Math.max(0, Math.min(besked.bund, map.getCanvas().clientHeight - 1));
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
    // Klyngeindekset stopper ved zoom 14. Ved sidste udfoldning kan punkterne stadig være for tætte at trykke på.
    const verdenPx = 512 * 2 ** KLYNGE_LOFT_ZOOM;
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
    if (map.isSourceLoaded('steder')) lag.push('sted', 'klynge');
    if (map.isSourceLoaded('steder-daempede')) lag.push('sted-daempet');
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
    // Synlige steder og klynger går forud for dæmpede: et dæmpet sted under en klynge må ikke vinde trykket.
    const daempet = (feature) => feature.layer?.id === 'sted-daempet' ? 1 : 0;
    const f = fund.sort((a, b) => daempet(a) - daempet(b) || afstandTilFinger(a) - afstandTilFinger(b))[0];
    if (!f) return;
    const { cluster_id, point_count, noegle } = f.properties;
    if (typeof noegle === 'string') {
      send({ t: 'stedTryk', noegle });
      return;
    }

    const kilde = map.getSource('steder');
    const version = stederVersion;
    const erAktuelt = () => version === stederVersion && trykNr === senesteTryk;
    let zoom;
    let blade;
    try {
      zoom = await kilde.getClusterExpansionZoom(cluster_id);
      if (!erAktuelt()) return;
      if (zoom >= KLYNGE_LOFT_ZOOM) blade = await kilde.getClusterLeaves(cluster_id, point_count, 0);
    } catch {
      return; // Klynge-id'et kan være udløbet under et filterskift.
    }
    if (!erAktuelt()) return;
    if (blade && (zoom > KLYNGE_LOFT_ZOOM || overlapperVedLoftet(blade))) {
      send({ t: 'klyngeTryk', noegler: blade.map(blad => blad.properties.noegle) });
    } else {
      map.easeTo({ center: f.geometry.coordinates, zoom, duration: VARIGHED });
    }
  }

  map.on('load', () => {
    map.addSource('steder', {
      type: 'geojson', data: geojson(), cluster: true, clusterRadius: 50, clusterMaxZoom: 14,
    });
    map.addSource('steder-daempede', { type: 'geojson', data: geojson(), cluster: false });
    map.addSource('placering', { type: 'geojson', data: geojson() });
    map.addLayer({ id: 'noejagtighed', type: 'fill', source: 'placering',
      filter: ['==', ['geometry-type'], 'Polygon'],
      paint: { 'fill-color': '${Colors.gold}', 'fill-opacity': 0.16 } });
    map.addLayer({ id: 'sted-daempet', type: 'circle', source: 'steder-daempede',
      paint: { 'circle-radius': radiusMedValg(null),
        'circle-color': ['case', ['==', ['get', 'omtrentlig'], 'alle'], 'transparent', '${Colors.inkMuted}'],
        'circle-opacity': 0.45, 'circle-stroke-width': 2,
        'circle-stroke-color': '${Colors.inkMuted}', 'circle-stroke-opacity': 0.45 } });
    map.addLayer({ id: 'klynge', type: 'circle', source: 'steder', filter: ['has', 'point_count'],
      paint: { 'circle-color': '${Colors.bordeaux}',
        'circle-radius': ['step', ['get', 'point_count'], 14, 5, 18, 20, 24] } });
    map.addLayer({ id: 'klyngetal', type: 'symbol', source: 'steder', filter: ['has', 'point_count'],
      layout: { ...kortskrift, 'text-field': '{point_count_abbreviated}', 'text-allow-overlap': true },
      paint: { 'text-color': '${Colors.onBordeaux}' } });

    const enkeltsted = ['!', ['has', 'point_count']];
    map.addLayer({ id: 'sted', type: 'circle', source: 'steder', filter: enkeltsted,
      paint: { 'circle-radius': radiusMedValg(null),
        'circle-color': ['case', ['==', ['get', 'omtrentlig'], 'alle'], 'transparent', stedfarve],
        'circle-stroke-width': 2, 'circle-stroke-color': stedfarve } });
    map.addLayer({ id: 'stedantal', type: 'symbol', source: 'steder', filter: enkeltsted,
      layout: { ...kortskrift, 'text-field': '{antal}', 'text-offset': [1.15, 0], 'text-anchor': 'left' },
      paint: tekstfarve });
    for (const [id, source] of [['stednavn', 'steder'], ['stednavn-daempet', 'steder-daempede']]) {
      map.addLayer({ id, type: 'symbol', source, filter: valgtFilter(null),
        layout: { ...kortskrift, 'text-field': '{navn}', 'text-offset': [0, -1.15], 'text-anchor': 'bottom',
          'text-size': 14, 'text-allow-overlap': true },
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
