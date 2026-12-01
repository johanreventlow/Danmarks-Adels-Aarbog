// #389: fælles kildefelt til Redaktions oplysningsformularer — bog, trykt side, »bogens ord / min vurdering« og note.
// Ren komponent: kilderne kommer udefra (fetchSources), og intet gemmes her. Ingen forvalgt bog, og intet forvalg af
// bogens ord / min vurdering — en DAA-udgave kan ikke gemmes, før redaktøren har valgt (kildeValgKlar).
import { useId, type CSSProperties } from 'react';
import { T } from '../theme';
import type { SourceRow } from '../data/redaktionRead';

export type KildeValg = { sourceId: number | null; sideTrykt: string; bogensOrd: boolean | null; note: string };
export const TOM_KILDE: KildeValg = { sourceId: null, sideTrykt: '', bogensOrd: null, note: '' };

const erDaaUdgave = (sources: SourceRow[], id: number | null): boolean =>
  id != null && sources.find((s) => s.id === id)?.slags === 'DAA-udgave';

export function kildeValgKlar(v: KildeValg, sources: SourceRow[]): boolean {
  return !(erDaaUdgave(sources, v.sourceId) && v.bogensOrd === null);
}

const inp: CSSProperties = { fontSize: 14, color: T.ink, background: '#fff', border: `1px solid ${T.lineStrong}`, borderRadius: 7, padding: '8px 10px', outline: 'none' };
const lbl: CSSProperties = { display: 'block', fontSize: 12, fontWeight: 600, color: T.inkMuted, marginBottom: 4 };

export function KildeFelt({ sources, vaerdi, onChange, fejl, advarsel, dryRun, kildelisteFejl }: {
  sources: SourceRow[]; vaerdi: KildeValg; onChange: (v: KildeValg) => void;
  fejl?: string | null; advarsel?: string | null; dryRun?: boolean;
  kildelisteFejl?: boolean; // fetchSources fejlede: listen er tom, og feltet siger det
}) {
  const uid = useId(); // unikke id'er og radionavn pr. forekomst (komponenten bruges i flere formularer)
  const harBog = vaerdi.sourceId != null;
  const daa = erDaaUdgave(sources, vaerdi.sourceId);
  // fetchSources leverer nyeste først; sorteringen her gør komponenten uafhængig af kaldeordenen (stabil sortering).
  const sorteret = [...sources].sort((a, b) => {
    if (a.aar == null || b.aar == null) return a.aar == null && b.aar == null ? 0 : a.aar == null ? 1 : -1;
    return b.aar - a.aar;
  });
  const navn = (s: SourceRow) => s.udgave ?? s.titel ?? `Kilde #${s.id}`;
  // En forudfyldt kilde, der ikke står i listen (fx fordi listen ikke kunne hentes), vises med sit id, så valget viser
  // den rigtige værdi og ikke falder tavst tilbage til »Vælg bog …«.
  const ukendt = harBog && !sources.some((s) => s.id === vaerdi.sourceId) ? vaerdi.sourceId : null;
  const radio = (v: boolean, tekst: string) => (
    <label style={{ fontSize: 13, color: T.ink, display: 'inline-flex', alignItems: 'center', gap: 6 }}>
      <input type="radio" name={`${uid}-bogens-ord`} checked={vaerdi.bogensOrd === v}
        onChange={() => onChange({ ...vaerdi, bogensOrd: v })} />
      {tekst}
    </label>
  );
  return (
    <div style={{ marginTop: 7 }}>
      <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap', alignItems: 'flex-end' }}>
        <div style={{ flex: '1 1 200px' }}>
          <label htmlFor={`${uid}-bog`} style={lbl}>Kilde</label>
          <select id={`${uid}-bog`} value={vaerdi.sourceId ?? ''} style={{ ...inp, width: '100%' }}
            onChange={(e) => onChange({ ...vaerdi, sourceId: e.target.value ? Number(e.target.value) : null, bogensOrd: null })}>
            <option value="">Vælg bog …</option>
            {ukendt != null && <option value={ukendt}>{`Kilde #${ukendt}`}</option>}
            {sorteret.map((s) => <option key={s.id} value={s.id}>{navn(s)}</option>)}
          </select>
          {kildelisteFejl && <div style={{ fontSize: 12.5, color: T.inkMuted, marginTop: 4 }}>Kildelisten kunne ikke hentes.</div>}
        </div>
        <div style={{ flex: '0 1 110px' }}>
          <label htmlFor={`${uid}-side`} style={lbl}>Trykt side</label>
          <input id={`${uid}-side`} value={vaerdi.sideTrykt} disabled={!harBog} placeholder="fx 55"
            onChange={(e) => onChange({ ...vaerdi, sideTrykt: e.target.value })}
            style={{ ...inp, width: '100%', opacity: harBog ? 1 : 0.55 }} />
        </div>
      </div>
      {daa && (
        <fieldset style={{ border: 'none', padding: 0, margin: '8px 0 0', display: 'flex', gap: 16, flexWrap: 'wrap' }}>
          <legend style={{ ...lbl, padding: 0 }}>Hvis ord er det?</legend>
          {radio(true, 'Bogen siger dette (rettet læsning)')}
          {radio(false, 'Min vurdering, med henvisning til bogen')}
        </fieldset>
      )}
      <div style={{ marginTop: 8 }}>
        <label htmlFor={`${uid}-note`} style={lbl}>Note (offentlig — ingen interne bemærkninger)</label>
        <input id={`${uid}-note`} value={vaerdi.note} placeholder="fx »nr. 5«"
          onChange={(e) => onChange({ ...vaerdi, note: e.target.value })} style={{ ...inp, width: '100%' }} />
      </div>
      {advarsel && <div style={{ fontSize: 12.5, color: T.inkMuted, marginTop: 6 }}>{advarsel}</div>}
      {dryRun && <div style={{ fontSize: 12.5, color: T.inkMuted, marginTop: 6 }}>Siden er ikke kontrolleret i prøvetilstand</div>}
      {fejl && <div role="alert" style={{ fontSize: 12.5, color: T.danger, marginTop: 6 }}>{fejl}</div>}
    </div>
  );
}
