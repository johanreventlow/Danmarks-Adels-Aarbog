import { GODSER_MAX_ZOOM, KORT_LAG, LANDSDEL_MAX_ZOOM } from '@daa/core';
import { daaKortStil, KLYNGE_MAX_ZOOM, KLYNGE_RADIUS_PX, KORT_SKRIFTER, protomapsKilde, SKYGGE_ID, skyggeLag } from '@daa/map-style';
import { Colors, NavigationSize } from '../../theme/tokens';
import {
  indlejr, KORT_FORKLARING, KORT_FORKLARING_SKYGGE, KORT_GLYPHS, MAPLIBRE_TAGS, MINITEGN_OFFSET, seglRegistreringJs, traeRegistreringJs,
} from '../geoMapHtml';
import { DANMARK_BBOX, KLYNGE_LOFT_ZOOM, MAKS_VAABEN } from './daaKortProtokol';

// Overblikkets klynger er større end de almindelige, så der højst står en håndfuld på en telefon.
const OVERBLIK_RADIUS_PX = 70;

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
  // Et tal på kortet er altid antal steder; hvor meget der er på ét sted, står i arket (decisions.md 2027-01-02).
  const LANDSDEL_MAX = ${LANDSDEL_MAX_ZOOM};
  const GODSER_MAX = ${GODSER_MAX_ZOOM};
  // Lagene, der tegner alt; under overblikket venter de, til man er tæt på. Skyggen har sin egen grænse (SKYGGE_MIN_ZOOM).
  const ALT_LAG = ['kort-graa', 'kort-klynger', 'kort-steder', ...KORT_LAG.map((l) => 'kort-minitegn-' + l)];
  // Våbnene over stederne: billedets navn er »vaaben-<version>-« og ét tegn pr. plads, så slægter på samme sted står side om side.
  const VAABEN = ${indlejr(Array.from({ length: MAKS_VAABEN }, (_, i) => `v${i}`))};
  const VAABEN_PX = 22;
  const vaabenBillede = (v) => ['concat', 'vaaben-' + v + '-', ...VAABEN.map((p) => ['case', ['boolean', ['get', p], false], '1', '0'])];
  const antalVaaben = ['+', ...VAABEN.map((p) => ['case', ['boolean', ['get', p], false], 1, 0])];
  let vaaben = [];
  let vaabenVersion = 0;
  const klyngeTekst = (visTal) => visTal ? ['to-string', ['get', 'point_count']] : '';
  const seglBillede = ['concat', 'segl-', ['get', 'art'], '-', ['get', 'variant']];
  const erSamlet = ['==', ['get', 'art'], 'samlet'];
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

  function tegnVaaben(id) {
    const [, v, flag] = id.split('-');
    const valgte = Number(v) === vaabenVersion ? vaaben.filter((_, i) => flag[i] === '1') : [];
    if (valgte.length === 0) return;
    // Et billede, der endnu hentes, tegnes ved et senere kald; kortet spørger igen, når laget genberegnes.
    Promise.all(valgte.map((x) => x.billede)).then((billeder) => {
      if (Number(v) !== vaabenVersion || map.hasImage(id)) return;
      const px = VAABEN_PX * 2;
      const c = document.createElement('canvas');
      c.width = px * billeder.length; c.height = px;
      const g = c.getContext('2d');
      billeder.forEach((img, i) => {
        if (img) {
          const skala = Math.min(px / img.width, px / img.height);
          g.drawImage(img, i * px + (px - img.width * skala) / 2, (px - img.height * skala) / 2, img.width * skala, img.height * skala);
          return;
        }
        g.fillStyle = '${Colors.surfaceRaised}'; g.strokeStyle = '${Colors.bordeaux}'; g.lineWidth = 2;
        g.beginPath(); g.arc((i + 0.5) * px, px / 2, px / 2 - 2, 0, 2 * Math.PI); g.fill(); g.stroke();
        g.fillStyle = '${Colors.ink}'; g.font = '24px Georgia, serif'; g.textAlign = 'center'; g.textBaseline = 'middle';
        g.fillText((valgte[i].navn || '?')[0], (i + 0.5) * px, px / 2 + 1);
      });
      map.addImage(id, g.getImageData(0, 0, c.width, px), { pixelRatio: 2 });
    });
  }
  map.on('styleimagemissing', ({ id }) => { if (id.startsWith('vaaben-')) tegnVaaben(id); });
  // crossOrigin: uden den må billedet ikke læses tilbage fra lærredet. Kan det ikke hentes, står bogstavet.
  const hentBillede = (uri) => uri ? new Promise((klar) => {
    const img = new Image();
    img.crossOrigin = 'anonymous';
    img.onload = () => klar(img);
    img.onerror = () => klar(null);
    img.src = uri;
  }) : Promise.resolve(null);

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

  // Alle slægter begynder roligt: ét tal pr. landsdel, så få store klynger, og først tæt på alle steder.
  function visOverblik(overblik, almindelige) {
    const landsdele = overblik ? overblik.landsdele : [];
    map.getSource('kort-landsdele').setData(geojson(landsdele.map(({ lat, lon, ...resten }) => ({
      type: 'Feature', properties: resten, geometry: { type: 'Point', coordinates: [lon, lat] },
    }))));
    map.getSource('kort-mellem').setData(geojson(!overblik ? []
      : overblik.kunGodser ? almindelige.filter((f) => f.properties.l_gods) : almindelige));
    map.setFilter('kort-graa-mellem', overblik ? (overblik.kunGodser ? ['get', 'l_gods'] : ['has', 'noegle']) : ['literal', false]);
    for (const lag of ALT_LAG) map.setLayerZoomRange(lag, overblik ? GODSER_MAX : 0, 24);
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
          type: 'Feature', properties: {}, geometry: { type: 'Point', coordinates: [s.lon, s.lat] },
        }))));
        opdaterForklaring();
        map.getSource('kort-steder').setData(geojson(almindelige));
        map.getSource('kort-graa').setData(geojson(graa));
        visOverblik(besked.overblik, almindelige);
        break;
      }
      case 'vaaben':
        vaaben = besked.vaaben.slice(0, VAABEN.length).map(({ navn, uri }) => ({ navn, billede: hentBillede(uri) }));
        vaabenVersion += 1;
        map.setLayoutProperty('kort-vaaben', 'icon-image', vaabenBillede(vaabenVersion));
        map.setLayoutProperty('kort-vaaben', 'visibility', vaaben.length ? 'visible' : 'none');
        break;
      case 'valgt':
        for (const lag of ['kort-steder', 'kort-graa', 'kort-mellem', 'kort-graa-mellem']) {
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
        const tilpas = { padding: kant, maxZoom: KLYNGE_LOFT_ZOOM };
        const kamera = typeof besked.minZoom === 'number' ? map.cameraForBounds(besked.bbox, tilpas) : null;
        if (kamera) map.easeTo({ ...kamera, zoom: Math.max(kamera.zoom, besked.minZoom), duration: VARIGHED });
        else map.fitBounds(besked.bbox, { ...tilpas, duration: VARIGHED });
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
    if (map.isSourceLoaded('kort-graa')) lag.push('kort-graa', 'kort-graa-mellem');
    if (map.isSourceLoaded('kort-landsdele')) lag.push('kort-landsdele');
    if (map.isSourceLoaded('kort-mellem')) lag.push('kort-mellem', 'kort-mellem-klynger');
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
    const graa = (feature) => ['kort-graa', 'kort-graa-mellem'].includes(feature.layer?.id) ? 1 : 0;
    const f = fund.sort((a, b) => graa(a) - graa(b) || afstandTilFinger(a) - afstandTilFinger(b))[0];
    if (!f) return;
    const { cluster_id, point_count, noegle } = f.properties;
    if (f.layer?.id === 'kort-landsdele') {
      send({ t: 'landsdelTryk', id: f.properties.id });
      return;
    }
    if (typeof noegle === 'string') {
      send({ t: 'stedTryk', noegle });
      return;
    }

    const kilde = map.getSource(f.layer?.id === 'kort-mellem-klynger' ? 'kort-mellem' : 'kort-steder');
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
      // En klynge bærer våbnene for alle sine steder.
      clusterProperties: Object.fromEntries(VAABEN.map((p) => [p, ['any', ['boolean', ['get', p], false]]])),
    });
    map.addSource('kort-graa', { type: 'geojson', data: geojson(), cluster: false });
    map.addSource('kort-landsdele', { type: 'geojson', data: geojson() });
    map.addSource('kort-mellem', {
      type: 'geojson', data: geojson(), cluster: true, clusterRadius: ${OVERBLIK_RADIUS_PX}, clusterMaxZoom: ${Math.floor(GODSER_MAX_ZOOM)},
    });
    map.addSource('placering', { type: 'geojson', data: geojson() });
    map.addSource('${SKYGGE_ID}', { type: 'geojson', data: geojson(), cluster: false });
    // Bløde skygger under usikre steder, under alle andre lag og ikke i trykkets lagliste.
    map.addLayer(${indlejr(skyggeLag(Colors.bordeaux))});
    map.addLayer({ id: 'noejagtighed', type: 'fill', source: 'placering',
      filter: ['==', ['geometry-type'], 'Polygon'],
      paint: { 'fill-color': '${Colors.gold}', 'fill-opacity': 0.16 } });
    // Grå steder under klynger og steder, så et gråt sted aldrig skygger for et synligt.
    map.addLayer({ id: 'kort-graa', type: 'symbol', source: 'kort-graa',
      layout: { 'icon-image': seglBillede, 'icon-size': storrelseMedValg(null), ...OVERLAP } });
    // Under stedernes tegn, så et våben aldrig dækker naboens tal. Steder, hvor flere slægter mødes, kommer først, når pladsen er trang.
    map.addLayer({ id: 'kort-vaaben', type: 'symbol', source: 'kort-steder', filter: ['>', antalVaaben, 0],
      layout: { visibility: 'none', 'icon-image': vaabenBillede(0), 'icon-anchor': 'bottom', 'icon-offset': [0, -13],
        'symbol-sort-key': ['-', antalVaaben], 'icon-size': ['case', ['>', antalVaaben, 1], 1.2, 1] } });
    map.addLayer({ id: 'kort-klynger', type: 'symbol', source: 'kort-steder', filter: ['has', 'point_count'],
      layout: { 'icon-image': 'segl-samlet-fuld', 'text-field': klyngeTekst(true), ...kortskrift, 'text-size': 12, ...OVERLAP },
      paint: { 'text-color': '#fff' } });
    map.addLayer({ id: 'kort-steder', type: 'symbol', source: 'kort-steder', filter: ['!', ['has', 'point_count']],
      layout: { 'icon-image': seglBillede, 'icon-size': storrelseMedValg(null), ...OVERLAP } });
    for (const lag of KORT_LAG) {
      map.addLayer({ id: 'kort-minitegn-' + lag, type: 'symbol', source: 'kort-steder',
        filter: ['all', ['==', ['get', 'art'], 'samlet'], ['get', 'l_' + lag]],
        layout: { 'icon-image': 'minitegn-' + lag, 'icon-offset': MINITEGN_OFFSET[lag], ...OVERLAP } });
    }
    const mellem = { minzoom: LANDSDEL_MAX, maxzoom: GODSER_MAX };
    map.addLayer({ id: 'kort-graa-mellem', type: 'symbol', source: 'kort-graa', ...mellem, filter: ['literal', false],
      layout: { 'icon-image': seglBillede, 'icon-size': storrelseMedValg(null), ...OVERLAP } });
    map.addLayer({ id: 'kort-mellem-klynger', type: 'symbol', source: 'kort-mellem', ...mellem, filter: ['has', 'point_count'],
      layout: { 'icon-image': 'segl-samlet-fuld', 'text-field': klyngeTekst(true), ...kortskrift, 'text-size': 12, ...OVERLAP },
      paint: { 'text-color': '#fff' } });
    map.addLayer({ id: 'kort-mellem', type: 'symbol', source: 'kort-mellem', ...mellem, filter: ['!', ['has', 'point_count']],
      layout: { 'icon-image': seglBillede, 'icon-size': storrelseMedValg(null), ...OVERLAP } });
    // Navnet står under tallet, men Nordsjællands over det, så det ikke dækker Sjællands tal.
    const nord = ['==', ['get', 'id'], 'nordsjaelland'];
    map.addLayer({ id: 'kort-landsdelsnavne', type: 'symbol', source: 'kort-landsdele', maxzoom: LANDSDEL_MAX,
      layout: { ...kortskrift, 'text-field': '{navn}', 'text-size': 12, 'text-max-width': 8, 'text-anchor': ['case', nord, 'bottom', 'top'],
        'text-offset': ['case', nord, ['literal', [0, -1.5]], ['literal', [0, 1.5]]] },
      paint: tekstfarve });
    map.addLayer({ id: 'kort-landsdele', type: 'symbol', source: 'kort-landsdele', maxzoom: LANDSDEL_MAX,
      layout: { 'icon-image': 'segl-samlet-fuld', 'icon-size': 1.3, 'text-field': ['to-string', ['get', 'antal']], ...kortskrift, 'text-size': 13, ...OVERLAP },
      paint: { 'text-color': '#fff' } });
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
