// Delte lazy-kort-bindinger (review 27 P2 udtrukket videre ved W-K1-splittet): maplibre-gl
// (~276 KB gzip) skal IKKE i initial-bundlen — lazy-load kort-komponenterne, så de først
// trækkes ind når en visning der reelt bruger kort (DetailPanel/EstatesView/OverviewMapView)
// rammes. Ét sted for alle tre forbrugere, frem for at hver fil re-definerer sin egen binding.
// Hvert kort har sin egen fejlgrænse (#820, R38-01): uden WebGL, eller når kortfilen ikke kan hentes, står der en besked i
// kortets plads, og resten af siden bliver stående.
import { Component, lazy, type ComponentType, type ErrorInfo, type ReactNode } from 'react';
import { T } from '../theme';

const flade = { width: '100%', borderRadius: 14, border: `1px solid ${T.line}`, background: T.surfaceGround, display: 'flex', alignItems: 'center', justifyContent: 'center', fontSize: 13, color: T.inkMuted } as const;

// Kortfilen kunne ikke hentes (nettet, eller en ny udgivelse har fjernet den). Browseren husker fejlen: Chrome henter ikke
// samme kodefil igen, før siden genindlæses (målt 22/12), så et nyt forsøg herfra ville altid fejle.
class KortfilFejl extends Error {}

class KortGraense extends Component<{ noegle: unknown; children: ReactNode }, { fejl: Error | null }> {
  state: { fejl: Error | null } = { fejl: null };
  static getDerivedStateFromError(fejl: Error) { return { fejl }; }
  componentDidCatch(error: Error, info: ErrorInfo) { console.error('[kort]', error, info.componentStack); }
  // Nye punkter er et nyt kort (næste person): fejlen fra det forrige må ikke følge med.
  componentDidUpdate(foer: { noegle: unknown }) { if (this.state.fejl && foer.noegle !== this.props.noegle) this.setState({ fejl: null }); }
  render() {
    if (!this.state.fejl) return this.props.children;
    const filMangler = this.state.fejl instanceof KortfilFejl;
    return (
      <div role="note" style={{ ...flade, minHeight: 160, height: '100%', boxSizing: 'border-box', flexDirection: 'column', gap: 4, padding: 16 }}>
        <span>{filMangler ? 'Kortet kunne ikke hentes.' : 'Kortet kan ikke vises i denne browser.'}</span>
        {filMangler && (
          <button type="button" onClick={() => window.location.reload()}
            style={{ font: 'inherit', fontWeight: 600, color: T.bordeaux, background: 'none', border: 0, padding: 8, cursor: 'pointer', textDecoration: 'underline' }}>
            Genindlæs siden
          </button>
        )}
      </div>
    );
  }
}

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
  <div style={{ ...flade, height: height ?? 160 }}>Indlæser kort…</div>
);
