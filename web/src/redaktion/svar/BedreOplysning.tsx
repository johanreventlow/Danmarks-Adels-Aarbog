// »Jeg har en bedre oplysning« (#552): en ny påstand med kilde. Bogens ord bliver stående; redaktørens
// eget svar afløses. Rammer den valgte påstand, eller, for fødsel og død, som kun den ældre bog har, et nyt faktum på den nyeste
// udgaves person.
import { useEffect, useState, type ReactNode } from 'react';
import { erLaesefejl, maalForBedreOplysning, type BedreMaal, type PublicPersonFactRow, type Rettemaal } from '@daa/core';
import type { KildeValg } from '../../components/KildeFelt';
import { Link } from '../../Link';
import { redaktionPersonPath } from '../../data/nav';
import { DATE_FELT } from '../../data/redaktionWrite';
import { harEgetDatofelt } from '../../components/DatoHint';
import type { SvarFormularProps, SvarProps } from '../HvadErGalt';
import { erBogensOrd, faktaAftryk, feltForFaktatype, gentjekFakta, gentjekValg, raekkeForNyt, rettemaalMedEvidens } from '../samletData';
import { LINKKNAP, NOTE } from '../udseende';
import { UDEN_EVIDENS } from './beskeder';
import { kildebogensUdsagn, modsigerBogen, tekstAf } from './kildebogen';
import { BogenStaarMed } from './BogenStaarMed';
import { EGEN, EGEN_SOM_BOGENS, faktumLukket } from './LaestForkert';
import { erSkilt, OplysningForm, type Skrevet, type Skrivemaal } from './OplysningForm';

export const LUKKET = {
  omstridt: ['Oplysningen er omstridt.', 'Ret den i den gamle visning.'],
  'uden-valg': ['Der er ikke valgt en oplysning.', 'Ret den i den gamle visning.'],
  'findes-paa-nyeste': ['Den nyeste udgave har allerede oplysningen.', 'Se den i den gamle visning.'],
} as const;

function GammelVej({ tekst, link, personId, onGammel }: { tekst: string; link: string; personId: string; onGammel: (id: string) => void }) {
  return <>{tekst} <Link href={redaktionPersonPath(personId)} onNavigate={() => onGammel(personId)} style={{ color: 'inherit', fontWeight: 600 }}>{link}</Link></>;
}

function lukketGrund(m: BedreMaal, p: SvarProps, factId?: string): ReactNode {
  if (p.samlet.evidens === null) return UDEN_EVIDENS; // uden den kan redaktionens egne ikke kendes fra bogens
  if (m.slags !== 'lukket') {
    // Intet er spærret, men der er heller intet at skrive på: sig det frem for at vise en formular uden felter.
    if (m.slags === 'vaelg' ? feltForFaktatype(p.linje.faktatype) : skrivemaal(m, p, p.linje.faktatype)) return null;
    const id = m.slags === 'vaelg' ? p.linje.maal[0]?.personId ?? p.samlet.gruppe.nyesteId : m.personId;
    return <GammelVej tekst="Oplysningen kan ikke rettes her." link="Ret den i den gamle visning." personId={id} onGammel={p.onGammel} />;
  }
  const personId = m.grund === 'findes-paa-nyeste' ? raekkeForNyt(p.samlet, p.linje.faktatype)
    : (p.linje.maal.find((x) => (factId ? x.factId === factId : x.spaerret === m.grund)) ?? p.linje.maal[0])?.personId ?? p.samlet.gruppe.nyesteId;
  const [tekst, link] = LUKKET[m.grund];
  return <GammelVej tekst={tekst} link={link} personId={personId} onGammel={p.onGammel} />;
}

export const bedreLukket = (p: SvarProps): ReactNode => lukketGrund(maalForBedreOplysning(p.linje, raekkeForNyt(p.samlet, p.linje.faktatype), p.alt), p);

function skrivemaal(m: BedreMaal, { alt, samlet }: SvarProps, faktatype: string): Skrivemaal | null {
  const felt = feltForFaktatype(faktatype);
  if (!felt) return null;
  if (m.slags === 'opret') {
    return { noegle: `opret:${faktatype}`, aftryk: faktaAftryk(alt.rows, faktatype), personId: m.personId, felt, faktatype, gammel: null };
  }
  if (m.slags !== 'ret') return null;
  const gammel = alt.rows.find((r) => String(r.fact_id) === m.factId && String(r.assertion_id) === m.assertionId);
  if (!gammel) return null;
  // Bærer redaktørens egen påstand en bogs egne ord, bliver den stående: databasen sletter dem aldrig.
  const bogensOrd = m.erstatEgen && samlet.evidens?.get(m.personId)?.some((f) => f.oplysninger.some((o) => String(o.assertionId) === m.assertionId && erBogensOrd(o)));
  return { noegle: `ret:${m.factId}`, aftryk: JSON.stringify([m.factId, m.assertionId, gammel.vaerdi_tekst, gammel.date_raw, bogensOrd]), personId: m.personId, felt, faktatype, gammel,
    ...(m.erstatEgen ? { egen: bogensOrd ? 'bogens-ord' as const : 'afloeses' as const } : {}) };
}

export function BedreOplysning(p: SvarFormularProps) {
  const { linje, samlet, alt, kontrakt } = p;
  const { ids } = samlet.gruppe;
  const raekkeId = raekkeForNyt(samlet, linje.faktatype);
  const [valgt, setValgt] = useState<string | null>(null);
  const [valgNr, setValgNr] = useState(0);
  const [noegle] = useState(() => `samlet:${linje.maal[0]?.factId}:bedre-oplysning`);
  // Først uden valget: et faktum, der ikke længere er på linjen, må aldrig nå reglen.
  const uden = maalForBedreOplysning(linje, raekkeId, alt);
  const kandidater = uden.slags === 'vaelg' ? [...new Map(uden.maal.map((m) => [m.factId, m])).values()] : [];
  const gyldig = valgt !== null && kandidater.some((m) => m.factId === valgt) ? valgt : null;
  useEffect(() => { if (valgt !== null && gyldig === null) setValgt(null); }, [valgt, gyldig]);
  const bedre = gyldig ? maalForBedreOplysning(linje, raekkeId, alt, gyldig) : uden;
  const lukket = lukketGrund(bedre, p, gyldig ?? undefined);
  const maal = lukket === null ? skrivemaal(bedre, p, linje.faktatype) : null;

  const vaelg = (factId: string) => {
    const skift = () => { setValgt(factId); setValgNr((n) => n + 1); };
    if (maal) kontrakt.forladSikkert(skift); else skift(); // uden et mål er der intet at forlade: det skrevne følger med
  };
  const navne = kandidater.map((m) => `${m.udgave?.label ?? 'Uden udgave'}: ${m.valgtVaerdi ?? 'ingen værdi'}`);
  const maalNavn = (i: number) => (navne.filter((n) => n === navne[i]).length > 1 ? `${navne[i]} (nr. ${navne.slice(0, i + 1).filter((n) => n === navne[i]).length})` : navne[i]);

  // Står målet ikke på den viste linje, siges det, hvilken bogs oplysning der rettes.
  const paaLinjen = bedre.slags === 'ret' && linje.maal.some((m) => m.factId === bedre.factId && (m.rolle === 'linje' || m.rolle === 'kun-i'));
  const retter = bedre.slags === 'ret' && maal?.gammel && (!paaLinjen || (p.vistUdgave !== null && bedre.udgave?.sourceId !== p.vistUdgave))
    ? `Retter oplysningen i ${bedre.udgave?.label ?? 'en post uden udgave'} (${tekstAf(maal.gammel)}).` : null;

  // »Bogens ord« fra en bog på linjen, men med en anden værdi, end bogen står med: så er DEN bog læst forkert.
  // Viser siden kun én udgave, har linjen kun dens mål: de øvrige findes på den samme linje i Samlet.
  const kendt = (m: Rettemaal) => linje.maal.some((x) => x.factId === m.factId) || (bedre.slags === 'ret' && m.factId === bedre.factId);
  const bogMaal = [...new Map([...linje.maal, ...alt.linjer.filter((l) => l.maal.some(kendt)).flatMap((l) => l.maal)].map((m) => [m.factId, m])).values()];
  type Laesefejl = { maal: Rettemaal; bogens: PublicPersonFactRow };
  const laesefejlFor = (k: KildeValg, skrevet: Skrevet): Laesefejl | null => {
    const iBogen = bogMaal.filter((m) => erLaesefejl(k, m.udgave));
    const raekker = alt.rows.filter((r) => iBogen.some((m) => m.factId === String(r.fact_id)));
    const henviste = kildebogensUdsagn(k, raekker);
    // Mangler henvisningen til udgaven, er det importerede på bogens række det, bogen står med.
    const egne = henviste.length ? henviste : raekker.filter((r) => !samlet.egne.has(String(r.assertion_id)));
    if (!modsigerBogen(egne, skrevet)) return null;
    const bogens = egne.find((r) => bedre.slags === 'ret' && String(r.fact_id) === bedre.factId) ?? egne[0];
    return { maal: iBogen.find((m) => m.factId === String(bogens.fact_id))!, bogens };
  };
  // Hvad redaktøren selv har skrevet. Et urørt felt viser målets værdi, ikke bogens, og må aldrig følge med til en anden bog.
  const roert = (s: Skrevet) => ({ vaerdi: s.vaerdi !== (maal?.gammel ? tekstAf(maal.gammel) : ''),
    dato: maal !== null && harEgetDatofelt(maal.felt, erSkilt(maal)) && s.dato !== (maal.gammel?.date_raw ?? '') });
  const skiftTil = ({ maal: m, bogens }: Laesefejl, skrevet: Skrevet) => {
    if (!maal) return;
    const toFelter = harEgetDatofelt(maal.felt, erSkilt(maal));
    const r = roert(skrevet);
    // Kun det, der også er anderledes end i bogen: resten henter den anden formular selv.
    const nyVaerdi = r.vaerdi && skrevet.vaerdi !== tekstAf(bogens);
    const nyDato = r.dato && skrevet.dato !== (bogens.date_raw ?? '');
    const tekst = nyVaerdi ? skrevet.vaerdi : '';
    p.onLaesefejl({ factId: m.factId, tekst, dato: toFelter ? (nyDato ? skrevet.dato : '') : DATE_FELT.has(maal.felt) ? tekst : null, form: nyDato ? 'dato' : toFelter && nyVaerdi ? 'tekst' : null });
  };
  const kanRettesHer = (factId: string) => rettemaalMedEvidens(linje, samlet.evidens).some((m) => m.maal.factId === factId);
  const vedKilde = (k: KildeValg, skrevet: Skrevet): boolean => {
    const fejl = laesefejlFor(k, skrevet);
    const r = roert(skrevet);
    // Vælges kilden først, skrives værdien bagefter: så skiftes der ikke af sig selv.
    if (!fejl || !(r.vaerdi || r.dato) || faktumLukket(p, fejl.maal.factId) !== null) return false;
    skiftTil(fejl, skrevet);
    return true;
  };
  const spaerretKilde = (k: KildeValg, skrevet: Skrevet): ReactNode => {
    const fejl = laesefejlFor(k, skrevet);
    if (!fejl) return null;
    const bog = fejl.maal.udgave?.label ?? 'Bogen';
    if (!kanRettesHer(fejl.maal.factId)) return <BogenStaarMed p={p} bog={bog} raekke={fejl.bogens} />;
    const grund = faktumLukket(p, fejl.maal.factId);
    const r = roert(skrevet);
    // Den viste påstand er redaktionens egen med bogens ord, også når bogens importerede står på samme faktum: databasen sletter dem ikke, og en afskrift at rette findes ikke.
    if (grund === EGEN_SOM_BOGENS) {
      return <GammelVej tekst="Redaktionen har selv skrevet dette som bogens ord, så den kan ikke erstattes her. Tilføj den rigtige i den gamle visning, vælg »Gør til konklusion« ved den, og slet den forkerte samme sted. Har du en anden kilde, kan du gemme den nye her."
        link="Åbn den gamle visning." personId={fejl.maal.personId} onGammel={p.onGammel} />;
    }
    return grund === null
      ? <>{r.vaerdi || r.dato ? 'Her står bogens egne ord. Er de afskrevet forkert, rettes afskriften her.' : `${bog} står med ${tekstAf(fejl.bogens)}. Skriv det, bogen siger, eller ret læsefejlen, hvis vi har læst den forkert.`}{' '}
          <button type="button" onClick={() => skiftTil(fejl, skrevet)} style={LINKKNAP}>Ret læsefejlen</button></>
      : <GammelVej tekst={grund === EGEN ? grund : `Her står bogens egne ord. ${grund}`} link="Ret den i den gamle visning." personId={fejl.maal.personId} onGammel={p.onGammel} />;
  };

  return (
    <div style={{ marginTop: 12 }}>
      <div style={NOTE}>
        {maal?.egen === 'afloeses' ? 'Afløser redaktionens tidligere oplysning. Bogens ord bliver stående.'
          : `Tilføjer din oplysning med kilde. ${maal?.egen ? 'Den tidligere bliver stående, fordi redaktionen har skrevet den som en bogs egne ord.' : 'Bogens ord bliver stående.'}`}
      </div>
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
        <div style={{ ...NOTE, marginTop: 6 }}>Den lægges på personen i {p.udgaveNavn(raekkeId) ?? 'den nyeste udgave'}, som ikke har den i dag.</div>
      )}
      {retter && <div style={{ ...NOTE, marginTop: 6 }}>{retter}</div>}
      <OplysningForm {...p} maal={maal} valgNr={valgNr} titel="Bedre oplysning" ugemt={{ noegle, navn: `Bedre oplysning om ${p.navn.toLocaleLowerCase('da-DK')}` }}
        tjek={(m) => (m.gammel ? gentjekValg({ personId: m.personId, factId: String(m.gammel.fact_id), valgtAssertionId: String(m.gammel.assertion_id) }, m.gammel)
          : gentjekFakta(ids, m.faktatype, alt.rows))}
        vedKilde={vedKilde} spaerretKilde={spaerretKilde} />
    </div>
  );
}
