// Fejlgrænsen om hvert kort (#820, R38-01): uden WebGL, eller når kortfilen ikke kan hentes, står der en besked i kortets
// plads, og resten af siden bliver stående.
import { Component, type ErrorInfo, type ReactNode } from 'react';
import { T } from '../theme';

export const kortflade = { width: '100%', borderRadius: 14, border: `1px solid ${T.line}`, background: T.surfaceGround, display: 'flex', alignItems: 'center', justifyContent: 'center', fontSize: 13, color: T.inkMuted } as const;

// En kalder kan give et nyt array med de samme punkter ved hver gengivelse (besiddelsens side). Det er samme kort, og et
// kort, der fejlede, skal ikke startes forfra hver gang.
const sammeNoegle = (a: unknown, b: unknown) => a === b
  || (Array.isArray(a) && Array.isArray(b) && a.length === b.length && a.every((v, i) => v === b[i]));

// Kortfilen kunne ikke hentes (nettet, eller en ny udgivelse har fjernet den). Browseren husker fejlen: Chrome henter ikke
// samme kodefil igen, før siden genindlæses (målt 22/12), så et nyt forsøg herfra ville altid fejle.
export class KortfilFejl extends Error {}

export class KortGraense extends Component<{ noegle: unknown; children: ReactNode }, { fejl: Error | null }> {
  state: { fejl: Error | null } = { fejl: null };
  static getDerivedStateFromError(fejl: Error) { return { fejl }; }
  componentDidCatch(error: Error, info: ErrorInfo) { console.error('[kort]', error, info.componentStack); }
  // Nye punkter er et nyt kort (næste person): fejlen fra det forrige må ikke følge med.
  componentDidUpdate(foer: { noegle: unknown }) { if (this.state.fejl && !sammeNoegle(foer.noegle, this.props.noegle)) this.setState({ fejl: null }); }
  render() {
    if (!this.state.fejl) return this.props.children;
    // Kun uden WebGL er der intet at gøre; ved alt andet kan en genindlæsning hjælpe.
    const udenWebgl = /webgl/i.test(this.state.fejl.message);
    const tekst = udenWebgl ? 'Kortet kan ikke vises i denne browser.'
      : this.state.fejl instanceof KortfilFejl ? 'Kortet kunne ikke hentes.' : 'Kortet kunne ikke vises.';
    return (
      <div role="note" style={{ ...kortflade, minHeight: 160, height: '100%', boxSizing: 'border-box', flexDirection: 'column', gap: 4, padding: 16 }}>
        <span>{tekst}</span>
        {!udenWebgl && (
          <button type="button" onClick={() => window.location.reload()}
            style={{ font: 'inherit', fontWeight: 600, color: T.bordeaux, background: 'none', border: 0, padding: 8, cursor: 'pointer', textDecoration: 'underline' }}>
            Genindlæs siden
          </button>
        )}
      </div>
    );
  }
}
