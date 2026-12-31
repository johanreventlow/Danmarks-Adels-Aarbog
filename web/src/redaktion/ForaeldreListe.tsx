import { useEffect, useState } from 'react';
import { fetchForaeldreKonflikter, manglerAfgoerelse, type ForaeldreKonflikt } from '../data/redaktionRead';
import { Link } from '../Link';
import { redaktionPersonPath } from '../data/nav';
import { T } from '../theme';
import type { FORAELDRE_FILTRE } from './adresse';

type Filter = (typeof FORAELDRE_FILTRE)[number];
const LABEL: Record<Filter, string> = { mangler: 'Mangler afgørelse', alle: 'Alle' };

/** Arbejdskøen »Forældre-konflikter« (#554, #552). Filteret står i adressen. */
export function ForaeldreListe({ revision, filter, onFilter, onOpen }: { revision: number; filter: Filter; onFilter: (f: Filter) => void; onOpen: (personId: string) => void }) {
  const [rows, setRows] = useState<ForaeldreKonflikt[] | undefined>(undefined);
  const [fejl, setFejl] = useState<string | null>(null); // review 30/Codex #2: fejl må ikke maskeres som "ingen konflikter"
  useEffect(() => {
    let alive = true;
    fetchForaeldreKonflikter().then((r) => { if (alive) { setRows(r); setFejl(null); } }).catch((e) => { if (alive) setFejl(String((e as { message?: string })?.message ?? e)); });
    return () => { alive = false; };
  }, [revision]);
  const viste = filter === 'alle' ? rows : rows?.filter(manglerAfgoerelse);
  return (
    <div style={{ padding: '18px 22px', maxWidth: 720 }}>
      <div style={{ fontFamily: T.serif, fontSize: 22, color: T.ink, marginBottom: 6 }}>Forældre-konflikter</div>
      <div style={{ fontSize: 13.5, color: T.inkMuted, marginBottom: 12, lineHeight: 1.5 }}>
        Personer hvor to udgaver påstår forskellige forældrefamilier. Åbn personen for at se påstandene side om side og vælge den kanoniske (bevarer begge, kildebundet).
      </div>
      <div role="group" aria-label="Filter" style={{ display: 'flex', gap: 6, marginBottom: 16 }}>
        {(Object.keys(LABEL) as Filter[]).map((f) => (
          <button key={f} type="button" aria-pressed={f === filter} onClick={() => onFilter(f)}
            style={{ border: 0, borderRadius: 6, padding: '5px 9px', cursor: 'pointer', fontFamily: T.sans, fontSize: 12.5, fontWeight: 600, background: f === filter ? T.bordeaux : T.surfaceSunken, color: f === filter ? T.onBordeaux : T.inkSecondary }}>
            {LABEL[f]}{rows && !fejl ? ` (${f === 'alle' ? rows.length : rows.filter(manglerAfgoerelse).length})` : ''}
          </button>
        ))}
      </div>
      {fejl ? (
        <div style={{ fontSize: 13.5, color: T.danger, background: '#faf1dc', border: '1px solid rgba(136,26,51,.3)', borderRadius: 8, padding: '10px 13px' }}>Kunne ikke hente konflikt-listen: {fejl}. (Konflikter kan ikke vises — ikke nødvendigvis fordi der ingen er.)</div>
      ) : viste === undefined ? (
        <div style={{ fontSize: 13.5, color: T.inkMuted }}>Henter…</div>
      ) : viste.length === 0 ? (
        <div style={{ fontSize: 13.5, color: T.inkMuted }}>{filter === 'alle' ? 'Ingen forældre-konflikter — alle personer har én afklaret forældrefamilie.' : 'Ingen forældre-konflikter mangler afgørelse.'}</div>
      ) : (
        viste.map((r) => (
          <Link key={r.factId} href={redaktionPersonPath(String(r.personId))} onNavigate={() => onOpen(String(r.personId))}
            style={{ display: 'flex', alignItems: 'center', gap: 10, padding: '11px 13px', marginBottom: 8,
              border: '1px solid rgba(136,26,51,.25)', borderRadius: 10, background: '#faf1dc' }}>
            <span style={{ fontFamily: T.mono, fontSize: 10, letterSpacing: '.1em', textTransform: 'uppercase', color: T.bordeaux }}>{r.ukendt ? 'forældre ukendt' : r.status ?? 'omstridt'}</span>
            <div style={{ flex: 1, fontSize: 14.5, color: T.inkSecondary, fontWeight: 600 }}>{r.navn ?? `Person ${r.personId}`}</div>
            <span style={{ fontSize: 12.5, color: T.inkMuted }}>{r.antalFamilier} familier · {r.antalPaastande} påstande</span>
            <span style={{ color: T.bordeaux, fontSize: 16 }}>→</span>
          </Link>
        ))
      )}
    </div>
  );
}
