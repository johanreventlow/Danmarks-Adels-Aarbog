// /slaegter: hele slægtsregistret (trin A2, docs/superpowers/specs/2026-12-29-web-og-kort-flere-slaegter-design.md). Samme adresse som i appen.
import { useState } from 'react';
import { radius } from '@daa/theme';
import { useSlaegter } from '../data/useSlaegter';
import type { Model } from '../data/types';
import { T } from '../theme';
import { KortFejl } from './KortFejl';
import { SlaegtsKortListe } from './SlaegtsKort';

const lille = (s: string) => s.trim().toLocaleLowerCase('da');

export function SlaegterView({ model }: { model: Model | null }) {
  const { slaegter, fejl, proevIgen } = useSlaegter();
  const [tekst, setTekst] = useState('');
  const vist = slaegter.filter((s) => lille(s.navn).includes(lille(tekst)));
  return (
    <div style={{ padding: 'clamp(24px, 4vw, 40px) clamp(16px, 4vw, 44px) 54px', maxWidth: 1140, margin: '0 auto' }}>
      <h1 style={{ margin: 0, fontFamily: T.serif, fontSize: 'clamp(34px, 6vw, 52px)', lineHeight: 1.05, fontWeight: 600, color: T.ink }}>Slægter</h1>
      <input type="search" aria-label="Find slægt" placeholder="Find slægt" value={tekst} onChange={(e) => setTekst(e.target.value)}
        style={{ display: 'block', width: '100%', maxWidth: 380, boxSizing: 'border-box', margin: '20px 0 24px', fontFamily: T.sans, fontSize: 16, lineHeight: '22px', padding: '11px 14px', borderRadius: radius.field, border: `1px solid ${T.lineStrong}`, background: T.surfaceRaised, color: T.ink }} />
      {vist.length > 0 ? <SlaegtsKortListe slaegter={vist} model={model} flere={slaegter.length > 1} />
        : <p role="status" style={{ margin: 0, fontSize: 14, color: T.inkSecondary }}>Ingen slægt her hedder »{tekst.trim()}«.</p>}
      {fejl && <KortFejl tekst="De øvrige slægter kunne ikke hentes." onProevIgen={proevIgen} />}
    </div>
  );
}
