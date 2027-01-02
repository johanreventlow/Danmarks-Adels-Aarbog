// En slægt i registret, på forsiden og på /slaegter: mærke, navn og »412 personer · 5 linjer · udgaver: …«.
import { useMemo } from 'react';
import { modelForSlaegt } from '@daa/core';
import { radius } from '@daa/theme';
import { Link } from '../Link';
import { slaegtPath, type Slaegt } from '../data/nav';
import { synligeLinjer } from '../data/lineage';
import type { Model } from '../data/types';
import { T } from '../theme';
import { Doedskors } from './Doedskors';
import { IkkeUdgivet } from './IkkeUdgivet';
import { SlaegtsMaerke } from './SlaegtsMaerke';

// Med én slægt (null) er det hele registret, som før der var flere.
function slaegtensTal(model: Model, slaegt: Slaegt | null): string {
  const m = slaegt?.id != null ? modelForSlaegt(model, slaegt.id) : model;
  // Kun synlige linjer (en teknisk nøgle er aldrig en linje); listen har én post pr. kanonisk linje.
  const linjer = synligeLinjer(m.lineage?.list ?? []).length;
  const egneLinjer = new Set((m.lineage?.raekker ?? []).filter((r) => r.slaegtId === slaegt?.id).map((r) => r.id));
  const kilder = slaegt && new Set(m.persons.flatMap((p) => m.sourcesBy?.[p.id] ?? [])
    .filter((r) => r.lineageId != null && egneLinjer.has(r.lineageId)).map((r) => r.sourceId));
  const udgaver = (m.udgaver ?? []).filter((u) => !kilder || kilder.has(u.sourceId)).map((u) => u.label).filter(Boolean);
  return [
    `${m.persons.length} ${m.persons.length === 1 ? 'person' : 'personer'}`,
    linjer > 0 ? `${linjer} ${linjer === 1 ? 'linje' : 'linjer'}` : null,
    udgaver.length > 0 ? `udgaver: ${udgaver.join(', ')}` : null,
  ].filter(Boolean).join(' · ');
}

/** `flere`: der er flere slægter i alt, så tallene er slægtens egne. */
export function SlaegtsKortListe({ slaegter, model, flere }: { slaegter: readonly Slaegt[]; model: Model | null; flere: boolean }) {
  return (
    <ul style={{ listStyle: 'none', margin: '12px 0 0', padding: 0, display: 'grid', gridTemplateColumns: 'repeat(auto-fill, minmax(min(100%, 320px), 1fr))', gap: 14 }}>
      {slaegter.map((s) => <li key={s.slug}><SlaegtsKort slaegt={s} model={model} flere={flere} /></li>)}
    </ul>
  );
}

function SlaegtsKort({ slaegt: s, model, flere }: { slaegt: Slaegt; model: Model | null; flere: boolean }) {
  const tal = useMemo(() => model && slaegtensTal(model, flere ? s : null), [model, s, flere]);
  return (
    <Link href={slaegtPath(s.slug)} style={{ display: 'flex', gap: 14, alignItems: 'center', padding: '16px 18px', background: T.surfaceRaised, border: `1px solid ${T.line}`, borderRadius: radius.card, textDecoration: 'none', color: T.ink }}>
      <SlaegtsMaerke slaegt={s} size={52} monogram={
        <span aria-hidden="true" style={{ flex: 'none', width: 48, height: 48, borderRadius: '50%', border: `1px solid ${T.lineStrong}`, display: 'flex', alignItems: 'center', justifyContent: 'center', fontFamily: T.serif, fontSize: 24, color: T.bordeaux }}>{s.navn.slice(0, 1)}</span>
      } />
      <span style={{ minWidth: 0 }}>
        <span style={{ display: 'block', fontFamily: T.serif, fontSize: 22, fontWeight: 600, lineHeight: 1.1 }}>{s.navn}<Doedskors slug={s.slug} /></span>
        {s.ikkeUdgivet && <span style={{ display: 'inline-block', marginTop: 6 }}><IkkeUdgivet /></span>}
        {/* Tallene først, når modellen er hentet — aldrig »0 personer« under indlæsning. */}
        <span style={{ display: 'block', fontFamily: T.sans, fontSize: 13, color: T.inkMuted, marginTop: 4 }}>{tal ?? 'Henter registret …'}</span>
      </span>
    </Link>
  );
}
