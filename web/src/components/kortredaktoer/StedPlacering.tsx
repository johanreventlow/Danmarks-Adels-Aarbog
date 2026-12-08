// Redaktion → Steder (#602): arbejdsliste over steder og godser uden (eller med lånt/omtrentligt) punkt og et kort,
// hvor redaktøren placerer dem. Siden ejer listen og alle skrivninger (submitChange: dry-run/rolle som resten af
// Redaktion); den valgte række bliver stående efter gem, og et gods går over i det nye godssted.
import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { T } from '../../theme';
import { hentKortredaktoerListe, type KortListe } from '../../data/kortredaktoer';
import { describeCall, oversaetFejl, submitChange, type Change } from '../../data/redaktionWrite';
import type { HistPost } from '../../data/historik';
import { HistorikPanel, type FortrydUdfald } from '../HistorikPanel';
import { StedDetalje, type GemInput } from './StedDetalje';
import { byggRaekker, filtrerOgSorter, fjernKode, type Filter } from './kortRaekke';
import { mistaenkeligeNavn } from './stedNavneTjek';

const FILTRE: { key: Filter; label: string }[] = [
  { key: 'mangler', label: 'Mangler på kortet' },
  { key: 'laant', label: 'Lånt punkt' },
  { key: 'omtrentlige', label: 'Omtrentlige' },
  { key: 'alle', label: 'Alle' },
];
const MAX_NABOER = 300;

export function StedPlacering({ role, dryRun, fortryd }: {
  role: string;
  dryRun: boolean;
  fortryd: (post: HistPost, force: boolean) => Promise<FortrydUdfald>;
}) {
  const [liste, setListe] = useState<KortListe | null>(null);
  const [indlaesFejl, setIndlaesFejl] = useState('');
  const [filter, setFilter] = useState<Filter>('mangler');
  const [soeg, setSoeg] = useState('');
  const [kunMistaenkelige, setKunMistaenkelige] = useState(false);
  const [valgt, setValgt] = useState<string | null>(null);
  const [travl, setTravl] = useState(false);
  const [fejl, setFejl] = useState('');
  const [besked, setBesked] = useState('');
  const [historikRev, setHistorikRev] = useState(0);
  const travlRef = useRef(false);

  const genindlaes = useCallback(async () => {
    try { setListe(await hentKortredaktoerListe()); setIndlaesFejl(''); }
    catch (e) { setIndlaesFejl(fjernKode(String((e as Error)?.message ?? e))); }
  }, []);
  useEffect(() => { void genindlaes(); }, [genindlaes]);

  const raekker = useMemo(() => (liste ? byggRaekker(liste) : []), [liste]);
  // Årsager til at et navn ser snavset ud (importen: »i Kbhvn.«, »Adelgade s.st.« …), pr. række.
  const mistanke = useMemo(
    () => new Map(raekker.map((r) => [r.noegle, r.navn === '(uden navn)' ? [] : mistaenkeligeNavn(r.navn)])),
    [raekker],
  );
  const synlige = useMemo(() => {
    const liste = filtrerOgSorter(raekker, filter, soeg);
    return kunMistaenkelige ? liste.filter((r) => (mistanke.get(r.noegle) ?? []).length > 0) : liste;
  }, [raekker, filter, soeg, kunMistaenkelige, mistanke]);
  const valgtRaekke = raekker.find((r) => r.noegle === valgt) ?? null;

  const naboer = useMemo(() => {
    if (!liste || !valgtRaekke?.center) return [];
    const [clon, clat] = valgtRaekke.center;
    return liste.steder
      .filter((s) => s.lat != null && s.lon != null && !(valgtRaekke.kind === 'sted' && s.id === valgtRaekke.id))
      .map((s) => ({ lat: s.lat as number, lon: s.lon as number, d: (s.lat as number - clat) ** 2 + (s.lon as number - clon) ** 2 }))
      .sort((a, b) => a.d - b.d).slice(0, MAX_NABOER).map(({ lat, lon }) => ({ lat, lon }));
  }, [liste, valgtRaekke]);

  // Ét kald ad gangen: ref'en spærrer også et hurtigt dobbeltklik, før state når at gengive.
  const kor = useCallback(async (change: Change) => {
    if (travlRef.current) return;
    travlRef.current = true;
    setTravl(true); setFejl(''); setBesked('');
    try {
      const res = await submitChange(change, { dryRun, role });
      if (res.dryRun) {
        setBesked(`Dry-run · dette ville blive sendt\n${describeCall(res.call)}`);
      } else {
        await genindlaes();
        // Et gods får sit eget godssted: rækken skifter til det nye sted (id fra red_placer_gods).
        if (change.art === 'placerGods' && res.result != null) setValgt(`sted:${String(res.result)}`);
        setHistorikRev((v) => v + 1);
        setBesked('Gemt.');
      }
    } catch (e) {
      setFejl(fjernKode(oversaetFejl(String((e as Error)?.message ?? e))));
      await genindlaes();
    } finally {
      travlRef.current = false;
      setTravl(false);
    }
  }, [dryRun, role, genindlaes]);

  const gem = (input: GemInput) => {
    if (!valgtRaekke) return;
    void kor(valgtRaekke.kind === 'gods'
      ? { art: 'placerGods', subjektType: 'estate', subjektId: valgtRaekke.id, estateId: valgtRaekke.id, lat: input.lat, lon: input.lon, sikkerhed: input.sikkerhed }
      : { art: 'placerSted', subjektType: 'place', subjektId: valgtRaekke.id, placeId: valgtRaekke.id, lat: input.lat, lon: input.lon, sikkerhed: input.sikkerhed, fjernQid: input.fjernQid });
  };
  const fjern = (fjernQid: boolean) => {
    if (!valgtRaekke || valgtRaekke.kind !== 'sted') return;
    void kor({ art: 'placerSted', subjektType: 'place', subjektId: valgtRaekke.id, placeId: valgtRaekke.id, lat: null, lon: null, sikkerhed: null, fjernQid });
  };

  const fortrydOgGenindlaes = useCallback(async (post: HistPost, force: boolean) => {
    const udfald = await fortryd(post, force);
    if (udfald === 'ok') await genindlaes();
    return udfald;
  }, [fortryd, genindlaes]);

  const godsIder = useMemo(
    // Et godssteds historik viser de godser, der har stedet som godssted (godssted_for) — ikke sognets uplacerede godser.
    () => (liste && valgtRaekke?.kind === 'sted' ? liste.steder.find((s) => s.id === valgtRaekke.id)?.godssted_for ?? [] : []),
    [liste, valgtRaekke],
  );

  const vaelg = (noegle: string) => { setValgt(noegle); setFejl(''); setBesked(''); };

  const chip = (aktiv: boolean): React.CSSProperties => ({
    fontSize: 12.5, fontWeight: 600, borderRadius: 14, padding: '4px 10px', cursor: 'pointer',
    border: `1px solid ${aktiv ? T.bordeaux : T.lineStrong}`, background: aktiv ? T.bordeaux : '#fff', color: aktiv ? T.onBordeaux : T.ink,
  });

  return (
    <div style={{ display: 'flex', height: '100%', minHeight: 0 }}>
      <div data-scroll style={{ flex: 'none', width: 340, borderRight: `1px solid ${T.line}`, overflowY: 'auto', padding: 14, background: T.surfaceGround }}>
        <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
          {FILTRE.map((f) => (
            <button key={f.key} type="button" aria-pressed={filter === f.key} style={chip(filter === f.key)} onClick={() => setFilter(f.key)}>{f.label}</button>
          ))}
        </div>
        <label style={{ display: 'block', fontSize: 13, color: T.ink, marginTop: 8 }}>
          <input type="checkbox" checked={kunMistaenkelige} onChange={(e) => setKunMistaenkelige(e.target.checked)} /> Kun mistænkelige navne
        </label>
        <input aria-label="Søg på navn" placeholder="Søg på navn" value={soeg} onChange={(e) => setSoeg(e.target.value)}
          style={{ width: '100%', margin: '10px 0', fontSize: 14, border: `1px solid ${T.lineStrong}`, borderRadius: 7, padding: '7px 9px', background: '#fff' }} />
        {indlaesFejl ? <div role="alert" style={{ fontSize: 13, color: T.danger }}>{indlaesFejl}</div> : null}
        {!liste && !indlaesFejl ? <div style={{ fontSize: 13, color: T.inkMuted }}>Henter listen…</div> : null}
        {liste && synlige.length === 0 ? <div style={{ fontSize: 13, color: T.inkMuted }}>Ingen poster passer.</div> : null}
        {synlige.map((r) => (
          <div key={r.noegle} role="button" tabIndex={0} onClick={() => vaelg(r.noegle)}
            onKeyDown={(e) => { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); vaelg(r.noegle); } }}
            style={{ padding: '8px 10px', borderRadius: 8, cursor: 'pointer', marginBottom: 3, background: r.noegle === valgt ? T.surfaceRaised : 'transparent' }}>
            <div style={{ fontSize: 14, fontWeight: 600, color: T.ink }}>{r.navn}</div>
            <div style={{ fontSize: 12, color: T.inkMuted }}>
              {r.kind === 'gods' ? 'gods' : 'sted'} · {r.sub} · brug {r.brug}
              {r.status === 'laant' ? ` · vises ved ${r.laantFra}` : ''}
              {r.laast ? ' · låst' : ''}
            </div>
            {(mistanke.get(r.noegle) ?? []).length > 0 ? (
              <div style={{ fontSize: 11.5, color: T.inkMuted }}>mistænkeligt: {(mistanke.get(r.noegle) ?? []).join(', ')}</div>
            ) : null}
          </div>
        ))}
      </div>
      <div data-scroll style={{ display: 'flex', flexDirection: 'column', flex: 1, height: '100%', minWidth: 0, overflowY: 'auto' }}>
        {valgtRaekke ? (
          <>
            <div style={{ display: 'flex', flexDirection: 'column', flex: '1 0 auto', minHeight: 0 }}>
              <StedDetalje key={`${valgtRaekke.noegle}:${valgtRaekke.lat}:${valgtRaekke.lon}:${valgtRaekke.sikkerhed}:${valgtRaekke.qid}`} raekke={valgtRaekke} naboer={naboer} travl={travl} fejl={fejl} besked={besked} onGem={gem} onFjern={fjern} />
            </div>
            <details style={{ flexShrink: 0, padding: '0 22px 12px' }}>
              <summary style={{ cursor: 'pointer', fontFamily: T.mono, fontSize: 10, letterSpacing: '.14em', textTransform: 'uppercase', color: T.goldInk, margin: '8px 0 10px' }}>Historik</summary>
              <HistorikPanel key={`${valgtRaekke.noegle}:${historikRev}`} personId={valgtRaekke.id}
                subjektType={valgtRaekke.kind === 'gods' ? 'estate' : 'place'} godsIds={godsIder.length > 0 ? godsIder : undefined}
                onFortryd={fortrydOgGenindlaes} />
            </details>
          </>
        ) : (
          <div style={{ padding: 24, fontSize: 14, color: T.inkMuted }}>
            {fejl ? <div role="alert" style={{ fontSize: 13, color: T.danger, marginBottom: 12 }}>{fejl}</div> : null}
            {besked ? <pre style={{ fontSize: 12, whiteSpace: 'pre-wrap', marginBottom: 12 }}>{besked}</pre> : null}
            Vælg et sted eller et gods i listen for at placere det på kortet.
          </div>
        )}
      </div>
    </div>
  );
}
