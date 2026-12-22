// »Steder i udsnittet« under slægtens kort (#820, R38-28): kortets segl kan ikke nås med tastatur eller skærmlæser, så de
// samme steder står som en liste med links. Virker også, når kortet selv ikke kan tegnes.
import { useState } from 'react';
import { kortStedRaekker, stederIUdsnit, type KortStedSamlet } from '@daa/core';
import { estatePath, personPath } from '../data/nav';
import { Link } from '../Link';
import { T } from '../theme';
import { aarTekst } from './kortAarTekst';

const SIDE = 20;
export type Udsnit = [number, number, number, number]; // vest, syd, øst, nord
const HELE_VERDEN: Udsnit = [-180, -90, 180, 90];
const linkStil = { color: T.bordeaux, fontWeight: 600, display: 'inline-block', padding: '4px 0' } as const;

export function StederIUdsnittet({ steder, udsnit, personNavn, onPickPerson, onPickEstate }: {
  steder: readonly KortStedSamlet[]; udsnit: Udsnit | null; personNavn: (id: string) => string | null;
  onPickPerson: (id: string) => void; onPickEstate: (id: string) => void;
}) {
  const noegle = (udsnit ?? HELE_VERDEN).join();
  const [mere, setMere] = useState({ noegle, n: SIDE });
  const n = mere.noegle === noegle ? mere.n : SIDE;
  const vist = stederIUdsnit(steder, udsnit ?? HELE_VERDEN, n);
  if (!steder.length) return null;
  const person = (id: string) => (
    <Link href={personPath(id)} onNavigate={() => onPickPerson(id)} style={linkStil}>{personNavn(id) || 'Ukendt person'}</Link>
  );
  return (
    <section aria-labelledby="steder-i-udsnittet" style={{ padding: '4px 0 40px', maxWidth: 760 }}>
      <h2 id="steder-i-udsnittet" style={{ margin: 0, fontFamily: T.serif, fontSize: 24, fontWeight: 600 }}>Steder i udsnittet</h2>
      {!vist.steder.length && <p style={{ margin: '8px 0 0', fontSize: 15, color: T.inkMuted }}>Ingen steder her. Flyt kortet, eller zoom ud.</p>}
      <ul style={{ listStyle: 'none', margin: '10px 0 0', padding: 0 }}>
        {vist.steder.map((s) => (
          <li key={s.noegle} style={{ borderTop: `1px solid ${T.line}` }}>
            <details>
              <summary style={{ cursor: 'pointer', padding: '10px 0', fontSize: 15 }}>
                <span style={{ fontFamily: T.serif, fontSize: 18, fontWeight: 600 }}>{s.navn}</span>{' '}
                <span style={{ color: T.inkMuted }}>({s.antal})</span>
              </summary>
              <ul style={{ listStyle: 'none', margin: 0, padding: '0 0 12px 18px', fontSize: 15 }}>
                {kortStedRaekker(s, { navn: (id) => personNavn(id) || 'Ukendt person' }).map((r) => {
                  if (r.art === 'gods') return <li key={r.noegle}><Link href={estatePath(r.id)} onNavigate={() => onPickEstate(r.id)} style={linkStil}>{r.navn}</Link></li>;
                  const aar = aarTekst(r.fra, r.til);
                  if (r.art === 'begivenhed') return <li key={r.noegle}>{[r.tekst, aar].filter(Boolean).join(' ')}</li>;
                  return (
                    <li key={r.noegle}>
                      {r.art === 'person' ? person(r.id) : <>Vielse{r.partnere.length ? ': ' : ''}{r.partnere.map((p, i) => <span key={p.id}>{i > 0 && ' og '}{person(p.id)}</span>)}</>}
                      {aar && <span style={{ color: T.inkMuted }}> {aar}</span>}
                    </li>
                  );
                })}
              </ul>
            </details>
          </li>
        ))}
      </ul>
      {vist.flere && (
        <button type="button" onClick={() => setMere({ noegle, n: n + SIDE })}
          style={{ marginTop: 10, fontFamily: T.sans, fontSize: 14, fontWeight: 600, padding: '10px 18px', borderRadius: 11, border: `1px solid ${T.lineStrong}`, background: T.surfaceRaised, color: T.ink, cursor: 'pointer' }}>
          Vis flere steder
        </button>
      )}
    </section>
  );
}
