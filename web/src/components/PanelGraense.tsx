// Fejlgrænsen om ét panel (#860, R39-11): en fejl i panelet må ikke fjerne resten af siden og dermed ugemt tekst.
// En fejlgrænse fanger kun fejl i komponenter under sig. Webredaktionens paneler er funktioner, der ellers kaldes i den
// store komponent selv; giv dem som `tegn`, så de kaldes her under. Kort har deres egen (KortGraense).
import { Component, type ErrorInfo, type ReactNode } from 'react';
import { meldFejl } from '../fejlmelding';
import { T } from '../theme';

type Props = {
  navn: string; // står i beskeden: »Familie« kunne ikke vises
  noegle?: unknown; // et nyt indhold (næste person, et andet vindue): fejlen fra det forrige må ikke følge med
  onLuk?: () => void; // et vindue uden plads i siden: beskeden lægges nederst, og »Luk« lukker selve vinduet
  skriver?: boolean; // vinduet gemmer selv: et nyt forsøg kunne gemme to gange, så der tilbydes kun »Luk«
  visning?: (proevIgen: () => void) => ReactNode; // i stedet for standardbeskeden
  tegn?: () => ReactNode;
  children?: ReactNode;
};

const Tegn = ({ tegn }: { tegn: () => ReactNode }) => <>{tegn()}</>;
const knap = { font: 'inherit', fontWeight: 600, color: T.bordeaux, background: 'none', border: 0, padding: 0, cursor: 'pointer', textDecoration: 'underline' } as const;
const boks = { display: 'flex', flexWrap: 'wrap', alignSelf: 'flex-start', maxWidth: 420, boxSizing: 'border-box', gap: '4px 14px', margin: '12px 0', padding: '12px 14px', background: T.surfaceRaised, border: `1px solid ${T.bordeaux}`, borderRadius: 10, fontFamily: T.sans, fontSize: 14, lineHeight: '20px', color: T.ink } as const;

export class PanelGraense extends Component<Props, { fejl: boolean }> {
  state = { fejl: false };
  static getDerivedStateFromError() { return { fejl: true }; }
  componentDidCatch(error: Error, info: ErrorInfo) { console.error(`[panel] ${this.props.navn}`, error, info.componentStack); meldFejl('panel', error); }
  componentDidUpdate(foer: Props) { if (this.state.fejl && !Object.is(foer.noegle, this.props.noegle)) this.proevIgen(); }
  proevIgen = () => this.setState({ fejl: false });
  render() {
    const { navn, onLuk, skriver, visning, tegn, children } = this.props;
    if (!this.state.fejl) return tegn ? <Tegn tegn={tegn} /> : children;
    if (visning) return visning(this.proevIgen);
    return (
      <div role="alert" style={onLuk ? { ...boks, position: 'fixed', bottom: 24, left: '50%', transform: 'translateX(-50%)', zIndex: 200, margin: 0 } : boks}>
        <span>»{navn}« kunne ikke vises. {skriver ? 'Var du ved at gemme, så kontrollér, om ændringen er gemt.' : 'Resten af siden virker stadig.'}</span>
        {!skriver && <button type="button" onClick={this.proevIgen} style={knap}>Prøv igen</button>}
        {onLuk && <button type="button" onClick={() => { onLuk(); this.proevIgen(); }} style={knap}>Luk</button>}
      </div>
    );
  }
}
