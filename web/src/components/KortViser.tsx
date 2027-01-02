// »Viser« på det fælles kort: alle slægter, op til fire slægter eller en persons steder. Søgefeltet finder steder, slægter og personer.
import { MAKS_KORTSLAEGTER, slaegtsvalg, soeg, STANDARD_FILTRE, matchNavn, type Kortkreds, type KortStedSamlet } from '@daa/core';
import { useDeferredValue, useMemo, useState, type CSSProperties, type ReactNode } from 'react';
import type { Slaegt } from '../data/nav';
import type { Model } from '../data/types';
import { T } from '../theme';
import { kortChipStil } from './kortChipStil';

const MAKS = 6; // pr. gruppe i søgningen
const INGEN: never[] = [];
const overskrift: CSSProperties = { margin: '10px 0 4px', fontFamily: T.sans, fontSize: 12.5, fontWeight: 600, color: T.inkMuted };
const raekke: CSSProperties = { display: 'block', width: '100%', minHeight: 44, padding: '6px 4px', border: 0, borderBottom: `1px solid ${T.line}`, background: 'none', textAlign: 'left', cursor: 'pointer', fontFamily: T.serif, fontSize: 16, color: T.ink };
const note: CSSProperties = { margin: '8px 0 0', fontSize: 13, color: T.inkMuted };
const KREDSE: [Kortkreds, string][] = [['egne', 'Egne steder'], ['aner', 'Aner'], ['familier', 'Aner med familier']];

export function KortViser({ model, slaegter, steder, valgte, person, mig, onSlaegter, onPerson, onSted }: {
  model: Model; slaegter: readonly Slaegt[]; steder: readonly KortStedSamlet[];
  valgte: readonly string[];
  person: { id: string; kreds: Kortkreds } | null;
  mig: string | null;
  onSlaegter: (slugs: string[]) => void; onPerson: (id: string, kreds: Kortkreds) => void; onSted: (sted: KortStedSamlet) => void;
}) {
  const [tekst, setTekst] = useState('');
  const q = useDeferredValue(tekst.trim());
  const fundne = useMemo(() => {
    if (!q) return null;
    const { personer, slaegter: s } = soeg(model, INGEN, { ...STANDARD_FILTRE, q }, undefined, slaegter);
    // Et sted kan hedde flere ting (byen og godset), så også de andre navne prøves.
    const st = steder.filter((x) => [x.navn, ...x.ogsaa].some((n) => matchNavn(n, q)));
    return { personer, slaegter: s, steder: st };
  }, [q, model, slaegter, steder]);
  const fuldt = valgte.length >= MAKS_KORTSLAEGTER;
  const { vist, flere } = slaegtsvalg(slaegter, valgte, '');
  const gruppe = (titel: string, alle: readonly unknown[], raekker: ReactNode[]) => raekker.length > 0 && (
    <section><h3 style={overskrift}>{titel}{alle.length > MAKS ? ` (${MAKS} af ${alle.length})` : ''}</h3>{raekker}</section>
  );
  return (
    <div style={{ width: 'min(300px, 70vw)' }}>
      <input type="search" aria-label="Søg sted, slægt eller person" placeholder="Søg sted, slægt eller person" value={tekst} onChange={(e) => setTekst(e.target.value)}
        style={{ width: '100%', boxSizing: 'border-box', minHeight: 44, padding: '0 12px', font: 'inherit', fontSize: 16, borderRadius: 8, border: `1px solid ${T.lineStrong}`, background: T.surfaceRaised, color: T.ink }} />
      {fundne ? (
        <div aria-live="polite">
          {gruppe('Steder', fundne.steder, fundne.steder.slice(0, MAKS).map((s) => <button key={s.noegle} type="button" style={raekke} onClick={() => onSted(s)}>{s.navn}</button>))}
          {gruppe('Slægter', fundne.slaegter, fundne.slaegter.slice(0, MAKS).map(({ slaegt: { slug, navn } }) => {
            const valgt = valgte.includes(slug);
            return (
              <button key={slug} type="button" disabled={fuldt && !valgt} style={{ ...raekke, ...(fuldt && !valgt ? { opacity: 0.5, cursor: 'default' } : {}) }}
                onClick={() => { setTekst(''); if (!valgt) onSlaegter([...valgte, slug]); }}>{navn}</button>
            );
          }))}
          {fuldt && fundne.slaegter.length > 0 && <p style={note}>Højst fire slægter ad gangen.</p>}
          {gruppe('Personer', fundne.personer, fundne.personer.slice(0, MAKS).map((p) => (
            <button key={p.id} type="button" style={raekke} onClick={() => { setTekst(''); onPerson(p.id, 'egne'); }}>{p.name} <span style={{ fontFamily: T.sans, fontSize: 13, color: T.inkMuted }}>{p.years}</span></button>
          )))}
          {fundne.steder.length + fundne.slaegter.length + fundne.personer.length === 0 && <p style={note}>Intet her hedder sådan.</p>}
        </div>
      ) : (
        <>
          {person && (
            <section>
              <h3 style={overskrift}>{model.byId[person.id]?.name}</h3>
              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
                {KREDSE.map(([k, navn]) => <button key={k} type="button" aria-pressed={person.kreds === k} style={kortChipStil(person.kreds === k)} onClick={() => onPerson(person.id, k)}>{navn}</button>)}
              </div>
            </section>
          )}
          <h3 style={overskrift}>Slægter</h3>
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
            <button type="button" aria-pressed={!person && valgte.length === 0} style={kortChipStil(!person && valgte.length === 0)} onClick={() => onSlaegter([])}>Alle slægter</button>
            {mig && <button type="button" aria-pressed={person?.id === mig && person.kreds === 'aner'} style={kortChipStil(person?.id === mig && person.kreds === 'aner')} onClick={() => onPerson(mig, 'aner')}>Dine aner</button>}
            {slaegter.length > 1 && vist.map(({ slug, navn, ikkeUdgivet }) => {
              const valgt = valgte.includes(slug);
              return (
                <button key={slug} type="button" aria-pressed={valgt} disabled={fuldt && !valgt} style={{ ...kortChipStil(valgt), ...(fuldt && !valgt ? { opacity: 0.5, cursor: 'default' } : {}) }}
                  onClick={() => onSlaegter(valgt ? valgte.filter((s) => s !== slug) : [...valgte, slug])}>{ikkeUdgivet ? `${navn} (ikke udgivet)` : navn}</button>
              );
            })}
          </div>
          {flere > 0 && <p style={note}>{flere} flere. Søg for at finde dem.</p>}
          {fuldt && <p style={note}>Højst fire slægter ad gangen.</p>}
        </>
      )}
    </div>
  );
}
