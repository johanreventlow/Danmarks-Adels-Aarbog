// »Hvad er galt?« (#552, etape 2): panelet, »Ret« åbner ved siden af linjerne (et ark nederst på smalle skærme). Hvert svar har
// sin egen formular i svar/; et svar uden formular står som tekst, ikke som en knap, der intet gør.
import { useRef, useState } from 'react';
import type { RedaktionsLinje } from '@daa/core';
import { Link } from '../Link';
import { useModalFokus } from '../components/useModalFokus';
import { redaktionPersonPath } from '../data/nav';
import { T } from '../theme';
import { useSmalSkaerm } from '../useSmalSkaerm';
import type { SamletKontrakt } from './SamletPerson';
import type { Samlet } from './samletData';
import { LaestForkert, laesefejlLukket } from './svar/LaestForkert';
import { KNAP, LINK, NOTE } from './udseende';

/** `onGemt` kaldes, når svaret er gemt (aldrig i øvetilstand); siden henter selv personen igen. `onLuk` spørger ikke selv. */
export type SvarProps = { linje: RedaktionsLinje; samlet: Samlet; kontrakt: SamletKontrakt; onGemt: () => Promise<void>; onLuk: () => void };
/** `navn`: linjens navn, som det står ud for »Ret«. */
export type SvarFormularProps = SvarProps & {
  navn: string;
  genhentFejl: boolean; // siden kunne ikke hentes igen: det viste kan være forældet
};

type Svar = {
  id: string; titel: string;
  Formular?: (p: SvarFormularProps) => JSX.Element;
  lukket?: (p: SvarProps) => string | null; // grunden, når svaret ikke kan vælges på denne linje
  senere?: boolean;
};
const SVAR: Svar[] = [
  { id: 'laest-forkert', titel: 'Vi har læst bogen forkert', Formular: LaestForkert, lukket: laesefejlLukket },
  { id: 'bedre-oplysning', titel: 'Jeg har en bedre oplysning' },
  { id: 'forkert-sted', titel: 'Stedet er forkert' },
  { id: 'uenige', titel: 'Udgaverne er uenige', senere: true },
];

export function HvadErGalt(p: SvarFormularProps & { onGammel: (id: string) => void }) {
  const smal = useSmalSkaerm('(max-width: 767px)');
  const [valgt, setValgt] = useState<string | null>(null);
  const ref = useRef<HTMLDivElement>(null);
  const luk = () => p.kontrakt.forladSikkert(p.onLuk);
  useModalFokus(ref, { onEscape: luk, ikkeModal: !smal });
  const titel = `Ret: ${p.navn}`;
  const Formular = SVAR.find((s) => s.id === valgt)?.Formular;
  const gammelId = p.linje.maal[0]?.personId ?? p.samlet.gruppe.nyesteId;
  const ikkeBygget = SVAR.filter((s) => !s.Formular && !s.senere);
  return (
    <div ref={ref} role="dialog" aria-label={titel} aria-modal={smal || undefined}
      style={{ background: T.surfaceRaised, border: `1px solid ${T.lineStrong}`, padding: '14px 18px', fontSize: 14,
        ...(smal ? { position: 'fixed', left: 0, right: 0, bottom: 0, zIndex: 90, maxHeight: '60vh', overflowY: 'auto', borderRadius: '16px 16px 0 0', boxShadow: '0 -10px 30px rgba(0,0,0,.2)' }
          : { marginTop: 26, borderRadius: 12 }) }}>
      <div style={{ display: 'flex', alignItems: 'baseline', justifyContent: 'space-between', gap: 10 }}>
        <h2 style={{ margin: 0, fontFamily: T.serif, fontSize: 20, fontWeight: 600 }}>{titel}</h2>
        <button type="button" aria-label="Luk" onClick={luk} style={KNAP}>Luk</button>
      </div>
      <fieldset style={{ border: 0, margin: '10px 0 0', padding: 0 }}>
        <legend style={{ padding: 0, fontWeight: 600 }}>Hvad er galt?</legend>
        {SVAR.map((s) => {
          if (!s.Formular && !s.senere) return null;
          const grund = s.lukket?.(p) ?? null;
          const lukket = s.senere || grund !== null;
          return (
            <div key={s.id} style={{ marginTop: 7 }}>
              <label style={{ display: 'flex', gap: 8, color: lukket ? T.inkMuted : T.ink }}>
                <input type="radio" name="hvad-er-galt" checked={valgt === s.id} disabled={lukket}
                  onChange={() => p.kontrakt.forladSikkert(() => setValgt(s.id))} />
                {s.titel}
              </label>
              {s.senere && <div style={{ ...NOTE, marginLeft: 24 }}>Kommer senere</div>}
              {grund && <div style={{ ...NOTE, marginLeft: 24 }}>{grund}</div>}
            </div>
          );
        })}
      </fieldset>
      {Formular && <Formular navn={p.navn} genhentFejl={p.genhentFejl} linje={p.linje} samlet={p.samlet} kontrakt={p.kontrakt} onGemt={p.onGemt} onLuk={p.onLuk} />}
      <div style={{ marginTop: 14, paddingTop: 10, borderTop: `1px solid ${T.line}` }}>
        <div style={NOTE}>Rettes indtil videre i den gamle visning:</div>
        <ul style={{ margin: '4px 0 0', paddingLeft: 18, ...NOTE }}>
          {ikkeBygget.map((s) => <li key={s.id}>{s.titel}</li>)}
        </ul>
        <Link href={redaktionPersonPath(gammelId)} onNavigate={() => p.onGammel(gammelId)} style={LINK}>Åbn den gamle visning</Link>
      </div>
    </div>
  );
}
