// Embeder, historiske begivenheder og godser på den samlede side (#552). Kun visning: de rettes i den gamle visning.
import { godsLinjer, periodeTekst, samlEmbeder } from '@daa/core';
import type { PersonRelation } from '../data/redaktionRead';
import { LISTE, Maerke, NOTE, RAEKKE } from './udseende';

type UdgaveNavn = (personId: string) => string | null; // null = kun én udgave, eller rækkens udgave er ukendt

const Udgaver = ({ ider, navn }: { ider: string[]; navn: UdgaveNavn }) =>
  <>{[...new Set(ider.map(navn))].filter((n) => n !== null).map((n) => <Maerke key={n}>{n}</Maerke>)}</>;
const Periode = ({ raa }: { raa: string }) => (periodeTekst(raa) ? <span style={NOTE}>{periodeTekst(raa)}</span> : null);
// Slog navneopslaget fejl, står der databasens id: det hører ikke til på siden.
const navnEllerNull = (r: PersonRelation) => (r.navn === `#${r.objektId}` ? null : r.navn);

export function Embeder({ relationer, udgaveNavn }: { relationer: PersonRelation[]; udgaveNavn: UdgaveNavn }) {
  const linjer = samlEmbeder(relationer.filter((r) => r.art === 'hverv').map((r) => ({
    relationId: String(r.relationId), personId: r.personId, rolle: r.rolle || null, organisation: navnEllerNull(r),
    organisationId: r.objektId, periode: r.periode || null, periodType: r.periodType,
  })));
  const begivenheder = relationer.filter((r) => r.art === 'event');
  if (!linjer.length && !begivenheder.length) return <p style={{ ...NOTE, margin: 0 }}>Ingen embeder.</p>;
  return (
    <ul style={LISTE}>
      {linjer.map((l) => (
        <li key={l.raekker[0].relationId} style={{ ...RAEKKE, alignItems: 'baseline' }}>
          <span style={{ fontSize: 15 }}>{l.label.startsWith('#') ? '(uden navn)' : l.label}</span>
          <Periode raa={l.periode} />
          <Udgaver ider={l.raekker.map((r) => r.personId)} navn={udgaveNavn} />
        </li>
      ))}
      {begivenheder.map((r) => (
        <li key={r.relationId} style={{ ...RAEKKE, alignItems: 'baseline' }}>
          <span style={{ fontSize: 15 }}>{['Historisk begivenhed', r.rolle].filter(Boolean).join(' · ')}</span>
          <Periode raa={r.periode} />
          <Udgaver ider={[r.personId]} navn={udgaveNavn} />
        </li>
      ))}
    </ul>
  );
}

export function Godser({ relationer, udgaveNavn }: { relationer: PersonRelation[]; udgaveNavn: UdgaveNavn }) {
  const linjer = godsLinjer(relationer.filter((r) => r.art === 'gods').map((r) => ({
    relationId: String(r.relationId), personId: r.personId, estateId: r.objektId, navn: navnEllerNull(r) ?? '(uden navn)',
    rolle: r.rolle || null, periode: r.periode || null, ikkeGods: r.ikkeGods,
  })));
  if (!linjer.length) return <p style={{ ...NOTE, margin: 0 }}>Ingen godser.</p>;
  return (
    <ul style={LISTE}>
      {linjer.map((l) => (
        <li key={l.estateId} style={{ ...RAEKKE, alignItems: 'baseline' }}>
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
        </li>
      ))}
    </ul>
  );
}
