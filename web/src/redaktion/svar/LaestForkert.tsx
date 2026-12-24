// »Vi har læst bogen forkert« (#552): retter afskriften af bogens ord på stedet; originalen gemmes af databasen. Dækker
// kvalitetsarket netop påstanden, bruges arkets rettelse (red_ret_ocr_felt), ellers red_ret_ocr_paastand.
import { useEffect, useMemo, useRef, useState } from 'react';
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
import { laesefejlTekst } from '../laeserneSer';
import type { Gemt } from '../SamletPerson';
import { aendretImens, UDEN_EVIDENS } from './beskeder';
import { feltForFaktatype, rettemaalMedEvidens, type RetMaal, type Samlet } from '../samletData';
import { KNAP, NOTE } from '../udseende';

export const EGEN = 'Det er redaktionens egen oplysning, ikke bogens.';
const KILDE = 'Kan ikke rettes som læsefejl her, fordi oplysningen har flere kilder eller ingen bog som kilde.';
const KUN_STED = 'Kan ikke rettes som læsefejl her, fordi oplysningen hverken har tekst eller dato.';
const ARK_UDEN_DATO = 'Bogen har ingen dato her, og teksten kan ikke rettes for fødsel og død.';
const VAEK = {
  omstridt: 'Oplysningen er nu omstridt og kan ikke rettes her.',
  'uden-valg': 'Der er ikke længere valgt en oplysning, så den kan ikke rettes her.',
} as const;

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
    // Arket retter kun datoen for fødsel og død, og databasen retter ikke deres tekst ad den anden vej.
    if (felt !== 'navn' && o.dateRaw == null) return { vej: 'lukket', grund: ARK_UDEN_DATO };
    return { vej: 'ark', raekke: ark, felt };
  }
  if (former(f, o).length) return { vej: 'paastand' };
  return { vej: 'lukket', grund: o.uforanderlig === false ? EGEN : o.vaerdiTekst == null && o.dateRaw == null ? KUN_STED : KILDE };
}

function maalLukket({ maal, faktum, oplysning }: RetMaal): string | null {
  const v = vaelgLaesefejlVej(maal, faktum, oplysning, null);
  return v.vej === 'lukket' && (oplysning.uforanderlig === false || !arkFelt(faktum)) ? v.grund : null;
}

/** Grunden, når netop dette faktum ikke kan rettes som læsefejl fra linjen. */
export function faktumLukket({ linje, samlet }: SvarProps, factId: string): string | null {
  const m = rettemaalMedEvidens(linje, samlet.evidens).find((x) => x.maal.factId === factId);
  return m ? maalLukket(m) : 'Oplysningen kan ikke rettes her.';
}

/** Grunden, når ingen af linjens mål kan rettes. Et mål, arket måske dækker, afgøres først i formularen. */
export function laesefejlLukket({ linje, samlet }: SvarProps): string | null {
  const grunde = rettemaalMedEvidens(linje, samlet.evidens).map(maalLukket);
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

export function LaestForkert({ linje, samlet, kontrakt, navn, grundlag, udgaveNavn: raekkensUdgave, maalLeveaar, genhentFejl, onGemt, onLuk, medbragt: fraAndetSvar }: SvarFormularProps) {
  const maal = rettemaalMedEvidens(linje, samlet.evidens)
    .sort((a, b) => (b.maal.udgave?.aar ?? 0) - (a.maal.udgave?.aar ?? 0));
  const [valgtMaal, setValgtMaal] = useState<string | null>(() => {
    const m = maal.find((x) => x.maal.factId === fraAndetSvar?.factId) ?? (maal.length === 1 ? maal[0] : null);
    return m && noegleFor(m);
  });
  const [valgtForm, setValgtForm] = useState<LaesefejlForm | null>(fraAndetSvar?.form ?? null);
  const [medbragt, setMedbragt] = useState(fraAndetSvar); // det skrevne fra »bedre oplysning«, til det er brugt eller kasseret
  const [kladde, setKladde] = useState<Kladde | null>(null);
  // Ændret imens. `foer` = det viste, da databasen sagde det; null = forskellen er set i det genhentede.
  const [aendret, setAendret] = useState<{ foer: Samlet | null } | null>(null);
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
      const med = medbragt?.factId === m?.maal.factId ? (form === 'dato' ? medbragt?.dato : medbragt?.tekst)?.trim() : '';
      setKladde({ ...nu, tekst: med || nu.start, bekraeft: false });
      return;
    }
    if (kladde.aftryk === nu.aftryk) return;
    // Hentet igen med noget andet: det skrevne bliver stående, et urørt felt følger med.
    setKladde({ ...nu, tekst: kladde.tekst === kladde.start ? nu.start : kladde.tekst, bekraeft: false });
    setAendret((a) => a ?? { foer: null });
  }, [nu, kladde, medbragt?.factId, medbragt?.dato, medbragt?.tekst, m?.maal.factId, form]);
  const aktuel = nu && kladde?.noegle === nu.noegle && kladde.aftryk === nu.aftryk ? kladde : null;

  const [personId, factId, assertionId, faktatype] = m ? [m.maal.personId, m.maal.factId, String(m.oplysning.assertionId), m.faktum.faktatype] : [];
  const kanRettes = vej !== null && vej.vej !== 'lukket';
  const laeserne = useMemo(() => (kanRettes && form && personId && factId && assertionId && faktatype
    ? laesefejlTekst({ personId, factId, assertionId, faktatype, form }, grundlag, raekkensUdgave) : null),
  // eslint-disable-next-line react-hooks/exhaustive-deps -- udgavens navn følger af rækken
  [kanRettes, form, personId, factId, assertionId, faktatype, grundlag]);

  const noegle = `samlet:${m?.maal.factId ?? linje.maal[0]?.factId}:laest-forkert`;
  const medTekst = (medbragt?.dato || medbragt?.tekst || '').trim();
  const meldGemt = useMeldGemt();
  useUgemt({
    noegle, navn: `Læsefejl i ${navn.toLocaleLowerCase('da-DK')}`, tekst: kladde?.tekst ?? medTekst,
    aendret: kladde !== null ? kladde.tekst !== kladde.start : medTekst !== '',
    nulstil: () => { setMedbragt(null); setKladde((k) => k && { ...k, tekst: k.start, bekraeft: false }); },
  });

  // Kaldet, »Gem« sender; null = intet at sende (tomt, uændret eller en dato, der hverken kan læses eller er bekræftet).
  function byg(): (() => Promise<Gemt | undefined>) | null {
    if (!m || !vej || !form || !aktuel) return null;
    const { faktum: f, oplysning: o } = m;
    const tekst = aktuel.tekst.trim();
    const change: Change = { art: 'retLaesefejl', subjektType: 'person', subjektId: m.maal.personId, felt: f.felt, vaerdi: tekst, assertionId: String(o.assertionId) };
    if (vej.vej === 'ark') {
      const { raekke, felt } = vej;
      if (tekst === '' || tekst === aktuel.start.trim() || (felt !== 'navn' && !normaliserOcrDato(tekst).understood && !aktuel.bekraeft)) return null;
      return () => kontrakt.gemOcrFelt({
        personId: raekke.personId, importKey: raekke.importKey as string, recordKey: raekke.recordKey as string, felt,
        inputFingerprint: raekke.inputFingerprint[felt] as string, korrigeret: ocrKorrigeret(felt, tekst), status: 'rettet',
      }, aendringTekst(change));
    }
    const args = byggOcrPaastand(f, o, tekst, aktuel.bekraeft, form);
    if (!args) return null;
    return () => kontrakt.gem({ ...change, payload: { forventet: args.p_forventet, ny: args.p_ny } }, 'Ret læsefejl', {
      onKonflikt: () => { if (!monteret.current) return false; setAendret({ foer: samlet }); return true; },
    });
  }
  const send = byg();

  async function gem() {
    if (!send || gemmerRef.current) return;
    gemmerRef.current = true; setGemmer(true); setFejl(null); setAendret(null);
    try {
      const gemt = await send();
      if (!gemt || gemt.dryRun) return; // fejlen er vist af arbejdsbordet; i øvetilstand er intet gemt
      if (laeserne?.kanSes) maalLeveaar(gemt.suppler); // også en begravelse eller en dateret titel kan flytte årene
      // Svarede gemmet et ventende spørgsmål, er redaktøren på vej et andet sted hen, og intet skal lukkes.
      if (monteret.current && !meldGemt(noegle)) await onGemt();
    } catch (e) {
      const besked = String((e as Error)?.message ?? e);
      if (besked.includes('OCR_FINGERPRINT_STALE')) { setAendret({ foer: samlet }); ark.igen(); }
      else setFejl(e instanceof LoggetUdFejl ? e.message : vej?.vej === 'ark' ? oversaetOcrFejl(e) : oversaetFejl(besked));
    } finally {
      gemmerRef.current = false; setGemmer(false);
    }
  }

  // Et andet mål eller en anden form forlader det skrevne.
  const skift = (videre: () => void) => kontrakt.forladSikkert(() => { setKladde(null); setFejl(null); setAendret(null); videre(); });
  // Bogen, teksten er fra: den ene kilde, påstanden har. Den kan være en anden end rækkens egen udgave.
  const udgaveNavn = ({ maal: { udgave }, oplysning: { kilder } }: RetMaal) => {
    const [kilde, ...flere] = new Map(kilder.map((k) => [k.sourceId, k])).values();
    const fraAnden = kilde?.sourceId != null && !flere.length && String(kilde.sourceId) !== udgave?.sourceId;
    return (fraAnden && (kilde.sourceUdgave || kilde.sourceTitel)) || (udgave?.label ?? 'Uden udgave');
  };
  const maalTekst = (x: RetMaal) => {
    const samme = maal.filter((y) => udgaveNavn(y) === udgaveNavn(x));
    if (samme.length === 1) return udgaveNavn(x);
    const ens = samme.filter((y) => y.oplysning.vaerdi === x.oplysning.vaerdi);
    const side = (y: RetMaal) => y.oplysning.kilder.find((k) => k.sideTrykt)?.sideTrykt;
    const skel = ens.length === 1 ? ''
      : new Set(ens.map(side)).size === ens.length && ens.every(side) ? `, s. ${side(x)}` : ` (nr. ${ens.indexOf(x) + 1})`;
    return `${udgaveNavn(x)}: ${x.oplysning.vaerdi}${skel}`;
  };
  // Hvorfor der ikke er noget at rette: linjen (eller den valgte bogs oplysning) er blevet spærret, væk eller ikke hentet.
  const spaerret = linje.spaerret ?? linje.maal.find((x) => `${x.personId}:${x.factId}` === valgtMaal)?.spaerret ?? null;
  const vaek = m !== null || (maal.length > 0 && valgtMaal === null) ? null
    : spaerret ? VAEK[spaerret]
      : samlet.evidens === null ? UDEN_EVIDENS
        : maal.length === 0 ? 'Oplysningen kan ikke længere rettes her.' : 'Den valgte bogs oplysning kan ikke længere rettes her.';
  // Tekst og dato rettes én ad gangen: den anden, redaktøren også skrev, må ikke forsvinde tavst.
  const [her, rest] = form === 'dato' ? [medbragt?.dato, medbragt?.tekst] : [medbragt?.tekst, medbragt?.dato];
  const ogsaa = aktuel && rest && rest !== her ? rest : null;
  const skrevet = aktuel ? null : kladde ? (kladde.tekst !== kladde.start ? kladde.tekst : null) : afventerArk && !ark.fejl ? null : medTekst || null;
  const dato = aktuel && form === 'dato' && aktuel.tekst.trim() !== '' ? normaliserOcrDato(aktuel.tekst.trim()) : null;

  return (
    <div style={{ marginTop: 12 }}>
      <div style={NOTE}>Retter vores afskrift, så den svarer til den trykte bog. Den gamle afskrift gemmes.</div>
      {fraAndetSvar && <p style={{ ...NOTE, margin: '6px 0 0' }}>Her står bogens egne ord.{(kanRettes || afventerArk) && !vaek ? ' Er de afskrevet forkert, rettes afskriften her.' : ''}{fraAndetSvar.tekst || fraAndetSvar.dato ? ' Det, du skrev, er taget med.' : ''}</p>}
      {ogsaa && <p style={{ margin: '6px 0 0', userSelect: 'text' }}>Tekst og dato rettes én ad gangen. Du skrev også: {ogsaa}</p>}
      {vaek && <p role="alert" style={{ ...NOTE, color: T.danger }}>{vaek}</p>}
      {(maal.length > 1 || (maal.length === 1 && m === null)) && (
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
      {afventerArk && !ark.fejl && <p role="status" style={NOTE}>Henter bogens afskrift…</p>}
      {afventerArk && ark.fejl && (
        <div role="alert" style={{ ...NOTE, marginTop: 10, color: T.danger }}>
          Bogens afskrift kunne ikke hentes. {ark.fejl} <button type="button" onClick={ark.igen} style={KNAP}>Prøv igen</button>
        </div>
      )}
      {vej?.vej === 'lukket' && <p style={NOTE}>{vej.grund}</p>}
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
      {aendret && (
        <p role="alert" style={{ margin: '10px 0 0', color: T.bordeaux }}>{aendretImens(genhentFejl, aendret.foer === samlet)}</p>
      )}
      {skrevet !== null && <p style={{ margin: '8px 0 0', userSelect: 'text' }}>Det, du skrev: {skrevet}</p>}
      {vej?.vej === 'ark' && vej.felt !== 'navn' && m?.oplysning.vaerdiTekst != null && <p style={{ ...NOTE, margin: '8px 0 0' }}>Kun datoen kan rettes her, ikke teksten.</p>}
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
                Kan ikke læses som dato.
                <label style={{ ...RAD, color: T.inkMuted }}>
                  <input type="checkbox" checked={aktuel.bekraeft} onChange={(e) => setKladde({ ...aktuel, bekraeft: e.target.checked })} />
                  Gem alligevel uden fortolket dato
                </label>
              </div>
            ))}
        </>
      )}
      {laeserne?.tekst && <p style={{ ...NOTE, margin: '10px 0 0' }}>{laeserne.tekst}</p>}
      {fejl && <p role="alert" style={{ margin: '8px 0 0', color: T.danger }}>{fejl}</p>}
      <div style={{ display: 'flex', gap: 8, marginTop: 12 }}>
        {/* aria-disabled: en slået fra knap ville miste fokus, mens der gemmes. */}
        <button type="button" aria-disabled={!send || gemmer} onClick={() => { void gem(); }}
          style={{ ...KNAP, background: T.bordeaux, color: T.onBordeaux, opacity: send && !gemmer ? 1 : 0.45, cursor: send && !gemmer ? 'pointer' : 'not-allowed' }}>Gem</button>
        <button type="button" onClick={() => kontrakt.forladSikkert(onLuk)} style={KNAP}>Annullér</button>
      </div>
    </div>
  );
}
