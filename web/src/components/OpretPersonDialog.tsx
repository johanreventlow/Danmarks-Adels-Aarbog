// #553: opret en ny person i web-redaktionen (red_opret_person, samme felter som mobilens OpretSheet).
// Dialogen skriver aldrig selv: onOpret sender gennem Redaktion's submitChange-flow (dry-run/LIVE, skrivedialog).
// Personen oprettes altid som privat (databasen), så den er skjult for læserne, til en redaktør gør den offentlig.
import { useRef, useState } from 'react';
import { T } from '../theme';
import { forladSikkert, useUgemt } from '../data/ugemt';
import { useModalFokus } from './useModalFokus';

export const OPRET_PERSON_NOEGLE = 'person:ny';

export type OpretPersonInput = { navn: string; koen: '' | 'mand' | 'kvinde' | 'ukendt'; levende: boolean; foedtRaw: string; doedRaw: string; titelRaw: string };

export function OpretPersonDialog({ startNavn, kobling, onOpret, onLuk }: {
  startNavn: string;
  kobling?: string;                    // fx »som barn i familien« — vises, når personen kobles straks efter oprettelsen
  onOpret: (input: OpretPersonInput) => Promise<void>;
  onLuk: () => void;
}) {
  const ref = useRef<HTMLFormElement>(null);
  const [start] = useState<OpretPersonInput>({ navn: startNavn, koen: '', levende: false, foedtRaw: '', doedRaw: '', titelRaw: '' });
  const [v, setV] = useState(start);
  const [busy, setBusy] = useState(false);
  useUgemt({
    noegle: OPRET_PERSON_NOEGLE, navn: 'Opret person', tekst: v.navn, nulstil: () => setV(start),
    aendret: (Object.keys(start) as (keyof OpretPersonInput)[]).some((k) => v[k] !== start[k]),
  });
  // Mens personen oprettes, kan dialogen ikke lukkes. Escape og klik udenfor spørger ved ændret indhold; »Annullér« kasserer (#552).
  const annuller = () => { if (!busy) onLuk(); };
  const lukUdenom = () => { if (!busy) forladSikkert(onLuk, OPRET_PERSON_NOEGLE); };
  useModalFokus(ref, { onEscape: lukUdenom });
  const kan = v.navn.trim() !== '' && !busy;
  const saet = <K extends keyof OpretPersonInput>(k: K, val: OpretPersonInput[K]) => setV((x) => ({ ...x, [k]: val }));
  const felt: React.CSSProperties = { width: '100%', fontSize: 14, color: T.ink, background: '#fff', border: `1px solid ${T.lineStrong}`, borderRadius: 7, padding: '7px 9px' };
  const lbl: React.CSSProperties = { display: 'block', fontSize: 12, fontWeight: 600, color: T.inkMuted, margin: '10px 0 4px' };
  return (
    <div onClick={lukUdenom} style={{ position: 'fixed', inset: 0, background: 'rgba(34,27,22,.55)', display: 'flex', alignItems: 'center', justifyContent: 'center', zIndex: 97, padding: 24 }}>
      <form ref={ref} role="dialog" aria-modal="true" aria-labelledby="opret-person-titel" onClick={(e) => e.stopPropagation()}
        onSubmit={async (e) => { e.preventDefault(); if (!kan) return; setBusy(true); try { await onOpret(v); } finally { setBusy(false); } }}
        style={{ width: 440, maxWidth: '100%', maxHeight: '86vh', overflowY: 'auto', background: T.surfaceRaised, borderRadius: 16, border: '1px solid rgba(34,31,26,.14)', boxShadow: '0 24px 60px rgba(0,0,0,.3)', padding: '18px 22px 18px' }}>
        <h2 id="opret-person-titel" style={{ margin: 0, fontFamily: T.serif, fontSize: 21, fontWeight: 600 }}>Opret person</h2>
        <p style={{ fontSize: 13, color: T.inkMuted, lineHeight: 1.5, margin: '4px 0 2px' }}>
          Personen oprettes som <b>privat</b> og er skjult for læserne, til du gør den offentlig på personens side.
          {kobling ? <> Bagefter kobles personen {kobling}.</> : null}
        </p>
        <fieldset disabled={busy} style={{ border: 0, padding: 0, margin: 0, minWidth: 0 }}>
        <label htmlFor="op-navn" style={lbl}>Navn</label>
        <input id="op-navn" value={v.navn} onChange={(e) => saet('navn', e.target.value)} style={felt} />
        <label htmlFor="op-koen" style={lbl}>Køn</label>
        <select id="op-koen" value={v.koen} onChange={(e) => saet('koen', e.target.value as OpretPersonInput['koen'])} style={felt}>
          <option value="">Ikke angivet</option><option value="mand">Mand</option><option value="kvinde">Kvinde</option><option value="ukendt">Ukendt</option>
        </select>
        <label style={{ ...lbl, display: 'flex', alignItems: 'center', gap: 8, fontWeight: 600 }}>
          <input type="checkbox" checked={v.levende} onChange={(e) => saet('levende', e.target.checked)} /> Personen lever
        </label>
        {v.levende && <div style={{ fontSize: 12.5, color: T.inkSecondary, lineHeight: 1.5 }}>Nulevende personer vises kun for redaktører (GDPR).</div>}
        <label htmlFor="op-foedt" style={lbl}>Født (som kilden skriver det)</label>
        <input id="op-foedt" value={v.foedtRaw} onChange={(e) => saet('foedtRaw', e.target.value)} placeholder="fx 3. maj 1801" style={felt} />
        <label htmlFor="op-doed" style={lbl}>Død (som kilden skriver det)</label>
        <input id="op-doed" value={v.doedRaw} onChange={(e) => saet('doedRaw', e.target.value)} disabled={v.levende} style={{ ...felt, opacity: v.levende ? 0.5 : 1 }} />
        <label htmlFor="op-titel" style={lbl}>Titel/rang</label>
        <input id="op-titel" value={v.titelRaw} onChange={(e) => saet('titelRaw', e.target.value)} style={felt} />
        <p style={{ fontSize: 12, color: T.inkMuted, lineHeight: 1.5, margin: '10px 0 0' }}>
          Oplysningerne gemmes uden kilde; tilføj kilden på personens side bagefter.
        </p>
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 14 }}>
          <button type="button" onClick={annuller} style={{ border: 0, background: 'transparent', fontSize: 13, fontWeight: 600, color: T.inkMuted, padding: '8px 10px', cursor: 'pointer' }}>Annullér</button>
          <button type="submit" disabled={!kan} style={{ border: 0, fontSize: 13, fontWeight: 600, color: T.onBordeaux, background: T.bordeaux, borderRadius: 7, padding: '8px 13px', cursor: kan ? 'pointer' : 'default', opacity: kan ? 1 : 0.45 }}>
            {busy ? 'Opretter…' : 'Opret person'}
          </button>
        </div>
        </fieldset>
      </form>
    </div>
  );
}
