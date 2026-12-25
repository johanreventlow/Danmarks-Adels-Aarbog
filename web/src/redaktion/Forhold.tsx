// Embeder, historiske begivenheder og godser på den samlede side (#552). Begivenheder rettes i den gamle visning.
import { godsLinjer, periodeTekst, samlEmbeder } from '@daa/core';
import { Link } from '../Link';
import type { PersonRelation } from '../data/redaktionRead';
import { ejerforholdLukket } from './svar/EjerforholdForm';
import { embedeLukket, foerRettelsen, organisationsNavn } from './svar/EmbedeForm';
import { KNAP, LINK, LISTE, Maerke, NOTE, RAEKKE } from './udseende';

type UdgaveNavn = (personId: string) => string | null; // null = kun én udgave, eller rækkens udgave er ukendt

const Udgaver = ({ ider, navn }: { ider: string[]; navn: UdgaveNavn }) =>
  <>{[...new Set(ider.map(navn))].filter((n) => n !== null).map((n) => <Maerke key={n}>{n}</Maerke>)}</>;
const Periode = ({ raa }: { raa: string }) => (periodeTekst(raa) ? <span style={NOTE}>{periodeTekst(raa)}</span> : null);
const navnEllerNull = (r: PersonRelation) => organisationsNavn(r) || null;

/** Linjerne, som siden viser dem. `noegle`: linjens `data-linje` (og »Ret«-knappens `data-ret`). `navn`: knappens og panelets. */
export function embedeLinjer(relationer: PersonRelation[]) {
  return samlEmbeder(relationer.filter((r) => r.art === 'hverv').map((r) => ({
    relationId: String(r.relationId), personId: r.personId, rolle: r.rolle || null, organisation: navnEllerNull(r),
    organisationId: r.objektId, periode: r.periode || null, periodType: r.periodType,
  }))).map((l) => {
    const label = l.label.startsWith('#') ? '(uden navn)' : l.label;
    const raekker = l.raekker.map((x) => relationer.find((r) => String(r.relationId) === x.relationId)!);
    return { ...l, noegle: `embede:${raekker[0].relationId}`, label, raekker, navn: [label, periodeTekst(l.periode)].filter(Boolean).join(', '),
      kanRettes: raekker.some((r) => embedeLukket(r) === null) };
  });
}
export function godsRaekker(relationer: PersonRelation[]) {
  return godsLinjer(relationer.filter((r) => r.art === 'gods').map((r) => ({
    relationId: String(r.relationId), personId: r.personId, estateId: r.objektId, navn: navnEllerNull(r) ?? '(uden navn)',
    rolle: r.rolle || null, periode: r.periode || null, ikkeGods: r.ikkeGods,
  }))).map((l) => {
    const raekker = l.forhold.map((f) => relationer.find((r) => String(r.relationId) === f.relationId)!);
    return { ...l, noegle: `gods:${raekker[0].relationId}`, raekker, kanRettes: raekker.some((r) => ejerforholdLukket(r) === null) };
  });
}

// Kun det, der vides: kunne påstandene ikke hentes, står der intet mærke.
function redaktionensMaerker(raekker: PersonRelation[], navn: UdgaveNavn): string[] {
  const alle = raekker.map((r) => (r.oprindelse === 'redaktion' ? 'Redaktionens oplysning'
    : r.oprindelse === 'bog' && foerRettelsen(r)?.length ? 'Rettet af redaktionen' : null));
  if (alle.every((m) => m === alle[0])) return alle[0] ? [alle[0]] : [];
  return [...new Set(raekker.flatMap((r, i) => {
    const udgave = navn(r.personId);
    return alle[i] ? [udgave ? `${alle[i]} (${udgave})` : alle[i]] : [];
  }))];
}

/** `navn`: embedet med periode, som linjen viser det. `raekker`: linjens rækker, én eller flere pr. udgave. */
export type EmbedeHandlinger = {
  onRet: (raekker: PersonRelation[], navn: string, knap: HTMLElement) => void;
  onFjern: (r: PersonRelation, navn: string, raekker: PersonRelation[]) => void;
};

function Handlinger({ raekker, navn, udgaveNavn, onRet, onFjern }: EmbedeHandlinger & { raekker: PersonRelation[]; navn: string; udgaveNavn: UdgaveNavn }) {
  const grunde = raekker.map(embedeLukket);
  const kanRettes = grunde.some((g) => g === null);
  // Bogens egne må ikke fjernes, og kan det ikke afgøres, hvor et embede kommer fra, behandles det som bogens.
  const kanFjernes = raekker.filter((r) => r.oprindelse === 'ingen' || r.oprindelse === 'redaktion');
  const hvilken = (r: PersonRelation) => {
    if (raekker.length === 1) return '';
    const ens = raekker.filter((x) => x.personId === r.personId);
    return ` (${[udgaveNavn(r.personId), ens.length > 1 ? `nr. ${ens.indexOf(r) + 1}` : null].filter(Boolean).join(', ')})`;
  };
  return (
    <>
      {kanRettes && <button type="button" aria-label={`Ret ${navn}`} data-ret={`embede:${raekker[0].relationId}`} onClick={(e) => onRet(raekker, navn, e.currentTarget)} style={KNAP}>Ret</button>}
      {kanFjernes.map((r) => <button key={r.relationId} type="button" aria-label={`Fjern ${navn}${hvilken(r)}`} onClick={() => onFjern(r, navn, raekker)} style={KNAP}>Fjern{hvilken(r)}</button>)}
      {!kanRettes && [...new Set(grunde)].map((g) => <div key={g} style={{ ...NOTE, flexBasis: '100%' }}>{g}</div>)}
    </>
  );
}

export function Embeder({ relationer, udgaveNavn, handlinger }: { relationer: PersonRelation[]; udgaveNavn: UdgaveNavn; handlinger?: EmbedeHandlinger }) {
  const linjer = embedeLinjer(relationer);
  const begivenheder = relationer.filter((r) => r.art === 'event');
  if (!linjer.length && !begivenheder.length) return <p style={{ ...NOTE, margin: 0 }}>Ingen embeder.</p>;
  return (
    <ul style={LISTE}>
      {linjer.map((l) => (
        <li key={l.noegle} data-linje={l.noegle} style={{ ...RAEKKE, alignItems: 'baseline' }}>
          <span style={{ fontSize: 15 }}>{l.label}</span>
          <Periode raa={l.periode} />
          <Udgaver ider={l.raekker.map((r) => r.personId)} navn={udgaveNavn} />
          {redaktionensMaerker(l.raekker, udgaveNavn).map((m) => <Maerke key={m} staerk>{m}</Maerke>)}
          {handlinger && <Handlinger {...handlinger} raekker={l.raekker} navn={l.navn} udgaveNavn={udgaveNavn} />}
        </li>
      ))}
      {begivenheder.map((r) => (
        <li key={r.relationId} data-linje={`begivenhed:${r.relationId}`} style={{ ...RAEKKE, alignItems: 'baseline' }}>
          <span style={{ fontSize: 15 }}>{['Historisk begivenhed', r.rolle].filter(Boolean).join(' · ')}</span>
          <Periode raa={r.periode} />
          <Udgaver ider={[r.personId]} navn={udgaveNavn} />
        </li>
      ))}
    </ul>
  );
}

// Et nyt ejerforhold får sin kilde på godsets egen side (#749). »Ikke et gods« kan hverken rettes eller få flere.
function GodsHandlinger({ raekker, navn, onRet }: { raekker: PersonRelation[]; navn: string; onRet: EmbedeHandlinger['onRet'] }) {
  if (raekker.every((r) => r.ikkeGods)) return null;
  const grunde = raekker.map(ejerforholdLukket);
  const kanRettes = grunde.some((g) => g === null);
  return (
    <>
      {kanRettes && <button type="button" aria-label={`Ret ${navn}`} data-ret={`gods:${raekker[0].relationId}`} onClick={(e) => onRet(raekker, navn, e.currentTarget)} style={KNAP}>Ret</button>}
      <Link href={`/redaktion/estate/${raekker[0].objektId}`} aria-label={`Tilføj et ejerforhold på siden for ${navn}`} style={LINK}>+ Tilføj ↗</Link>
      {!kanRettes && [...new Set(grunde)].map((g) => <div key={g} style={{ ...NOTE, flexBasis: '100%' }}>{g}</div>)}
    </>
  );
}

export function Godser({ relationer, udgaveNavn, onRet }: { relationer: PersonRelation[]; udgaveNavn: UdgaveNavn; onRet?: EmbedeHandlinger['onRet'] }) {
  const linjer = godsRaekker(relationer);
  if (!linjer.length) return <p style={{ ...NOTE, margin: 0 }}>Ingen godser.</p>;
  return (
    <ul style={LISTE}>
      {linjer.map((l) => (
        <li key={l.estateId} data-linje={l.noegle} style={{ ...RAEKKE, alignItems: 'baseline' }}>
          <span style={{ flex: '0 1 180px', fontSize: 15 }}>{l.navn}</span>
          <div style={{ flex: '1 1 220px', display: 'flex', flexDirection: 'column', gap: 4 }}>
            {l.forhold.map((f) => (
              <div key={f.relationId} style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'baseline', gap: '4px 10px' }}>
                <span style={{ fontSize: 14 }}>{[f.rolle ?? 'rolle ikke angivet', periodeTekst(f.periode ?? '')].filter(Boolean).join(', ')}</span>
                <Udgaver ider={[f.personId]} navn={udgaveNavn} />
                {f.ikkeGods && <span style={NOTE}>ikke et gods</span>}
                {!f.visesForLaesere && <Maerke>Vises ikke for læserne</Maerke>}
              </div>
            ))}
          </div>
          {onRet && <GodsHandlinger raekker={l.raekker} navn={l.navn} onRet={onRet} />}
        </li>
      ))}
    </ul>
  );
}
