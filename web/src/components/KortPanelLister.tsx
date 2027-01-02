// Listerne i kortets panel: slægterne eller personerne, der har noget på kortet nu, med antal steder.
import { aneOrd, moedeTekst, type KortStedSamlet, type KredsPerson } from '@daa/core';
import { useMemo, useState, type ReactNode } from 'react';
import type { Slaegt } from '../data/nav';
import type { EstateItem } from '../data/public';
import type { GeoPoint, Model } from '../data/types';
import { SlaegtsMaerke } from './SlaegtsMaerke';

const VIST = 6;
export const stedTekst = (n: number, godser = false) => `${n} ${godser ? (n === 1 ? 'gods' : 'godser') : n === 1 ? 'sted' : 'steder'}`;

/** Antal steder pr. nøgle, flest først. */
export function taelSteder(steder: readonly KortStedSamlet[], noegler: (p: GeoPoint) => readonly string[]): [string, number][] {
  const antal = new Map<string, number>();
  for (const s of steder) for (const n of new Set(s.originaler.flatMap((p) => noegler(p)))) antal.set(n, (antal.get(n) ?? 0) + 1);
  return [...antal].sort((a, b) => b[1] - a[1]);
}

export function PanelListe({ titel, raekker }: { titel: string; raekker: { id: string; maerke?: ReactNode; navn: string; under?: string; tekst: string; valgt?: boolean; onTryk: () => void }[] }) {
  const [alle, setAlle] = useState(false);
  if (!raekker.length) return null;
  return (
    <section aria-label={titel}>
      <h3>{titel}</h3>
      <ul className="ks-liste">
        {(alle ? raekker : raekker.slice(0, VIST)).map((r) => (
          <li key={r.id}><button type="button" aria-pressed={r.valgt} onClick={r.onTryk}>{r.maerke}<span>{r.navn}{r.under && <small className="under">{r.under}</small>}</span>{' '}<small>{r.tekst}</small></button></li>
        ))}
      </ul>
      {raekker.length > VIST && !alle && <button type="button" className="ks-link" onClick={() => setAlle(true)}>Vis alle {raekker.length}</button>}
    </section>
  );
}

/** Hvor meget Aarbogen har om stedet: begivenhederne og godsets ejere. */
export const antalOplysninger = (s: KortStedSamlet, ejere: ReadonlyMap<string, number>) =>
  s.originaler.reduce((n, p) => n + (p.estateId != null ? Math.max(1, ejere.get(p.estateId) ?? 0) : 1), 0);

const stedSlags = (s: KortStedSamlet) => (s.lag.includes('gods') ? 'Gods' : 'Sted');
type StedValg = { steder: readonly KortStedSamlet[]; onSted: (s: KortStedSamlet) => void };

/** `steder` står i orden, flest oplysninger først. */
export function BedstBelyste({ steder, ejere, onSted }: StedValg & { ejere: ReadonlyMap<string, number> }) {
  return <PanelListe titel="Steder med flest oplysninger" raekker={steder.slice(0, VIST).map((s) => {
    const n = antalOplysninger(s, ejere);
    return { id: s.noegle, navn: s.navn, tekst: `${stedSlags(s)}, ${n} ${n === 1 ? 'oplysning' : 'oplysninger'}`, onTryk: () => onSted(s) };
  })} />;
}

export function HerMoedes({ steder, slaegterAf, stedSlaegter, slaegter, onSted }: StedValg & {
  slaegterAf: (p: GeoPoint) => readonly string[]; stedSlaegter: ReadonlyMap<string, readonly string[]>; slaegter: readonly Slaegt[];
}) {
  if (!steder.length) return <section><h3>Her mødes de</h3><p>Ingen fælles steder på dette kort.</p></section>;
  return <PanelListe titel="Her mødes de" raekker={steder.map((s) => {
    const slugs = stedSlaegter.get(s.noegle) ?? [];
    return { id: s.noegle, navn: s.navn, under: moedeTekst(s.originaler, slaegterAf, slugs) ?? undefined, tekst: '', onTryk: () => onSted(s),
      maerke: <>{slugs.map((slug) => <Maerke key={slug} slaegt={slaegter.find((x) => x.slug === slug)} />)}</> };
  })} />;
}

const KM = 111.2;
/** De fire nærmeste steder. */
export function INaerheden({ sted, steder, onSted }: StedValg & { sted: KortStedSamlet }) {
  const naer = useMemo(() => steder.filter((s) => s.noegle !== sted.noegle)
    .map((s) => ({ s, km: Math.hypot((s.lat - sted.lat) * KM, (s.lon - sted.lon) * KM * Math.cos((sted.lat * Math.PI) / 180)) }))
    .filter((x) => x.km < 30).sort((a, b) => a.km - b.km).slice(0, 4), [sted, steder]);
  return <PanelListe titel="I nærheden" raekker={naer.map(({ s, km }) => ({ id: s.noegle, navn: s.navn, tekst: `${stedSlags(s)}, ${km < 1 ? 'under 1' : Math.round(km)} km`, onTryk: () => onSted(s) }))} />;
}

const Maerke = ({ slaegt: s }: { slaegt?: Slaegt }) => (s ? <span className="ks-maerke" aria-hidden="true"><SlaegtsMaerke slaegt={s} size={22} monogram={s.navn[0]} /></span> : null);

export function SlaegterPaaKortet({ titel = 'Slægter på kortet nu', steder, slaegter, slaegterAf, valgte, kunGodser, onSlaegt }: {
  titel?: string; steder: readonly KortStedSamlet[]; slaegter: readonly Slaegt[]; slaegterAf: (p: GeoPoint) => readonly string[]; valgte: readonly string[]; kunGodser: boolean; onSlaegt: (slug: string) => void;
}) {
  const raekker = useMemo(() => taelSteder(steder, slaegterAf).flatMap(([slug, n]) => {
    const s = slaegter.find((x) => x.slug === slug);
    return s && (!valgte.length || valgte.includes(slug)) ? [{ id: slug, navn: s.navn, tekst: stedTekst(n, kunGodser), maerke: <Maerke slaegt={s} />, onTryk: () => onSlaegt(slug) }] : [];
  }), [steder, slaegter, slaegterAf, valgte, kunGodser, onSlaegt]);
  return <PanelListe titel={titel} raekker={raekker} />;
}

/** aner: kredsens aner med led. Ægtefæller og børn (»Med familier«) står uden slægtskabsord. */
export function PersonerPaaKortet({ steder, model, kreds, aner, estates, erMig, onPerson }: {
  steder: readonly KortStedSamlet[]; model: Model; kreds: ReadonlySet<string>; aner: ReadonlyMap<string, KredsPerson> | null; estates: readonly EstateItem[]; erMig: boolean; onPerson: (id: string) => void;
}) {
  const raekker = useMemo(() => {
    const ejere = new Map(estates.map((e) => [e.id, (e.ejerIds ?? []).map((id) => model.canonicalIdById?.[id] ?? id)]));
    const led = (id: string) => aner?.get(id)?.led ?? Infinity;
    return taelSteder(steder, (p) => (p.estateId != null ? ejere.get(p.estateId) ?? [] : p.personId ? [p.personId] : p.partnere ?? []).filter((id) => kreds.has(id)))
      .sort(([a], [b]) => (led(a) === led(b) ? 0 : led(a) - led(b)))
      .map(([id, n]) => {
        const l = led(id), ord = l === 0 ? (erMig ? 'dig' : '') : l < Infinity ? aneOrd(l, model.byId[id]?.koen) : '';
        return { id, navn: model.byId[id]?.name ?? '', tekst: [ord, stedTekst(n)].filter(Boolean).join(' · '), onTryk: () => onPerson(id) };
      });
  }, [steder, model, kreds, aner, estates, erMig, onPerson]);
  return <PanelListe titel="Personer med steder på kortet" raekker={raekker} />;
}
