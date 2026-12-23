// »Hvad er galt?« (#552, etape 2): svarene, »Ret« åbner ved siden af linjerne. Hvert svar har sin egen formular i svar/; et svar
// uden formular står som tekst, ikke som en knap, der intet gør.
import { useEffect, useRef, useState, type ReactNode } from 'react';
import type { PublicPersonFactRow, RedaktionsLinje } from '@daa/core';
import { Link } from '../Link';
import { redaktionPersonPath } from '../data/nav';
import type { LaesefejlForm } from '../data/ocrPaastand';
import { T } from '../theme';
import type { LaeserGrundlag } from './laeserneSer';
import { Panel } from './Panel';
import type { SamletKontrakt } from './SamletPerson';
import type { Samlet } from './samletData';
import { BedreOplysning, bedreLukket } from './svar/BedreOplysning';
import { LaestForkert, laesefejlLukket } from './svar/LaestForkert';
import { LINK, NOTE } from './udseende';

/** Det, siden giver enhver formular. `onGemt` kaldes, når svaret er gemt (aldrig i øvetilstand); siden henter selv personen igen.
 *  `onLuk` spørger ikke selv. */
export type SideProps = {
  samlet: Samlet; kontrakt: SamletKontrakt; onGemt: () => Promise<void>; onLuk: () => void;
  /** Alle personens linjer og rækker, også når siden kun viser én udgave. */
  alt: { linjer: RedaktionsLinje[]; rows: PublicPersonFactRow[] };
  grundlag: LaeserGrundlag | null; // personen, som gæster får den; null = de kan ikke se den
  udgaveNavn: (personId: string) => string | null;
  vistUdgave: string | null; // den ene udgave, siden viser; null = Samlet
  genhentFejl: boolean; // siden kunne ikke hentes igen: det viste kan være forældet
  genhent: () => void;
  /** Skriver på kvitteringen, om leveårene ændrede sig, når personen er hentet igen. */
  maalLeveaar: (suppler: (tekst: string) => void) => void;
  onGammel: (id: string) => void;
  onRetLinje: (l: RedaktionsLinje) => void; // åbner »Ret« på linjen i Samlet; spørger selv om det ugemte
  navnPaa: (l: RedaktionsLinje) => string;
};
export type SvarProps = SideProps & { linje: RedaktionsLinje };
/** Det ændrede, når »bedre oplysning« viser sig at være en læsefejl. */
export type Medbragt = { factId: string; tekst: string; dato: string | null; form: LaesefejlForm | null };
/** `navn`: linjens navn, som det står ud for »Ret«. */
export type SvarFormularProps = SvarProps & { navn: string; medbragt: Medbragt | null; onLaesefejl: (m: Medbragt) => void };

type Svar = {
  id: string; titel: string;
  Formular?: (p: SvarFormularProps) => JSX.Element;
  lukket?: (p: SvarProps) => ReactNode; // grunden, når svaret ikke kan vælges på denne linje; ellers null
  senere?: boolean;
};
const SVAR: Svar[] = [
  { id: 'laest-forkert', titel: 'Vi har læst bogen forkert', Formular: LaestForkert, lukket: laesefejlLukket },
  { id: 'bedre-oplysning', titel: 'Jeg har en bedre oplysning', Formular: BedreOplysning, lukket: bedreLukket },
  { id: 'forkert-sted', titel: 'Stedet er forkert' },
  { id: 'uenige', titel: 'Udgaverne er uenige', senere: true },
];

export function HvadErGalt({ navn, ...p }: SvarProps & { navn: string }) {
  const [valgt, setValgt] = useState<string | null>(null);
  const [medbragt, setMedbragt] = useState<Medbragt | null>(null);
  // Skiftede formularen selv svar, er feltet med fokus væk: fokus går til det svar, der nu er valgt.
  const valgtKnap = useRef<HTMLInputElement>(null);
  useEffect(() => { if (medbragt) valgtKnap.current?.focus(); }, [medbragt]);
  const Formular = SVAR.find((s) => s.id === valgt)?.Formular;
  const gammelId = p.linje.maal[0]?.personId ?? p.samlet.gruppe.nyesteId;
  const ikkeBygget = SVAR.filter((s) => !s.Formular && !s.senere);
  return (
    <Panel titel={`Ret: ${navn}`} onLuk={() => p.kontrakt.forladSikkert(p.onLuk)}>
      <fieldset style={{ border: 0, margin: '10px 0 0', padding: 0 }}>
        <legend style={{ padding: 0, fontWeight: 600 }}>Hvad er galt?</legend>
        {SVAR.map((s) => {
          if (!s.Formular && !s.senere) return null;
          const grund = s.lukket?.(p) ?? null;
          const lukket = s.senere || grund !== null;
          return (
            <div key={s.id} style={{ marginTop: 7 }}>
              <label style={{ display: 'flex', gap: 8, color: lukket ? T.inkMuted : T.ink }}>
                <input ref={valgt === s.id ? valgtKnap : undefined} type="radio" name="hvad-er-galt" checked={valgt === s.id} disabled={lukket}
                  onChange={() => p.kontrakt.forladSikkert(() => { setMedbragt(null); setValgt(s.id); })} />
                {s.titel}
              </label>
              {s.senere && <div style={{ ...NOTE, marginLeft: 24 }}>Kommer senere</div>}
              {grund && valgt !== s.id && <div style={{ ...NOTE, marginLeft: 24 }}>{grund}</div>}
            </div>
          );
        })}
      </fieldset>
      {Formular && <Formular {...p} navn={navn} medbragt={medbragt} onLaesefejl={(m) => { setMedbragt(m); setValgt('laest-forkert'); }} />}
      <div style={{ marginTop: 14, paddingTop: 10, borderTop: `1px solid ${T.line}` }}>
        <div style={NOTE}>Rettes indtil videre i den gamle visning:</div>
        <ul style={{ margin: '4px 0 0', paddingLeft: 18, ...NOTE }}>
          {ikkeBygget.map((s) => <li key={s.id}>{s.titel}</li>)}
        </ul>
        <Link href={redaktionPersonPath(gammelId)} onNavigate={() => p.onGammel(gammelId)} style={LINK}>Åbn den gamle visning</Link>
      </div>
    </Panel>
  );
}
