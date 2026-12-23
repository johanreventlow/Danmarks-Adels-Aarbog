// »Vi har læst bogen forkert« (#552): retter afskriften af bogens ord på stedet; originalen gemmes af databasen. Dækker
// kvalitetsarket netop påstanden, bruges arkets rettelse (red_ret_ocr_felt), ellers red_ret_ocr_paastand.
import { useEffect, useRef, useState } from 'react';
import { normaliserOcrDato, type OcrFelt, type PersonKvalitetsarkRow, type Rettemaal } from '@daa/core';
import { datoForstaaet } from '../../components/KildeFelt';
import { ocrKorrigeret } from '../../components/OcrKildepanel';
import { aendringTekst } from '../../data/aendringTekst';
import { LoggetUdFejl } from '../../data/handling';
import { byggOcrPaastand, feltetsForm, kanRetteLaesefejl, laesefejlStartvaerdi, type LaesefejlForm } from '../../data/ocrPaastand';
import { fetchPersonKvalitetsarkRaekke, oversaetOcrFejl } from '../../data/personKvalitetsark';
import type { FeltEvidens, Oplysning } from '../../data/redaktionRead';
import { oversaetFejl, type Change } from '../../data/redaktionWrite';
import { useMeldGemt, useUgemt } from '../../data/ugemt';
import { T } from '../../theme';
import type { SvarFormularProps, SvarProps } from '../HvadErGalt';
import { feltForFaktatype, rettemaalMedEvidens, type RetMaal } from '../samletData';
import { KNAP, NOTE } from '../udseende';

const EGEN = 'Det er redaktionens egen oplysning, ikke bogens';
const KILDE = 'Oplysningen har ikke præcis én bog som kilde';
const DRIFT = 'Oplysningen er ændret imens. Siden er hentet igen, så se på den, før du retter.';

// De felter, kvalitetsarket kan rette (nøglen er feltForFaktatype's).
const ARKFELT: Record<string, OcrFelt> = { navn: 'navn', foedt: 'foedsel', doed: 'doed' };
const arkFelt = (f: FeltEvidens): OcrFelt | null => ARKFELT[feltForFaktatype(f.faktatype) ?? ''] ?? null;

// Formerne, påstanden kan rettes i; feltets egen først.
function former(f: FeltEvidens, o: Oplysning): LaesefejlForm[] {
  const egen = feltetsForm(f);
  return [egen, egen === 'dato' ? 'tekst' as const : 'dato' as const].filter((form) => kanRetteLaesefejl(f, o, form));
}

export type LaesefejlVej = { vej: 'ark'; raekke: PersonKvalitetsarkRow; felt: OcrFelt }
  | { vej: 'paastand' } | { vej: 'lukket'; grund: string };

export function vaelgLaesefejlVej(m: Rettemaal, f: FeltEvidens, o: Oplysning, ark: PersonKvalitetsarkRow | null): LaesefejlVej {
  const felt = arkFelt(f);
  const aid = String(o.assertionId);
  if (ark && felt && m.vistAssertionId === aid && ark.kanRettes[felt]
    && { navn: ark.navnAssertionId, foedsel: ark.foedselAssertionId, doed: ark.doedAssertionId, koen: null }[felt] === aid) {
    return { vej: 'ark', raekke: ark, felt };
  }
  if (former(f, o).length) return { vej: 'paastand' };
  return { vej: 'lukket', grund: o.uforanderlig === false ? EGEN : KILDE };
}

/** Grunden, når ingen af linjens mål kan rettes. Et mål, arket måske dækker, afgøres først i formularen. */
export function laesefejlLukket({ linje, samlet }: SvarProps): string | null {
  const grunde = rettemaalMedEvidens(linje, samlet.evidens).map(({ maal, faktum, oplysning }) => {
    const v = vaelgLaesefejlVej(maal, faktum, oplysning, null);
    return v.vej === 'lukket' && (oplysning.uforanderlig === false || !arkFelt(faktum)) ? v.grund : null;
  });
  return grunde.length && grunde.every((g) => g !== null) ? grunde[0] : null;
}

const noegleFor = (m: RetMaal) => `${m.maal.personId}:${m.maal.factId}`;

type Ark = { raekker: Map<string, PersonKvalitetsarkRow | null> | null; fejl: string | null; igen: () => void };
// Hentes først, når formularen åbnes, og igen efter hver skrivning. En fejlet hentning er ikke »ingen række«.
function useArk(ids: string[], revision: number): Ark {
  const [forsoeg, setForsoeg] = useState(0);
  const [svar, setSvar] = useState<{ raekker: Ark['raekker']; fejl: string | null }>({ raekker: null, fejl: null });
  const noegle = ids.join(',');
  useEffect(() => {
    let alive = true;
    const hent = noegle ? noegle.split(',') : [];
    Promise.all(hent.map(fetchPersonKvalitetsarkRaekke)).then(
      (r) => { if (alive) setSvar({ raekker: new Map(hent.map((id, i) => [id, r[i]])), fejl: null }); },
      (e) => { if (alive) setSvar({ raekker: null, fejl: oversaetOcrFejl(e) }); },
    );
    return () => { alive = false; };
  }, [noegle, revision, forsoeg]);
  return { ...svar, igen: () => { setSvar({ raekker: null, fejl: null }); setForsoeg((n) => n + 1); } };
}

// Det, rettelsen bygger på. `aftryk` er det, databasen sammenligner med: skifter det, er oplysningen ændret imens.
type Grundlag = { noegle: string; aftryk: string; start: string };
type Kladde = Grundlag & { tekst: string; bekraeft: boolean };

const RAD = { display: 'flex', gap: 8, marginTop: 6 } as const;

export function LaestForkert({ linje, samlet, kontrakt, navn, onGemt, onLuk }: SvarFormularProps) {
  const maal = rettemaalMedEvidens(linje, samlet.evidens)
    .sort((a, b) => (b.maal.udgave?.aar ?? 0) - (a.maal.udgave?.aar ?? 0));
  const [valgtMaal, setValgtMaal] = useState<string | null>(() => (maal.length === 1 ? noegleFor(maal[0]) : null));
  const [valgtForm, setValgtForm] = useState<LaesefejlForm | null>(null);
  const [kladde, setKladde] = useState<Kladde | null>(null);
  const [aendret, setAendret] = useState(false);
  const [fejl, setFejl] = useState<string | null>(null);
  const [gemmer, setGemmer] = useState(false);
  const gemmerRef = useRef(false);
  // Et svar, der kommer efter at formularen er forladt, må ikke lukke den, der er åbnet imens.
  const monteret = useRef(true);
  useEffect(() => { monteret.current = true; return () => { monteret.current = false; }; }, []);
  const ark = useArk([...new Set(maal.filter((m) => arkFelt(m.faktum)).map((m) => m.maal.personId))].sort(), kontrakt.revision);

  const m = maal.find((x) => noegleFor(x) === valgtMaal) ?? null;
  const afventerArk = m !== null && arkFelt(m.faktum) !== null && !ark.raekker?.has(m.maal.personId);
  const vej = m && !afventerArk ? vaelgLaesefejlVej(m.maal, m.faktum, m.oplysning, ark.raekker?.get(m.maal.personId) ?? null) : null;
  const valgbare = m && vej?.vej === 'paastand' ? former(m.faktum, m.oplysning) : [];
  const form = m === null ? null : vej?.vej === 'ark' ? (vej.felt === 'navn' ? 'tekst' : 'dato')
    : valgtForm && valgbare.includes(valgtForm) ? valgtForm : valgbare[0] ?? null;

  let nu: Grundlag | null = null;
  if (m && vej && vej.vej !== 'lukket' && form) {
    const { faktum: f, oplysning: o } = m;
    const start = vej.vej === 'ark'
      ? { navn: vej.raekke.navn, foedsel: vej.raekke.foedselRaw, doed: vej.raekke.doedRaw, koen: vej.raekke.koen }[vej.felt] ?? ''
      : laesefejlStartvaerdi(f, o, form);
    nu = { noegle: `${noegleFor(m)}:${form}`, start, aftryk: JSON.stringify([o.assertionId, o.vaerdiTekst, o.dateRaw, f.konklusionAssertionId,
      o.kilder.map((k) => k.sourceId), vej.vej === 'ark' ? vej.raekke.inputFingerprint[vej.felt] : null]) };
  }
  useEffect(() => {
    if (!nu) return;
    if (!kladde || kladde.noegle !== nu.noegle) {
      setKladde({ ...nu, tekst: nu.start, bekraeft: false });
      return;
    }
    if (kladde.aftryk === nu.aftryk) return;
    // Hentet igen med noget andet: det skrevne bliver stående, et urørt felt følger med.
    setKladde({ ...nu, tekst: kladde.tekst === kladde.start ? nu.start : kladde.tekst, bekraeft: false });
    setAendret(true);
  });
  const aktuel = nu && kladde?.noegle === nu.noegle && kladde.aftryk === nu.aftryk ? kladde : null;

  const noegle = `samlet:${m?.maal.factId ?? linje.maal[0]?.factId}:laest-forkert`;
  const meldGemt = useMeldGemt();
  useUgemt({
    noegle, navn: `Læsefejl i ${navn.toLocaleLowerCase('da-DK')}`, tekst: kladde?.tekst,
    aendret: kladde !== null && kladde.tekst !== kladde.start,
    nulstil: () => setKladde((k) => k && { ...k, tekst: k.start, bekraeft: false }),
  });

  // Kaldet, »Gem« sender; null = intet at sende (tomt, uændret eller en dato, der hverken kan læses eller er bekræftet).
  function byg(): (() => Promise<boolean>) | null {
    if (!m || !vej || !form || !aktuel) return null;
    const { faktum: f, oplysning: o } = m;
    const tekst = aktuel.tekst.trim();
    const change: Change = { art: 'retLaesefejl', subjektType: 'person', subjektId: m.maal.personId, felt: f.felt, vaerdi: tekst, assertionId: String(o.assertionId) };
    if (vej.vej === 'ark') {
      const { raekke, felt } = vej;
      if (tekst === '' || tekst === aktuel.start.trim() || (felt !== 'navn' && !normaliserOcrDato(tekst).understood && !aktuel.bekraeft)) return null;
      return async () => !(await kontrakt.gemOcrFelt({
        personId: raekke.personId, importKey: raekke.importKey as string, recordKey: raekke.recordKey as string, felt,
        inputFingerprint: raekke.inputFingerprint[felt] as string, korrigeret: ocrKorrigeret(felt, tekst), status: 'rettet',
      }, aendringTekst(change))).dryRun;
    }
    const args = byggOcrPaastand(f, o, tekst, aktuel.bekraeft, form);
    if (!args) return null;
    return async () => {
      const svar = await kontrakt.gem({ ...change, payload: { forventet: args.p_forventet, ny: args.p_ny } }, 'Ret læsefejl');
      return svar !== undefined && !svar.dryRun; // undefined: fejlen er vist af arbejdsbordet
    };
  }
  const send = byg();

  async function gem() {
    if (!send || gemmerRef.current) return;
    gemmerRef.current = true; setGemmer(true); setFejl(null); setAendret(false);
    try {
      if (await send() && monteret.current) { meldGemt(noegle); await onGemt(); }
    } catch (e) {
      const besked = String((e as Error)?.message ?? e);
      if (besked.includes('OCR_FINGERPRINT_STALE')) { setAendret(true); ark.igen(); }
      else setFejl(e instanceof LoggetUdFejl ? e.message : vej?.vej === 'ark' ? oversaetOcrFejl(e) : oversaetFejl(besked));
    } finally {
      gemmerRef.current = false; setGemmer(false);
    }
  }

  // Et andet mål eller en anden form forlader det skrevne.
  const skift = (videre: () => void) => kontrakt.forladSikkert(() => { setKladde(null); setFejl(null); setAendret(false); videre(); });
  const udgaveNavn = (x: RetMaal) => x.maal.udgave?.label ?? 'Uden udgave';
  const maalTekst = (x: RetMaal) => (maal.filter((y) => udgaveNavn(y) === udgaveNavn(x)).length > 1
    ? `${udgaveNavn(x)}: ${x.oplysning.vaerdi}` : udgaveNavn(x));
  const dato = aktuel && form === 'dato' && aktuel.tekst.trim() !== '' ? normaliserOcrDato(aktuel.tekst.trim()) : null;

  return (
    <div style={{ marginTop: 12 }}>
      <div style={NOTE}>Retter bogens tekst, som den står trykt. Originalen gemmes.</div>
      {maal.length === 0 && <p role="alert" style={{ ...NOTE, color: T.danger }}>Oplysningen kan ikke rettes, før redaktionens oplysninger er hentet igen.</p>}
      {maal.length > 1 && (
        <fieldset style={{ border: 0, margin: '10px 0 0', padding: 0 }}>
          <legend style={{ padding: 0, fontWeight: 600 }}>Hvilken bog?</legend>
          {maal.map((x) => (
            <label key={noegleFor(x)} style={RAD}>
              <input type="radio" name="laesefejl-bog" checked={noegleFor(x) === valgtMaal} onChange={() => skift(() => setValgtMaal(noegleFor(x)))} />
              {maalTekst(x)}
            </label>
          ))}
        </fieldset>
      )}
      {afventerArk && !ark.fejl && <p role="status" style={NOTE}>Henter kvalitetsarket…</p>}
      {afventerArk && ark.fejl && (
        <div role="alert" style={{ ...NOTE, marginTop: 10, color: T.danger }}>
          Kvalitetsarket kunne ikke hentes. {ark.fejl} <button type="button" onClick={ark.igen} style={KNAP}>Prøv igen</button>
        </div>
      )}
      {vej?.vej === 'lukket' && <p style={NOTE}>{vej.grund}.</p>}
      {valgbare.length > 1 && (
        <fieldset style={{ border: 0, margin: '10px 0 0', padding: 0 }}>
          <legend style={{ padding: 0, fontWeight: 600 }}>Hvad er læst forkert?</legend>
          {valgbare.map((v) => (
            <label key={v} style={RAD}>
              <input type="radio" name="laesefejl-form" checked={v === form} onChange={() => skift(() => setValgtForm(v))} />
              {v === 'tekst' ? 'Teksten' : 'Datoen'}
            </label>
          ))}
        </fieldset>
      )}
      {aendret && <p role="alert" style={{ margin: '10px 0 0', color: T.bordeaux }}>{DRIFT}</p>}
      {aktuel && (
        <>
          <label style={{ display: 'block', marginTop: 10, fontWeight: 600 }}>
            Sådan står det i bogen
            <input value={aktuel.tekst} readOnly={gemmer} onChange={(e) => setKladde({ ...aktuel, tekst: e.target.value, bekraeft: false })}
              style={{ display: 'block', width: '100%', boxSizing: 'border-box', marginTop: 4, font: 'inherit', fontWeight: 400, padding: '6px 9px', border: `1px solid ${T.lineStrong}`, borderRadius: 7 }} />
          </label>
          {dato && (dato.understood
            ? <div style={{ ...NOTE, marginTop: 6 }}>Forstået som {datoForstaaet(dato.min, dato.max)}</div>
            : (
              <div style={{ ...NOTE, marginTop: 6, color: T.danger }}>
                Kan ikke fortolkes som dato.
                <label style={{ ...RAD, color: T.inkMuted }}>
                  <input type="checkbox" checked={aktuel.bekraeft} onChange={(e) => setKladde({ ...aktuel, bekraeft: e.target.checked })} />
                  Gem alligevel uden fortolket dato
                </label>
              </div>
            ))}
        </>
      )}
      {fejl && <p role="alert" style={{ margin: '8px 0 0', color: T.danger }}>{fejl}</p>}
      <div style={{ display: 'flex', gap: 8, marginTop: 12 }}>
        {/* aria-disabled: en slået fra knap ville miste fokus, mens der gemmes. */}
        <button type="button" aria-disabled={!send || gemmer} onClick={() => { void gem(); }}
          style={{ ...KNAP, background: T.bordeaux, color: T.onBordeaux, opacity: send && !gemmer ? 1 : 0.45, cursor: send && !gemmer ? 'pointer' : 'not-allowed' }}>Gem</button>
        <button type="button" onClick={() => kontrakt.forladSikkert(onLuk)} style={KNAP}>Annuller</button>
      </div>
    </div>
  );
}
