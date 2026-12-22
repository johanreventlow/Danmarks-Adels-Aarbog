// Steder (redaktion): »Brugt af« — hvilke fakta, godser og børnesteder der bruger det valgte sted, og bogens ordlyd.
// Indlæses ved skift af sted og efter ændringer. Valg af fakta styres af den kaldende rude.
import { UDEN_NAVN } from '@daa/core';
import { useEffect, useRef, useState } from 'react';
import { T } from '../../theme';
import { hentStedBrug, type StedBrug as StedBrugData, type StedBrugFaktum } from '../../data/kortredaktoer';
import { Link } from '../../Link';
import { kerneord } from './stedNavneTjek';

const MAX_HOEJDE = 240;
const MAX_VALGTE = 200;

const aarAf = (f: StedBrugFaktum): string | null => f.dato_raw ?? (f.date_min ? f.date_min.slice(0, 4) : null);
const kildeTekst = (k: { kilde: string | null; side: string | null }): string | null =>
  k.kilde ? (k.side ? `${k.kilde}, s. ${k.side}` : k.kilde) : null;
const harTekst = (f: StedBrugFaktum): boolean => f.narrativ != null || f.kilder.some((k) => (k.citat ?? '').trim() !== '');
const personHref = (id: string) => `/redaktion/person/${id}`;

// Teksten med kerneordet fremhævet (uafhængigt af store/små bogstaver).
function Fremhaevet({ tekst, ord }: { tekst: string; ord: string | null }) {
  if (!ord) return <>{tekst}</>;
  const dele = tekst.split(new RegExp(`(${ord.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')})`, 'gi'));
  return <>{dele.map((d, i) => (i % 2 === 1 ? <mark key={i}>{d}</mark> : <span key={i}>{d}</span>))}</>;
}

function PersonLink({ id, navn }: { id: string; navn: string | null }) {
  return (
    <Link href={personHref(id)} target="_blank" rel="noopener noreferrer" style={{ color: T.bordeaux, fontWeight: 600 }}>
      {navn ?? `Person ${id}`}
    </Link>
  );
}

function Faktum({ f, ord, markeret, valgt, onValg, travl }: {
  f: StedBrugFaktum;
  ord: string | null;
  markeret: boolean;
  valgt: boolean;
  onValg?: (valgt: boolean) => void;
  travl: boolean;
}) {
  const [aaben, setAaben] = useState(false);
  const aar = aarAf(f);
  const kilde = f.kilder.length > 0 ? kildeTekst(f.kilder[0]) : null;
  return (
    <li style={{ padding: '6px 0', borderTop: `1px solid ${T.line}`, fontSize: 13, color: T.ink }}>
      <div style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'baseline', gap: '2px 8px' }}>
        {onValg ? (
          <input type="checkbox" aria-label={`Vælg ${f.faktatype} (#${f.fact_id})`} checked={valgt} disabled={travl}
            onChange={(e) => onValg(e.target.checked)} />
        ) : null}
        {f.subjekt_type === 'person'
          ? <PersonLink id={f.subjekt_id} navn={f.navn} />
          : f.partnere && f.partnere.length > 0
            ? <span>{f.partnere.map((p, i) => <span key={p.person_id}>{i > 0 ? ' og ' : ''}<PersonLink id={p.person_id} navn={p.navn} /></span>)}{' '}</span>
            : <span style={{ fontWeight: 600 }}>{f.subjekt_type === 'family' ? `Familie ${f.subjekt_id}` : `${f.subjekt_type} ${f.subjekt_id}`}</span>}
        {f.levende ? <span title="Levende person" style={{ fontSize: 11, fontWeight: 600, color: T.bordeaux, border: `1px solid ${T.bordeaux}`, borderRadius: 8, padding: '0 6px' }}>levende</span> : null}
        {f.konklusion_status === 'tilbagetrukket' ? <span title="Faktummet er trukket tilbage og vises ikke for læsere" style={{ fontSize: 11, fontWeight: 600, color: T.inkMuted, border: `1px solid ${T.lineStrong}`, borderRadius: 8, padding: '0 6px' }}>tilbagetrukket</span> : null}
        <span style={{ color: T.inkMuted }}>{f.faktatype}{' '}</span>
        {markeret ? <mark>Låst af import</mark> : null}
        {aar ? <span style={{ color: T.inkMuted }}>{aar}{' '}</span> : null}
        {kilde ? <span style={{ color: T.inkMuted }}>· {kilde}</span> : null}
        {harTekst(f) ? (
          <button type="button" aria-expanded={aaben} onClick={() => setAaben((v) => !v)}
            style={{ border: 0, background: 'none', padding: 0, fontSize: 12.5, color: T.bordeaux, cursor: 'pointer', textDecoration: 'underline' }}>
            {aaben ? 'Skjul tekst' : 'Vis tekst'}
          </button>
        ) : null}
      </div>
      {aaben ? (
        <div style={{ marginTop: 5 }}>
          {f.kilder.filter((k) => (k.citat ?? '').trim() !== '').map((k) => (
            <blockquote key={k.citation_id} style={{ margin: '4px 0', paddingLeft: 10, borderLeft: `3px solid ${T.lineStrong}`, color: T.inkSecondary }}>
              <Fremhaevet tekst={k.citat as string} ord={ord} />
              {kildeTekst(k) ? <div style={{ fontSize: 11.5, color: T.inkMuted }}>{kildeTekst(k)}{k.valgt ? ' · valgt påstand' : ''}</div> : null}
            </blockquote>
          ))}
          {f.narrativ ? (
            <blockquote style={{ margin: '4px 0', paddingLeft: 10, borderLeft: `3px solid ${T.lineStrong}`, color: T.inkSecondary }}>
              <div style={{ fontSize: 11.5, fontWeight: 600, color: T.inkMuted }}>Fra biografien</div>
              <Fremhaevet tekst={f.narrativ.uddrag} ord={ord} />
              {kildeTekst(f.narrativ) ? <div style={{ fontSize: 11.5, color: T.inkMuted }}>{kildeTekst(f.narrativ)}</div> : null}
            </blockquote>
          ) : null}
        </div>
      ) : null}
    </li>
  );
}

const overskrift: React.CSSProperties = { fontSize: 12, fontWeight: 600, color: T.inkMuted, margin: '10px 0 2px' };

export function StedBrug({ stedId, revision = 0, markeret, valgte, onValgte, travl = false }: {
  stedId: string;
  revision?: number;
  markeret?: string | null;
  valgte?: Set<string>;
  onValgte?: (s: Set<string>) => void;
  travl?: boolean;
}) {
  const [data, setData] = useState<StedBrugData | null>(null);
  const [fejl, setFejl] = useState('');
  const [visValgloft, setVisValgloft] = useState(false);
  const valgtSted = useRef(stedId);

  // Kun et skift af sted rydder valget. Efter ændringer på samme sted rydder eller beskærer ruden det selv.
  useEffect(() => {
    if (valgtSted.current === stedId) return;
    valgtSted.current = stedId;
    if (valgte?.size) onValgte?.(new Set());
  }, [stedId, valgte, onValgte]);

  useEffect(() => { setVisValgloft(false); }, [stedId, revision]);

  useEffect(() => {
    let aktuel = true;
    setData(null);
    setFejl('');
    hentStedBrug(stedId).then(
      (d) => { if (aktuel) setData(d); },
      (e) => { if (aktuel) setFejl(String((e as Error)?.message ?? e)); },
    );
    return () => { aktuel = false; };
  }, [stedId, revision]);

  const ord = data ? kerneord(data.sted.navn ?? '') : null;
  const tomt = data != null && data.antal.fakta === 0 && data.antal.godser === 0;

  function vaelgAlleViste() {
    if (!data || !onValgte || travl) return;
    onValgte(new Set(data.fakta.slice(0, MAX_VALGTE).map((f) => f.fact_id)));
    setVisValgloft(data.fakta.length > MAX_VALGTE);
  }

  function vaelgFaktum(id: string, valgt: boolean) {
    if (!onValgte || travl) return;
    const nye = new Set(valgte);
    if (valgt && !nye.has(id) && nye.size >= MAX_VALGTE) {
      setVisValgloft(true);
      return;
    }
    if (valgt) nye.add(id);
    else nye.delete(id);
    setVisValgloft(false);
    onValgte(nye);
  }

  return (
    <details open style={{ marginTop: 10 }}>
      <summary style={{ cursor: 'pointer', fontFamily: T.mono, fontSize: 10, letterSpacing: '.14em', textTransform: 'uppercase', color: T.goldInk }}>Brugt af</summary>
      <div data-testid="sted-brug" style={{ maxHeight: MAX_HOEJDE, overflowY: 'auto', marginTop: 6, paddingRight: 4 }}>
        {fejl ? <div role="alert" style={{ fontSize: 13, color: T.danger }}>{fejl}</div> : null}
        {!data && !fejl ? <div style={{ fontSize: 13, color: T.inkMuted }}>Henter…</div> : null}
        {data ? (
          <>
            {tomt ? <div style={{ fontSize: 13, color: T.inkMuted }}>Stedet bruges ikke af nogen fakta eller godser.</div> : null}
            {data.fakta.length > 0 ? (
              <>
                <div style={{ ...overskrift, marginTop: 0 }}>Fakta ({data.antal.fakta})</div>
                {data.afkortet ? (
                  <div style={{ fontSize: 12.5, color: T.inkMuted }}>
                    Viser de første {data.fakta.length} af {data.antal.fakta} fakta{onValgte ? ' — kun de viste kan vælges.' : ''}
                  </div>
                ) : null}
                {onValgte ? (
                  <>
                    <button type="button" disabled={travl} onClick={vaelgAlleViste}>Vælg alle viste (højst 200)</button>
                    {visValgloft ? <div role="status" style={{ fontSize: 12.5, color: T.inkMuted }}>200 begivenheder er valgt. Du kan vælge højst 200 ad gangen.</div> : null}
                  </>
                ) : null}
                <ul style={{ listStyle: 'none', margin: 0, padding: 0 }}>
                  {data.fakta.map((f) => (
                    <Faktum key={f.fact_id} f={f} ord={ord} markeret={f.fact_id === markeret}
                      valgt={valgte?.has(f.fact_id) ?? false} travl={travl}
                      onValg={onValgte ? (valgt) => vaelgFaktum(f.fact_id, valgt) : undefined} />
                  ))}
                </ul>
              </>
            ) : null}
            {data.godser.length > 0 ? (
              <>
                <div style={overskrift}>Godser ({data.antal.godser})</div>
                <ul style={{ listStyle: 'none', margin: 0, padding: 0 }}>
                  {data.godser.map((g) => (
                    <li key={g.id} style={{ padding: '4px 0', borderTop: `1px solid ${T.line}`, fontSize: 13, color: T.ink }}>
                      <span style={{ fontWeight: 600 }}>{g.navn ?? `Gods ${g.id}`}</span>
                      <span style={{ color: T.inkMuted }}> · {g.som === 'godssted' ? 'har stedet som godssted' : 'ligger i stedet'}</span>
                      {g.ejere.length > 0 ? (
                        <div style={{ color: T.inkMuted }}>
                          Ejere:{' '}
                          {g.ejere.map((e, i) => (
                            <span key={`${e.person_id}-${i}`}>
                              {i > 0 ? ', ' : ''}<PersonLink id={e.person_id} navn={e.navn} />{e.periode_raw ? ` (${e.periode_raw})` : ''}
                            </span>
                          ))}
                        </div>
                      ) : null}
                    </li>
                  ))}
                </ul>
              </>
            ) : null}
            {data.boern.length > 0 ? (
              <>
                <div style={overskrift}>Underordnede steder ({data.antal.boern})</div>
                <div style={{ fontSize: 13, color: T.ink }}>
                  {data.boern.map((b) => (b.type ? `${b.navn ?? UDEN_NAVN} (${b.type})` : (b.navn ?? UDEN_NAVN))).join(', ')}
                </div>
              </>
            ) : null}
          </>
        ) : null}
      </div>
    </details>
  );
}
