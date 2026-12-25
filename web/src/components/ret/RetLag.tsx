// »Ret« på læsernes personside (#552, spec 2026-12-23 §6.2). Kun for redaktionen: filen hentes først, når kontakten slås til.
import { useId, useState, type CSSProperties } from 'react';
import { faktaTypeNavn, type UdgaveFaktaLinje } from '@daa/core';
import { Link } from '../../Link';
import { retAdresse, retVejForAfsnit } from '../../data/retAdresse';
import { T } from '../../theme';
import { useSmalSkaerm } from '../../useSmalSkaerm';

export type RetPlads =
  | { slags: 'fakta'; ider: string[]; navn: string; faktatype?: string }
  | { slags: 'relation'; ider: string[]; navn: string }
  | { slags: 'afsnit'; afsnit: Parameters<typeof retVejForAfsnit>[0]; id: string; navn: string }
  | { slags: 'beregnet'; kilder: { navn: string; ider: string[] }[]; forklaring: string; navn: string }
  | { slags: 'leveaar'; aar: string; linjer: UdgaveFaktaLinje[] };

/** De slags, redaktionens formularer kender (FELT_FAKTATYPE; en test holder dem ens uden at hente skrivelaget hertil). */
export const KENDTE_FAKTATYPER: ReadonlySet<string> = new Set(['navn', 'fødenavn', 'fødsel', 'død', 'titel', 'dåb', 'begravelse',
  'floruit', 'naturalisering', 'overhoved', 'dekoration', 'dødsårsag', 'klosterindgang', 'tilnavn', 'adling']);

const KNAP: CSSProperties = { display: 'inline-flex', alignItems: 'center', alignSelf: 'flex-start', fontFamily: T.sans, fontSize: 13, lineHeight: '18px', fontWeight: 600, color: T.bordeaux, background: 'none', border: 0, padding: 0, cursor: 'pointer', textDecoration: 'underline' };
const TEKST: CSSProperties = { alignSelf: 'flex-start', fontFamily: T.sans, fontSize: 12, color: T.inkMuted };

// Leveårene bygger på fødsels- og dødslinjerne; er de kun »nævnt«, på de daterede linjer.
function leveaar(aar: string, linjer: UdgaveFaktaLinje[]): Extract<RetPlads, { slags: 'beregnet' }> {
  const kilder = (med: (l: UdgaveFaktaLinje) => boolean) => linjer.filter((l) => l.factIds?.length && med(l))
    .map((l) => ({ navn: faktaTypeNavn(l.faktatype, {}), ider: l.factIds! }));
  const liv = kilder((l) => l.faktatype === 'fødsel' || l.faktatype === 'død');
  const naevnt = !liv.length && /^Nævn/.test(aar);
  return {
    slags: 'beregnet', navn: 'Leveår', kilder: naevnt ? kilder((l) => /\d{3}/.test(l.vaerdi)) : liv,
    forklaring: naevnt ? 'Årene er de første og sidste, personen er nævnt i.' : liv.length ? 'Årene bygger på:' : 'Årene står ikke på en linje på siden.',
  };
}

export default function RetKnap({ plads: valgtPlads, personId, udgave }: { plads: RetPlads; personId: string; udgave: string | null }) {
  const smal = useSmalSkaerm();
  // På telefon står ordet øverst i trykfladen, så det flugter med linjen ved siden af.
  const stil: CSSProperties = smal ? { ...KNAP, alignItems: 'flex-start', minHeight: 44, minWidth: 44 } : KNAP;
  const [aaben, setAaben] = useState(false);
  const boks = useId();
  const plads = valgtPlads.slags === 'leveaar' ? leveaar(valgtPlads.aar, valgtPlads.linjer) : valgtPlads;

  if (plads.slags === 'beregnet') {
    return (
      <span style={{ display: 'flex', flexDirection: 'column', gap: 4, alignItems: 'flex-start' }}>
        <button type="button" aria-label={`Hvor kommer det fra? ${plads.navn}`} aria-expanded={aaben} aria-controls={aaben ? boks : undefined} onClick={() => setAaben((a) => !a)} style={stil}>
          Hvor kommer det fra?
        </button>
        {aaben && (
          <span id={boks} style={{ display: 'flex', flexWrap: 'wrap', alignItems: smal ? 'flex-start' : 'center', gap: '4px 14px' }}>
            <span style={TEKST}>{plads.forklaring}</span>
            {plads.kilder.map((k) => <Link key={k.ider.join(',')} href={retAdresse(personId, { udgave, fakta: k.ider })} style={stil}>{k.navn}</Link>)}
          </span>
        )}
      </span>
    );
  }
  // Uden id'er eller formular fører »Ret« til den gamle skærm.
  const kendt = plads.slags === 'afsnit' || (plads.ider.length > 0 && !(plads.slags === 'fakta' && plads.faktatype && !KENDTE_FAKTATYPER.has(plads.faktatype)));
  if (plads.slags !== 'afsnit' && kendt) {
    const maal = plads.slags === 'fakta' ? { udgave, fakta: plads.ider } : { udgave, relation: plads.ider };
    return <Link href={retAdresse(personId, maal)} aria-label={`Ret ${plads.navn}`} style={stil}>Ret</Link>;
  }
  const vej = plads.slags === 'afsnit' ? retVejForAfsnit(plads.afsnit, plads.id) : retVejForAfsnit('anden-faktatype', personId);
  if (vej.vej === 'ikke-endnu' || (plads.slags === 'afsnit' && !plads.id)) return <span style={TEKST}>Kan ikke rettes endnu</span>;
  if (vej.vej === 'gammel' && smal) return <span style={TEKST}>Rettes på computer</span>;
  return <Link href={vej.href} aria-label={`Ret ${plads.navn}`} style={stil}>Ret</Link>;
}
