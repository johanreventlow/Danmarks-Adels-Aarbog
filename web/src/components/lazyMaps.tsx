// Delte lazy-kort-bindinger (review 27 P2 udtrukket videre ved W-K1-splittet): maplibre-gl
// (~276 KB gzip) skal IKKE i initial-bundlen — lazy-load kort-komponenterne, så de først
// trækkes ind når en visning der reelt bruger kort (DetailPanel/EstatesView/OverviewMapView)
// rammes. Ét sted for alle tre forbrugere, frem for at hver fil re-definerer sin egen binding.
// Hvert kort har sin egen fejlgrænse (#820, R38-01): uden WebGL, eller når kortfilen ikke kan hentes, står der en besked i
// kortets plads, og resten af siden bliver stående.
import { lazy, type ComponentType } from 'react';
import { KortfilFejl, KortGraense, kortflade } from './KortGraense';

export function kortMedGraense<P extends object>(hent: () => Promise<ComponentType<P>>, noegle: (p: P) => unknown): ComponentType<P> {
  const Kort = lazy(() => hent().then((k) => ({ default: k }), (e) => { throw new KortfilFejl(String(e)); })) as unknown as ComponentType<P>;
  return function KortMedGraense(props: P) {
    return <KortGraense noegle={noegle(props)}><Kort {...props} /></KortGraense>;
  };
}

export const GeoMap = kortMedGraense(() => import('./GeoMap').then((m) => m.GeoMap), (p) => p.points);
export const ExpandableMiniMap = kortMedGraense(() => import('./MapLightbox').then((m) => m.ExpandableMiniMap), (p) => p.points);
export const PlaceringsKort = kortMedGraense(() => import('./kortredaktoer/PlaceringsKort').then((m) => m.PlaceringsKort), (p) => p.center);

export const MapFallback = ({ height }: { height?: number | string }) => (
  <div style={{ ...kortflade, height: height ?? 160 }}>Indlæser kort…</div>
);
