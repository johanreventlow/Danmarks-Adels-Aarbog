// review 27 R3: mangler helt — uden en ErrorBoundary giver en render-crash en hvid, tavs
// skærm. Fanger crashes i renderet træ (Folgesvend OG Redaktion) og viser en redaktionelt
// stilet fallback i stedet, med en genindlæs-knap som eneste vej ud (svarer til app'ens
// hard-reload-recovery andre steder, fx før R2's "Prøv igen").
import { Component, type ErrorInfo, type ReactNode } from 'react';
import { meldFejl } from '../fejlmelding';
import { T } from '../theme';

type Props = { children: ReactNode };
type State = { error: Error | null };

export class ErrorBoundary extends Component<Props, State> {
  state: State = { error: null };

  static getDerivedStateFromError(error: Error): State {
    return { error };
  }

  // Tilbage og Frem fører væk fra siden, der fejlede; vis den nye side i stedet for fejlen (#820, R38-01).
  nulstil = () => { if (this.state.error) this.setState({ error: null }); };
  componentDidMount() { window.addEventListener('popstate', this.nulstil); }
  componentWillUnmount() { window.removeEventListener('popstate', this.nulstil); }

  componentDidCatch(error: Error, info: ErrorInfo) {
    console.error('[errorboundary]', error, info.componentStack);
    meldFejl('side', error);
  }

  render() {
    if (!this.state.error) return this.props.children;
    return (
      <div style={{ minHeight: '100vh', background: T.surfaceGround, display: 'flex', alignItems: 'center', justifyContent: 'center', padding: 24, fontFamily: T.sans }}>
        <div style={{ maxWidth: 420, background: T.surfaceRaised, borderRadius: 16, border: '1px solid #cabfa9', padding: '32px 28px', textAlign: 'center' }}>
          <div style={{ fontFamily: T.serif, fontSize: 22, fontWeight: 600, color: T.bordeaux, marginBottom: 12 }}>Noget gik galt.</div>
          <div style={{ color: T.inkMuted, fontSize: 14, marginBottom: 20 }}>
            Siden stødte på en uventet fejl. Prøv at genindlæse.
          </div>
          <button
            onClick={() => window.location.reload()}
            style={{ background: T.bordeaux, color: T.onBordeaux, border: 'none', borderRadius: 10, padding: '10px 22px', fontFamily: T.sans, fontSize: 15, fontWeight: 600, cursor: 'pointer' }}
          >
            Genindlæs siden
          </button>
          {/* Fejldetaljer kun under udvikling; læseren får forklaringen ovenfor, og fejlen ligger i konsollen. */}
          {import.meta.env.DEV && (
            <details style={{ marginTop: 18, textAlign: 'left', fontSize: 13, color: T.inkMuted }}>
              <summary style={{ cursor: 'pointer' }}>Fejldetaljer</summary>
              <pre style={{ whiteSpace: 'pre-wrap', wordBreak: 'break-word' }}>{this.state.error.message}</pre>
            </details>
          )}
        </div>
      </div>
    );
  }
}
