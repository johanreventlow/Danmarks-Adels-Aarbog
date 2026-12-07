// Kortredaktøren (#602): detaljeret Protomaps-kort med trækbar nål, nabopunkter og søgering.
import maplibregl from 'maplibre-gl';
import 'maplibre-gl/dist/maplibre-gl.css';
import { useEffect, useRef, useState } from 'react';
import { T } from '../../theme';
import { kortValg } from '../kortValg';
import { registrerTraeMoenster } from '../traeMoenster';

const STILNOEGLE = 'daa.kortredaktoer.stil';
type Stil = 'standard' | 'daa';
const stilvalg = (stil: Stil) => kortValg('explorer', import.meta.env.VITE_PROTOMAPS_KEY, location.origin, stil);

function gemtStil(): Stil {
  try {
    return localStorage.getItem(STILNOEGLE) === 'daa' ? 'daa' : 'standard';
  } catch {
    return 'standard';
  }
}

type Punkt = { lat: number; lon: number };

const punktData = (punkter: Punkt[]) => ({
  type: 'FeatureCollection' as const,
  features: punkter.map((p) => ({ type: 'Feature' as const, properties: {}, geometry: { type: 'Point' as const, coordinates: [p.lon, p.lat] } })),
});

export function PlaceringsKort({ center, nål, naboer, onNål, fokus }: {
  center: [number, number] | null;
  nål: Punkt | null;
  naboer: Punkt[];
  onNål: (p: Punkt) => void;
  fokus?: Punkt | null;
}) {
  const [stil, setStil] = useState<Stil>(gemtStil);
  const containerRef = useRef<HTMLDivElement>(null);
  const mapRef = useRef<maplibregl.Map | null>(null);
  const markerRef = useRef<maplibregl.Marker | null>(null);
  const onNålRef = useRef(onNål);
  const naboerRef = useRef(naboer);
  const nålRef = useRef(nål);
  const fokusRef = useRef(fokus);
  const forsteCenter = useRef(true);
  useEffect(() => { onNålRef.current = onNål; naboerRef.current = naboer; nålRef.current = nål; fokusRef.current = fokus; });

  const tegnNaboer = () => {
    const kilde = mapRef.current?.getSource('naboer') as maplibregl.GeoJSONSource | undefined;
    kilde?.setData(punktData(naboerRef.current));
  };

  useEffect(() => {
    const container = containerRef.current;
    if (!container) return;
    const map = new maplibregl.Map({
      container,
      ...stilvalg(stil),
      center: center ?? [10, 55.5],
      zoom: center ? 9 : 5,
    });
    mapRef.current = map;
    map.addControl(new maplibregl.NavigationControl({ showCompass: false }), 'top-right');
    map.on('click', (e) => onNålRef.current({ lat: e.lngLat.lat, lon: e.lngLat.lng }));
    function tilfoejEgneLag(map: maplibregl.Map) {
      map.addSource('naboer', { type: 'geojson', data: punktData(naboerRef.current) });
      map.addLayer({
        id: 'naboer', type: 'circle', source: 'naboer',
        paint: { 'circle-radius': 4, 'circle-color': T.inkMuted, 'circle-opacity': 0.4 },
      });
      const p = fokusRef.current;
      map.addSource('fokus', { type: 'geojson', data: punktData(p ? [p] : []) });
      map.addLayer({
        id: 'fokus', type: 'circle', source: 'fokus',
        paint: { 'circle-radius': 14, 'circle-opacity': 0, 'circle-stroke-width': 2, 'circle-stroke-color': T.bordeaux, 'circle-stroke-opacity': 0.7 },
      });
    }
    map.on('style.load', () => tilfoejEgneLag(map));
    const afmeldTraeMoenster = registrerTraeMoenster(map);
    const observer = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(() => map.resize());
    observer?.observe(container);
    return () => {
      observer?.disconnect();
      afmeldTraeMoenster();
      markerRef.current = null;
      mapRef.current = null;
      map.remove();
    };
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

  useEffect(() => {
    const map = mapRef.current;
    const kilde = map?.getSource<maplibregl.GeoJSONSource>('fokus');
    kilde?.setData(punktData(fokus ? [fokus] : []));
    if (fokus) map?.flyTo({ center: [fokus.lon, fokus.lat], zoom: 16 });
  }, [fokus]);

  function skiftStil(nyStil: Stil) {
    const map = mapRef.current;
    if (!map || nyStil === stil) return;
    // En fuld stilindlæsning udløser style.load, så de egne lag genskabes.
    map.setStyle(stilvalg(nyStil).style, { diff: false });
    setStil(nyStil);
    try {
      localStorage.setItem(STILNOEGLE, nyStil);
    } catch {
      // Kortet kan stadig skifte stil, når browseren blokerer lokal lagring.
    }
  }

  return (
    <div style={{ position: 'relative', height: '100%', minHeight: 400, width: '100%' }}>
      <div ref={containerRef} data-testid="placerings-kort" style={{ height: '100%', minHeight: 400, boxSizing: 'border-box', width: '100%', borderRadius: 12, border: `1px solid ${T.line}`, overflow: 'hidden' }} />
      <div role="group" aria-label="Kortstil" style={{ position: 'absolute', top: 10, left: 10, zIndex: 1, display: 'flex', gap: 4 }}>
        {([['standard', 'Detaljekort'], ['daa', 'Læserens kort']] as const).map(([valg, label]) => (
          <button key={valg} type="button" aria-pressed={stil === valg} onClick={() => skiftStil(valg)}
            style={{
              cursor: 'pointer', padding: '6px 9px', borderRadius: 6, border: `1px solid ${T.lineStrong}`,
              background: stil === valg ? T.bordeaux : '#fff', color: stil === valg ? T.onBordeaux : T.ink,
            }}>
            {label}
          </button>
        ))}
      </div>
    </div>
  );
}
