// Øverst i stedets boks på det fælles kort: forbindelsen til stedet, hvad slægternes møde består i, og godsets ejere gennem tiden.
// Reglerne er @daa/core's kortHistorie, de samme som i appen.
import {
  byggEjerraekke, ejefald, godsHistorie, godsPeriodeAar, konfTekst, medStort, moedeTekst, stedetsForbindelser, stedetsSlaegter,
  type EjerRaekke, type GodsHistorie, type KortStedSamlet, type KredsPerson, type StedForbindelse,
} from '@daa/core';
import { useEffect, useMemo, useState, type CSSProperties, type ReactNode } from 'react';
import { personPath, type Slaegt } from '../data/nav';
import { fetchEstateOwners } from '../data/public';
import type { GeoPoint, Model } from '../data/types';
import { Link } from '../Link';
import { T } from '../theme';
import { SlaegtsMaerke } from './SlaegtsMaerke';

const VIST = 3; // forbindelser og perioder, før læseren beder om alle
const lille: CSSProperties = { fontSize: 13, color: T.inkMuted };
const knap: CSSProperties = { font: 'inherit', fontSize: 13, fontWeight: 600, color: T.bordeaux, background: 'none', border: 0, padding: '6px 0', cursor: 'pointer' };

/** Ejerrækken for stedets besiddelser; null, mens den hentes. */
function useEjere(ider: string, model: Model) {
  const [svar, setSvar] = useState<{ ider: string; ejere: { id: string; raekker: EjerRaekke[] }[] | 'fejl' } | null>(null);
  useEffect(() => {
    if (!ider) return;
    let aktiv = true;
    Promise.all(ider.split(',').map(async (id) => ({ id, raekker: byggEjerraekke(await fetchEstateOwners(id, model), model).raekker }))).then(
      (ejere) => { if (aktiv) setSvar({ ider, ejere }); },
      () => { if (aktiv) setSvar({ ider, ejere: 'fejl' }); },
    );
    return () => { aktiv = false; };
  }, [ider, model]);
  return svar?.ider === ider ? svar.ejere : null;
}

export function StedFortaelling({ sted, model, slaegter, valgte, slaegterAf, fra, kreds, erMig, onPerson }: {
  sted: KortStedSamlet; model: Model; slaegter: readonly Slaegt[];
  valgte: readonly string[]; // kortets valgte slægter
  slaegterAf: (p: GeoPoint) => readonly string[];
  fra: string | null; // den, forbindelsen regnes fra: kortets person, ellers læseren selv
  kreds: ReadonlyMap<string, KredsPerson> | null; // dens aner
  erMig: boolean;
  onPerson: (id: string) => void;
}) {
  const punkter = sted.originaler;
  const godser = useMemo(() => [...new Map(punkter.flatMap((p) => (p.kind === 'estate' && p.estateId ? [[p.estateId, p.navn] as const] : [])))], [punkter]);
  const ejere = useEjere(godser.map(([id]) => id).join(), model);
  const fundne = ejere === 'fejl' || !ejere ? null : ejere;
  const forbindelser = useMemo(() => (kreds ? stedetsForbindelser(model, kreds, punkter, fundne?.flatMap((e) => e.raekker) ?? []) : []), [kreds, model, punkter, fundne]);
  const moede = valgte.length > 1 ? moedeTekst(punkter, slaegterAf, stedetsSlaegter(punkter, slaegterAf, valgte)) : null;
  const historier = useMemo(() => (fundne ?? []).flatMap(({ id, raekker }) => {
    const historie = godsHistorie(raekker, model, slaegter);
    return historie.perioder.length > 1 ? [{ id, historie }] : [];
  }), [fundne, model, slaegter]);
  const navn = fra ? model.byId[fra]?.name : undefined;
  return (
    <>
      {navn && forbindelser.length > 0 && <Forbindelser forbindelser={forbindelser} hvem={erMig ? null : navn} sted={sted.navn} model={model} onPerson={onPerson} />}
      {moede && <Boks titel="Her mødes slægterne"><div style={{ fontSize: 14 }}>{moede}</div></Boks>}
      {ejere === 'fejl' && <div style={{ ...lille, marginTop: 8 }}>Godsets ejere kunne ikke hentes.</div>}
      {historier.map(({ id, historie }) => (
        <Historie key={id} titel={historier.length > 1 ? `${godser.find(([g]) => g === id)?.[1] ?? ''} gennem tiden` : 'Godsets ejere gennem tiden'} historie={historie} onPerson={onPerson} />
      ))}
    </>
  );
}

function Boks({ titel, din = false, children }: { titel: string; din?: boolean; children: ReactNode }) {
  if (din) return <section className="ks-din"><h3>{titel}</h3>{children}</section>;
  return (
    <section style={{ marginTop: 10, paddingTop: 8, borderTop: `1px solid ${T.line}` }}>
      <h3 style={{ margin: '0 0 4px', fontFamily: T.sans, fontSize: 12.5, fontWeight: 600, color: T.inkMuted }}>{titel}</h3>
      {children}
    </section>
  );
}

/** hvem: null = læseren selv. */
function Forbindelser({ forbindelser, hvem, sted, model, onPerson }: { forbindelser: StedForbindelse[]; hvem: string | null; sted: string; model: Model; onPerson: (id: string) => void }) {
  const [alle, setAlle] = useState(false);
  const [vej, setVej] = useState<string | null>(null);
  const hvis = hvem === null ? 'Din' : ejefald(hvem);
  const navn = (id: string) => model.byId[id]?.name ?? '';
  return (
    <Boks din titel={`${hvis} forbindelse til ${sted}`}>
      {(alle ? forbindelser : forbindelser.slice(0, VIST)).map((f) => (
        <div key={f.id} style={{ paddingBottom: 4 }}>
          <Link href={personPath(f.id)} onNavigate={() => onPerson(f.id)} style={{ color: T.ink, display: 'block', padding: '4px 0' }}>
            {f.led === 0 ? `${hvem ?? 'Du'} ${f.gjorde}.` : `${medStort(hvis)} ${f.ord}, ${navn(f.id)}, ${f.gjorde}.`}
          </Link>
          {f.usikker && <div style={lille}>Vejen dertil går gennem et usikkert slægtskab.</div>}
          {f.led > 1 && <button type="button" aria-expanded={vej === f.id} onClick={() => setVej(vej === f.id ? null : f.id)} style={knap}>{vej === f.id ? 'Skjul slægtskabet' : 'Vis slægtskabet'}</button>}
          {vej === f.id && (
            <ol style={{ ...lille, margin: 0, paddingLeft: 20 }}>
              {f.vej.map((id, i) => {
                const kant = `${f.vej[i - 1]}|${id}`;
                const usikker = i > 0 && (konfTekst(model.indexes.konfByEdge?.[kant]) || (model.indexes.udgaveUenigByEdge?.[kant] ? 'udgaverne er uenige' : ''));
                return <li key={id}>{[navn(id), model.byId[id]?.years, usikker].filter(Boolean).join(' · ')}</li>;
              })}
            </ol>
          )}
        </div>
      ))}
      {forbindelser.length > VIST && !alle && <button type="button" onClick={() => setAlle(true)} style={knap}>Vis alle {forbindelser.length}</button>}
    </Boks>
  );
}

function Historie({ titel, historie: { perioder, udenAar }, onPerson }: { titel: string; historie: GodsHistorie; onPerson: (id: string) => void }) {
  const [alle, setAlle] = useState(false);
  const slugs = [...new Set(perioder.flatMap((p) => (p.slags === 'ejer' ? [p.slaegt?.slug ?? ''] : [])))];
  return (
    <Boks titel={titel}>
      {/* Bjælken er billedet; rækkerne under den siger det samme med ord. */}
      <div aria-hidden="true" style={{ display: 'flex', height: 30, margin: '6px 0', borderRadius: 6, overflow: 'hidden' }}>
        {perioder.map((p, i) => (
          <div key={i} style={{ flex: p.andel, minWidth: 0, boxSizing: 'border-box', display: 'flex', alignItems: 'center', justifyContent: 'center', overflow: 'hidden',
            ...(p.slags === 'hul' ? { border: `1px dashed ${T.lineStrong}` } : { borderRight: `1px solid ${T.surfaceRaised}`, background: slugs.indexOf(p.slaegt?.slug ?? '') % 2 ? T.gold : T.surfaceSunken }) }}>
            {p.slags === 'ejer' && p.slaegt && p.andel > 0.12 && <SlaegtsMaerke slaegt={p.slaegt} size={22} monogram={p.slaegt.navn[0]} />}
          </div>
        ))}
      </div>
      <ul style={{ listStyle: 'none', margin: 0, padding: 0, fontSize: 13 }}>
        {(alle ? perioder : perioder.slice(0, VIST + 2)).map((p, i) => {
          if (p.slags === 'hul') return <li key={i} style={{ ...lille, padding: '3px 0' }}>{godsPeriodeAar(p)} · Ingen ejer oplyst</li>;
          const tekst = `${godsPeriodeAar(p)} · ${p.navn}${p.personIds.length > 1 ? ` · ${p.personIds.length} ejere` : ''}`;
          return (
            <li key={i} style={{ padding: '3px 0' }}>
              {p.personIds.length > 1 ? tekst : <Link href={personPath(p.personIds[0])} onNavigate={() => onPerson(p.personIds[0])} style={{ color: T.ink }}>{tekst}</Link>}
            </li>
          );
        })}
      </ul>
      {perioder.length > VIST + 2 && !alle && <button type="button" onClick={() => setAlle(true)} style={knap}>Vis alle {perioder.length} perioder</button>}
      {udenAar > 0 && <div style={lille}>{udenAar === 1 ? 'Én ejer står uden årstal.' : `${udenAar} ejere står uden årstal.`}</div>}
    </Boks>
  );
}
