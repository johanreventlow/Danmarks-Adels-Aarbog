// Personens fakta som linjer (#552): det, læserne ser, med redaktionens egne oplysninger og hver bogs ord ved siden af.
import { byggRedaktionsLinjer, byggUdgaveFakta, faktaTypeNavn, ogsaaSomTekst, udgaveNoteTekst,
  type RedaktionsLinje, type UdgaveFaktaInput, type UdgaveFaktaVisning } from '@daa/core';
import { Link } from '../Link';
import { noteAf } from '../data/kildeAf';
import { redaktionPersonPath } from '../data/nav';
import { T } from '../theme';
import { laeserTekster, type LaeserGrundlag } from './laeserneSer';
import { feltForFaktatype, rettemaalMedEvidens, type Samlet } from './samletData';
import { KNAP, LINK, LISTE, Maerke, NOTE, RAEKKE } from './udseende';

const SPAERRET = { omstridt: 'Omstridt', 'uden-valg': 'Ikke afgjort' } as const;
type LaeserLinje = UdgaveFaktaVisning['linjer'][number];

// Bøgernes ord, når de siger noget andet end linjen. Er det udgaverne indbyrdes, der er uenige, siges det.
function bogensOrdTekst(l: RedaktionsLinje, valgt: string | null): string[] {
  const uenige = !l.redaktionens && l.bogensOrd.some((b) => b.udgave.sourceId !== (l.kunI?.sourceId ?? valgt));
  return l.bogensOrd.map((b, i) => `${uenige && i === 0 ? 'Udgaverne er uenige. ' : ''}${b.udgave.label} skriver: ${b.vaerdi}`);
}

// Redaktørens note vises ikke på læsernes side (projektejeren 2026-12-25), så den skal kunne læses her.
type MedNote = (tekst: string, assertionId: string | null) => string;
const noteTekst = (note: string) => `Note, som ikke vises på siden: ${note}`;

// Redaktionens oplysninger på linjens øvrige fakta (typisk en anden udgaves række); den, linjen selv viser, står der allerede.
function andreEgne(l: RedaktionsLinje, medNote: MedNote): string[] {
  return [...new Set(l.maal.filter((m) => m.egen && m.valgtVaerdi !== null && m.valgtAssertionId !== l.redaktionens?.assertionId)
    .map((m) => medNote(`Redaktionens oplysning${m.udgave ? ` (${m.udgave.label})` : ''}: ${m.valgtVaerdi}`, m.valgtAssertionId)))];
}

const spaerredeAndre = (l: RedaktionsLinje): string[] =>
  (l.spaerret ? [] : [...new Set(l.maal.filter((m) => m.spaerret).map((m) => `${SPAERRET[m.spaerret!]}${m.udgave ? ` i ${m.udgave.label}` : ''}`))]);

/** Linjerne, siden viser. Den enkelte udgave viser kun sit eget, og kun dens fakta kan rettes. */
export function redaktionsLinjer(input: UdgaveFaktaInput, egne: ReadonlySet<string>, valgt: string | null, kunDenne: boolean): RedaktionsLinje[] {
  const alle = byggRedaktionsLinjer(input, valgt, egne);
  // Hverken »Kun i …« eller redaktionens oplysning på en anden udgaves række: den rettes i den udgave, også når læserne ser den her.
  return kunDenne ? alle.filter((l) => l.kunI === null && tilRettelse(l, valgt, true).maal.length > 0) : alle;
}
export const tilRettelse = (l: RedaktionsLinje, valgt: string | null, kunDenne: boolean): RedaktionsLinje =>
  (kunDenne ? { ...l, maal: l.maal.filter((m) => !m.udgave || m.udgave.sourceId === valgt) } : l);
export const linjeNavn = (l: RedaktionsLinje, foedtISlaegten: boolean, laeser?: LaeserLinje): string =>
  faktaTypeNavn(l.faktatype, { foedtISlaegten, fornavne: laeser?.fornavne != null, medSlaegtsnavn: laeser?.valgtNavn?.medSlaegtsnavn === true });

/** Linjernes navne: `navn` står ved linjen, `retNavn` i knappen og panelet (med værdien, når flere hedder det samme). */
export function linjeNavne(input: UdgaveFaktaInput, linjer: RedaktionsLinje[], valgt: string | null) {
  const laeserens = new Map(byggUdgaveFakta(input, valgt).linjer.map((l) => [l.noegle, l]));
  const alle = linjer.map((l) => {
    const laeser = l.visesForLaesere ? laeserens.get(l.noegle) : undefined;
    return { l, laeser, navn: linjeNavn(l, input.foedtISlaegten === true, laeser) };
  });
  return alle.map((x) => ({ ...x, retNavn: alle.filter((y) => y.navn === x.navn).length > 1 ? `${x.navn}: ${x.l.vaerdi}${x.l.kunI ? ` (${x.l.kunI.label})` : ''}` : x.navn }));
}

function Linje({ l, noter: egneNoter, onRet, navn, retNavn, laeser, grundlag, input, valgt, kunDenne, flereUdgaver, toUdgaver, gammelId, onGammel }: {
  onRet: ((knap: HTMLElement, navn: string) => void) | null; // null = intet på linjen kan rettes her
  navn: string; retNavn: string;
  noter: ReadonlyMap<string, string>; // redaktørens noter pr. påstand
  l: RedaktionsLinje; laeser: LaeserLinje | undefined; grundlag: LaeserGrundlag | null; input: UdgaveFaktaInput;
  valgt: string | null; kunDenne: boolean; flereUdgaver: boolean; toUdgaver: boolean;
  gammelId: string; onGammel: (id: string) => void;
}) {
  const foedtISlaegten = input.foedtISlaegten === true;
  // Redaktionens valg er linjens værdi her; hos læserne står det under bogens ord (spec 2026-12-23, afsnit 6.1).
  const { raaMaerke, tekster } = laeserTekster(l, grundlag, foedtISlaegten, kunDenne ? valgt ?? undefined : undefined);
  const stedNavn = l.kunI ? l.stedMaal[0]?.stedNavn : laeser?.sted;
  const sted = stedNavn && !l.vaerdi.toLowerCase().includes(stedNavn.toLowerCase()) ? stedNavn : null;
  const vaerdi = laeser?.daempet ? ogsaaSomTekst(laeser.daempet, input.koen) : l.vaerdi;
  const andre = spaerredeAndre(l);
  const kanIkkeRettesHer = l.spaerret !== null || andre.length > 0 || feltForFaktatype(l.faktatype) === null;
  const spaerretMaal = l.maal.find((m) => m.spaerret) ?? l.maal[0];
  const medNote: MedNote = (t, id) => { const n = id === null ? undefined : egneNoter.get(id); return n ? `${t}. ${noteTekst(n)}` : t; };
  // Noten til linjens egen oplysning, også når redaktøren har skrevet den som bogens ord; resten står i `andreEgne` og `laeser.andre`.
  const linjensEgne = [l.redaktionens?.assertionId, ...(l.spaerret ? [] : l.maal.filter((m) => !m.egen).map((m) => m.valgtAssertionId))];
  const egneNoterHer = new Set(linjensEgne.flatMap((id) => (id && egneNoter.get(id)) || []));
  const noter = [
    ...[...egneNoterHer].map(noteTekst),
    // Et omstridt eller uvalgt faktum har ingen værdi: så står alle udsagn med deres kilde.
    ...(l.spaerret && laeser ? laeser.andre.map((u) => medNote(`${u.value} (${u.source.label})`, u.assertionId)) : bogensOrdTekst(l, valgt)),
    ...(laeser?.noter ?? []).filter((n) => n.art === 'sted').map((n) => udgaveNoteTekst(n)),
    ...(laeser?.ogsaaSom ?? []).map((o) => ogsaaSomTekst(o, input.koen)),
  ];
  // `enige` er de andre bøger. Skriver den viste udgaves egen bog noget andet end redaktionens valg, er det ikke begge.
  const hjemmeUenig = l.bogensOrd.some((b) => b.udgave.sourceId === valgt);
  const enige = l.enige.length === 0 ? null : toUdgaver && !hjemmeUenig ? 'Begge udgaver' : `Også i ${l.enige.map((u) => u.label).join(', ')}`;
  return (
    <li data-linje={l.noegle} style={RAEKKE}>
      <span style={{ flex: 'none', width: 104, fontSize: 13, color: T.inkMuted, paddingTop: 1 }}>{navn}</span>
      <div style={{ flex: '1 1 220px', minWidth: 0, display: 'flex', flexDirection: 'column', gap: 4 }}>
        <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'baseline', gap: '4px 10px' }}>
          {vaerdi && <span style={laeser?.daempet ? NOTE : { fontSize: 15, color: T.ink, lineHeight: 1.35 }}>{vaerdi}</span>}
          {sted && <span style={NOTE}>{sted}</span>}
          {l.redaktionens && <Maerke staerk>Redaktionens oplysning</Maerke>}
          {raaMaerke && <Maerke>Vises ikke for læserne</Maerke>}
          {l.spaerret && <Maerke staerk>{SPAERRET[l.spaerret]}</Maerke>}
          {andre.map((t) => <Maerke key={t} staerk>{t}</Maerke>)}
          {flereUdgaver && l.kunI && <Maerke>{`Kun i ${l.kunI.label}`}</Maerke>}
          {flereUdgaver && enige && <span style={NOTE}>{enige}</span>}
        </div>
        {[...tekster, ...noter, ...andreEgne(l, medNote)].map((t, i) => <div key={`${i}:${t}`} style={NOTE}>{t}</div>)}
        {kanIkkeRettesHer && (
          <div><Link href={redaktionPersonPath(spaerretMaal?.personId ?? gammelId)} onNavigate={() => onGammel(spaerretMaal?.personId ?? gammelId)} style={LINK}>Se den i den gamle visning</Link></div>
        )}
      </div>
      {onRet && <button type="button" data-ret={l.noegle} aria-label={`Ret ${retNavn}`} onClick={(e) => onRet(e.currentTarget, retNavn)} style={{ ...KNAP, alignSelf: 'flex-start' }}>Ret</button>}
    </li>
  );
}

/** `valgt`: udgaven, linjerne står i (null = alt som én). `kunDenne`: kun den udgave, uden det, de andre har for sig selv. */
export function LinjeListe({ input, egne, grundlag, valgt, kunDenne, antalUdgaver, gammelId, onGammel, evidens, onRet }: {
  evidens: Samlet['evidens']; onRet: (l: RedaktionsLinje, knap: HTMLElement, navn: string) => void;
  input: UdgaveFaktaInput; egne: ReadonlySet<string>; valgt: string | null; kunDenne: boolean; antalUdgaver: number;
  gammelId: string; onGammel: (id: string) => void;
  grundlag: LaeserGrundlag | null; // gæsternes udgave af personen; null = de kan ikke se personen
}) {
  const linjer = redaktionsLinjer(input, egne, valgt, kunDenne);
  const noter = new Map([...(evidens?.values() ?? [])].flat().flatMap((f) => f.oplysninger)
    .flatMap((o): [string, string][] => { const n = noteAf(o); return n === null ? [] : [[String(o.assertionId), n]]; }));
  if (!linjer.length) return <p style={{ ...NOTE, margin: 0 }}>Ingen oplysninger.</p>;
  return (
    <ul style={LISTE}>
      {linjeNavne(input, linjer, valgt).map(({ l, laeser, navn, retNavn }) => (
        <Linje key={l.noegle} l={l} noter={noter} navn={navn} retNavn={retNavn} onRet={rettemaalMedEvidens(tilRettelse(l, valgt, kunDenne), evidens).length ? (knap, navn) => onRet(l, knap, navn) : null} laeser={laeser}
          grundlag={grundlag} input={input} valgt={valgt} kunDenne={kunDenne}
          flereUdgaver={antalUdgaver > 1} toUdgaver={antalUdgaver === 2} gammelId={gammelId} onGammel={onGammel} />
      ))}
    </ul>
  );
}
