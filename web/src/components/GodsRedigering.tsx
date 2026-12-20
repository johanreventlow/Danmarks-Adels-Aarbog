// Godsredigering i redaktionen (#555, #554 trin 2). Bygger på #471-funktionerne i prod: ret navn og art
// (red_saet_estate), læg et gods sammen i et andet (red_sammenlaeg_estate) og sæt en gård under et majorat med
// periode og kilde (red_hoerer_under). Komponenten skriver aldrig selv: alle kald går gennem `run` (Redaktion's
// submitChange-flow med dry-run/LIVE, skrivedialog og fejloversættelse).
import { useEffect, useMemo, useRef, useState } from 'react';
import { T } from '../theme';
import { useFletning } from '../data/fletning';
import { andetUgemt, kasserUgemt, useMeldGemt, useUgemt } from '../data/ugemt';
import { AendretImens } from './AendretImens';
import { bekraeftUgemt } from './BekraeftDialog';
import type { Change } from '../data/redaktionWrite';
import { MAJORAT_SLAGS, type EntityRecord, type SourceRow } from '../data/redaktionRead';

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

const FELTGRUPPE = { border: 0, padding: 0, margin: 0, minWidth: 0 } as const; // låser formularens felter, mens den gemmes
type Rettet = { navn: string; slags: string };
type RunResultat = { dryRun: boolean } | undefined;
export type GodsPerson = { id: string; navn: string; aar: string; levende?: boolean; privat?: boolean };
// Skelnen mellem navnlige personer: id og et mærke for nulevende/private, så redaktøren ikke vælger forkert.
const personMaerke = (p: GodsPerson): string => [p.levende ? 'nulevende' : '', p.privat ? 'privat' : ''].filter(Boolean).join(', ');

export function GodsRedigering({ gods, side, godser, sources, personer, run, onAendret, onSammenlagt, foraeldet = false }: {
  gods: { id: string; navn: string; slags: string | null };
  side: 'estate' | 'majorat';
  godser: EntityRecord[] | undefined;      // alle ikke-sammenlagte godser (inkl. majorater); undefined = henter
  sources: SourceRow[];
  personer: GodsPerson[];                   // til personsøgningen i »Tilføj ejer«
  run: (change: Change, titel: string) => Promise<RunResultat>;
  // Efter en LIVE-ændring: genindlæs lister og koblinger. rettet = det netop gemte navn og art, så de kan vises straks.
  onAendret: (rettet?: Rettet) => void;
  foraeldet?: boolean;                      // navn og art kunne ikke hentes igen og må ikke sendes, før de er hentet
  onSammenlagt: (tilId: string) => void;    // efter en LIVE-sammenlægning: gå til det beholdte gods
}) {
  // Mens godset lægges sammen, kan der ikke skrives i de andre formularer: teksten ville forsvinde med godset.
  const [sammenlaegger, setSammenlaegger] = useState<string | null>(null);
  const laast = sammenlaegger === gods.id;
  return (
    <>
      <fieldset disabled={laast} style={FELTGRUPPE}>
      <NavnOgArt key={`na:${gods.id}`} gods={gods} foraeldet={foraeldet} run={run} onAendret={onAendret} />
      <HoererUnderForm key={`hu:${gods.id}`} gods={gods} side={side} godser={godser} sources={sources} run={run} onAendret={onAendret} />
      <TilfoejEjerForm key={`te:${gods.id}`} gods={gods} sources={sources} personer={personer} run={run} onAendret={onAendret} />
      </fieldset>
      <Sammenlaeg key={`sl:${gods.id}`} gods={gods} godser={godser} run={run} onAendret={onAendret} onSammenlagt={onSammenlagt}
        gemmer={laast} onGemmer={(i) => setSammenlaegger((nu) => (i ? gods.id : nu === gods.id ? null : nu))} />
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

const ensTekst = (a: string, b: string) => a.trim() === b.trim();

function NavnOgArt({ gods, foraeldet, run, onAendret }: { gods: { id: string; navn: string; slags: string | null }; foraeldet: boolean;
  run: (c: Change, t: string) => Promise<RunResultat>; onAendret: (rettet?: Rettet) => void }) {
  const [gemmer, setGemmer] = useState(false);
  const data = useMemo<Rettet>(() => ({ navn: gods.navn, slags: gods.slags ?? '' }), [gods.navn, gods.slags]);
  const fletning = useFletning(data, ensTekst, gemmer);
  const { v: { navn, slags }, start } = fletning;
  const aendret = fletning.aendret('navn') || fletning.aendret('slags');
  const noegle = `gods:${gods.id}:navn`;
  const meldGemt = useMeldGemt();
  useUgemt({ noegle, navn: 'Gods: navn og art', tekst: navn, aendret, nulstil: fletning.nulstil });
  const kanGemme = aendret && navn.trim() !== '' && !gemmer && !foraeldet && !fletning.konflikt('navn') && !fletning.konflikt('slags');
  const gem = async () => {
    if (!kanGemme) return;
    setGemmer(true);
    try {
      const res = await run({ art: 'saetEstate', subjektType: 'estate', subjektId: gods.id, payload: { navn, slags } }, 'Ret gods');
      if (!res || res.dryRun) return;
      fletning.gemt({ navn, slags });
      onAendret({ navn: navn.trim(), slags });
      meldGemt(noegle);
    } finally { setGemmer(false); }
  };
  return (
    <>
      {sektion('Navn og art')}
      <fieldset disabled={gemmer} style={{ ...FELTGRUPPE, ...boks }}>
        <label htmlFor={`gods-navn-${gods.id}`} style={lbl}>Navn</label>
        <input id={`gods-navn-${gods.id}`} value={navn} onChange={(e) => fletning.saet({ navn: e.target.value })} style={felt} />
        {fletning.konflikt('navn') && <AendretImens nu={`»${start.navn}«`} onBehold={() => fletning.behold('navn')} onBrugNy={() => fletning.brugNy('navn')} />}
        <label htmlFor={`gods-art-${gods.id}`} style={{ ...lbl, marginTop: 10 }}>Art</label>
        <select id={`gods-art-${gods.id}`} value={slags} onChange={(e) => fletning.saet({ slags: e.target.value })} style={felt}>
          {GODS_ARTER.map((a) => <option key={a.kode} value={a.kode}>{a.label}</option>)}
        </select>
        {fletning.konflikt('slags') && <AendretImens nu={`»${GODS_ARTER.find((a) => a.kode === start.slags)?.label ?? start.slags}«`}
          onBehold={() => fletning.behold('slags')} onBrugNy={() => fletning.brugNy('slags')} />}
        <div style={hjaelp}>
          Et nyt navn rettes alle steder, godset nævnes. Bogens oprindelige navneform bevares som citat på ejerforholdene.
          Grevskab, baroni og stamhus er majorater og står under »Majorater«.
        </div>
        <div style={{ marginTop: 10 }}>
          <button type="button" disabled={!kanGemme} onClick={gem} style={knap(kanGemme)}>Gem navn og art</button>
        </div>
      </fieldset>
    </>
  );
}

// Skiftede godsets art, mens der stod ugemt tekst i en formular, der kun passer til den gamle art.
const artAendret = <div style={{ ...hjaelp, marginTop: 0, marginBottom: 8, color: T.danger }}>Godsets art er ændret, så dette kan ikke længere gemmes. Teksten bliver stående, til du rydder felterne eller forlader siden.</div>;

// En tilføj-formular (hører under, ny ejer): udkast, registrering som ugemt, lås under gem, og rydning efter et bekræftet LIVE-gem.
function useFormular<V extends Record<string, string>>(noegle: string, navn: string, tom: V, tekster: (v: V) => string[]) {
  const [start, setStart] = useState(tom);
  const [v, setV] = useState(tom);
  const [gemmer, setGemmer] = useState(false);
  const meldGemt = useMeldGemt();
  const aendret = Object.keys(v).some((k) => v[k] !== start[k]);
  useUgemt({ noegle, navn, tekst: tekster(v).filter((x) => x.trim()).join(' · '), aendret, nulstil: () => setV(start) });
  const gem = async (skriv: () => Promise<RunResultat>, bagefter: V, onAendret: () => void) => {
    setGemmer(true);
    try {
      const res = await skriv();
      if (!res || res.dryRun) return;
      setStart(bagefter); setV(bagefter);
      onAendret();
      meldGemt(noegle);
    } finally { setGemmer(false); }
  };
  return { v, saet: (del: Partial<V>) => setV((x) => ({ ...x, ...del })), aendret, gemmer, gem };
}

function HoererUnderForm({ gods, side, godser, sources, run, onAendret }: {
  gods: { id: string; navn: string; slags: string | null }; side: 'estate' | 'majorat';
  godser: EntityRecord[] | undefined; sources: SourceRow[];
  run: (c: Change, t: string) => Promise<RunResultat>; onAendret: () => void;
}) {
  const formular = useFormular(`gods:${gods.id}:hoerer-under`, 'Gods: hører under', { modpart: '', periode: '', sourceId: '', citat: '' },
    (v) => [v.periode, v.citat]);
  const { v: { modpart, periode, sourceId, citat }, saet, aendret, gemmer } = formular;
  // På et majorat vælges en gård eller byejendom; på et gods vælges et majorat.
  const valg = useMemo(() => (godser ?? []).filter((g) => g.id !== gods.id
    && (side === 'majorat' ? erGaardEllerByejendom(g.slags) : erMajorat(g.slags))), [godser, gods.id, side]);
  // Et gods, der hverken er gård eller byejendom, kan ikke sættes under et majorat herfra (majorater og »ikke et gods«).
  // (Ukendt art på majoratsiden: listen dér rummer kun majorater.)
  const tilladt = side === 'majorat' ? gods.slags == null || erMajorat(gods.slags) : erGaardEllerByejendom(gods.slags);
  const kanGemme = tilladt && modpart !== '' && sourceId !== '' && citat.trim() !== '' && !gemmer;
  const gem = () => {
    if (!kanGemme) return;
    const payload = side === 'majorat'
      ? { gaardId: modpart, majoratId: gods.id, periodeRaw: periode, sourceId: Number(sourceId), citat }
      : { gaardId: gods.id, majoratId: modpart, periodeRaw: periode, sourceId: Number(sourceId), citat };
    // Kilden bliver valgt: den næste kobling står ofte i samme bog.
    void formular.gem(() => run({ art: 'hoererUnder', subjektType: 'estate', subjektId: payload.gaardId, payload }, 'Hører under'),
      { modpart: '', periode: '', sourceId, citat: '' }, onAendret);
  };
  if (!tilladt && !aendret) return null;
  const id = (s: string) => `hu-${s}-${gods.id}`;
  return (
    <>
      {sektion(side === 'majorat' ? 'Tilføj gård eller byejendom under majoratet' : 'Sæt under et majorat')}
      <fieldset disabled={gemmer} style={{ ...FELTGRUPPE, ...boks }}>
        {!tilladt && artAendret}
        {godser === undefined ? <div style={{ fontSize: 13.5, color: T.inkMuted }}>Henter godser…</div> : (
          <>
            <label htmlFor={id('modpart')} style={lbl}>{side === 'majorat' ? 'Gård eller byejendom' : 'Majorat'}</label>
            <select id={id('modpart')} value={modpart} onChange={(e) => saet({ modpart: e.target.value })} style={felt}>
              <option value="">Vælg …</option>
              {valg.map((g) => <option key={g.id} value={g.id}>{g.label}</option>)}
            </select>
            <label htmlFor={id('periode')} style={{ ...lbl, marginTop: 10 }}>Periode (som bogen skriver den)</label>
            <input id={id('periode')} value={periode} onChange={(e) => saet({ periode: e.target.value })} placeholder="fx 1729-1924" style={felt} />
            <label htmlFor={id('kilde')} style={{ ...lbl, marginTop: 10 }}>Kilde</label>
            <select id={id('kilde')} value={sourceId} onChange={(e) => saet({ sourceId: e.target.value })} style={felt}>
              <option value="">Vælg kilde …</option>
              {sources.map((s) => <option key={s.id} value={String(s.id)}>{s.udgave || s.titel || `Kilde ${s.id}`}</option>)}
            </select>
            <label htmlFor={id('citat')} style={{ ...lbl, marginTop: 10 }}>Bogens ordlyd</label>
            <input id={id('citat')} value={citat} onChange={(e) => saet({ citat: e.target.value })} placeholder="det bogen skriver om tilhøret" style={felt} />
            <div style={hjaelp}>Kilde og bogens ordlyd er påkrævet, så koblingen kan efterprøves.</div>
            <div style={{ marginTop: 10 }}>
              <button type="button" disabled={!kanGemme} onClick={gem} style={knap(kanGemme)}>{side === 'majorat' ? 'Tilføj gård eller byejendom' : 'Sæt under majorat'}</button>
            </div>
          </>
        )}
      </fieldset>
    </>
  );
}

const EJER_ROLLER: { kode: string; label: string }[] = [
  { kode: 'ejer', label: 'Ejer' }, { kode: 'medejer', label: 'Medejer' }, { kode: 'panthaver', label: 'Panthaver' },
  { kode: 'forpagter', label: 'Forpagter' }, { kode: 'lejer', label: 'Lejer' },
];

// Tilføj et ejerforhold (person → gods) med rolle, periode, kilde og bogens ordlyd (red_tilfoej_ejerforhold).
function TilfoejEjerForm({ gods, sources, personer, run, onAendret }: {
  gods: { id: string; navn: string; slags: string | null }; sources: SourceRow[]; personer: GodsPerson[];
  run: (c: Change, t: string) => Promise<RunResultat>; onAendret: () => void;
}) {
  const [soeg, setSoeg] = useState(''); // søgeteksten er ikke en ændring; den valgte person er
  const tom = { personId: '', rolle: 'ejer', periode: '', sourceId: '', side: '', citat: '' };
  const formular = useFormular(`gods:${gods.id}:ejer`, 'Gods: ny ejer', tom, (v) => [v.personId && soeg, v.periode, v.side, v.citat]);
  const { v: { personId, rolle, periode, sourceId, side, citat }, saet, aendret, gemmer } = formular;
  const tilladt = gods.slags !== 'ikke_gods';
  if (!tilladt && !aendret) return null;
  const q = soeg.trim().toLocaleLowerCase('da');
  const kandidater = q.length < 2 ? [] : personer.filter((p) => p.navn.toLocaleLowerCase('da').includes(q)).slice(0, 12);
  const valgt = personId ? personer.find((p) => p.id === personId) : undefined;
  const kanGemme = tilladt && valgt !== undefined && rolle !== '' && sourceId !== '' && citat.trim() !== '' && !gemmer;
  const gem = () => {
    if (!valgt || !kanGemme) return;
    void formular.gem(() => run({ art: 'tilfoejEjerforhold', subjektType: 'estate', subjektId: gods.id,
      payload: { personId: valgt.id, rolle, periodeRaw: periode, sourceId: Number(sourceId), sideTrykt: side, citat } }, 'Tilføj ejer'),
      { ...tom, sourceId }, () => { setSoeg(''); onAendret(); });
  };
  const id = (s: string) => `te-${s}-${gods.id}`;
  return (
    <>
      {sektion('Tilføj ejer')}
      <fieldset disabled={gemmer} style={{ ...FELTGRUPPE, ...boks }}>
        {!tilladt && artAendret}
        <label htmlFor={id('person')} style={lbl}>Find person</label>
        <input id={id('person')} value={soeg} onChange={(e) => { setSoeg(e.target.value); saet({ personId: '' }); }} placeholder="Skriv mindst to bogstaver" style={felt} />
        {!valgt && kandidater.length > 0 && (
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, marginTop: 8 }}>
            {kandidater.map((p) => (
              <button key={p.id} type="button" onClick={() => { saet({ personId: p.id }); setSoeg(p.navn); }}
                style={{ border: `1px solid ${T.lineStrong}`, background: '#fff', borderRadius: 7, padding: '5px 9px', fontSize: 13, cursor: 'pointer' }}>
                {p.navn} <span style={{ color: T.inkMuted, fontSize: 11.5 }}>· {p.aar || '—'} · #{p.id}{personMaerke(p) ? ` · ${personMaerke(p)}` : ''}</span>
              </button>
            ))}
          </div>
        )}
        {valgt && <div style={hjaelp}>Valgt: <b>{valgt.navn}</b>{valgt.aar ? ` (${valgt.aar})` : ''} #{valgt.id}{personMaerke(valgt) ? ` · ${personMaerke(valgt)}` : ''}</div>}
        <label htmlFor={id('rolle')} style={{ ...lbl, marginTop: 10 }}>Rolle</label>
        <select id={id('rolle')} value={rolle} onChange={(e) => saet({ rolle: e.target.value })} style={felt}>
          {EJER_ROLLER.map((r) => <option key={r.kode} value={r.kode}>{r.label}</option>)}
        </select>
        <label htmlFor={id('periode')} style={{ ...lbl, marginTop: 10 }}>Periode (som bogen skriver den)</label>
        <input id={id('periode')} value={periode} onChange={(e) => saet({ periode: e.target.value })} placeholder="fx 1729-1924" style={felt} />
        <label htmlFor={id('kilde')} style={{ ...lbl, marginTop: 10 }}>Kilde</label>
        <select id={id('kilde')} value={sourceId} onChange={(e) => saet({ sourceId: e.target.value })} style={felt}>
          <option value="">Vælg kilde …</option>
          {sources.map((s) => <option key={s.id} value={String(s.id)}>{s.udgave || s.titel || `Kilde ${s.id}`}</option>)}
        </select>
        <label htmlFor={id('side')} style={{ ...lbl, marginTop: 10 }}>Trykt side</label>
        <input id={id('side')} value={side} onChange={(e) => saet({ side: e.target.value })} placeholder="fx 55 eller 55-56 (valgfri)" style={felt} />
        <label htmlFor={id('citat')} style={{ ...lbl, marginTop: 10 }}>Bogens ordlyd</label>
        <input id={id('citat')} value={citat} onChange={(e) => saet({ citat: e.target.value })} placeholder="det bogen skriver om ejerforholdet" style={felt} />
        <div style={hjaelp}>Person, kilde og bogens ordlyd er påkrævet, så ejerforholdet kan efterprøves.</div>
        <div style={{ marginTop: 10 }}>
          <button type="button" disabled={!kanGemme} onClick={gem} style={knap(kanGemme)}>Tilføj ejer</button>
        </div>
      </fieldset>
    </>
  );
}

function Sammenlaeg({ gods, godser, run, onAendret, onSammenlagt, gemmer, onGemmer }: {
  gods: { id: string; navn: string; slags: string | null }; godser: EntityRecord[] | undefined;
  run: (c: Change, t: string) => Promise<RunResultat>; onSammenlagt: (tilId: string) => void;
  onAendret: () => void; gemmer: boolean; onGemmer: (igang: boolean) => void;
}) {
  const [soeg, setSoeg] = useState('');
  const [tilId, setTilId] = useState<string | null>(null);
  const noegle = `sammenlaeg-gods:${gods.id}`;
  // Anden ugemt tekst på siden forsvinder med godset. Den nævnes i advarslen, så der kun spørges én gang.
  const [gaarTabt, setGaarTabt] = useState<{ noegler: string[]; linjer: string[] }>({ noegler: [], linjer: [] });
  const meldGemt = useMeldGemt();
  const monteret = useRef(true);
  useEffect(() => { monteret.current = true; return () => { monteret.current = false; }; }, []);
  useUgemt({ noegle, navn: 'Læg godser sammen', aendret: tilId !== null, nulstil: () => setTilId(null) });
  if (gods.slags === 'ikke_gods') return null;
  const q = soeg.trim().toLocaleLowerCase('da');
  const kandidater = q.length < 2 ? [] : (godser ?? [])
    .filter((g) => g.id !== gods.id && g.slags !== 'ikke_gods' && g.label.toLocaleLowerCase('da').includes(q)).slice(0, 12);
  const til = tilId ? (godser ?? []).find((g) => g.id === tilId) : undefined;
  const laegSammen = async () => {
    if (!til || gemmer) return;
    const nu = andetUgemt(noegle);
    // Er der skrevet noget, siden advarslen blev vist, vises det først; næste klik sender.
    if (nu.linjer.join('\n') !== gaarTabt.linjer.join('\n')) { setGaarTabt(nu); return; }
    onGemmer(true);
    try {
      const res = await run({ art: 'sammenlaegEstate', subjektType: 'estate', subjektId: gods.id, payload: { tilId: til.id } }, 'Læg godser sammen');
      if (!res || res.dryRun) return;
      const herEndnu = monteret.current;
      if (herEndnu) kasserUgemt(nu.noegler);
      onAendret();
      if (herEndnu && !meldGemt(noegle)) onSammenlagt(til.id);
    } finally { onGemmer(false); }
  };
  return (
    <>
      {sektion('Læg sammen med et andet gods')}
      <fieldset disabled={gemmer} style={{ ...FELTGRUPPE, ...boks }}>
        <div style={{ ...hjaelp, marginTop: 0, marginBottom: 8 }}>Brug det, når to poster er samme gods (fx to stavemåder).</div>
        <label htmlFor={`sl-soeg-${gods.id}`} style={lbl}>Find det gods, »{gods.navn}« skal lægges ind i</label>
        <input id={`sl-soeg-${gods.id}`} value={soeg} onChange={(e) => { setSoeg(e.target.value); setTilId(null); }} placeholder="Skriv mindst to bogstaver" style={felt} />
        {!til && kandidater.length > 0 && (
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, marginTop: 8 }}>
            {kandidater.map((g) => (
              <button key={g.id} type="button" onClick={() => { setTilId(g.id); setGaarTabt(andetUgemt(noegle)); }}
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
            {bekraeftUgemt(gaarTabt.linjer)}
            <div style={{ display: 'flex', gap: 8, marginTop: 10 }}>
              <button type="button" onClick={laegSammen} style={knap(true)}>Læg sammen</button>
              <button type="button" onClick={() => setTilId(null)} style={{ border: 0, background: 'transparent', fontSize: 13, fontWeight: 600, color: T.inkMuted, cursor: 'pointer' }}>Fortryd valget</button>
            </div>
          </div>
        )}
      </fieldset>
    </>
  );
}
