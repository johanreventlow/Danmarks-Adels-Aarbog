import { useEffect, useId, useState } from 'react';
import { hentFaktaDetaljer, hentNavneformer, type Navneform, type RegisterSted } from '../../data/kortredaktoer';
import { laesFlytSvar, strukturFejl, type StrukturFejl } from '../../data/redaktionWrite';
import { forladSikkert, kasserUgemt, useMeldGemt, useUgemt } from '../../data/ugemt';
import { T } from '../../theme';
import { Dialog, dialogFelt, dialogLabel, ForaeldetListe, type DryRunTekst } from './Dialog';
import { FejlVisning } from './Navneformer';
import type { StedDialogProps } from './StedPlacering';
import { StedVaelger } from './StedVaelger';
import { erRelativOrdlyd } from './stedNavneTjek';
import { faellesDetalje, forventetDetaljeVedFlyt, laastFaktumId } from './stedRedaktion';

const UDELAD_TYPER = new Set(['land', 'region', 'relativ_henvisning']);
const visDetalje = (detalje: string | null) => detalje === null ? 'ingen' : `›${detalje}‹`;

function kvitteringslinjer(factIds: string[], detaljer: Map<string, string>, forventet: string | null | undefined) {
  const antalPrDetalje = new Map<string, number>();
  let ingen = 0;
  let afviger = false;
  for (const id of factIds) {
    const detalje = detaljer.get(id) ?? null;
    if (detalje === null) ingen++;
    else antalPrDetalje.set(detalje, (antalPrDetalje.get(detalje) ?? 0) + 1);
    if (forventet !== undefined && detalje !== forventet) afviger = true;
  }
  const linjer = [...antalPrDetalje].map(([detalje, antal]) =>
    `${antal} begivenheder har nu præciseringen ${visDetalje(detalje)}`);
  if (linjer.length === 1) linjer[0] += `, ${ingen} har ingen`;
  else linjer.push(`${ingen} begivenheder har nu ingen præcisering`);
  if (afviger) linjer.push('Resultatet afviger fra det forventede.');
  return linjer;
}

export function FlytDialog({
  fraSted, factIds, register, laastIds, travl = false, arbejder = false, onHentIgen, dryRunTekst, advar = false, ugemtPaaStedet,
  korMedKvittering, vaelgSted, onMarkeret, onLuk,
}: Pick<StedDialogProps, 'register' | 'laastIds' | 'korMedKvittering' | 'vaelgSted'> & {
  fraSted: RegisterSted;
  factIds: string[];
  /** Intet kan gemmes: siden er optaget, eller det viste er forældet. */
  travl?: boolean;
  /** Siden skriver eller henter lige nu. Kun imens kan dialogen ikke lukkes. */
  arbejder?: boolean;
  /** Sat, når stedlisten ikke kunne hentes igen. */
  onHentIgen?: () => void;
  dryRunTekst?: DryRunTekst | null;
  advar?: boolean;
  /** Det ugemte på siden, der hører til et sted, og som går tabt, hvis stedet forsvinder. */
  ugemtPaaStedet?: StedDialogProps['ugemtPaaStedet'];
  onMarkeret: (id: string | null) => void;
  onLuk: () => void;
}) {
  const feltId = useId();
  const [tilId, setTilId] = useState<string | null>(null);
  const [startNavneform] = useState(() => erRelativOrdlyd(fraSted.navn) ? '' : fraSted.navn ?? '');
  const [navneform, setNavneform] = useState(startNavneform);
  const [detalje, setDetalje] = useState('');
  const [kildeLaesning, setKildeLaesning] = useState<{
    factIds: string[]; svar: ReturnType<typeof faellesDetalje> | StrukturFejl;
  } | null>(null);
  const [forsoeg, setForsoeg] = useState(0);
  const [maalLaesning, setMaalLaesning] = useState<{ id: string; former: Navneform[] | null } | null>(null);
  const [feedback, setFeedback] = useState<StrukturFejl | 'dryRun' | null>(null);
  const [skriver, setSkriver] = useState(false);

  useEffect(() => {
    let aktuel = true;
    hentFaktaDetaljer(factIds).then(
      (detaljer) => { if (aktuel) setKildeLaesning({ factIds, svar: faellesDetalje(factIds, detaljer) }); },
      (e) => { if (aktuel) setKildeLaesning({ factIds, svar: strukturFejl(e) }); },
    );
    return () => { aktuel = false; };
  }, [factIds]);

  useEffect(() => {
    if (tilId === null) return;
    let aktuel = true;
    hentNavneformer(tilId).then(
      (former) => { if (aktuel) setMaalLaesning({ id: tilId, former }); },
      () => { if (aktuel) setMaalLaesning({ id: tilId, former: null }); },
    );
    return () => { aktuel = false; };
  }, [tilId, forsoeg, factIds]); // en ny liste betyder, at noget er ændret udefra: målets navneformer læses også igen

  const optaget = travl || skriver;
  const maaLukkes = !arbejder && !skriver;
  const til = tilId === null ? undefined : register.get(tilId);
  const tilNavn = til?.navn || 'Uden navn';
  const laast = laastIds.has(fraSted.id) || (tilId !== null && laastIds.has(tilId));
  const nu = kildeLaesning?.factIds === factIds ? kildeLaesning.svar : null;
  const nuvaerende = nu && 'ens' in nu ? nu : null;
  const aktuelMaalLaesning = maalLaesning?.id === tilId ? maalLaesning : null;
  const former = aktuelMaalLaesning?.former;
  const feltNavneform = navneform.trim() || null;
  const feltDetalje = feltNavneform ? detalje.trim() || null : null;
  const maalDetalje = former ? forventetDetaljeVedFlyt(feltNavneform, null, former) : null;
  const forventet = !feltNavneform ? null : former ? forventetDetaljeVedFlyt(feltNavneform, feltDetalje, former) : undefined;
  const kanFlytte = !!til && til.id !== fraSted.id && !UDELAD_TYPER.has(til.type ?? '') &&
    factIds.length > 0 && nuvaerende?.ens === true && (!feltNavneform || former != null) && !laast && !optaget;
  const fejl = feedback === 'dryRun' ? null : feedback;
  const luk = () => { if (maaLukkes) onLuk(); };
  const noegle = `kort:flyt:${fraSted.id}`;
  const meldGemt = useMeldGemt();
  const nyNavneform = navneform.trim() !== startNavneform.trim();
  useUgemt({
    noegle, navn: `Flyt fra ${fraSted.navn || 'Uden navn'}`, aendret: advar && (tilId !== null || nyNavneform || !!detalje.trim()),
    tekst: [tilId !== null ? `til ${tilNavn}` : '', nyNavneform ? navneform.trim() : '', detalje.trim()].filter(Boolean).join(' · '),
    nulstil: () => { setTilId(null); setNavneform(startNavneform); setDetalje(''); },
  });
  // Et sted, der kun er en relativ henvisning, slettes af databasen, når det er tømt.
  const kanForsvinde = fraSted.type === 'relativ_henvisning' || erRelativOrdlyd(fraSted.navn);
  const gaarTabt = kanForsvinde ? ugemtPaaStedet?.(fraSted.id) : undefined;

  function vaelgMaal(id: string | null) {
    if (id !== tilId) setMaalLaesning(null);
    setTilId(id);
    setFeedback(null);
  }

  async function flyt() {
    if (!kanFlytte || !til) return;
    const afsendteIds = [...factIds];
    const afsendtForventning = forventet;
    setSkriver(true);
    setFeedback(null);
    onMarkeret(null);
    try {
      const svar = await korMedKvittering({
        art: 'flytFaktaSted', subjektType: 'place', subjektId: til.id,
        payload: { factIds: afsendteIds, tilId: til.id, navneform: feltNavneform, detalje: feltDetalje },
      }, {
        maalId: til.id, maalNavn: tilNavn, visMaal: true,
        efterLaes: async (resultat) => {
          // Et svar uden for kontrakten må ikke springe målvalget over: målet findes altid, kilden kan være slettet.
          let slettetRelativt: string[] | null = null;
          try {
            slettetRelativt = laesFlytSvar(resultat).slettetRelativt;
          } catch { /* ukendt svar */ }
          if (slettetRelativt?.length && gaarTabt) kasserUgemt(gaarTabt.noegler);
          meldGemt(noegle);
          vaelgSted(slettetRelativt !== null && slettetRelativt.length === 0 ? fraSted.id : til.id);
          const detaljer = await hentFaktaDetaljer(afsendteIds);
          return kvitteringslinjer(afsendteIds, detaljer, afsendtForventning);
        },
      });
      if (svar.ok === false) {
        setFeedback(svar.fejl);
        onMarkeret(laastFaktumId(svar.fejl));
      }
      if (svar.ok === 'dryRun') setFeedback('dryRun');
      if (svar.ok === true) onLuk();
    } catch (e) {
      const fejl = strukturFejl(e);
      setFeedback(fejl);
      onMarkeret(laastFaktumId(fejl));
    } finally {
      setSkriver(false);
    }
  }

  return (
    <Dialog titel="Flyt valgte til…" onLuk={() => { if (maaLukkes) forladSikkert(onLuk, noegle); }} dryRunTekst={feedback === 'dryRun' ? dryRunTekst : undefined}>
      <fieldset disabled={optaget} style={{ border: 0, padding: 0, margin: 0, minWidth: 0, fontSize: 13 }}>
        <StedVaelger label="Mål" register={register} udelad={new Set([fraSted.id])} udeladTyper={UDELAD_TYPER}
          valgt={tilId} onVaelg={vaelgMaal} />
        <label htmlFor={`${feltId}-form`} style={dialogLabel}>Navneform (bogens ordlyd)</label>
        <input id={`${feltId}-form`} aria-describedby={`${feltId}-form-hjaelp`} style={dialogFelt} value={navneform}
          onChange={(e) => {
            setNavneform(e.target.value);
            setFeedback(null);
          }} />
        <p id={`${feltId}-form-hjaelp`} style={{ marginTop: 4 }}>
          Navneformen bruges af importen til at genkende stedet; skriv kun bogens egen ordlyd, ikke prosa eller flere steder.
          Navneformen og dens detalje er stedtekst og kan blive vist offentligt — skriv aldrig noget om en person her.
        </p>
        <label htmlFor={`${feltId}-detalje`} style={dialogLabel}>Detalje (vises ved begivenheden i Livsrejse og på kortet)</label>
        <input id={`${feltId}-detalje`} aria-describedby={`${feltId}-detalje-hjaelp`} style={dialogFelt}
          value={feltNavneform ? detalje : ''} disabled={!feltNavneform} onChange={(e) => { setDetalje(e.target.value); setFeedback(null); }} />
        <p id={`${feltId}-detalje-hjaelp`} style={{ marginTop: 4 }}>
          Detaljen er offentlig stedtekst — skriv aldrig noget om en person her.
        </p>
        {!nu ? <p role="status">Henter begivenhedernes præcisering…</p> : null}
        {nu && 'besked' in nu ? <FejlVisning fejl={nu} /> : null}
        {nuvaerende?.ens === false ? <p role="alert">Flyt begivenheder med forskellig præcisering hver for sig.</p> : null}
        {til && feltNavneform && !aktuelMaalLaesning ? <p role="status">Henter målets navneformer…</p> : null}
        {til && feltNavneform && former === null ? (
          <div>
            <p>Navneformerne kunne ikke læses til forhåndsvisningen.</p>
            <button type="button" onClick={() => {
              setMaalLaesning(null);
              setForsoeg((n) => n + 1);
            }}>Prøv igen</button>
          </div>
        ) : null}
        {til && nuvaerende?.ens && forventet !== undefined ? (
          <p>I dag: {visDetalje(nuvaerende.detalje)} → efter flytning: {visDetalje(forventet)} <small>forventet</small></p>
        ) : null}
        {til && maalDetalje !== null ? <p>Målet har allerede navneformen med detaljen {visDetalje(maalDetalje)} (forventet)</p> : null}
        {!feltNavneform && nuvaerende?.detalje != null ? <p>Præciseringen forsvinder fra {factIds.length} begivenheder.</p> : null}
        {til ? <p>{factIds.length} begivenheder flyttes. Bogens ordlyd bevares, og flytningen kan fortrydes i ›{tilNavn}‹s Historik.</p> : null}
        {gaarTabt?.linjer.length ? (
          <div>
            Forsvinder ›{fraSted.navn || 'Uden navn'}‹, når det er tømt, går dette også tabt. Det er ikke gemt:
            <ul style={{ margin: '4px 0 0', paddingLeft: 20 }}>{gaarTabt.linjer.map((linje, i) => <li key={i}>{linje}</li>)}</ul>
          </div>
        ) : null}
        {laast ? <p style={{ color: T.danger }}>Låst: ny import kan stadig fortrydes</p> : null}
        {fejl ? <FejlVisning fejl={fejl} /> : null}
      </fieldset>
      <ForaeldetListe onHentIgen={onHentIgen} />
      <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 14, fontSize: 13 }}>
        <button type="button" disabled={!maaLukkes} onClick={luk}>Annullér</button>
        <button type="button" disabled={!kanFlytte} onClick={() => void flyt()}>Flyt</button>
      </div>
    </Dialog>
  );
}
