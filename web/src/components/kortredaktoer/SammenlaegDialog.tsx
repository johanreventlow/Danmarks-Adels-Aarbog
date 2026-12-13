import { useEffect, useId, useState } from 'react';
import { hentNavneformer, type Navneform, type RegisterSted } from '../../data/kortredaktoer';
import { laesSammenlaegSvar, strukturFejl, type StrukturFejl } from '../../data/redaktionWrite';
import { T } from '../../theme';
import { Dialog, dialogFelt, dialogLabel } from './Dialog';
import { FejlVisning } from './Navneformer';
import { StedBrug } from './StedBrug';
import type { StedDialogProps } from './StedPlacering';
import { StedVaelger } from './StedVaelger';
import { erRelativOrdlyd, stedformNorm } from './stedNavneTjek';
import {
  afstandKm, forventetDetaljeVedSammenlaeg, foreslaaDetalje, laastFaktumId, sammenlaegSpaerring, stedEtiket,
} from './stedRedaktion';

const UDELAD_TYPER = new Set(['land', 'region', 'relativ_henvisning']);
const afstandsformat = new Intl.NumberFormat('da-DK', { maximumFractionDigits: 1 });
const stedNavn = (sted?: RegisterSted) => sted?.navn || 'Uden navn';
const visDetalje = (detalje: string | null) => detalje === null ? 'ingen' : `›${detalje}‹`;
const tilladtMaal = (sted?: RegisterSted) => !!sted && !UDELAD_TYPER.has(sted.type ?? '');

type StedPar = { fra: string; til: string | null };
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
  fraId, startMaalId, register, laastIds, revision = 0, travl = false, dryRunTekst,
  korMedKvittering, vaelgSted, onLuk,
}: Pick<StedDialogProps, 'register' | 'laastIds' | 'korMedKvittering' | 'vaelgSted'> & {
  fraId: string;
  startMaalId?: string | null;
  revision?: number;
  travl?: boolean;
  dryRunTekst?: string;
  onLuk: () => void;
}) {
  const feltId = useId();
  const [par, setPar] = useState<StedPar>(() => ({
    fra: fraId,
    til: startMaalId && startMaalId !== fraId && tilladtMaal(register.get(startMaalId)) ? startMaalId : null,
  }));
  const fra = register.get(par.fra);
  const til = par.til !== null ? register.get(par.til) : undefined;
  const [detalje, setDetalje] = useState(() => foreslaaDetalje(fra?.navn ?? null, til?.navn ?? null));
  const [opslag, setOpslag] = useState(true);
  const [forsoeg, setForsoeg] = useState(0);
  const [laesning, setLaesning] = useState<NavneformLaesning | null>(null);
  const [feedback, setFeedback] = useState<StrukturFejl | 'dryRun' | null>(null);
  const [skriver, setSkriver] = useState(false);

  useEffect(() => {
    if (par.til === null) return;
    let aktuel = true;
    Promise.all([hentNavneformer(par.fra), hentNavneformer(par.til)]).then(
      ([fra, til]) => { if (aktuel) setLaesning({ par, revision, forsoeg, former: { fra, til } }); },
      () => { if (aktuel) setLaesning({ par, revision, forsoeg, former: null }); },
    );
    return () => { aktuel = false; };
  }, [par, revision, forsoeg]);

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
  const kanSammenlaegge = !!fra && !!til && tilladtMaal(til) && !!parFormer && !relativ && !laast && !spaerring && !optaget;
  const luk = () => { if (!optaget) onLuk(); };

  function skiftPar(nytPar: StedPar) {
    setPar(nytPar);
    setDetalje(foreslaaDetalje(
      register.get(nytPar.fra)?.navn ?? null,
      nytPar.til !== null ? register.get(nytPar.til)?.navn ?? null : null,
    ));
    setFeedback(null);
  }

  async function sammenlaeg() {
    if (!kanSammenlaegge || !fra || !til) return;
    const { id: fraId } = fra;
    const { id: tilId } = til;
    setSkriver(true);
    setFeedback(null);
    try {
      const svar = await korMedKvittering({
        art: 'sammenlaegSted', subjektType: 'place', subjektId: fraId,
        payload: { fraId, tilId, detalje: feltDetalje, opslag },
      }, {
        maalId: tilId, maalNavn: tilNavn, visMaal: false,
        efterLaes: async (resultat) => {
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
      if (svar.ok === false) setFeedback(svar.fejl);
      if (svar.ok === 'dryRun') setFeedback('dryRun');
      if (svar.ok === true) {
        vaelgSted(tilId);
        onLuk();
      }
    } catch (e) {
      setFeedback(strukturFejl(e));
    } finally {
      setSkriver(false);
    }
  }

  return (
    <Dialog bred titel={`Læg ›${fraNavn}‹ sammen med …`} onLuk={luk} dryRunTekst={feedback === 'dryRun' ? dryRunTekst : undefined}>
      <fieldset disabled={optaget} style={{ border: 0, padding: 0, margin: 0, minWidth: 0, fontSize: 13 }}>
        <StedVaelger label="Mål" register={register} udelad={new Set([par.fra])} udeladTyper={UDELAD_TYPER}
          valgt={par.til} onVaelg={(id) => skiftPar({ fra: par.fra, til: id })} />
        {fra && til ? (
          <>
            <p>›{fraNavn}‹ (#{fra.id}) forsvinder. Dets fakta, godser, underordnede steder og navneformer flyttes til ›{tilNavn}‹ (#{til.id}).</p>
            {afstand !== null ? <p>{afstandsformat.format(afstand)} km. Målets punkt beholdes</p> : null}
            <button type="button" disabled={!tilladtMaal(fra) || relativtMaal}
              title={relativtMaal ? 'Afklares med ›Flyt valgte til…‹' : undefined}
              onClick={() => skiftPar({ fra: til.id, til: fra.id })}>Byt om</button>
            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(2, minmax(0, 1fr))', gap: 12, marginTop: 10, overflowWrap: 'anywhere' }}>
              <div>
                <strong>{etiketMedPunkt(fra, register)}</strong>
                <StedBrug key={fra.id} stedId={fra.id} revision={revision} markeret={fejl ? laastFaktumId(fejl) : null} />
              </div>
              <div>
                <strong>{etiketMedPunkt(til, register)}</strong>
                <StedBrug key={til.id} stedId={til.id} revision={revision} />
              </div>
            </div>
            <label htmlFor={feltId} style={dialogLabel}>Detalje (vises ved begivenheden i Livsrejse og på kortet)</label>
            <input id={feltId} aria-describedby={`${feltId}-hjaelp`} disabled={!fra.navn?.trim() || relativ}
              style={dialogFelt} value={detalje} onChange={(e) => { setDetalje(e.target.value); setFeedback(null); }} />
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
              <input type="checkbox" checked={opslag} onChange={(e) => { setOpslag(e.target.checked); setFeedback(null); }} /> Importen må genkende det gamle navn som dette sted
            </label>
            <p style={{ marginTop: 4 }}>Har redaktionen tidligere slået det fra, slås det ikke til igen her.</p>
            <p>Bogens ordlyd bevares, og sammenlægningen kan fortrydes i ›{tilNavn}‹s Historik.</p>
          </>
        ) : null}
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
