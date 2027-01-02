// »Viser« på det fælles kort: alle slægter, op til fire slægter eller en persons steder. Søgefeltet finder steder, slægter og personer.
import { MAKS_KORTSLAEGTER, slaegtsvalg, soeg, STANDARD_FILTRE, matchNavn, type Kortkreds, type KortStedSamlet } from '@daa/core';
import { useDeferredValue, useMemo, useState, type ReactNode } from 'react';
import { useErForfar } from '../data/migRolle';
import type { Slaegt } from '../data/nav';
import type { Model } from '../data/types';
import { SlaegtsMaerke } from './SlaegtsMaerke';

const MAKS = 6; // pr. gruppe i søgningen
const INGEN: never[] = [];
export function KortViser({ model, slaegter, steder, valgte, person, mig, onSlaegter, onPerson, onSted }: {
  model: Model; slaegter: readonly Slaegt[]; steder: readonly KortStedSamlet[];
  valgte: readonly string[];
  person: { id: string; kreds: Kortkreds } | null;
  mig: string | null;
  onSlaegter: (slugs: string[]) => void; onPerson: (id: string, kreds: Kortkreds) => void; onSted: (sted: KortStedSamlet) => void;
}) {
  const erForfar = useErForfar();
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
    <section><h3>{titel}{alle.length > MAKS ? ` (${MAKS} af ${alle.length})` : ''}</h3>{raekker}</section>
  );
  const maerke = (s: Slaegt) => <span className="ks-maerke" aria-hidden="true"><SlaegtsMaerke slaegt={s} size={22} monogram={s.navn[0]} /></span>;
  const valg = (er: boolean, titel: string, tekst: string, vaelg: () => void) => (
    <button type="button" className={er ? 'ks-raekke er' : 'ks-raekke'} aria-pressed={er} onClick={vaelg}><span><b>{titel}</b><small>{tekst}</small></span></button>
  );
  return (
    <>
      <label className="ks-soeg">Sted, slægt eller person
        <input type="search" placeholder="Fx et gods, et sogn eller et navn" value={tekst} onChange={(e) => setTekst(e.target.value)} />
      </label>
      {fundne ? (
        <div aria-live="polite">
          {gruppe('Steder', fundne.steder, fundne.steder.slice(0, MAKS).map((s) => <button key={s.noegle} type="button" className="ks-raekke" onClick={() => onSted(s)}>{s.navn}</button>))}
          {gruppe('Slægter', fundne.slaegter, fundne.slaegter.slice(0, MAKS).map(({ slaegt }) => {
            const valgt = valgte.includes(slaegt.slug);
            return (
              <button key={slaegt.slug} type="button" className="ks-raekke" disabled={fuldt && !valgt}
                onClick={() => { setTekst(''); if (!valgt) onSlaegter([...valgte, slaegt.slug]); }}>{maerke(slaegt)}{slaegt.navn}</button>
            );
          }))}
          {fuldt && fundne.slaegter.length > 0 && <p>Højst fire slægter ad gangen.</p>}
          {gruppe('Personer', fundne.personer, fundne.personer.slice(0, MAKS).map((p) => (
            <button key={p.id} type="button" className="ks-raekke" onClick={() => { setTekst(''); onPerson(p.id, 'egne'); }}>{p.name}<small>{p.years}</small></button>
          )))}
          {fundne.steder.length + fundne.slaegter.length + fundne.personer.length === 0 && <p>Intet her hedder sådan.</p>}
        </div>
      ) : (
        <>
          {valg(!person && valgte.length === 0, 'Alle slægter', 'Hele Aarbogen', () => onSlaegter([]))}
          {mig && valg(person?.id === mig, erForfar ? 'Din forfars aner' : 'Dine aner', `Steder, ${erForfar ? 'din forfars' : 'dine'} forfædre var knyttet til eller ejede`, () => onPerson(mig, 'aner'))}
          {person && person.id !== mig && valg(true, model.byId[person.id]?.name ?? '', 'Personens steder', () => {})}
          {slaegter.length > 1 && (
            <div role="group" aria-label="Slægter">
              <h3>Slægter <small>vælg op til fire</small></h3>
              {vist.map((s) => {
                const valgt = valgte.includes(s.slug), fra = fuldt && !valgt;
                return (
                  <label key={s.slug} className={fra ? 'ks-raekke slaaet-fra' : 'ks-raekke'}>
                    <input type="checkbox" checked={valgt} disabled={fra} onChange={() => onSlaegter(valgt ? valgte.filter((x) => x !== s.slug) : [...valgte, s.slug])} />
                    {maerke(s)}<span>{s.ikkeUdgivet ? `${s.navn} (ikke udgivet)` : s.navn}</span>
                  </label>
                );
              })}
            </div>
          )}
          {flere > 0 && <p>{flere} flere. Søg for at finde dem.</p>}
          {fuldt && <p>Højst fire slægter ad gangen.</p>}
        </>
      )}
    </>
  );
}
