// MIDLERTIDIG (#627): skydere til at finde slørets størrelse og tydelighed på preview. Fjernes før merge.
import type maplibregl from 'maplibre-gl';
import { useEffect, useState, type RefObject } from 'react';
import { SKYGGE_ID } from '@daa/map-style';

export const VIS_SLOER_PROEVE = typeof window !== 'undefined'
  && window.location.hostname === 'daa-kort-preview.vercel.app';

export function SloerProeve({ mapRef }: { mapRef: RefObject<maplibregl.Map | null> }) {
  const [r13, setR13] = useState(80);
  const [r17, setR17] = useState(120);
  const [opacity, setOpacity] = useState(0.55);
  const [fraZoom, setFraZoom] = useState(11);
  const [bloed, setBloed] = useState(0.8);
  const [klyngeTil, setKlyngeTil] = useState(11);
  const [klyngeRadius, setKlyngeRadius] = useState(30);
  const [zoom, setZoom] = useState<number | null>(null);
  const [map, setMap] = useState<maplibregl.Map | null>(null);

  // Barnets effekt kører før forælderens, så kortet findes ikke endnu ved første effekt: vent på det.
  useEffect(() => {
    if (map) return;
    const t = window.setInterval(() => { if (mapRef.current) setMap(mapRef.current); }, 200);
    return () => window.clearInterval(t);
  }, [map, mapRef]);

  useEffect(() => {
    if (!map) return;
    const anvend = () => {
      if (!map.getLayer(SKYGGE_ID)) return;
      map.setPaintProperty(SKYGGE_ID, 'circle-radius', ['interpolate', ['linear'], ['zoom'], 13, r13, 17, r17]);
      map.setPaintProperty(SKYGGE_ID, 'circle-opacity', opacity);
      map.setPaintProperty(SKYGGE_ID, 'circle-blur', bloed);
      map.setLayerZoomRange(SKYGGE_ID, fraZoom, 24);
    };
    const zoomet = () => setZoom(map.getZoom());
    anvend();
    zoomet();
    map.on('styledata', anvend);
    map.on('zoom', zoomet);
    return () => { map.off('styledata', anvend); map.off('zoom', zoomet); };
  }, [map, r13, r17, opacity, bloed, fraZoom]);

  // Klyngerne ligger på kildens indstillinger; kilden findes først efter kortets 'load'.
  useEffect(() => {
    if (!map) return;
    const klyng = () => {
      const kilde = map.getSource('kort-steder') as maplibregl.GeoJSONSource | undefined;
      kilde?.setClusterOptions({ cluster: true, clusterMaxZoom: klyngeTil, clusterRadius: klyngeRadius });
    };
    if (map.getSource('kort-steder')) klyng();
    else map.once('load', klyng);
    return () => { map.off('load', klyng); };
  }, [map, klyngeTil, klyngeRadius]);

  const raekke = (navn: string, v: number, min: number, max: number, trin: number, saet: (n: number) => void) => (
    <label style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
      <span style={{ width: 92 }}>{navn}</span>
      <input type="range" min={min} max={max} step={trin} value={v} onChange={(e) => saet(Number(e.target.value))} />
      <span style={{ width: 34, textAlign: 'right' }}>{v}</span>
    </label>
  );

  return (
    <div
      style={{
        position: 'absolute', right: 12, bottom: 32, zIndex: 5, background: 'rgba(251,248,241,0.95)',
        border: '1px solid rgba(34,31,26,0.2)', borderRadius: 8, padding: '6px 10px', fontSize: 12, fontFamily: 'monospace',
      }}
    >
      <div style={{ marginBottom: 4 }}>Slør-prøve · zoom {zoom == null ? '–' : zoom.toFixed(1)}</div>
      {raekke('klynger til zoom', klyngeTil, 4, 16, 1, setKlyngeTil)}
      {raekke('klyngeradius', klyngeRadius, 10, 80, 1, setKlyngeRadius)}
      {raekke('slør fra zoom', fraZoom, 6, 16, 1, setFraZoom)}
      {raekke('radius z13', r13, 10, 200, 1, setR13)}
      {raekke('radius z17', r17, 10, 300, 1, setR17)}
      {raekke('tydelighed', opacity, 0.1, 0.9, 0.05, setOpacity)}
      {raekke('blødhed', bloed, 0, 1, 0.05, setBloed)}
    </div>
  );
}
