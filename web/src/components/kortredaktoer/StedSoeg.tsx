import { useState, type FormEvent } from 'react';
import { soegSted, StedsoegFejl, type StedHit } from '../../data/stedsoeg';
import { T } from '../../theme';

type Soegestatus =
  | { art: 'klar' | 'venter' }
  | { art: 'svar'; hits: StedHit[] }
  | { art: 'fejl'; besked: string };

export function StedSoeg({ startTekst, naer, onVaelg, soeg = soegSted }: {
  startTekst: string;
  naer: [number, number] | null;
  onVaelg: (h: StedHit) => void;
  soeg?: typeof soegSted;
}) {
  const [tekst, setTekst] = useState(startTekst);
  const [status, setStatus] = useState<Soegestatus>({ art: 'klar' });
  const venter = status.art === 'venter';

  async function indsend(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const q = tekst.trim();
    if (!q || venter) return;

    setStatus({ art: 'venter' });
    try {
      setStatus({ art: 'svar', hits: await soeg(q, { naer: naer ?? undefined }) });
    } catch (e) {
      setStatus({
        art: 'fejl',
        besked: e instanceof StedsoegFejl ? e.message : 'Søgningen svarer ikke lige nu. Prøv igen om lidt.',
      });
    }
  }

  return (
    <form onSubmit={indsend} style={{ flex: '1 1 270px', minWidth: 0, fontSize: 13 }}>
      <div style={{ display: 'flex', gap: 6 }}>
        <input aria-label="Søg sted på kortet" placeholder="Søg sted på kortet" value={tekst} readOnly={venter}
          onChange={(e) => { setTekst(e.target.value); setStatus({ art: 'klar' }); }}
          style={{ flex: 1, minWidth: 0, border: `1px solid ${T.lineStrong}`, borderRadius: 7, padding: '7px 9px' }} />
        <button type="submit" disabled={venter || !tekst.trim()}
          style={{ border: `1px solid ${T.lineStrong}`, borderRadius: 7, background: '#fff', color: T.ink, padding: '7px 10px' }}>Søg</button>
      </div>
      {status.art === 'fejl' && <div role="alert" style={{ color: T.danger, marginTop: 4 }}>{status.besked}</div>}
      {status.art === 'svar' && (
        <div style={{ marginTop: 4 }}>
          {status.hits.length === 0 ? <div role="status">Intet fundet.</div> : (
            <ul aria-label="Søgeresultater" style={{ listStyle: 'none', margin: 0, padding: 0, maxHeight: 140, overflowY: 'auto' }}>
              {status.hits.map((hit, i) => (
                <li key={i}>
                  <button type="button" onClick={() => onVaelg(hit)}
                    style={{ textAlign: 'left', width: '100%', color: T.ink, background: '#fff', cursor: 'pointer', border: 0, borderBottom: `1px solid ${T.line}`, padding: '5px 7px' }}>
                    {[hit.navn, hit.type, hit.omraade].filter(Boolean).join(' · ')}
                  </button>
                </li>
              ))}
            </ul>
          )}
          <a href="https://www.openstreetmap.org/copyright" target="_blank" rel="noreferrer" style={{ color: T.inkMuted }}>
            Søgning: © OpenStreetMap
          </a>
        </div>
      )}
    </form>
  );
}
