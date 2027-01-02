// #389: fælles kildefelt til Redaktions oplysningsformularer — bog, trykt side, »bogens ord / min vurdering« og note.
// Ren komponent: kilderne kommer udefra (fetchSources), og intet gemmes her (»+ Ny kilde« gemmer gennem Redaktion).
// Ingen forvalgt bog, og intet forvalg af bogens ord / min vurdering — en DAA-udgave kan ikke gemmes, før redaktøren har valgt (kildeValgKlar).
import { useId, type CSSProperties } from 'react';
import { kildefeltTekst } from '@daa/core';
import { T } from '../theme';
import { NyKilde } from './NyKilde';
import type { SourceRow } from '../data/redaktionRead';
import type { Change } from '../data/redaktionWrite';

export type KildeValg = { sourceId: number | null; sideTrykt: string; bogensOrd: boolean | null; note: string };
export const TOM_KILDE: KildeValg = { sourceId: null, sideTrykt: '', bogensOrd: null, note: '' };
export const sammeKilde = (a: KildeValg, b: KildeValg) =>
  a.sourceId === b.sourceId && a.sideTrykt === b.sideTrykt && a.bogensOrd === b.bogensOrd && a.note === b.note;

const erDaaUdgave = (sources: SourceRow[], id: number | null): boolean =>
  id != null && sources.find((s) => s.id === id)?.slags === 'DAA-udgave';

// Kildevalget som felter på en ændring (kildeFritekst/-SourceId/-SideTrykt/-BogensOrd). Delt af personens fakta og
// familiearkets vielse/skilsmisse (#556).
export type KildeAendring = Pick<Change, 'kildeFritekst' | 'kildeSourceId' | 'kildeSideTrykt' | 'kildeBogensOrd'>;
export function kildeTilAendring(v: KildeValg): KildeAendring {
  const out: KildeAendring = { kildeFritekst: v.note.trim() || undefined };
  if (v.sourceId != null) {
    out.kildeSourceId = v.sourceId;
    out.kildeSideTrykt = v.sideTrykt;
    if (v.bogensOrd != null) out.kildeBogensOrd = v.bogensOrd;
  }
  return out;
}

// En KILDE_-fejl fra databasen som tekst til feltet (uden koden); null for andre fejl.
export const kildeFejlTekst = (msg: string): string | null => /^KILDE_[A-Z_]+: ([\s\S]*)$/.exec(msg)?.[1] ?? null;

// »Forstået som …«: én dag som d.m.åååå, et helt år som »år åååå«, ellers et interval. Delt af personens fakta og
// familiearket (#556).
export function datoForstaaet(min: string | null, max: string | null): string {
  const kort = (iso: string) => { const [y, m, d] = iso.split('-'); return `${Number(d)}.${Number(m)}.${y}`; };
  if (min && max && min === max) return kort(min);
  if (min && max && min.slice(0, 4) === max.slice(0, 4) && min.endsWith('-01-01') && max.endsWith('-12-31')) return `år ${min.slice(0, 4)}`;
  if (min && max) return `${kort(min)} – ${kort(max)}`;
  if (min) return `efter ${kort(min)}`;
  if (max) return `før ${kort(max)}`;
  return 'uden datogrænser';
}

export function kildeValgKlar(v: KildeValg, sources: SourceRow[]): boolean {
  return !(erDaaUdgave(sources, v.sourceId) && v.bogensOrd === null);
}

/** Er der angivet en kilde? Enten en bog (med »bogens ord / min vurdering« for en DAA-udgave) eller en note. */
export const kildeErUdfyldt = (v: KildeValg, sources: SourceRow[]): boolean =>
  kildeValgKlar(v, sources) && (v.sourceId != null || v.note.trim() !== '');

const inp: CSSProperties = { fontSize: 14, color: T.ink, background: '#fff', border: `1px solid ${T.lineStrong}`, borderRadius: 7, padding: '8px 10px', outline: 'none' };
const lbl: CSSProperties = { display: 'block', fontSize: 12, fontWeight: 600, color: T.inkMuted, marginBottom: 4 };

export function KildeFelt({ sources, vaerdi, onChange, fejl, advarsel, dryRun, kildelisteFejl, kunBog = false, personkilde, ugemtNoegle }: {
  sources: SourceRow[]; vaerdi: KildeValg; onChange: (v: KildeValg) => void;
  fejl?: string | null; advarsel?: string | null; dryRun?: boolean;
  kunBog?: boolean; // kun bog og side: ordene er altid bogens, og en note kan ikke gemmes (embeder)
  kildelisteFejl?: boolean; // fetchSources fejlede: listen er tom, og feltet siger det
  // Kilden til en persons oplysning (#552): under feltet står, hvad læserne ser. `skjult` = læserne kan ikke se personens række.
  personkilde?: { faktatype: string; skjult?: boolean };
  ugemtNoegle?: string; // formularens nøgle i data/ugemt, hvor der spørges på et præfiks
}) {
  const uid = useId(); // unikke id'er og radionavn pr. forekomst (komponenten bruges i flere formularer)
  const harBog = vaerdi.sourceId != null;
  const daa = erDaaUdgave(sources, vaerdi.sourceId);
  const noteLabel = personkilde ? 'Note (vises ikke på siden — skriv intet fortroligt)' : 'Note (offentlig — ingen interne bemærkninger)';
  const laeserneId = personkilde ? `${uid}-laeserne` : undefined;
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
          <select id={`${uid}-bog`} aria-describedby={laeserneId} value={vaerdi.sourceId ?? ''} style={{ ...inp, width: '100%' }}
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
      {!kunBog && <NyKilde ugemtNoegle={ugemtNoegle} onOprettet={(id) => onChange({ ...vaerdi, sourceId: id, bogensOrd: null })} />}
      {daa && !kunBog && (
        <fieldset style={{ border: 'none', padding: 0, margin: '8px 0 0', display: 'flex', gap: 16, flexWrap: 'wrap' }}>
          <legend style={{ ...lbl, padding: 0 }}>Hvis ord er det?</legend>
          {radio(true, 'Bogen siger dette (rettet læsning)')}
          {radio(false, 'Min vurdering, med henvisning til bogen')}
        </fieldset>
      )}
      {!kunBog && <div style={{ marginTop: 8 }}>
        <label htmlFor={`${uid}-note`} style={lbl}>{noteLabel}</label>
        <input id={`${uid}-note`} aria-describedby={laeserneId} value={vaerdi.note} placeholder="fx »nr. 5«"
          onChange={(e) => onChange({ ...vaerdi, note: e.target.value })} style={{ ...inp, width: '100%' }} />
      </div>}
      {personkilde && (
        <div id={laeserneId} style={{ fontSize: 12.5, color: T.inkMuted, marginTop: 4 }}>
          {kildefeltTekst({ ...personkilde, etiketAdvarer: true, kilde: !harBog ? 'ingen' : !daa ? 'anden' : vaerdi.bogensOrd === false ? 'vurdering' : 'bogens-ord' })}
        </div>
      )}
      {advarsel && <div style={{ fontSize: 12.5, color: T.inkMuted, marginTop: 6 }}>{advarsel}</div>}
      {dryRun && <div style={{ fontSize: 12.5, color: T.inkMuted, marginTop: 6 }}>Siden er ikke kontrolleret i øvetilstand</div>}
      {fejl && <div role="alert" style={{ fontSize: 12.5, color: T.danger, marginTop: 6 }}>{fejl}</div>}
    </div>
  );
}
