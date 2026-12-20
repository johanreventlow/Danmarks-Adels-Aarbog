// Godsredigering i redaktionen (#555, #554 trin 2). Bygger på #471-funktionerne i prod: ret navn og art
// (red_saet_estate), læg et gods sammen i et andet (red_sammenlaeg_estate) og sæt en gård under et majorat med
// periode og kilde (red_hoerer_under). Komponenten skriver aldrig selv: alle kald går gennem `run` (Redaktion's
// submitChange-flow med dry-run/LIVE, skrivedialog og fejloversættelse).
import { useEffect, useMemo, useRef, useState } from 'react';
import { EJERFORHOLD_ROLLER, ejerforholdKanGemmes } from '@daa/core';
import { T } from '../theme';
import { Link } from '../Link';
import { redaktionPersonPath } from '../data/nav';
import type { Change } from '../data/redaktionWrite';
import { MAJORAT_SLAGS, fetchGodsEjerforhold, type EntityRecord, type GodsEjerforhold, type SourceRow } from '../data/redaktionRead';

// vocab 'estate_slags' (schema.sql). Tom = art ukendt.
export const GODS_ARTER: { kode: string; label: string }[] = [
  { kode: '', label: 'Art ukendt' },
  { kode: 'gård', label: 'Gård' },
  { kode: 'byejendom', label: 'Byejendom' },
  { kode: 'grevskab', label: 'Grevskab (majorat)' },
  { kode: 'baroni', label: 'Baroni (majorat)' },
  { kode: 'stamhus', label: 'Stamhus (majorat)' },
  { kode: 'ikke_gods', label: 'Ikke et gods' },
];
export const erMajorat = (slags: string | null | undefined) => (MAJORAT_SLAGS as readonly string[]).includes(slags ?? '');
// Den underordnede side af »hører under«: databasen tager kun gård eller byejendom (art NULL afvises).
const erGaardEllerByejendom = (slags: string | null | undefined) => slags === 'gård' || slags === 'byejendom';

type RunResultat = { dryRun: boolean } | undefined;
export type GodsPerson = { id: string; navn: string; aar: string; levende?: boolean; privat?: boolean };
// Skelnen mellem navnlige personer: id og et mærke for nulevende/private, så redaktøren ikke vælger forkert.
const personMaerke = (p: GodsPerson): string => [p.levende ? 'nulevende' : '', p.privat ? 'privat' : ''].filter(Boolean).join(', ');

export function GodsRedigering({ gods, side, godser, sources, personer, forvalgtPersonId, revision = 0, run, onAendret, onSammenlagt, onOpenPerson, onEjerTilfoejet }: {
  gods: { id: string; navn: string; slags: string | null };
  side: 'estate' | 'majorat';
  godser: EntityRecord[] | undefined;      // alle ikke-sammenlagte godser (inkl. majorater); undefined = henter
  sources: SourceRow[];
  personer: GodsPerson[];                   // til personsøgningen i »Tilføj ejer«
  forvalgtPersonId?: string;                // personen, redaktøren kom fra (personsidens »Tilføj gods«)
  revision?: number;                        // skifter efter en ændring: ejerlisten genhentes
  run: (change: Change, titel: string) => Promise<RunResultat>;
  onAendret: () => void;                    // efter en LIVE-ændring: genindlæs lister og koblinger
  onSammenlagt: (tilId: string) => void;    // efter en LIVE-sammenlægning: gå til det beholdte gods
  onOpenPerson?: (personId: string) => void; // klik på en ejer i listen
  onEjerTilfoejet?: () => void;             // kun efter en LIVE »Tilføj ejer« (ikke ved andre ændringer)
}) {
  return (
    <>
      <NavnOgArt key={`na:${gods.id}`} gods={gods} run={run} onAendret={onAendret} />
      <HoererUnderForm key={`hu:${gods.id}`} gods={gods} side={side} godser={godser} sources={sources} run={run} onAendret={onAendret} />
      <EjerListe key={`el:${gods.id}`} gods={gods} personer={personer} revision={revision} onOpenPerson={onOpenPerson} />
      <TilfoejEjerForm key={`te:${gods.id}`} gods={gods} sources={sources} personer={personer} forvalgtPersonId={forvalgtPersonId} run={run} onAendret={onAendret} onEjerTilfoejet={onEjerTilfoejet} />
      <Sammenlaeg key={`sl:${gods.id}`} gods={gods} godser={godser} run={run} onSammenlagt={onSammenlagt} />
    </>
  );
}

const sektion = (titel: string) => (
  <div style={{ marginTop: 24, fontFamily: T.mono, fontSize: 10, letterSpacing: '.14em', textTransform: 'uppercase', color: T.goldInk, marginBottom: 10 }}>{titel}</div>
);
const boks: React.CSSProperties = { background: T.surfaceGround, border: `1px solid ${T.line}`, borderRadius: 12, padding: '14px 15px' };
const felt: React.CSSProperties = { width: '100%', fontSize: 14, color: T.ink, background: '#fff', border: `1px solid ${T.lineStrong}`, borderRadius: 7, padding: '7px 9px' };
const lbl: React.CSSProperties = { display: 'block', fontSize: 12, fontWeight: 600, color: T.inkMuted, marginBottom: 4 };
const knap = (aktiv: boolean): React.CSSProperties => ({ border: 0, fontSize: 13, fontWeight: 600, borderRadius: 7, padding: '8px 13px',
  cursor: aktiv ? 'pointer' : 'default', color: T.onBordeaux, background: T.bordeaux, opacity: aktiv ? 1 : 0.45 });
const hjaelp: React.CSSProperties = { fontSize: 12.5, color: T.inkMuted, lineHeight: 1.5, marginTop: 6 };

function NavnOgArt({ gods, run, onAendret }: { gods: { id: string; navn: string; slags: string | null };
  run: (c: Change, t: string) => Promise<RunResultat>; onAendret: () => void }) {
  const [navn, setNavn] = useState(gods.navn);
  const [slags, setSlags] = useState(gods.slags ?? '');
  const aendret = navn.trim() !== gods.navn.trim() || slags !== (gods.slags ?? '');
  const kanGemme = aendret && navn.trim() !== '';
  const gem = async () => {
    if (!kanGemme) return;
    const res = await run({ art: 'saetEstate', subjektType: 'estate', subjektId: gods.id, payload: { navn, slags } }, 'Ret gods');
    if (res && !res.dryRun) onAendret();
  };
  return (
    <>
      {sektion('Navn og art')}
      <div style={boks}>
        <label htmlFor={`gods-navn-${gods.id}`} style={lbl}>Navn</label>
        <input id={`gods-navn-${gods.id}`} value={navn} onChange={(e) => setNavn(e.target.value)} style={felt} />
        <label htmlFor={`gods-art-${gods.id}`} style={{ ...lbl, marginTop: 10 }}>Art</label>
        <select id={`gods-art-${gods.id}`} value={slags} onChange={(e) => setSlags(e.target.value)} style={felt}>
          {GODS_ARTER.map((a) => <option key={a.kode} value={a.kode}>{a.label}</option>)}
        </select>
        <div style={hjaelp}>
          Et nyt navn rettes alle steder, godset nævnes. Bogens oprindelige navneform bevares som citat på ejerforholdene.
          Grevskab, baroni og stamhus er majorater og står under »Majorater«.
        </div>
        <div style={{ marginTop: 10 }}>
          <button type="button" disabled={!kanGemme} onClick={gem} style={knap(kanGemme)}>Gem navn og art</button>
        </div>
      </div>
    </>
  );
}

function HoererUnderForm({ gods, side, godser, sources, run, onAendret }: {
  gods: { id: string; navn: string; slags: string | null }; side: 'estate' | 'majorat';
  godser: EntityRecord[] | undefined; sources: SourceRow[];
  run: (c: Change, t: string) => Promise<RunResultat>; onAendret: () => void;
}) {
  // På et majorat vælges en gård eller byejendom; på et gods vælges et majorat.
  const valg = useMemo(() => (godser ?? []).filter((g) => g.id !== gods.id
    && (side === 'majorat' ? erGaardEllerByejendom(g.slags) : erMajorat(g.slags))), [godser, gods.id, side]);
  const [modpart, setModpart] = useState('');
  const [periode, setPeriode] = useState('');
  const [sourceId, setSourceId] = useState('');
  const [citat, setCitat] = useState('');
  const kanGemme = modpart !== '' && sourceId !== '' && citat.trim() !== '';
  const gem = async () => {
    if (!kanGemme) return;
    const payload = side === 'majorat'
      ? { gaardId: modpart, majoratId: gods.id, periodeRaw: periode, sourceId: Number(sourceId), citat }
      : { gaardId: gods.id, majoratId: modpart, periodeRaw: periode, sourceId: Number(sourceId), citat };
    const res = await run({ art: 'hoererUnder', subjektType: 'estate', subjektId: payload.gaardId, payload }, 'Hører under');
    if (res && !res.dryRun) { setModpart(''); setPeriode(''); setCitat(''); onAendret(); }
  };
  // Et gods, der hverken er gård eller byejendom, kan ikke sættes under et majorat herfra (majorater og »ikke et gods«).
  if (side === 'estate' && !erGaardEllerByejendom(gods.slags)) return null;
  const id = (s: string) => `hu-${s}-${gods.id}`;
  return (
    <>
      {sektion(side === 'majorat' ? 'Tilføj gård eller byejendom under majoratet' : 'Sæt under et majorat')}
      <div style={boks}>
        {godser === undefined ? <div style={{ fontSize: 13.5, color: T.inkMuted }}>Henter godser…</div> : (
          <>
            <label htmlFor={id('modpart')} style={lbl}>{side === 'majorat' ? 'Gård eller byejendom' : 'Majorat'}</label>
            <select id={id('modpart')} value={modpart} onChange={(e) => setModpart(e.target.value)} style={felt}>
              <option value="">Vælg …</option>
              {valg.map((g) => <option key={g.id} value={g.id}>{g.label}</option>)}
            </select>
            <label htmlFor={id('periode')} style={{ ...lbl, marginTop: 10 }}>Periode (som bogen skriver den)</label>
            <input id={id('periode')} aria-label="Periode (som bogen skriver den) for hører under" value={periode} onChange={(e) => setPeriode(e.target.value)} placeholder="fx 1729-1924" style={felt} />
            <label htmlFor={id('kilde')} style={{ ...lbl, marginTop: 10 }}>Kilde</label>
            <select id={id('kilde')} aria-label="Kilde for hører under" value={sourceId} onChange={(e) => setSourceId(e.target.value)} style={felt}>
              <option value="">Vælg kilde …</option>
              {sources.map((s) => <option key={s.id} value={String(s.id)}>{s.udgave || s.titel || `Kilde ${s.id}`}</option>)}
            </select>
            <label htmlFor={id('citat')} style={{ ...lbl, marginTop: 10 }}>Bogens ordlyd</label>
            <input id={id('citat')} aria-label="Bogens ordlyd for hører under" value={citat} onChange={(e) => setCitat(e.target.value)} placeholder="det bogen skriver om tilhøret" style={felt} />
            <div style={hjaelp}>Kilde og bogens ordlyd er påkrævet, så koblingen kan efterprøves.</div>
            <div style={{ marginTop: 10 }}>
              <button type="button" disabled={!kanGemme} onClick={gem} style={knap(kanGemme)}>{side === 'majorat' ? 'Tilføj gård eller byejendom' : 'Sæt under majorat'}</button>
            </div>
          </>
        )}
      </div>
    </>
  );
}

// Ejerne af godset i dag (kun redaktionen): person, rolle, periode og den udgave, påstanden er hentet fra (#749).
// En fejlet hentning vises som fejl, aldrig som en tom liste.
function EjerListe({ gods, personer, revision, onOpenPerson }: {
  gods: { id: string; slags: string | null }; personer: GodsPerson[]; revision: number; onOpenPerson?: (personId: string) => void;
}) {
  const [rows, setRows] = useState<GodsEjerforhold[] | null>(null);
  const [fejl, setFejl] = useState(false);
  useEffect(() => {
    let aktuel = true;
    setFejl(false);
    fetchGodsEjerforhold(gods.id).then((r) => { if (aktuel) setRows(r); }).catch(() => { if (aktuel) { setRows(null); setFejl(true); } });
    return () => { aktuel = false; };
  }, [gods.id, revision]);
  const rolleLabel = (kode: string) => EJERFORHOLD_ROLLER.find((r) => r.kode === kode)?.label ?? kode;
  return (
    <>
      {sektion('Ejere')}
      <div style={boks} data-ejerliste>
        {fejl ? <div style={{ fontSize: 13.5, color: T.inkMuted }}>Kunne ikke hente ejerne</div>
          : rows === null ? <div style={{ fontSize: 13.5, color: T.inkMuted }}>Henter ejere…</div>
          : rows.length === 0 ? <div style={{ fontSize: 13.5, color: T.inkMuted }}>Ingen ejere registreret.</div>
          : rows.map((r) => {
            const p = personer.find((x) => x.id === r.personId);
            return (
              <div key={r.relationId} style={{ marginBottom: 8 }}>
                <Link href={redaktionPersonPath(r.personId)} onNavigate={onOpenPerson ? () => onOpenPerson(r.personId) : undefined} title="Åbn person"
                  style={{ fontFamily: T.serif, fontSize: 16, fontWeight: 600, color: T.bordeaux }}>
                  {p ? `${p.navn}${p.aar ? ` (${p.aar})` : ''} #${r.personId}` : `#${r.personId}`}
                </Link>
                <div style={{ fontSize: 12.5, color: T.inkMuted }}>
                  {rolleLabel(r.rolle)}{r.periode ? ` · ${r.periode}` : ''} · Udgave: {r.udgave ?? '—'}
                </div>
              </div>
            );
          })}
      </div>
    </>
  );
}

// Tilføj et ejerforhold (person → gods) med rolle, periode, kilde og bogens ordlyd (red_tilfoej_ejerforhold).
function TilfoejEjerForm({ gods, sources, personer, forvalgtPersonId, run, onAendret, onEjerTilfoejet }: {
  gods: { id: string; navn: string; slags: string | null }; sources: SourceRow[]; personer: GodsPerson[]; forvalgtPersonId?: string;
  run: (c: Change, t: string) => Promise<RunResultat>; onAendret: () => void; onEjerTilfoejet?: () => void;
}) {
  const forvalgt = forvalgtPersonId ? personer.find((p) => p.id === forvalgtPersonId) : undefined;
  const [soeg, setSoeg] = useState(forvalgt?.navn ?? '');
  const [personId, setPersonId] = useState<string | null>(forvalgtPersonId ?? null);
  const ref = useRef<HTMLDivElement>(null);
  // Kom redaktøren fra en persons side, rulles formularen i syne (jsdom har ingen scrollIntoView).
  useEffect(() => { if (forvalgtPersonId) ref.current?.scrollIntoView?.({ block: 'center' }); }, [forvalgtPersonId]);
  const [rolle, setRolle] = useState('ejer');
  const [periode, setPeriode] = useState('');
  const [sourceId, setSourceId] = useState('');
  const [side, setSide] = useState('');
  const [citat, setCitat] = useState('');
  if (gods.slags === 'ikke_gods') return null;
  const q = soeg.trim().toLocaleLowerCase('da');
  const kandidater = q.length < 2 ? [] : personer.filter((p) => p.navn.toLocaleLowerCase('da').includes(q)).slice(0, 12);
  const valgt = personId ? personer.find((p) => p.id === personId) : undefined;
  const kanGemme = valgt !== undefined && ejerforholdKanGemmes({ personId: valgt.id, rolle, sourceId, citat });
  const gem = async () => {
    if (!valgt || !kanGemme) return;
    const res = await run({ art: 'tilfoejEjerforhold', subjektType: 'estate', subjektId: gods.id,
      payload: { personId: valgt.id, rolle, periodeRaw: periode, sourceId: Number(sourceId), sideTrykt: side, citat } }, 'Tilføj ejer');
    if (res && !res.dryRun) { setSoeg(''); setPersonId(null); setRolle('ejer'); setPeriode(''); setSide(''); setCitat(''); onEjerTilfoejet?.(); onAendret(); }
  };
  const id = (s: string) => `te-${s}-${gods.id}`;
  return (
    <>
      {sektion('Tilføj ejer')}
      <div ref={ref} style={boks}>
        <label htmlFor={id('person')} style={lbl}>Find person</label>
        <input id={id('person')} value={soeg || valgt?.navn || ''} onChange={(e) => { setSoeg(e.target.value); setPersonId(null); }} placeholder="Skriv mindst to bogstaver" style={felt} />
        {!valgt && kandidater.length > 0 && (
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, marginTop: 8 }}>
            {kandidater.map((p) => (
              <button key={p.id} type="button" onClick={() => { setPersonId(p.id); setSoeg(p.navn); }}
                style={{ border: `1px solid ${T.lineStrong}`, background: '#fff', borderRadius: 7, padding: '5px 9px', fontSize: 13, cursor: 'pointer' }}>
                {p.navn} <span style={{ color: T.inkMuted, fontSize: 11.5 }}>· {p.aar || '—'} · #{p.id}{personMaerke(p) ? ` · ${personMaerke(p)}` : ''}</span>
              </button>
            ))}
          </div>
        )}
        {valgt && <div style={hjaelp}>Valgt: <b>{valgt.navn}</b>{valgt.aar ? ` (${valgt.aar})` : ''} #{valgt.id}{personMaerke(valgt) ? ` · ${personMaerke(valgt)}` : ''}</div>}
        <label htmlFor={id('rolle')} style={{ ...lbl, marginTop: 10 }}>Rolle</label>
        <select id={id('rolle')} value={rolle} onChange={(e) => setRolle(e.target.value)} style={felt}>
          {EJERFORHOLD_ROLLER.map((r) => <option key={r.kode} value={r.kode}>{r.label}</option>)}
        </select>
        <label htmlFor={id('periode')} style={{ ...lbl, marginTop: 10 }}>Periode (som bogen skriver den)</label>
        <input id={id('periode')} aria-label="Periode (som bogen skriver den) for ejerforholdet" value={periode} onChange={(e) => setPeriode(e.target.value)} placeholder="fx 1729-1924" style={felt} />
        <label htmlFor={id('kilde')} style={{ ...lbl, marginTop: 10 }}>Kilde</label>
        <select id={id('kilde')} aria-label="Kilde for ejerforholdet" value={sourceId} onChange={(e) => setSourceId(e.target.value)} style={felt}>
          <option value="">Vælg kilde …</option>
          {sources.map((s) => <option key={s.id} value={String(s.id)}>{s.udgave || s.titel || `Kilde ${s.id}`}</option>)}
        </select>
        <label htmlFor={id('side')} style={{ ...lbl, marginTop: 10 }}>Trykt side</label>
        <input id={id('side')} value={side} onChange={(e) => setSide(e.target.value)} placeholder="fx 55 eller 55-56 (valgfri)" style={felt} />
        <label htmlFor={id('citat')} style={{ ...lbl, marginTop: 10 }}>Bogens ordlyd</label>
        <input id={id('citat')} aria-label="Bogens ordlyd for ejerforholdet" value={citat} onChange={(e) => setCitat(e.target.value)} placeholder="det bogen skriver om ejerforholdet" style={felt} />
        <div style={hjaelp}>Person, kilde og bogens ordlyd er påkrævet, så ejerforholdet kan efterprøves.</div>
        <div style={{ marginTop: 10 }}>
          <button type="button" disabled={!kanGemme} onClick={gem} style={knap(kanGemme)}>Tilføj ejer</button>
        </div>
      </div>
    </>
  );
}

function Sammenlaeg({ gods, godser, run, onSammenlagt }: {
  gods: { id: string; navn: string; slags: string | null }; godser: EntityRecord[] | undefined;
  run: (c: Change, t: string) => Promise<RunResultat>; onSammenlagt: (tilId: string) => void;
}) {
  const [soeg, setSoeg] = useState('');
  const [tilId, setTilId] = useState<string | null>(null);
  useEffect(() => { setTilId(null); setSoeg(''); }, [gods.id]);
  if (gods.slags === 'ikke_gods') return null;
  const q = soeg.trim().toLocaleLowerCase('da');
  const kandidater = q.length < 2 ? [] : (godser ?? [])
    .filter((g) => g.id !== gods.id && g.slags !== 'ikke_gods' && g.label.toLocaleLowerCase('da').includes(q)).slice(0, 12);
  const til = tilId ? (godser ?? []).find((g) => g.id === tilId) : undefined;
  const laegSammen = async () => {
    if (!til) return;
    const res = await run({ art: 'sammenlaegEstate', subjektType: 'estate', subjektId: gods.id, payload: { tilId: til.id } }, 'Læg godser sammen');
    if (res && !res.dryRun) onSammenlagt(til.id);
  };
  return (
    <>
      {sektion('Læg sammen med et andet gods')}
      <div style={boks}>
        <div style={{ ...hjaelp, marginTop: 0, marginBottom: 8 }}>Brug det, når to poster er samme gods (fx to stavemåder).</div>
        <label htmlFor={`sl-soeg-${gods.id}`} style={lbl}>Find det gods, »{gods.navn}« skal lægges ind i</label>
        <input id={`sl-soeg-${gods.id}`} value={soeg} onChange={(e) => { setSoeg(e.target.value); setTilId(null); }} placeholder="Skriv mindst to bogstaver" style={felt} />
        {!til && kandidater.length > 0 && (
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, marginTop: 8 }}>
            {kandidater.map((g) => (
              <button key={g.id} type="button" onClick={() => setTilId(g.id)}
                style={{ border: `1px solid ${T.lineStrong}`, background: '#fff', borderRadius: 7, padding: '5px 9px', fontSize: 13, cursor: 'pointer' }}>
                {g.label} <span style={{ color: T.inkMuted, fontSize: 11.5 }}>· {g.sub}</span>
              </button>
            ))}
          </div>
        )}
        {til && (
          <div role="alert" style={{ marginTop: 10, border: '1px solid rgba(136,26,51,.35)', background: T.bordeauxTint, borderRadius: 9, padding: '11px 13px', fontSize: 13.5, lineHeight: 1.5 }}>
            <b>»{gods.navn}«</b> lægges ind i <b>»{til.label}«</b>. Ejere, billeder og »hører under«-koblinger flyttes til
            »{til.label}«, og »{gods.navn}« forsvinder fra listen. Har »{gods.navn}« andre koblinger (fx en tekst), afviser
            databasen sammenlægningen og siger hvorfor. Ændringen kan fortrydes i historikken på »{til.label}«.
            <div style={{ display: 'flex', gap: 8, marginTop: 10 }}>
              <button type="button" onClick={laegSammen} style={knap(true)}>Læg sammen</button>
              <button type="button" onClick={() => setTilId(null)} style={{ border: 0, background: 'transparent', fontSize: 13, fontWeight: 600, color: T.inkMuted, cursor: 'pointer' }}>Fortryd valget</button>
            </div>
          </div>
        )}
      </div>
    </>
  );
}
