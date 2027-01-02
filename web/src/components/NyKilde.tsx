// »+ Ny kilde« i kildefeltet (#552, R40-05): en kirkebog, et skifte eller et andet værk registreres og vælges med det samme.
// Skrivningen kommer fra Redaktion gennem konteksten, så formularerne med et kildefelt ikke skal kende den.
import { createContext, useContext, useEffect, useId, useRef, useState, type CSSProperties } from 'react';
import { T } from '../theme';
import { useUgemt } from '../data/ugemt';

export type NyKildeInput = { titel: string; slags: string; aar: number | null };
/** Svarer med kildens id, 'gemt' (oprettet, men id'et gik tabt: vælges på listen) eller null (øvetilstand eller fejl). Uden vært vises knappen ikke. */
export const OpretKildeContext = createContext<((kilde: NyKildeInput) => Promise<number | 'gemt' | null>) | null>(null);

const SLAGS = [['kirkebog', 'Kirkebog'], ['skifte', 'Skifte'], ['bog', 'Bog'], ['artikel', 'Artikel'], ['arkivalie', 'Andet fra et arkiv']] as const;
const TOM = { titel: '', slags: 'kirkebog', aar: '' };
const inp: CSSProperties = { width: '100%', fontSize: 14, color: T.ink, background: '#fff', border: `1px solid ${T.lineStrong}`, borderRadius: 7, padding: '8px 10px' };
const lbl: CSSProperties = { display: 'block', fontSize: 12, fontWeight: 600, color: T.inkMuted, marginBottom: 4 };
const knap: CSSProperties = { fontFamily: 'inherit', border: 0, background: 'none', padding: '4px 0', fontSize: 13, fontWeight: 600, color: T.bordeaux, cursor: 'pointer' };

/** ugemtNoegle: formularens egen nøgle, så dens præfiks også dækker en kilde, der er ved at blive skrevet (data/ugemt). */
export function NyKilde({ onOprettet, ugemtNoegle }: { onOprettet: (id: number) => void; ugemtNoegle?: string }) {
  const opret = useContext(OpretKildeContext);
  const uid = useId();
  const [aaben, setAaben] = useState(false);
  const [v, setV] = useState(TOM);
  const [gemmer, setGemmer] = useState(false);
  // Kildefeltet kan være ændret, mens der gemmes: den nyeste onOprettet bruges.
  const oprettet = useRef(onOprettet);
  useEffect(() => { oprettet.current = onOprettet; });
  const monteret = useRef(true);
  useEffect(() => { monteret.current = true; return () => { monteret.current = false; }; }, []);
  const nulstil = () => { setV(TOM); setAaben(false); };
  useUgemt({ noegle: `${ugemtNoegle ?? 'kilde'}:ny-kilde:${uid}`, navn: 'Ny kilde', tekst: v.titel, aendret: aaben && (v.titel !== '' || v.aar !== ''), nulstil });
  if (!opret) return null;
  if (!aaben) return <button type="button" onClick={() => setAaben(true)} style={knap}>+ Ny kilde</button>;
  const klar = v.titel.trim() !== '' && /^(\d{3,4})?$/.test(v.aar.trim()) && !gemmer;
  const gem = async () => {
    if (!klar) return;
    setGemmer(true);
    try {
      const id = await opret({ titel: v.titel.trim(), slags: v.slags, aar: v.aar.trim() ? Number(v.aar) : null });
      if (id == null || !monteret.current) return;
      nulstil();
      if (id !== 'gemt') oprettet.current(id);
    } finally { if (monteret.current) setGemmer(false); }
  };
  return (
    <fieldset disabled={gemmer} aria-label="Ny kilde" style={{ border: `1px solid ${T.line}`, borderRadius: 8, padding: 10, margin: '8px 0 0', minWidth: 0 }}>
      <label htmlFor={`${uid}-titel`} style={lbl}>Titel, som læserne skal se den</label>
      <input id={`${uid}-titel`} autoFocus value={v.titel} placeholder="fx Eksempel Sogns kirkebog 1791–1814" onChange={(e) => setV({ ...v, titel: e.target.value })} style={inp} />
      <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap', marginTop: 8 }}>
        <div style={{ flex: '1 1 150px' }}>
          <label htmlFor={`${uid}-slags`} style={lbl}>Slags</label>
          <select id={`${uid}-slags`} value={v.slags} onChange={(e) => setV({ ...v, slags: e.target.value })} style={inp}>
            {SLAGS.map(([id, navn]) => <option key={id} value={id}>{navn}</option>)}
          </select>
        </div>
        <div style={{ flex: '0 1 110px' }}>
          <label htmlFor={`${uid}-aar`} style={lbl}>År (valgfrit)</label>
          <input id={`${uid}-aar`} inputMode="numeric" value={v.aar} onChange={(e) => setV({ ...v, aar: e.target.value })} style={inp} />
        </div>
      </div>
      <div style={{ display: 'flex', gap: 14, marginTop: 8 }}>
        <button type="button" disabled={!klar} onClick={() => void gem()} style={{ ...knap, opacity: klar ? 1 : 0.45 }}>{gemmer ? 'Opretter…' : 'Opret kilden'}</button>
        <button type="button" onClick={nulstil} style={{ ...knap, color: T.inkMuted }}>Annullér</button>
      </div>
    </fieldset>
  );
}
