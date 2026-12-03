// GeoMap — delt kort-komponent (godskort v1). MapLibre GL JS med DAA-kortstilen (@daa/map-style)
// på hostede Protomaps-fliser (nøgle: VITE_PROTOMAPS_KEY) og egen EB Garamond-skrift.
// mode='mini': lille, statisk (ingen zoom/pan) forhåndsvisning — til gods-/person-detaljer.
// mode='explorer': fuld interaktiv, klynget oversigt — til gods-/overbliks-lister.
import maplibregl from 'maplibre-gl';
import 'maplibre-gl/dist/maplibre-gl.css';
import { useEffect, useRef } from 'react';
import { boundsOf } from '@daa/core';
import { KORT_SKRIFTER, MINI_MAX_ZOOM } from '@daa/map-style';
import type { GeoPoint } from '../data/types';
import { T } from '../theme';
import { KortPynt } from './KortPynt';
import { kortPopupTekst } from './kortPopupTekst';
import { kortValg } from './kortValg';
import { registrerTraeMoenster } from './traeMoenster';

const KORT_FORKLARING = 'Hult punkt = omtrentlig placering';

let advaretOmNoegle = false;
function advarHvisNoegleMangler(noegle: string | undefined): void {
  if (!import.meta.env.PROD || advaretOmNoegle || (noegle ?? '').trim() !== '') return;
  advaretOmNoegle = true;
  console.warn('VITE_PROTOMAPS_KEY mangler i dette build: kortene viser kun papirfladen uden kortdata.');
}

export function GeoMap({
  points, mode = 'explorer', onPointPress, height, pynt,
}: {
  points: GeoPoint[];
  mode?: 'mini' | 'explorer';
  onPointPress?: (point: GeoPoint) => void;
  height?: number | string;
  /** Kortpynt (målestok, kompasrose, evt. kartouche). Ingen pynt uden prop. */
  pynt?: { kartouche?: string };
}) {
  const containerRef = useRef<HTMLDivElement>(null);
  const mapRef = useRef<maplibregl.Map | null>(null);
  const onPointPressRef = useRef(onPointPress);
  // Ref-opdatering SKAL ske i en effect, ikke under render (react-hooks/refs).
  useEffect(() => { onPointPressRef.current = onPointPress; });

  // Kort oprettes ÉN gang pr. mount — points-opdateringer sker via separat effect (data-kilde).
  useEffect(() => {
    if (!containerRef.current) return;
    advarHvisNoegleMangler(import.meta.env.VITE_PROTOMAPS_KEY);
    const map = new maplibregl.Map({
      container: containerRef.current,
      ...kortValg(mode, import.meta.env.VITE_PROTOMAPS_KEY, location.origin),
      center: [10, 55.5], // Danmark/Holsten — slægtens kerneområde
      zoom: 5,
    });
    mapRef.current = map;
    const ryddTrae = registrerTraeMoenster(map);
    if (mode === 'explorer') map.addControl(new maplibregl.NavigationControl({ showCompass: false }), 'top-right');
    if (pynt) map.addControl(new maplibregl.ScaleControl({ unit: 'metric' }), 'bottom-right');

    // Hover-tekst på enkeltpunkter (kort spor 2): stedets navn, type og om placeringen er omtrentlig/lånt.
    // setText (ikke setHTML): navnene kommer fra databasen.
    const popup = new maplibregl.Popup({ closeButton: false, closeOnClick: false, offset: 10 });

    map.on('load', () => {
      map.addSource('geo-points', {
        type: 'geojson',
        data: { type: 'FeatureCollection', features: [] },
        cluster: true, clusterRadius: 50, clusterMaxZoom: 14,
        // Kortets kildelinje: stedernes koordinater er hentet fra Wikidata (kort spor 2).
        attribution: 'Koordinater: Wikidata',
      });
      map.addLayer({
        id: 'clusters', type: 'circle', source: 'geo-points', filter: ['has', 'point_count'],
        paint: {
          'circle-color': T.bordeaux,
          'circle-opacity': 0.85,
          'circle-radius': ['step', ['get', 'point_count'], 14, 5, 18, 20, 24],
        },
      });
      map.addLayer({
        id: 'cluster-count', type: 'symbol', source: 'geo-points', filter: ['has', 'point_count'],
        layout: { 'text-field': '{point_count_abbreviated}', 'text-size': 11, 'text-font': [...KORT_SKRIFTER.normal] },
        paint: { 'text-color': '#fff' },
      });
      map.addLayer({
        id: 'unclustered-point', type: 'circle', source: 'geo-points', filter: ['!', ['has', 'point_count']],
        // Usikre punkter (omtrentlig eller lånt fra et overordnet sted) tegnes hule: kun bordeaux kant.
        paint: {
          'circle-color': ['case', ['get', 'omtrentlig'], 'rgba(0,0,0,0)', T.bordeaux], 'circle-radius': 7,
          'circle-stroke-width': 2, 'circle-stroke-color': ['case', ['get', 'omtrentlig'], T.bordeaux, T.surfaceRaised],
        },
      });

      map.on('click', 'clusters', (e) => {
        const feature = e.features?.[0];
        if (!feature) return;
        const clusterId = feature.properties?.cluster_id;
        const source = map.getSource('geo-points') as maplibregl.GeoJSONSource;
        source.getClusterExpansionZoom(clusterId).then((zoom) => {
          map.easeTo({ center: (feature.geometry as GeoJSON.Point).coordinates as [number, number], zoom });
        }).catch(() => {});
      });
      map.on('click', 'unclustered-point', (e) => {
        const feature = e.features?.[0];
        const raw = feature?.properties?.pointJson;
        if (raw && onPointPressRef.current) onPointPressRef.current(JSON.parse(raw));
      });
      ['clusters', 'unclustered-point'].forEach((layer) => {
        map.on('mouseenter', layer, () => { map.getCanvas().style.cursor = 'pointer'; });
        map.on('mouseleave', layer, () => { map.getCanvas().style.cursor = ''; });
      });
      // mousemove (ikke kun mouseenter): tekst og position følger det punkt, musen står på; mouseleave fjerner den.
      map.on('mousemove', 'unclustered-point', (e) => {
        const feature = e.features?.[0];
        const raw = feature?.properties?.pointJson;
        if (!feature || !raw) return;
        popup.setLngLat((feature.geometry as GeoJSON.Point).coordinates as [number, number])
          .setText(kortPopupTekst(JSON.parse(raw) as GeoPoint))
          .addTo(map);
      });
      map.on('mouseleave', 'unclustered-point', () => { popup.remove(); });
    });

    if (mode === 'mini') {
      map.scrollZoom.disable(); map.dragPan.disable(); map.dragRotate.disable();
      map.doubleClickZoom.disable(); map.touchZoomRotate.disable();
    }

    return () => { ryddTrae(); popup.remove(); map.remove(); mapRef.current = null; };
    // eslint-disable-next-line react-hooks/exhaustive-deps -- kortet genskabes bevidst ikke ved mode-skift
  }, []);

  // Data-opdatering: separat fra opsætning, så et nyt points-array ikke genskaber hele kortet.
  useEffect(() => {
    const map = mapRef.current;
    if (!map) return;
    const apply = () => {
      const source = map.getSource('geo-points') as maplibregl.GeoJSONSource | undefined;
      if (!source) return;
      source.setData({
        type: 'FeatureCollection',
        features: points.map((p) => ({
          type: 'Feature',
          geometry: { type: 'Point', coordinates: [p.lon, p.lat] },
          // omtrentlig som egen egenskab, så lagets paint-udtryk kan læse den; altid boolean (ældre punkter mangler feltet).
          properties: { pointJson: JSON.stringify(p), omtrentlig: p.omtrentlig === true },
        })),
      });
      const bounds = boundsOf(points);
      if (bounds) {
        map.fitBounds(
          [[bounds.minLon, bounds.minLat], [bounds.maxLon, bounds.maxLat]],
          // Minikortet stopper ved byniveau, så kobberstikket ses med omegn frem for gader (PE 2/12).
          { padding: mode === 'mini' ? 24 : 60, maxZoom: mode === 'mini' ? MINI_MAX_ZOOM : 15, duration: 0 },
        );
      }
    };
    if (map.isStyleLoaded()) apply(); else map.once('load', apply);
  }, [points, mode]);

  // Fast forklaring af de hule punkter (PE 3/12, valg c): vises kun, når mindst ét punkt er omtrentlig/lånt, og ikke i
  // minikortet (160 px, statisk), hvor teksten ville fylde mere end kortet kan bære.
  const visForklaring = mode !== 'mini' && points.some((p) => p.omtrentlig === true);

  return (
    <div
      style={{
        position: 'relative',
        height: height ?? (mode === 'mini' ? 160 : '100%'),
        width: '100%',
        borderRadius: 14,
        overflow: 'hidden',
        border: `1px solid ${T.line}`,
      }}
    >
      <div ref={containerRef} style={{ position: 'absolute', inset: 0 }} />
      {pynt && <KortPynt kartouche={pynt.kartouche} />}
      {visForklaring && (
        <div
          data-testid="kort-forklaring"
          style={{
            position: 'absolute', left: 12, bottom: 8, zIndex: 3, pointerEvents: 'none',
            background: 'rgba(248, 243, 230, 0.82)', color: T.inkSecondary, fontFamily: T.serif,
            fontSize: 11.5, lineHeight: 1.4, padding: '0 6px',
          }}
        >
          {KORT_FORKLARING}
        </div>
      )}
    </div>
  );
}
