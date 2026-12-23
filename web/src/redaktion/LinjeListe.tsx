// Personens fakta som linjer (#552): det, læserne ser, med redaktionens egne oplysninger og hver bogs ord ved siden af.
import { byggRedaktionsLinjer, byggUdgaveFakta, faktaLinjeVaerdi, faktaTypeNavn, ogsaaSomTekst, udgaveNoteTekst,
  type RedaktionsLinje, type UdgaveFaktaInput, type UdgaveFaktaVisning } from '@daa/core';
import { Link } from '../Link';
import { redaktionPersonPath } from '../data/nav';
import { T } from '../theme';
import { hvorLaeserneSer, type LaeserGrundlag } from './laeserneSer';
import { feltForFaktatype } from './samletData';
import { LINK, LISTE, Maerke, NOTE, RAEKKE } from './udseende';

const SPAERRET = { omstridt: 'Omstridt', 'uden-valg': 'Uden valg' } as const;
type LaeserLinje = UdgaveFaktaVisning['linjer'][number];

// Bøgernes ord, når de siger noget andet end linjen. Er det udgaverne indbyrdes, der er uenige, siges det.
function bogensOrdTekst(l: RedaktionsLinje, valgt: string | null): string[] {
  const uenige = !l.redaktionens && l.bogensOrd.some((b) => b.udgave.sourceId !== (l.kunI?.sourceId ?? valgt));
  return l.bogensOrd.map((b, i) => `${uenige && i === 0 ? 'Udgaverne er uenige. ' : ''}${b.udgave.label} skriver: ${b.vaerdi}`);
}

// Redaktionens valg er linjens værdi her, men faktalisten hos læserne viser bogens ord (docs/decisions.md 2026-11-12).
const laesernesTekst = (l: RedaktionsLinje, vaerdi: string | undefined): string | null =>
  (l.redaktionens && vaerdi && vaerdi !== l.vaerdi ? `I faktalisten ser læserne: ${vaerdi}` : null);

// Linjernes værdier, som læserne ser dem. »Kun i …« har ingen nøgle hos læseren, men står i samme orden som redaktionens.
function laesernesVaerdier(linjer: RedaktionsLinje[], v: UdgaveFaktaVisning, foedtISlaegten: boolean): Map<string, string> {
  const kunI = v.kunI.flatMap((k) => k.vaerdier);
  return new Map([
    ...v.linjer.map((l): [string, string] => [l.noegle, faktaLinjeVaerdi(foedtISlaegten ? { ...l, fornavne: undefined } : l)]),
    ...linjer.filter((l) => l.kunI).map((l, i): [string, string] => [l.noegle, kunI[i]]),
  ]);
}

// Redaktionens oplysninger på linjens øvrige fakta (typisk en anden udgaves række); den, linjen selv viser, står der allerede.
function andreEgne(l: RedaktionsLinje): string[] {
  return [...new Set(l.maal.filter((m) => m.egen && m.valgtVaerdi !== null && m.valgtAssertionId !== l.redaktionens?.assertionId)
    .map((m) => `Redaktionens oplysning${m.udgave ? ` (${m.udgave.label})` : ''}: ${m.valgtVaerdi}`))];
}

const spaerredeAndre = (l: RedaktionsLinje): string[] =>
  (l.spaerret ? [] : [...new Set(l.maal.filter((m) => m.spaerret).map((m) => `${SPAERRET[m.spaerret!]}${m.udgave ? ` i ${m.udgave.label}` : ''}`))]);

function Linje({ l, laeser, laesernesVaerdi, grundlag, input, valgt, flereUdgaver, toUdgaver, gammelId, onGammel }: {
  l: RedaktionsLinje; laeser: LaeserLinje | undefined; laesernesVaerdi: string | undefined; grundlag: LaeserGrundlag; input: UdgaveFaktaInput; valgt: string | null; flereUdgaver: boolean; toUdgaver: boolean;
  gammelId: string; onGammel: (id: string) => void;
}) {
  const foedtISlaegten = input.foedtISlaegten === true;
  const navn = faktaTypeNavn(l.faktatype, { foedtISlaegten, fornavne: laeser?.fornavne != null, medSlaegtsnavn: laeser?.valgtNavn?.medSlaegtsnavn === true });
  // Ikke i faktalisten, når siden åbner; læserne kan stadig se oplysningen et andet sted. En person, der er født i slægten,
  // har ingen fødenavn-række hos læserne (visningForFoedtISlaegten).
  const skjult = !l.visesForLaesere || (foedtISlaegten && l.faktatype === 'fødenavn');
  const sesHer = skjult ? hvorLaeserneSer(l, grundlag) : [];
  const stedNavn = l.kunI ? l.stedMaal[0]?.stedNavn : laeser?.sted;
  const sted = stedNavn && !l.vaerdi.toLowerCase().includes(stedNavn.toLowerCase()) ? stedNavn : null;
  const vaerdi = laeser?.daempet ? ogsaaSomTekst(laeser.daempet, input.koen) : l.vaerdi;
  const andre = spaerredeAndre(l);
  const kanIkkeRettesHer = l.spaerret !== null || andre.length > 0 || feltForFaktatype(l.faktatype) === null;
  const spaerretMaal = l.maal.find((m) => m.spaerret) ?? l.maal[0];
  const noter = [
    // Et omstridt eller uvalgt faktum har ingen værdi: så står alle udsagn med deres kilde.
    ...(l.spaerret && laeser ? laeser.andre.map((u) => `${u.source.label}: ${u.value}`) : bogensOrdTekst(l, valgt)),
    ...(laeser?.noter ?? []).filter((n) => n.art === 'sted').map((n) => udgaveNoteTekst(n)),
    ...(laeser?.ogsaaSom ?? []).map((o) => ogsaaSomTekst(o, input.koen)),
  ];
  const enige = l.enige.length === 0 ? null : toUdgaver ? 'Begge udgaver' : `Også i ${l.enige.map((u) => u.label).join(', ')}`;
  return (
    <li style={RAEKKE}>
      <span style={{ flex: 'none', width: 104, fontSize: 13, color: T.inkMuted, paddingTop: 1 }}>{navn}</span>
      <div style={{ flex: '1 1 220px', minWidth: 0, display: 'flex', flexDirection: 'column', gap: 4 }}>
        <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'baseline', gap: '4px 10px' }}>
          {vaerdi && <span style={laeser?.daempet ? NOTE : { fontSize: 15, color: T.ink, lineHeight: 1.35 }}>{vaerdi}</span>}
          {sted && <span style={NOTE}>{sted}</span>}
          {l.redaktionens && <Maerke staerk>Redaktionens oplysning</Maerke>}
          {skjult && sesHer.length === 0 && <Maerke>Vises ikke for læserne</Maerke>}
          {l.spaerret && <Maerke staerk>{SPAERRET[l.spaerret]}</Maerke>}
          {andre.map((t) => <Maerke key={t} staerk>{t}</Maerke>)}
          {flereUdgaver && l.kunI && <Maerke>{`Kun i ${l.kunI.label}`}</Maerke>}
          {flereUdgaver && enige && <span style={NOTE}>{enige}</span>}
        </div>
        {[...sesHer, skjult ? null : laesernesTekst(l, laesernesVaerdi), ...noter, ...andreEgne(l)].filter((t) => t !== null).map((t, i) => <div key={`${i}:${t}`} style={NOTE}>{t}</div>)}
        {kanIkkeRettesHer && (
          <div><Link href={redaktionPersonPath(spaerretMaal?.personId ?? gammelId)} onNavigate={() => onGammel(spaerretMaal?.personId ?? gammelId)} style={LINK}>Se den i den gamle visning</Link></div>
        )}
      </div>
    </li>
  );
}

/** `valgt`: udgaven, linjerne står i (null = alt som én). `kunDenne`: kun den udgave, uden det, de andre har for sig selv. */
export function LinjeListe({ grundlag, valgt, kunDenne, antalUdgaver, gammelId, onGammel }: {
  grundlag: LaeserGrundlag; valgt: string | null; kunDenne: boolean; antalUdgaver: number;
  gammelId: string; onGammel: (id: string) => void;
}) {
  const { input, egne } = grundlag;
  const alle = byggRedaktionsLinjer(input, valgt, egne);
  // Den enkelte udgave viser kun sit eget: hverken »Kun i …« eller redaktionens oplysning på en anden udgaves række.
  const linjer = kunDenne ? alle.filter((l) => l.kunI === null && l.visesForLaesere) : alle;
  const visning = byggUdgaveFakta(input, valgt);
  const laeserens = new Map(visning.linjer.map((l) => [l.noegle, l]));
  const vaerdier = laesernesVaerdier(alle, visning, input.foedtISlaegten === true);
  if (!linjer.length) return <p style={{ ...NOTE, margin: 0 }}>Ingen oplysninger.</p>;
  return (
    <ul style={LISTE}>
      {linjer.map((l) => (
        <Linje key={l.noegle} l={l} laeser={l.visesForLaesere ? laeserens.get(l.noegle) : undefined} laesernesVaerdi={vaerdier.get(l.noegle)}
          grundlag={grundlag} input={input} valgt={valgt}
          flereUdgaver={antalUdgaver > 1} toUdgaver={antalUdgaver === 2} gammelId={gammelId} onGammel={onGammel} />
      ))}
    </ul>
  );
}
