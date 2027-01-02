// Listerne i kortets panel: slægterne eller personerne, der har noget på kortet nu, med antal steder.
import { aneOrd, type KortStedSamlet, type KredsPerson } from '@daa/core';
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

export function PanelListe({ titel, raekker }: { titel: string; raekker: { id: string; maerke?: ReactNode; navn: string; tekst: string; valgt?: boolean; onTryk: () => void }[] }) {
  const [alle, setAlle] = useState(false);
  if (!raekker.length) return null;
  return (
    <section aria-label={titel}>
      <h3>{titel}</h3>
      <ul className="ks-liste">
        {(alle ? raekker : raekker.slice(0, VIST)).map((r) => (
          <li key={r.id}><button type="button" aria-pressed={r.valgt} onClick={r.onTryk}>{r.maerke}{r.navn}{' '}<small>{r.tekst}</small></button></li>
        ))}
      </ul>
      {raekker.length > VIST && !alle && <button type="button" className="ks-link" onClick={() => setAlle(true)}>Vis alle {raekker.length}</button>}
    </section>
  );
}

export function SlaegterPaaKortet({ steder, slaegter, slaegterAf, valgte, kunGodser, onSlaegt }: {
  steder: readonly KortStedSamlet[]; slaegter: readonly Slaegt[]; slaegterAf: (p: GeoPoint) => readonly string[]; valgte: readonly string[]; kunGodser: boolean; onSlaegt: (slug: string) => void;
}) {
  const raekker = useMemo(() => taelSteder(steder, slaegterAf).flatMap(([slug, n]) => {
    const s = slaegter.find((x) => x.slug === slug);
    return s && (!valgte.length || valgte.includes(slug)) ? [{ id: slug, navn: s.navn, tekst: stedTekst(n, kunGodser), maerke: <span className="ks-maerke" aria-hidden="true"><SlaegtsMaerke slaegt={s} size={22} monogram={s.navn[0]} /></span>, onTryk: () => onSlaegt(slug) }] : [];
  }), [steder, slaegter, slaegterAf, valgte, kunGodser, onSlaegt]);
  return <PanelListe titel="Slægter på kortet nu" raekker={raekker} />;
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
