// »Start fra« i stamtræet (spec docs/superpowers/specs/2026-11-29-stamtrae-fokus-design.md): viser altid, hvem træet står
// på, og samler genvejene ét sted — slægtens stamfader, mig og »Senest set«. Søgningen er stamtræets egen (onSoeg
// fokuserer søgefeltet), så der kun findes én måde at søge på. data-overlay: Følgesvends Esc-lytter lader panelet lukke
// sig selv uden også at lukke detaljepanelet.
import { useEffect, useRef, useState } from 'react';
import { linjernesStamfaedre, linjernesYngste, slaegtensStamfader, synligeSenestSet } from '@daa/core';
import type { Model } from '../data/types';
import { radius, shadow } from '@daa/theme';
import { T } from '../theme';

type Props = {
  model: Model; focusId: string | null; meId: string | null; senestSet: string[];
  onVaelg: (id: string) => void; onSoeg: () => void;
};

export function StartFra({ model, focusId, meId, senestSet, onVaelg, onSoeg }: Props) {
  const [aaben, setAaben] = useState(false);
  const rodRef = useRef<HTMLDivElement>(null);
  // Esc og klik udenfor lukker valget, uanset hvor tastaturfokus står (det bliver typisk på »Skift«). Følgesvends egen
  // Esc-lytter ser panelets data-overlay og lader detaljepanelet være.
  useEffect(() => {
    if (!aaben) return;
    const tast = (e: KeyboardEvent) => { if (e.key === 'Escape') setAaben(false); };
    const klik = (e: MouseEvent) => { if (rodRef.current && !rodRef.current.contains(e.target as Node)) setAaben(false); };
    document.addEventListener('keydown', tast);
    document.addEventListener('mousedown', klik);
    return () => { document.removeEventListener('keydown', tast); document.removeEventListener('mousedown', klik); };
  }, [aaben]);
  const navn = (id: string) => model.byId[id]?.name ?? '';
  // Linjernes stamfædre: slægten har ingen fælles stamfar i data (projektejeren 29/11). Uden linjer: slægtens rod.
  // … og under hver: linjens yngste (senest fødte, man må se), så man kan starte i toppen eller bunden af linjen.
  const yngste = linjernesYngste(model);
  const genveje: { id: string; etiket: string; under: string }[] = linjernesStamfaedre(model).flatMap((f) => {
    const y = yngste[f.noegle];
    const top = { id: f.id, etiket: `▲ ${f.linje}`, under: navn(f.id) };
    return y && y !== f.id ? [top, { id: y, etiket: '▼ yngste i linjen', under: `${navn(y)}${model.byId[y]?.years ? ` · ${model.byId[y].years}` : ''}` }] : [top];
  });
  const rod = genveje.length ? null : slaegtensStamfader(model);
  if (rod) genveje.push({ id: rod, etiket: '▲ Slægtens stamfader', under: navn(rod) });
  if (meId && model.byId[meId]) genveje.push({ id: meId, etiket: '★ Mig', under: navn(meId) });
  const senest = synligeSenestSet(senestSet, model);
  const vaelg = (id: string) => { setAaben(false); onVaelg(id); };
  const knap = { display: 'block', width: '100%', textAlign: 'left' as const, background: 'none', border: 0, padding: '8px 4px', cursor: 'pointer', fontFamily: T.sans, color: T.ink };

  return (
    <div ref={rodRef} style={{ position: 'relative', display: 'flex', alignItems: 'baseline', gap: 10, padding: '6px 0 10px' }}>
      <span style={{ fontFamily: T.mono, fontSize: 10, letterSpacing: '.12em', textTransform: 'uppercase', color: T.goldInk }}>Viser</span>
      <span style={{ fontFamily: T.serif, fontSize: 18, fontWeight: 600, minWidth: 0, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{focusId ? navn(focusId) : ''}</span>
      <button type="button" aria-expanded={aaben} onClick={() => setAaben((a) => !a)}
        style={{ background: 'none', border: 0, cursor: 'pointer', fontFamily: T.sans, fontSize: 14, fontWeight: 600, color: T.bordeaux }}>Skift ▾</button>
      {aaben && (
        <div data-overlay role="dialog" aria-label="Start fra"
          style={{ position: 'absolute', top: '100%', left: 0, zIndex: 30, width: 300, background: T.surfaceRaised, border: `1px solid ${T.line}`, borderRadius: radius.card, boxShadow: shadow.popover, padding: 10 }}>
          <button type="button" style={{ ...knap, fontWeight: 600, color: T.bordeaux }} onClick={() => { setAaben(false); onSoeg(); }}>Søg efter en person…</button>
          {genveje.map((g) => (
            <button key={`${g.etiket}:${g.id}`} type="button" style={knap} onClick={() => vaelg(g.id)}>
              <span style={{ fontWeight: 600, color: T.bordeaux }}>{g.etiket}</span>
              <span style={{ display: 'block', fontSize: 12.5, color: T.inkMuted }}>{g.under}</span>
            </button>
          ))}
          {senest.length > 0 && (
            <>
              <div style={{ fontFamily: T.mono, fontSize: 9.5, letterSpacing: '.1em', textTransform: 'uppercase', color: T.inkMuted, padding: '8px 4px 2px' }}>Senest set</div>
              {senest.map((id) => (
                <button key={id} type="button" style={knap} onClick={() => vaelg(id)}>{navn(id)}</button>
              ))}
            </>
          )}
        </div>
      )}
    </div>
  );
}
