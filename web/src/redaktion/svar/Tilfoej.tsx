// »Tilføj« (#552): en oplysning, personen ikke har. Den lægges altid på den nyeste udgaves person som et nyt faktum (red_opret_fakta).
import { useState, type ReactNode } from 'react';
import type { PublicPersonFactRow, RedaktionsLinje } from '@daa/core';
import type { KildeValg } from '../../components/KildeFelt';
import { redaktionPersonPath } from '../../data/nav';
import { EKSTRA_FELT_DEFS, FELT_DEFS, feltEtiket } from '../../data/redaktionFelter';
import { FELT_FAKTATYPE } from '../../data/redaktionWrite';
import { Link } from '../../Link';
import { T } from '../../theme';
import type { SideProps } from '../HvadErGalt';
import { laeserTekster, type LaeserGrundlag } from '../laeserneSer';
import { Panel } from '../Panel';
import { gentjekFakta, rettemaalMedEvidens } from '../samletData';
import { LINK, LINKKNAP, NOTE } from '../udseende';
import { UDEN_EVIDENS } from './beskeder';
import { bogensEgne, modsigerBogen, tekstAf } from './bogensEgne';
import { OplysningForm, type Skrevet, type Skrivemaal } from './OplysningForm';

/** Felterne, der kan tilføjes: dem, den gamle skærm kan oprette, og som hverken den nyeste række eller en skjult linje har. */
export function tilfoejbareFelter(a: { linjer: RedaktionsLinje[]; rows: PublicPersonFactRow[] }, nyesteId: string, grundlag: LaeserGrundlag | null, foedtISlaegten: boolean): string[] {
  const optaget = new Set(a.rows.filter((r) => String(r.person_id) === nyesteId).map((r) => r.faktatype));
  for (const l of a.linjer) if (!optaget.has(l.faktatype) && (!l.visesForLaesere || laeserTekster(l, grundlag, foedtISlaegten).raaMaerke)) optaget.add(l.faktatype);
  // Navnet rettes, det tilføjes ikke.
  return [...FELT_DEFS, ...EKSTRA_FELT_DEFS].map(([felt]) => felt).filter((felt) => felt !== 'navn' && !optaget.has(FELT_FAKTATYPE[felt]));
}

// En bog kan nævne flere titler og ordener; de modsiger ikke hinanden.
const FLERE: ReadonlySet<string> = new Set(['titel', 'dekoration']);

export function Tilfoej(p: SideProps & { felter: string[] | null; onRetLinje: (l: RedaktionsLinje, navn: string) => void; navnPaa: (l: RedaktionsLinje) => string }) {
  const { samlet, kontrakt, alt } = p;
  const { nyesteId, ids } = samlet.gruppe;
  const [felt, setFelt] = useState<string | null>(null);
  const [valgNr, setValgNr] = useState(0);
  const kan = p.felter !== null; // null: fakta eller evidens kunne ikke hentes. Panelet bliver, så det skrevne kan læses.
  const felter = p.felter ?? [];
  const faktatype = felt && FELT_FAKTATYPE[felt];
  const maal: Skrivemaal | null = kan && felt && faktatype && felter.includes(felt)
    ? { noegle: `opret:${felt}`, aftryk: felt, personId: nyesteId, felt, faktatype, gammel: null } : null;
  // Er den valgte kommet til imens, står den der stadig, så feltet ikke skifter af sig selv.
  const valgmuligheder = felt && !felter.includes(felt) ? [felt, ...felter] : felter;
  const harOrden = alt.rows.some((r) => String(r.person_id) === nyesteId && r.faktatype === 'dekoration');
  const spaerretKilde = (k: KildeValg, skrevet: Skrevet): ReactNode => {
    if (!faktatype || FLERE.has(faktatype)) return null;
    const egne = bogensEgne(k, alt.rows.filter((r) => r.faktatype === faktatype));
    if (!modsigerBogen(egne, skrevet)) return null;
    const linje = alt.linjer.find((l) => l.maal.some((m) => m.factId === String(egne[0].fact_id)));
    const kanRettes = linje !== undefined && rettemaalMedEvidens(linje, samlet.evidens).length > 0;
    const personId = String(egne[0].person_id);
    return (
      <>
        {egne[0].source_label ?? 'Bogen'} står allerede med {tekstAf(egne[0])}. Er det læst forkert, så ret det dér.{' '}
        {kanRettes ? <button type="button" onClick={() => p.onRetLinje(linje, p.navnPaa(linje))} style={LINKKNAP}>Ret linjen »{p.navnPaa(linje)}«</button>
          : <Link href={redaktionPersonPath(personId)} onNavigate={() => p.onGammel(personId)} style={LINK}>Åbn den gamle visning</Link>}
      </>
    );
  };
  return (
    <Panel titel="Tilføj en oplysning" onLuk={() => kontrakt.forladSikkert(p.onLuk)}>
      <label style={{ display: 'block', marginTop: 10, fontWeight: 600 }}>
        Hvad vil du tilføje?
        <select value={felt ?? ''} onChange={(e) => { setFelt(e.target.value || null); setValgNr((n) => n + 1); }}
          style={{ display: 'block', marginTop: 4, font: 'inherit', fontWeight: 400, padding: '6px 9px', border: `1px solid ${T.lineStrong}`, borderRadius: 7 }}>
          <option value="">Vælg …</option>
          {valgmuligheder.map((f) => <option key={f} value={f}>{feltEtiket(f)}</option>)}
        </select>
      </label>
      {harOrden && (
        <div style={{ ...NOTE, marginTop: 6 }}>
          Endnu en orden tilføjes i <Link href={redaktionPersonPath(nyesteId)} onNavigate={() => p.onGammel(nyesteId)} style={{ color: 'inherit', fontWeight: 600 }}>den gamle visning</Link>.
        </div>
      )}
      <div style={{ ...NOTE, marginTop: 6 }}>Den lægges på personen i {p.udgaveNavn(nyesteId) ?? 'den nyeste udgave'}.</div>
      {!kan && <p role="alert" style={{ ...NOTE, color: T.danger }}>{UDEN_EVIDENS}</p>}
      {kan && felt && !maal && <p role="alert" style={{ ...NOTE, color: T.danger }}>Personen har nu denne oplysning. Ret den fra dens linje.</p>}
      <OplysningForm {...p} maal={maal} valgNr={valgNr} titel="Tilføj oplysning" ugemt={{ noegle: 'samlet:ny:tilfoej', navn: 'Ny oplysning' }}
        tjek={(m) => gentjekFakta(ids, m.faktatype, alt.rows)} spaerretKilde={spaerretKilde} />
    </Panel>
  );
}
