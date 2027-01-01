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
import { gentjekFakta, raekkeForNyt } from '../samletData';
import { NOTE } from '../udseende';
import { UDEN_EVIDENS } from './beskeder';
import { kildebogensUdsagn, modsigerBogen } from './kildebogen';
import { BogenStaarMed } from './BogenStaarMed';
import { OplysningForm, type Skrevet, type Skrivemaal } from './OplysningForm';

/** Felterne, der kan tilføjes: dem, den gamle skærm kan oprette, og som hverken den nyeste række, en skjult linje eller en linje, der
 *  er redaktionens, har: den rettes fra sin linje. */
export function tilfoejbareFelter(a: { linjer: RedaktionsLinje[]; rows: PublicPersonFactRow[] }, nyesteId: string, grundlag: LaeserGrundlag | null, foedtISlaegten: boolean, datoId = nyesteId): string[] {
  const optaget = new Set(a.rows.filter((r) => String(r.person_id) === nyesteId || (String(r.person_id) === datoId && (r.faktatype === 'fødsel' || r.faktatype === 'død')))
    .map((r) => r.faktatype));
  for (const l of a.linjer) if (!optaget.has(l.faktatype) && ((l.redaktionens !== null && l.kunI === null) || laeserTekster(l, grundlag, foedtISlaegten).raaMaerke)) optaget.add(l.faktatype);
  // Navnet rettes, det tilføjes ikke. Et eget slægtsnavn har kun virkning for født i slægten.
  return [...FELT_DEFS, ...EKSTRA_FELT_DEFS].map(([felt]) => felt).filter((felt) => felt !== 'navn' && (foedtISlaegten || !felt.startsWith('slaegtsnavn')) && !optaget.has(FELT_FAKTATYPE[felt]));
}

// En bog kan nævne flere titler og ordener; de modsiger ikke hinanden.
const FLERE: ReadonlySet<string> = new Set(['titel', 'dekoration']);

export function Tilfoej(p: SideProps & { felter: string[] | null }) {
  const { samlet, kontrakt, alt } = p;
  const { nyesteId, ids } = samlet.gruppe;
  const [felt, setFelt] = useState<string | null>(null);
  const [valgNr, setValgNr] = useState(0);
  const kan = p.felter !== null; // null: fakta eller evidens kunne ikke hentes. Panelet bliver, så det skrevne kan læses.
  const felter = p.felter ?? [];
  const faktatype = felt && FELT_FAKTATYPE[felt];
  const raekkeId = raekkeForNyt(samlet, faktatype ?? '');
  const maal: Skrivemaal | null = kan && felt && faktatype && felter.includes(felt)
    ? { noegle: `opret:${felt}`, aftryk: felt, personId: raekkeId, felt, faktatype, gammel: null } : null;
  // Er den valgte kommet til imens, står den der stadig, så feltet ikke skifter af sig selv.
  const valgmuligheder = felt && !felter.includes(felt) ? [felt, ...felter] : felter;
  const nyesteHar = (type: string) => alt.rows.some((r) => String(r.person_id) === nyesteId && r.faktatype === type);
  const spaerretKilde = (k: KildeValg, skrevet: Skrevet): ReactNode => {
    if (!faktatype || FLERE.has(faktatype)) return null;
    const egne = kildebogensUdsagn(k, alt.rows.filter((r) => r.faktatype === faktatype));
    if (!modsigerBogen(egne, skrevet)) return null;
    return <BogenStaarMed p={p} bog={egne[0].source_label ?? 'Bogen'} raekke={egne[0]} />;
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
      {nyesteHar('dekoration') && (
        <div style={{ ...NOTE, marginTop: 6 }}>
          Endnu en orden tilføjes i <Link href={redaktionPersonPath(nyesteId)} onNavigate={() => p.onGammel(nyesteId)} style={{ color: 'inherit', fontWeight: 600 }}>den gamle visning</Link>.
        </div>
      )}
      {/* Den gamle visning kan heller ikke: dér får den titel, der er, kun en oplysning mere. */}
      {nyesteHar('titel') && <div style={{ ...NOTE, marginTop: 6 }}>Endnu en titel kan ikke tilføjes endnu.</div>}
      <div style={{ ...NOTE, marginTop: 6 }}>Den lægges på personen i {p.udgaveNavn(raekkeId) ?? 'den nyeste udgave'}.</div>
      {!kan && <p role="alert" style={{ ...NOTE, color: T.danger }}>{UDEN_EVIDENS}</p>}
      {kan && felt && !maal && <p role="alert" style={{ ...NOTE, color: T.danger }}>Personen har nu denne oplysning. Ret den fra dens linje.</p>}
      <OplysningForm {...p} maal={maal} valgNr={valgNr} titel="Tilføj oplysning" ugemt={{ noegle: 'samlet:ny:tilfoej', navn: 'Ny oplysning' }}
        tjek={(m) => gentjekFakta(ids, m.faktatype, alt.rows)} spaerretKilde={spaerretKilde} />
    </Panel>
  );
}
