import { useEffect, useId, useRef, useState } from 'react';
import {
  hentNavneformer, hentStedBrug, type Navneform, type RegisterSted, type StedBrug as StedBrugData,
} from '../../data/kortredaktoer';
import { laesSammenlaegSvar, strukturFejl, type StrukturFejl } from '../../data/redaktionWrite';
import { forladSikkert, kasserUgemt, useMeldGemt, useUgemt } from '../../data/ugemt';
import { T } from '../../theme';
import { bekraeftUgemt } from '../BekraeftDialog';
import { Dialog, dialogFelt, dialogLabel, type DryRunTekst } from './Dialog';
import { FejlVisning } from './Navneformer';
import { StedBrug } from './StedBrug';
import type { StedDialogProps } from './StedPlacering';
import { StedVaelger } from './StedVaelger';
import { erRelativOrdlyd, stedformNorm } from './stedNavneTjek';
import {
  afstandKm, forventetDetaljeVedSammenlaeg, foreslaaDetalje, foreslaaRetning, laastFaktumId, sammenlaegSpaerring, stedEtiket,
} from './stedRedaktion';

const UDELAD_TYPER = new Set(['land', 'region', 'relativ_henvisning']);
const afstandsformat = new Intl.NumberFormat('da-DK', { maximumFractionDigits: 1 });
const stedNavn = (sted?: RegisterSted) => sted?.navn || 'Uden navn';
const visDetalje = (detalje: string | null) => detalje === null ? 'ingen' : `›${detalje}‹`;
const tilladtMaal = (sted?: RegisterSted) => !!sted && !UDELAD_TYPER.has(sted.type ?? '');

type StedPar = { fra: string; til: string | null };
type ParValg = { par: StedPar; linje: string | null; afventer: boolean };

// Parret efter et valg af mål: vendt, hvis det bedst udfyldte sted skal være mål. Byt om vender uden forslag.
function foreslaaPar(
  register: Map<string, RegisterSted>, fraId: string, tilId: string | null,
  antal: { fra: number; til: number } | null,
): ParValg {
  const fra = register.get(fraId);
  const til = tilId !== null ? register.get(tilId) : undefined;
  if (!fra || !til || tilId === null) return { par: { fra: fraId, til: tilId }, linje: null, afventer: false };
  const forslag = foreslaaRetning(fra, til, antal);
  if (forslag.vend && tilladtMaal(fra) && !(til.type === 'relativ_henvisning' || erRelativOrdlyd(til.navn ?? ''))) {
    return { par: { fra: tilId, til: fraId }, linje: forslag.linje, afventer: false };
  }
  return { par: { fra: fraId, til: tilId }, linje: null, afventer: forslag.uafgjort };
}
type NavneformLaesning = {
  par: StedPar;
  revision: number;
  forsoeg: number;
  former: { fra: Navneform[]; til: Navneform[] } | null;
};

function etiketMedPunkt(sted: RegisterSted, register: Map<string, RegisterSted>) {
  const punkt = sted.lat !== null && sted.lon !== null ? 'ja' : 'nej';
  return `${stedEtiket({ ...sted, navn: stedNavn(sted) }, register)} · punkt ${punkt} · ${sted.wikidata_qid ?? 'Wikidata-ID mangler'}`;
}

export function SammenlaegDialog({
  fraId, startMaalId, register, laastIds, revision = 0, travl = false, dryRunTekst, advar = false, ugemtPaaStedet,
  korMedKvittering, vaelgSted, onLuk,
}: Pick<StedDialogProps, 'register' | 'laastIds' | 'korMedKvittering' | 'vaelgSted'> & {
  fraId: string;
  startMaalId?: string | null;
  revision?: number;
  travl?: boolean;
  dryRunTekst?: DryRunTekst | null;
  advar?: boolean;
  /** Det ugemte på siden, der hører til et sted, og som forsvinder med stedet. */
  ugemtPaaStedet?: StedDialogProps['ugemtPaaStedet'];
  onLuk: () => void;
}) {
  const feltId = useId();
  const [valg] = useState<ParValg>(() => {
    const til = startMaalId && startMaalId !== fraId && tilladtMaal(register.get(startMaalId)) ? startMaalId : null;
    return foreslaaPar(register, fraId, til, null);
  });
  const [par, setPar] = useState<StedPar>(valg.par);
  const [startPar, setStartPar] = useState<StedPar>(valg.par); // det foreslåede par ved åbning; »ændret« måles herfra
  // Parret, hvis »Brugt af«-antal endnu mangler til retningsforslaget (kun når punkt og forælder ikke afgjorde det).
  const [afventerAntal, setAfventerAntal] = useState<StedPar | null>(valg.afventer ? valg.par : null);
  const [retningslinje, setRetningslinje] = useState<string | null>(valg.linje);
  const [laastFaktum, setLaastFaktum] = useState<string | null>(null);
  const fra = register.get(par.fra);
  const til = par.til !== null ? register.get(par.til) : undefined;
  const [detalje, setDetalje] = useState(() => foreslaaDetalje(fra?.navn ?? null, til?.navn ?? null));
  const [opslag, setOpslag] = useState(true);
  const [forsoeg, setForsoeg] = useState(0);
  const [laesning, setLaesning] = useState<NavneformLaesning | null>(null);
  const [feedback, setFeedback] = useState<StrukturFejl | 'dryRun' | null>(null);
  const [skriver, setSkriver] = useState(false);
  const redaktoerHandlet = useRef(false);

  useEffect(() => {
    if (par.til === null) return;
    let aktuel = true;
    Promise.all([hentNavneformer(par.fra), hentNavneformer(par.til)]).then(
      ([fra, til]) => { if (aktuel) setLaesning({ par, revision, forsoeg, former: { fra, til } }); },
      () => { if (aktuel) setLaesning({ par, revision, forsoeg, former: null }); },
    );
    return () => { aktuel = false; };
  }, [par, revision, forsoeg]);

  // Tredje led i retningsforslaget: flest henvisninger i »Brugt af«. Et sent svar overskriver aldrig et nyere valg.
  useEffect(() => {
    if (afventerAntal === null || afventerAntal.til === null) return;
    const valgtPar = afventerAntal;
    const tilId = afventerAntal.til;
    let aktuel = true;
    Promise.all([hentStedBrug(valgtPar.fra), hentStedBrug(tilId)]).then(([a, b]) => {
      if (!aktuel) return;
      const sum = (brug: StedBrugData) => brug.antal.fakta + brug.antal.godser + brug.antal.boern;
      const forslag = foreslaaPar(register, valgtPar.fra, tilId, { fra: sum(a), til: sum(b) });
      setAfventerAntal(null);
      if (forslag.par.fra !== valgtPar.fra && !redaktoerHandlet.current) {
        setPar(forslag.par);
        setStartPar((start) => start === valgtPar ? forslag.par : start); // forslaget er ikke redaktørens valg
        setDetalje(foreslaaDetalje(register.get(forslag.par.fra)?.navn ?? null, register.get(forslag.par.til ?? '')?.navn ?? null));
        setRetningslinje(forslag.linje);
      }
    }, () => { if (aktuel) setAfventerAntal(null); });
    return () => { aktuel = false; };
  }, [afventerAntal, register]);

  const fraNavn = stedNavn(fra);
  const tilNavn = stedNavn(til);
  const relativ = fra?.type === 'relativ_henvisning' || erRelativOrdlyd(fra?.navn ?? '');
  const relativtMaal = til?.type === 'relativ_henvisning' || erRelativOrdlyd(til?.navn ?? '');
  const laast = laastIds.has(par.fra) || (par.til !== null && laastIds.has(par.til));
  const spaerring = fra && til ? sammenlaegSpaerring(fra, til) : null;
  const afstand = fra && til ? afstandKm(fra, til) : null;
  const optaget = travl || skriver;
  const feltDetalje = fra?.navn?.trim() ? detalje.trim() || null : null;
  const norm = fra?.navn ? stedformNorm(fra.navn) : null;
  const parLaesning = laesning?.par === par && laesning.revision === revision && laesning.forsoeg === forsoeg
    ? laesning
    : null;
  const parFormer = parLaesning?.former;
  const maalDetalje = norm && parFormer
    ? parFormer.til.find((form) => stedformNorm(form.navneform) === norm)?.detalje
    : undefined;
  const forventetDetalje = parFormer
    ? forventetDetaljeVedSammenlaeg(fra?.navn ?? null, feltDetalje, parFormer.fra, parFormer.til)
    : undefined;
  const fejl = feedback === 'dryRun' ? null : feedback;
  const kanSammenlaegge = !!fra && !!til && tilladtMaal(til) && !!parFormer && !relativ && !laast && !spaerring && !optaget
    && afventerAntal === null;
  const luk = () => { if (!optaget) onLuk(); };
  const noegle = `kort:sammenlaeg:${fraId}`;
  const detaljeNoegle = `${noegle}:detalje`;
  const meldGemt = useMeldGemt();
  const forslagDetalje = foreslaaDetalje(fra?.navn ?? null, til?.navn ?? null);
  const detaljeRettet = detalje.trim() !== forslagDetalje.trim();
  useUgemt({
    noegle, navn: `Læg ${stedNavn(register.get(fraId))} sammen`, tekst: til ? `${fraNavn} → ${tilNavn}` : '',
    aendret: advar && (par.fra !== startPar.fra || par.til !== startPar.til || !opslag),
    nulstil: () => { skiftPar(startPar); setOpslag(true); },
  });
  useUgemt({
    noegle: detaljeNoegle, navn: 'Detalje ved sammenlægningen', tekst: detalje, aendret: advar && detaljeRettet,
    nulstil: () => setDetalje(forslagDetalje),
  });
  const gaarTabt = til ? ugemtPaaStedet?.(par.fra) : undefined;

  // Ændres stederne udefra (en fortrydelse), må intet forudfyldt leve videre: en urørt detalje følger det nye forslag,
  // og en retning, systemet selv har vendt, foreslås igen. Redaktørens egne valg røres ikke.
  const [retningForeslaaetIgen, setRetningForeslaaetIgen] = useState(false);
  const [sidsteForslag, setSidsteForslag] = useState(forslagDetalje);
  if (sidsteForslag !== forslagDetalje) {
    setSidsteForslag(forslagDetalje);
    if (detalje.trim() === sidsteForslag.trim()) setDetalje(forslagDetalje);
  }
  const grundlag = JSON.stringify([fra, til].map((s) => s && [s.navn, s.type, s.parent_id, s.lat, s.lon, s.wikidata_qid]));
  const [sidsteGrundlag, setSidsteGrundlag] = useState({ par, grundlag });
  if (sidsteGrundlag.par !== par || sidsteGrundlag.grundlag !== grundlag) {
    setSidsteGrundlag({ par, grundlag });
    // En linje findes kun, når systemet har vendt parret.
    if (sidsteGrundlag.par === par && retningslinje !== null && par.til !== null && fra && til) {
      const nyt = foreslaaPar(register, fraId, par.fra === fraId ? par.til : par.fra, null);
      setRetningslinje(nyt.linje);
      if (nyt.par.fra !== par.fra) {
        setPar(nyt.par);
        setStartPar((start) => (start === par ? nyt.par : start));
        setAfventerAntal(nyt.afventer ? nyt.par : null);
        setRetningForeslaaetIgen(true);
      }
    }
  }

  function skiftPar(nytPar: StedPar, valg: Pick<ParValg, 'linje' | 'afventer'> = { linje: null, afventer: false }) {
    setPar(nytPar);
    setDetalje(foreslaaDetalje(
      register.get(nytPar.fra)?.navn ?? null,
      nytPar.til !== null ? register.get(nytPar.til)?.navn ?? null : null,
    ));
    setAfventerAntal(valg.afventer ? nytPar : null);
    setRetningslinje(valg.linje);
    setRetningForeslaaetIgen(false);
    setLaastFaktum(null);
    redaktoerHandlet.current = false;
    setFeedback(null);
  }

  // Valg af mål (ikke Byt om): det bedst udfyldte sted bliver mål. Kilden er altid det sted, dialogen er åbnet fra.
  function vaelgMaal(id: string | null) {
    const nyt = foreslaaPar(register, fraId, id, null);
    // Et nyt par får sin egen foreslåede detalje. En rettet detalje kasseres ikke uden spørgsmål.
    forladSikkert(() => skiftPar(nyt.par, nyt), detaljeNoegle);
  }

  async function sammenlaeg() {
    if (!kanSammenlaegge || !fra || !til) return;
    const { id: fraId } = fra;
    const { id: tilId } = til;
    // Et ventende retningsforslag må aldrig vende parret under eller efter afsendelsen.
    redaktoerHandlet.current = true;
    setAfventerAntal(null);
    setSkriver(true);
    setFeedback(null);
    setLaastFaktum(null);
    try {
      const svar = await korMedKvittering({
        art: 'sammenlaegSted', subjektType: 'place', subjektId: fraId,
        payload: { fraId, tilId, detalje: feltDetalje, opslag },
      }, {
        maalId: tilId, maalNavn: tilNavn, visMaal: false,
        efterLaes: async (resultat) => {
          kasserUgemt([detaljeNoegle, ...(gaarTabt?.noegler ?? [])]);
          meldGemt(noegle);
          const { flyttetFakta, flyttetGodser, flyttetBoern, opslagAendret } = laesSammenlaegSvar(resultat);
          const navneformer = await hentNavneformer(tilId);
          const linjer = [`Flyttet: ${flyttetFakta} fakta, ${flyttetGodser} godser, ${flyttetBoern} underordnede steder`];
          if (opslagAendret) linjer.push('Importgenkendelse slået fra på eksisterende navneform');
          linjer.push(...navneformer.map((form) =>
            `${form.navneform} · ${visDetalje(form.detalje)} · gælder ${form.antal_fakta} begivenheder`));
          if (navneformer.length === 0) linjer.push('Ingen navneformer');
          const faktiskDetalje = norm
            ? navneformer.find((form) => stedformNorm(form.navneform) === norm)?.detalje ?? null
            : null;
          if (forventetDetalje !== undefined && faktiskDetalje !== forventetDetalje) {
            linjer.push('Resultatet afviger fra det forventede.');
          }
          return linjer;
        },
      });
      if (svar.ok === false) {
        setFeedback(svar.fejl);
        setLaastFaktum(laastFaktumId(svar.fejl));
      }
      if (svar.ok === 'dryRun') setFeedback('dryRun');
      if (svar.ok === true) {
        vaelgSted(tilId);
        onLuk();
      }
    } catch (e) {
      const fejl = strukturFejl(e);
      setFeedback(fejl);
      setLaastFaktum(laastFaktumId(fejl));
    } finally {
      setSkriver(false);
    }
  }

  return (
    <Dialog bred titel={fra ? `Læg ›${fraNavn}‹ sammen med …` : 'Læg sammen'} onLuk={() => { if (!optaget) forladSikkert(onLuk, noegle); }}
      dryRunTekst={feedback === 'dryRun' ? dryRunTekst : undefined}>
      <fieldset disabled={optaget} style={{ border: 0, padding: 0, margin: 0, minWidth: 0, fontSize: 13 }}>
        <StedVaelger label="Mål" register={register} udelad={new Set([fraId])} udeladTyper={UDELAD_TYPER}
          valgt={par.fra === fraId ? par.til : par.fra} onVaelg={vaelgMaal} />
        {fra && til ? (
          <>
            {retningslinje ? <p role="status">{retningslinje}</p> : null}
            {retningForeslaaetIgen ? <p role="status">Stederne er ændret, så retningen er foreslået igen. Se den efter.</p> : null}
            <p>›{fraNavn}‹ (#{fra.id}) forsvinder. Dets fakta, godser, underordnede steder og navneformer flyttes til ›{tilNavn}‹ (#{til.id}).</p>
            {afstand !== null ? <p>{afstandsformat.format(afstand)} km. Målets punkt beholdes</p> : null}
            <button type="button" disabled={!tilladtMaal(fra) || relativtMaal}
              title={relativtMaal ? 'Afklares med ›Flyt valgte til…‹' : undefined}
              onClick={() => forladSikkert(() => skiftPar({ fra: til.id, til: fra.id }), detaljeNoegle)}>Byt om</button>
            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(2, minmax(0, 1fr))', gap: 12, marginTop: 10, overflowWrap: 'anywhere' }}>
              <div>
                <strong>{etiketMedPunkt(fra, register)}</strong>
                <StedBrug key={fra.id} stedId={fra.id} revision={revision} markeret={laastFaktum} />
              </div>
              <div>
                <strong>{etiketMedPunkt(til, register)}</strong>
                <StedBrug key={til.id} stedId={til.id} revision={revision} />
              </div>
            </div>
            <label htmlFor={feltId} style={dialogLabel}>Detalje (vises ved begivenheden i Livsrejse og på kortet)</label>
            <input id={feltId} aria-describedby={`${feltId}-hjaelp`} disabled={!fra.navn?.trim() || relativ}
              style={dialogFelt} value={detalje} onChange={(e) => { redaktoerHandlet.current = true; setDetalje(e.target.value); setFeedback(null); }} />
            <p id={`${feltId}-hjaelp`} style={{ marginTop: 4 }}>
              Detaljen beskriver stedet, ikke personen, og er offentlig stedtekst. Den vises ved de flyttede begivenheder, der ikke allerede har deres egen navneform.
            </p>
            {maalDetalje !== undefined ? <p>Målet har allerede navneformen med detaljen {visDetalje(maalDetalje)} (forventet)</p> : null}
            {forventetDetalje !== undefined ? <p>Detalje efter sammenlægning (forventet): {visDetalje(forventetDetalje)}</p> : null}
            {!parLaesning ? <p role="status">Henter navneformer…</p> : null}
            {parFormer === null ? (
              <div>
                <p>Navneformerne kunne ikke læses til forhåndsvisningen.</p>
                <button type="button" onClick={() => setForsoeg((n) => n + 1)}>Prøv igen</button>
              </div>
            ) : null}
            <label>
              <input type="checkbox" checked={opslag} onChange={(e) => { redaktoerHandlet.current = true; setOpslag(e.target.checked); setFeedback(null); }} /> Importen må genkende det gamle navn som dette sted
            </label>
            <p style={{ marginTop: 4 }}>Har redaktionen tidligere slået det fra, slås det ikke til igen her.</p>
            <p>Bogens ordlyd bevares, og sammenlægningen kan fortrydes i ›{tilNavn}‹s Historik.</p>
          </>
        ) : null}
        {gaarTabt ? bekraeftUgemt(gaarTabt.linjer) : null}
        {laast ? <p style={{ color: T.danger }}>Låst: ny import kan stadig fortrydes</p> : null}
        {relativ ? <p style={{ color: T.danger }}>Afklares med ›Flyt valgte til…‹</p> : null}
        {spaerring ? <p style={{ color: T.danger }}>{spaerring}</p> : null}
        {fejl ? <FejlVisning fejl={fejl} /> : null}
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 14 }}>
          <button type="button" onClick={luk}>Annullér</button>
          {!relativ ? <button type="button" disabled={!kanSammenlaegge} onClick={() => void sammenlaeg()}>Læg sammen</button> : null}
        </div>
      </fieldset>
    </Dialog>
  );
}
