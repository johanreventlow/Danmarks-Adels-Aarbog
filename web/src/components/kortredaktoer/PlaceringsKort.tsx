// Kortredaktøren (#602): kort hvor redaktøren klikker eller trækker en nål. Samme grundkort som GeoMap
// (kortValg), så ingen ny ekstern kilde. Naboer (andre stedes egne punkter) tegnes svagt.
import maplibregl from 'maplibre-gl';
import 'maplibre-gl/dist/maplibre-gl.css';
import { useEffect, useRef } from 'react';
import { T } from '../../theme';
import { kortValg } from '../kortValg';

type Punkt = { lat: number; lon: number };

const naboData = (naboer: Punkt[]) => ({
  type: 'FeatureCollection' as const,
  features: naboer.map((p) => ({ type: 'Feature' as const, properties: {}, geometry: { type: 'Point' as const, coordinates: [p.lon, p.lat] } })),
});

export function PlaceringsKort({ center, nål, naboer, onNål, height = 360 }: {
  center: [number, number] | null;
  nål: Punkt | null;
  naboer: Punkt[];
  onNål: (p: Punkt) => void;
  height?: number;
}) {
  const containerRef = useRef<HTMLDivElement>(null);
  const mapRef = useRef<maplibregl.Map | null>(null);
  const markerRef = useRef<maplibregl.Marker | null>(null);
  const onNålRef = useRef(onNål);
  const naboerRef = useRef(naboer);
  const nålRef = useRef(nål);
  const forsteCenter = useRef(true);
  useEffect(() => { onNålRef.current = onNål; naboerRef.current = naboer; nålRef.current = nål; });

  const tegnNaboer = () => {
    const kilde = mapRef.current?.getSource('naboer') as maplibregl.GeoJSONSource | undefined;
    kilde?.setData(naboData(naboerRef.current) as never);
  };

  useEffect(() => {
    if (!containerRef.current) return;
    const map = new maplibregl.Map({
      container: containerRef.current,
      ...kortValg('explorer', import.meta.env.VITE_PROTOMAPS_KEY, location.origin),
      center: center ?? [10, 55.5],
      zoom: center ? 9 : 5,
    });
    mapRef.current = map;
    map.addControl(new maplibregl.NavigationControl({ showCompass: false }), 'top-right');
    map.on('click', (e) => onNålRef.current({ lat: e.lngLat.lat, lon: e.lngLat.lng }));
    map.on('load', () => {
      map.addSource('naboer', { type: 'geojson', data: naboData(naboerRef.current) as never });
      map.addLayer({
        id: 'naboer', type: 'circle', source: 'naboer',
        paint: { 'circle-radius': 4, 'circle-color': T.inkMuted, 'circle-opacity': 0.4 },
      });
    });
    return () => { markerRef.current = null; mapRef.current = null; map.remove(); };
    // Kortet oprettes én gang; center/nål/naboer følges af effekterne nedenfor.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  // Kun når selve midtpunktet ændrer sig (ny række) — ikke ved nål-flyt, tastetryk eller nyt array med samme tal.
  const clon = center ? center[0] : null;
  const clat = center ? center[1] : null;
  useEffect(() => {
    const map = mapRef.current;
    if (!map) return;
    if (forsteCenter.current) { forsteCenter.current = false; return; }
    if (clon == null || clat == null) return;
    // Er der en nål, er redaktøren i gang med at zoome ind: behold zoom og flyt kun midten.
    // Uden nål (første visning af en række uden punkt) zoomes til niveau 9.
    if (nålRef.current) map.easeTo({ center: [clon, clat] });
    else map.easeTo({ center: [clon, clat], zoom: 9 });
  }, [clon, clat]);

  useEffect(() => {
    const map = mapRef.current;
    if (!map) return;
    if (!nål) { markerRef.current?.remove(); markerRef.current = null; return; }
    if (!markerRef.current) {
      const m = new maplibregl.Marker({ draggable: true, color: T.bordeaux }).setLngLat([nål.lon, nål.lat]).addTo(map);
      m.on('dragend', () => { const p = m.getLngLat(); onNålRef.current({ lat: p.lat, lon: p.lng }); });
      markerRef.current = m;
    } else {
      markerRef.current.setLngLat([nål.lon, nål.lat]);
    }
  }, [nål]);

  useEffect(tegnNaboer, [naboer]);

  return <div ref={containerRef} data-testid="placerings-kort" style={{ height, width: '100%', borderRadius: 12, border: `1px solid ${T.line}`, overflow: 'hidden' }} />;
}
