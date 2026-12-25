// »Start fra« i stamtræet (spec docs/superpowers/specs/2026-11-29-stamtrae-fokus-design.md): viser altid, hvem træet står
// på, og samler genvejene ét sted — slægtens stamfader, mig og »Senest set«. Søgningen er stamtræets egen (onSoeg
// fokuserer søgefeltet), så der kun findes én måde at søge på. data-overlay: Følgesvends Esc-lytter lader panelet lukke
// sig selv uden også at lukke detaljepanelet.
import { useEffect, useRef, useState } from 'react';
import { linjernesStamfaedre, linjernesYngste, sammeSlaegtsnavn, slaegtensStamfader, slaegtIdAfNoegle, synligeSenestSet } from '@daa/core';
import { useSlaegter } from '../data/useSlaegter';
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
  // … og i samme blok: linjens yngste (senest fødte, man må se), så man kan starte i toppen eller bunden af linjen.
  const yngste = linjernesYngste(model);
  const aarTekst = (id: string) => (model.byId[id]?.years ? ` · ${model.byId[id].years}` : '');
  // Træet uden slægt rummer flere slægters linjer: så samles de pr. slægt, og hver siger sin slægt.
  const { slaegter } = useSlaegter();
  const plads = (noegle: string) => slaegter.findIndex((s) => s.id != null && s.id === slaegtIdAfNoegle(noegle));
  const faedre = linjernesStamfaedre(model);
  const flere = new Set(faedre.map((f) => plads(f.noegle))).size > 1;
  if (flere) faedre.sort((a, b) => plads(a.noegle) - plads(b.noegle));
  const linjer = faedre.map((f) => {
    const y = yngste[f.noegle];
    const slaegt = flere ? slaegter[plads(f.noegle)]?.navn : null;
    return { linje: slaegt && !sammeSlaegtsnavn(slaegt, f.linje) ? `${slaegt} · ${f.linje}` : f.linje, valg: [
      { id: f.id, etiket: '▲ Stamfader', under: navn(f.id) },
      ...(y && y !== f.id ? [{ id: y, etiket: '▼ Yngste', under: `${navn(y)}${aarTekst(y)}` }] : []),
    ] };
  });
  const genveje: { id: string; etiket: string; under: string }[] = [];
  const rod = linjer.length ? null : slaegtensStamfader(model);
  if (rod) genveje.push({ id: rod, etiket: '▲ Slægtens stamfader', under: navn(rod) });
  const mig = meId && model.byId[meId] ? { id: meId, etiket: '★ Mig', under: navn(meId) } : null; // øverst (projektejeren 29/11)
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
          style={{ position: 'absolute', top: '100%', left: 0, zIndex: 30, width: 340, maxHeight: '70vh', overflowY: 'auto', background: T.surfaceRaised, border: `1px solid ${T.line}`, borderRadius: radius.card, boxShadow: shadow.popover, padding: 10 }}>
          <button type="button" style={{ ...knap, fontWeight: 600, color: T.bordeaux }} onClick={() => { setAaben(false); onSoeg(); }}>Søg efter en person…</button>
          {mig && (
            <button type="button" style={knap} onClick={() => vaelg(mig.id)}>
              <span style={{ fontWeight: 600, color: T.bordeaux }}>{mig.etiket}</span>
              <span style={{ display: 'block', fontSize: 12.5, color: T.inkMuted }}>{mig.under}</span>
            </button>
          )}
          {linjer.map((l) => (
            <div key={l.linje} role="group" aria-label={l.linje} style={{ padding: '6px 4px 8px' }}>
              <div style={{ fontFamily: T.mono, fontSize: 9.5, letterSpacing: '.1em', textTransform: 'uppercase', color: T.goldInk, marginBottom: 5 }}>{l.linje}</div>
              <div style={{ display: 'flex', gap: 6 }}>
                {l.valg.map((v) => (
                  <button key={v.etiket} type="button" onClick={() => vaelg(v.id)}
                    style={{ ...knap, flex: 1, width: 'auto', padding: '7px 9px', border: `1px solid ${T.line}`, borderRadius: 8, background: T.surfaceGround }}>
                    <span style={{ fontWeight: 600, color: T.bordeaux }}>{v.etiket}</span>
                    <span style={{ display: 'block', fontSize: 12, color: T.inkMuted }}>{v.under}</span>
                  </button>
                ))}
              </div>
            </div>
          ))}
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
