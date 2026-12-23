// »Jeg har en bedre oplysning« (#552): en ny påstand med kilde. Bogens ord bliver stående. Rammer den valgte påstand, eller, for
// fødsel og død, som kun den ældre bog har, et nyt faktum på den nyeste udgaves person.
import { useEffect, useState, type ReactNode } from 'react';
import { erLaesefejl, maalForBedreOplysning, type BedreMaal, type Rettemaal } from '@daa/core';
import type { KildeValg } from '../../components/KildeFelt';
import { Link } from '../../Link';
import { redaktionPersonPath } from '../../data/nav';
import { DATE_FELT } from '../../data/redaktionWrite';
import { harEgetDatofelt } from '../../components/DatoHint';
import type { SvarFormularProps, SvarProps } from '../HvadErGalt';
import { faktaAftryk, feltForFaktatype, gentjekFakta, gentjekValg } from '../samletData';
import { NOTE } from '../udseende';
import { UDEN_EVIDENS } from './beskeder';
import { faktumLukket } from './LaestForkert';
import { erSkilt, OplysningForm, type Skrevet, type Skrivemaal } from './OplysningForm';

const LUKKET = {
  egen: ['Det er redaktionens egen oplysning.', 'Ret den i den gamle visning.'],
  omstridt: ['Oplysningen er omstridt.', 'Ret den i den gamle visning.'],
  'uden-valg': ['Der er ikke valgt en oplysning.', 'Ret den i den gamle visning.'],
  'findes-paa-nyeste': ['Den nyeste udgave har allerede oplysningen.', 'Se den i den gamle visning.'],
} as const;

function GammelVej({ tekst, link, personId, onGammel }: { tekst: string; link: string; personId: string; onGammel: (id: string) => void }) {
  return <>{tekst} <Link href={redaktionPersonPath(personId)} onNavigate={() => onGammel(personId)} style={{ color: 'inherit', fontWeight: 600 }}>{link}</Link></>;
}

function lukketGrund(m: BedreMaal, p: SvarProps, factId?: string): ReactNode {
  if (p.samlet.evidens === null) return UDEN_EVIDENS; // uden den kan redaktionens egne ikke kendes fra bogens
  if (m.slags !== 'lukket') return null;
  const personId = m.grund === 'findes-paa-nyeste' ? p.samlet.gruppe.nyesteId
    : (p.linje.maal.find((x) => (factId ? x.factId === factId : m.grund === 'egen' ? x.egen : x.spaerret === m.grund)) ?? p.linje.maal[0])?.personId ?? p.samlet.gruppe.nyesteId;
  const [tekst, link] = LUKKET[m.grund];
  return <GammelVej tekst={tekst} link={link} personId={personId} onGammel={p.onGammel} />;
}

export const bedreLukket = (p: SvarProps): ReactNode => lukketGrund(maalForBedreOplysning(p.linje, p.samlet.gruppe.nyesteId, p.alt), p);

function skrivemaal(m: BedreMaal, { alt }: SvarProps, faktatype: string): Skrivemaal | null {
  const felt = feltForFaktatype(faktatype);
  if (!felt) return null;
  if (m.slags === 'opret') {
    return { noegle: `opret:${faktatype}`, aftryk: faktaAftryk(alt.rows, faktatype), personId: m.personId, felt, faktatype, gammel: null };
  }
  if (m.slags !== 'ret') return null;
  const gammel = alt.rows.find((r) => String(r.fact_id) === m.factId && String(r.assertion_id) === m.assertionId);
  return gammel ? { noegle: `ret:${m.factId}`, aftryk: JSON.stringify([m.factId, m.assertionId, gammel.vaerdi_tekst, gammel.date_raw]), personId: m.personId, felt, faktatype, gammel } : null;
}

export function BedreOplysning(p: SvarFormularProps) {
  const { linje, samlet, alt, kontrakt } = p;
  const { nyesteId, ids } = samlet.gruppe;
  const [valgt, setValgt] = useState<string | null>(null);
  const [valgNr, setValgNr] = useState(0);
  const [noegle] = useState(() => `samlet:${linje.maal[0]?.factId}:bedre-oplysning`);
  // Først uden valget: et faktum, der ikke længere er på linjen, må aldrig nå reglen.
  const uden = maalForBedreOplysning(linje, nyesteId, alt);
  const kandidater = uden.slags === 'vaelg' ? [...new Map(uden.maal.map((m) => [m.factId, m])).values()] : [];
  const gyldig = valgt !== null && kandidater.some((m) => m.factId === valgt) ? valgt : null;
  useEffect(() => { if (valgt !== null && gyldig === null) setValgt(null); }, [valgt, gyldig]);
  const bedre = gyldig ? maalForBedreOplysning(linje, nyesteId, alt, gyldig) : uden;
  const lukket = lukketGrund(bedre, p, gyldig ?? undefined);
  const maal = lukket === null ? skrivemaal(bedre, p, linje.faktatype) : null;

  const vaelg = (factId: string) => {
    const skift = () => { setValgt(factId); setValgNr((n) => n + 1); };
    if (maal) kontrakt.forladSikkert(skift); else skift(); // uden et mål er der intet at forlade: det skrevne følger med
  };
  const navne = kandidater.map((m) => `${m.udgave?.label ?? 'Uden udgave'}: ${m.valgtVaerdi ?? 'ingen værdi'}`);
  const maalNavn = (i: number) => (navne.filter((n) => n === navne[i]).length > 1 ? `${navne[i]} (nr. ${navne.slice(0, i + 1).filter((n) => n === navne[i]).length})` : navne[i]);

  // Bogens egen oplysning, når kilden er den bog selv og »bogens ord«: så er den gamle læsning forkert.
  const laesefejlFor = (k: KildeValg): string | null => {
    if (bedre.slags === 'ret') return erLaesefejl(k, bedre.udgave) ? bedre.factId : null;
    return bedre.slags === 'opret' ? linje.maal.find((m: Rettemaal) => erLaesefejl(k, m.udgave))?.factId ?? null : null;
  };
  const vedKilde = (k: KildeValg, skrevet: Skrevet): boolean => {
    const factId = laesefejlFor(k);
    if (!factId || !maal || faktumLukket(p, factId) !== null) return false;
    const toFelter = harEgetDatofelt(maal.felt, erSkilt(maal));
    const start = maal.gammel;
    const nyVaerdi = skrevet.vaerdi !== (start?.vaerdi_tekst ?? start?.date_raw ?? '');
    const nyDato = toFelter && skrevet.dato !== (start?.date_raw ?? '');
    // Kun det ændrede: resten er bogens nuværende tekst, som den anden formular selv henter.
    const tekst = nyVaerdi ? skrevet.vaerdi : '';
    p.onLaesefejl({ factId, tekst, dato: toFelter ? (nyDato ? skrevet.dato : '') : DATE_FELT.has(maal.felt) ? tekst : null, form: nyDato ? 'dato' : toFelter && nyVaerdi ? 'tekst' : null });
    return true;
  };
  const spaerretKilde = (k: KildeValg): ReactNode => {
    const factId = laesefejlFor(k);
    if (!factId) return null;
    const grund = faktumLukket(p, factId);
    return grund === null ? 'Det er bogens egne ord, så det er en læsefejl. Vælg »Vi har læst bogen forkert«.'
      : <GammelVej tekst={`Det er bogens egne ord, så det er en læsefejl. ${grund}.`} link="Ret den i den gamle visning." personId={maal?.personId ?? nyesteId} onGammel={p.onGammel} />;
  };

  return (
    <div style={{ marginTop: 12 }}>
      <div style={NOTE}>Tilføjer din oplysning med kilde. Bogens ord bliver stående.</div>
      {lukket && <p role="alert" style={NOTE}>{lukket}</p>}
      {kandidater.length > 0 && (
        <fieldset style={{ border: 0, margin: '10px 0 0', padding: 0 }}>
          <legend style={{ padding: 0, fontWeight: 600 }}>Hvilken oplysning gælder det?</legend>
          {kandidater.map((m, i) => (
            <label key={m.factId} style={{ display: 'flex', gap: 8, marginTop: 6 }}>
              <input type="radio" name="bedre-maal" checked={m.factId === gyldig} onChange={() => vaelg(m.factId)} />
              {maalNavn(i)}
            </label>
          ))}
        </fieldset>
      )}
      {maal && bedre.slags === 'opret' && (
        <div style={{ ...NOTE, marginTop: 6 }}>Den lægges på personen i {p.udgaveNavn(nyesteId) ?? 'den nyeste udgave'}, som ikke har den i dag.</div>
      )}
      <OplysningForm {...p} maal={maal} valgNr={valgNr} titel="Bedre oplysning" ugemt={{ noegle, navn: `Bedre oplysning om ${p.navn.toLocaleLowerCase('da-DK')}` }}
        tjek={(m) => (m.gammel ? gentjekValg({ personId: m.personId, factId: String(m.gammel.fact_id), valgtAssertionId: String(m.gammel.assertion_id) })
          : gentjekFakta(ids, m.faktatype, alt.rows))}
        vedKilde={vedKilde} spaerretKilde={spaerretKilde} />
    </div>
  );
}
