// Formularen til en ny oplysning med kilde (#552): værdi, evt. dato, kilde og det, læserne vil se. Fælles for »Jeg har en bedre
// oplysning« og »Tilføj«; de afgør selv, hvilket faktum den skriver på.
import { useEffect, useMemo, useState, type ReactNode } from 'react';
import { erRelativDato, REDAKTION_UNDTAGET, type NyPaastand, type PublicPersonFactRow } from '@daa/core';
import { DatoHint, datoPayload, harEgetDatofelt } from '../../components/DatoHint';
import { KildeFelt, TOM_KILDE, kildeErUdfyldt, kildeFejlTekst, kildeTilAendring, sammeKilde, type KildeValg } from '../../components/KildeFelt';
import { DATE_FELT, oversaetFejl, planCall, type Change } from '../../data/redaktionWrite';
import { useUgemt } from '../../data/ugemt';
import { T } from '../../theme';
import type { SideProps } from '../HvadErGalt';
import { slaaErstatningOp } from '../samletData';
import type { Gemt } from '../SamletPerson';
import { svarTekst, type SvarTekst } from '../laeserneSer';
import { KNAP, NOTE } from '../udseende';
import { aendretImens } from './beskeder';
import { tekstAf } from './kildebogen';
import { useGem } from './useGem';

/** Faktummet, der skrives på. `gammel`: rækken med den valgte påstand (ved `ret`). `aftryk` skifter, når det viste er ændret.
 *  `egen`: den gamle er redaktørens egen. Den afløses, medmindre den er mærket som en bogs egne ord. */
export type Skrivemaal = { noegle: string; aftryk: string; personId: string; felt: string; faktatype: string; gammel: PublicPersonFactRow | null; egen?: 'afloeses' | 'bogens-ord' };
export type Skrevet = { vaerdi: string; dato: string };
type Kladde = Skrevet & { kilde: KildeValg; start: Skrevet; noegle: string; aftryk: string; valgNr: number };

// Som den gamle formular: er værdien mere end datoen, har datoen sit eget felt.
export const erSkilt = (m: Skrivemaal): boolean => m.gammel !== null && tekstAf(m.gammel) !== (m.gammel.date_raw ?? '');
const startFor = (m: Skrivemaal): Skrevet => (m.gammel ? { vaerdi: tekstAf(m.gammel), dato: m.gammel.date_raw ?? '' } : { vaerdi: '', dato: '' });
const erAendret = (k: Kladde): boolean => k.vaerdi !== k.start.vaerdi || k.dato !== k.start.dato || !sammeKilde(k.kilde, TOM_KILDE);

function byg(m: Skrivemaal, vaerdi: string, dato: string, kilde: KildeValg): Change {
  const faelles = { subjektType: 'person', subjektId: m.personId, felt: m.felt, vaerdi: vaerdi.trim(), ...kildeTilAendring(kilde), ...datoPayload(m.felt, erSkilt(m), dato) };
  return m.gammel ? { art: 'redigerOplysning', ...faelles, assertionId: String(m.gammel.assertion_id), ...(m.egen ? { erstatEgen: true } : {}) } : { art: 'opretFakta', ...faelles };
}

// Bygges af selve kaldet, så det, der står om læserne, gælder præcis det, der sendes.
function nyPaastand(m: Skrivemaal, c: Change, kilde: KildeValg): NyPaastand {
  const a = planCall(c, 'redaktion').args as { p_vaerdi?: string | null; p_date_raw?: string; p_date_min?: string | null; p_date_max?: string | null };
  return { slags: m.gammel ? 'ret' : 'opret', personId: m.personId, factId: m.gammel ? String(m.gammel.fact_id) : null, faktatype: m.faktatype,
    vaerdiTekst: a.p_vaerdi ?? null, dato: a.p_date_raw ? { raw: a.p_date_raw, min: a.p_date_min ?? null, max: a.p_date_max ?? null } : null,
    kilde, erstatEgen: m.egen === 'afloeses' };
}

// Læserne ser redaktionens oplysning, som den er skrevet, så et nyt »3. juni s.å.« må ikke gemmes. Bogens egne ord skrives
// ordret, og et urørt felt er bogens dato (et tomt datofelt beholder den).
function harRelativDato(m: Skrivemaal, k: Kladde): boolean {
  if (REDAKTION_UNDTAGET.has(m.faktatype) || k.kilde.bogensOrd === true) return false; // et navns »S. A.« kan være initialer
  return (k.vaerdi !== k.start.vaerdi && erRelativDato(k.vaerdi))
    || (harEgetDatofelt(m.felt, erSkilt(m)) && k.dato !== k.start.dato && erRelativDato(k.dato));
}

const afloest = (svar: unknown): boolean | undefined => (svar as { erstattet?: boolean } | null | undefined)?.erstattet;

// Den nye oplysning er gemt, men den gamle står måske stadig: kvitteringen må kun sige det, der er slået op.
async function ikkeAfloest(gemt: Gemt, m: Skrivemaal, sigVirkning: (v: SvarTekst) => void, medDenGamle: () => SvarTekst, udenDenGamle: SvarTekst) {
  const nyId = (gemt.svar as { ny_assertion_id?: number | string } | null | undefined)?.ny_assertion_id;
  if (nyId == null || !m.gammel) { gemt.suppler('Det vides ikke, om den tidligere oplysning blev erstattet. Se på siden, hvad der gælder.'); return; }
  // Har formularen på forhånd sagt, at den gamle bliver stående, er det ikke en afvigelse.
  const uventet = () => gemt.erstat('Din oplysning er gemt, men den tidligere blev ikke erstattet.');
  if (m.egen !== 'bogens-ord') uventet();
  try {
    const { nyErValgt, gammel } = await slaaErstatningOp({ personId: m.personId, gammelId: String(m.gammel.assertion_id), nyId: String(nyId) });
    if (!nyErValgt) { gemt.erstat('Oplysningen var ændret i mellemtiden. Din nye oplysning er gemt, men den er ikke valgt.'); return; }
    if (gammel === 'bogens-ord') gemt.suppler('Den tidligere oplysning står stadig, fordi den er en bogs egne ord.');
    else if (gammel === 'staar') uventet();
    sigVirkning(gammel === 'vaek' ? udenDenGamle : medDenGamle());
  } catch (e) {
    console.warn('[samlet] den gemte oplysning kunne ikke slås op:', e);
    gemt.suppler('Det kunne ikke kontrolleres, hvad læserne ser nu.');
  }
}

// Værdien, når den har stået stille et øjeblik: beregningen kan tage 200 ms og må ikke ramme hvert tastetryk.
function useStille<V>(vaerdi: V): V {
  const [stille, setStille] = useState(vaerdi);
  useEffect(() => {
    const t = setTimeout(() => setStille(vaerdi), 250);
    return () => clearTimeout(t);
  }, [vaerdi]);
  return stille;
}

export function OplysningForm(p: SideProps & {
  maal: Skrivemaal | null; // null: intet at skrive på (endnu); det skrevne vises stadig
  valgNr: number; // tæller op, når redaktøren selv vælger et andet mål; ellers er målet ændret udefra
  ugemt: { noegle: string; navn: string }; titel: string;
  tjek: (m: Skrivemaal) => Promise<'uaendret' | 'aendret'>;
  spaerretKilde?: (k: KildeValg, skrevet: Skrevet) => ReactNode; // grunden, når det skrevne ikke kan gemmes med kilden; ellers null
  vedKilde?: (k: KildeValg, skrevet: Skrevet) => boolean; // sand: et andet svar har overtaget
}) {
  const { maal, samlet, kontrakt, grundlag, udgaveNavn, ugemt } = p;
  const [kladde, setKladde] = useState<Kladde | null>(null);
  const g = useGem(samlet);
  const { fejl, setFejl, gemmer, monteret } = g;
  const [kildeFejl, setKildeFejl] = useState<string | null>(null);

  useEffect(() => {
    if (!maal) return;
    if (kladde?.noegle === maal.noegle && kladde.aftryk === maal.aftryk && kladde.valgNr === p.valgNr) return;
    const start = startFor(maal);
    const skrevet = kladde !== null && erAendret(kladde);
    // Det skrevne bliver stående, et urørt felt følger med det nye mål.
    setKladde({ noegle: maal.noegle, aftryk: maal.aftryk, valgNr: p.valgNr, start, kilde: kladde?.kilde ?? TOM_KILDE,
      vaerdi: skrevet && kladde.vaerdi !== kladde.start.vaerdi ? kladde.vaerdi : start.vaerdi,
      dato: skrevet && kladde.dato !== kladde.start.dato ? kladde.dato : start.dato });
    if (kladde && kladde.valgNr === p.valgNr) g.genhentetMedAndet();
    // eslint-disable-next-line react-hooks/exhaustive-deps -- kun setState i hooken
  }, [maal, kladde, p.valgNr]);
  const aktuel = maal && kladde?.noegle === maal.noegle && kladde.aftryk === maal.aftryk ? kladde : null;

  const skilt = maal !== null && erSkilt(maal);
  const egetDatofelt = maal !== null && harEgetDatofelt(maal.felt, skilt);
  const skrevetTekst = kladde ? [kladde.vaerdi, kladde.dato !== kladde.start.dato ? kladde.dato : '', kladde.kilde.sideTrykt, kladde.kilde.note].filter((t) => t.trim()).join(' · ') : '';
  useUgemt({ noegle: ugemt.noegle, navn: ugemt.navn, tekst: skrevetTekst, aendret: kladde !== null && erAendret(kladde),
    nulstil: () => setKladde((k) => k && { ...k, ...k.start, kilde: TOM_KILDE }) });

  const spaerret = aktuel ? p.spaerretKilde?.(aktuel.kilde, { vaerdi: aktuel.vaerdi, dato: egetDatofelt ? aktuel.dato : '' }) ?? null : null;
  const relativ = aktuel !== null && maal !== null && harRelativDato(maal, aktuel);
  const klar = aktuel !== null && !relativ && aktuel.vaerdi.trim() !== '' && kildeErUdfyldt(aktuel.kilde, kontrakt.sources) && spaerret === null;
  const { vaerdi, dato, kilde } = aktuel ?? { vaerdi: '', dato: '', kilde: TOM_KILDE };
  const aftryk = maal?.aftryk;
  const svar = useMemo(() => {
    if (!klar || !maal) return null;
    const change = byg(maal, vaerdi, dato, kilde);
    return { change, ny: nyPaastand(maal, change, kilde), grundlag };
    // eslint-disable-next-line react-hooks/exhaustive-deps -- målet er et nyt objekt ved hvert render; aftrykket bærer det
  }, [klar, aftryk, vaerdi, dato, kilde, grundlag]);
  const udsat = useStille(svar);
  // eslint-disable-next-line react-hooks/exhaustive-deps
  const laeserne = useMemo(() => udsat && svarTekst(udsat.ny, udsat.grundlag, udgaveNavn), [udsat]);

  async function gem() {
    if (!svar || !maal) return;
    await g.koer(async () => {
      setKildeFejl(null);
      let status: 'uaendret' | 'aendret';
      try {
        status = await p.tjek(maal);
      } catch (e) {
        setFejl(`Det kunne ikke kontrolleres, om oplysningen er ændret imens, så intet er sendt. ${oversaetFejl(String((e as Error)?.message ?? e))}`);
        return;
      }
      if (!monteret.current) return; // forladt imens: så skal intet gemmes
      if (status === 'aendret') { g.erAendret(); p.genhent(); return; }
      const virkning = laeserne && udsat === svar ? laeserne : svarTekst(svar.ny, svar.grundlag, udgaveNavn);
      const gemt = await kontrakt.gem(svar.change, p.titel, { onKonflikt: g.onKonflikt });
      if (!gemt || gemt.dryRun) return; // fejlen er vist af arbejdsbordet; i øvetilstand er intet gemt
      const sigVirkning = (v: SvarTekst) => {
        gemt.suppler(v.tekst);
        if (v.kanSes) p.maalLeveaar(gemt.suppler);
      };
      if (!maal.egen || afloest(gemt.svar) === true) sigVirkning(virkning);
      // Der ventes ikke på opslaget, før formularen lukker: siden er allerede ved at blive hentet igen.
      else void ikkeAfloest(gemt, maal, sigVirkning, () => svarTekst({ ...svar.ny, erstatEgen: false }, svar.grundlag, udgaveNavn), virkning);
      await g.luk(ugemt.noegle, p.onGemt);
    }, (e) => {
      const besked = String((e as Error)?.message ?? e);
      const vedKilden = kildeFejlTekst(besked);
      if (vedKilden) setKildeFejl(vedKilden); else setFejl(oversaetFejl(besked));
    });
  }

  const saet = (del: Partial<Kladde>) => setKladde((k) => k && { ...k, ...del });
  const felt = (label: string, v: string, onChange: (v: string) => void, placeholder?: string) => (
    <label style={{ display: 'block', marginTop: 10, fontWeight: 600 }}>
      {label}
      <input value={v} placeholder={placeholder} onChange={(e) => onChange(e.target.value)}
        style={{ display: 'block', width: '100%', boxSizing: 'border-box', marginTop: 4, font: 'inherit', fontWeight: 400, padding: '6px 9px', border: `1px solid ${T.lineStrong}`, borderRadius: 7 }} />
    </label>
  );
  const kunDato = maal !== null && DATE_FELT.has(maal.felt) && !egetDatofelt;
  return (
    <div style={{ marginTop: 10 }}>
      {g.aendret && <p role="alert" style={{ margin: '10px 0 0', color: T.bordeaux }}>{aendretImens(p.genhentFejl, g.venter)}</p>}
      {!aktuel && kladde && erAendret(kladde) && <p style={{ margin: '8px 0 0', userSelect: 'text' }}>Det, du skrev: {skrevetTekst}</p>}
      {aktuel && maal && (
        <>
          <fieldset disabled={gemmer} style={{ border: 0, margin: 0, padding: 0, minWidth: 0 }}>
            {felt('Oplysning', vaerdi, (v) => saet({ vaerdi: v }), kunDato ? 'Dato, som kilden skriver den (fx 1801 (3. maj))' : undefined)}
            {egetDatofelt && felt('Dato', dato, (v) => saet({ dato: v }), DATE_FELT.has(maal.felt) ? 'Dato, som kilden skriver den' : 'Dato, som kilden skriver den — valgfri')}
            <DatoHint felt={maal.felt} vaerdi={vaerdi} dato={dato} skilt={skilt}
              gammel={maal.gammel ? { dateRaw: maal.gammel.date_raw, min: maal.gammel.date_min, max: maal.gammel.date_max } : undefined} />
            {relativ && <p role="alert" style={{ margin: '6px 0 0', color: T.danger }}>Skriv hele datoen, fx 3. juni 1747.</p>}
            <KildeFelt personkilde={{ faktatype: maal.faktatype, skjult: !grundlag?.raekker.some((r) => r.id === maal.personId) }} sources={kontrakt.sources} kildelisteFejl={kontrakt.kildelisteFejl} vaerdi={kilde} fejl={kildeFejl} dryRun={kontrakt.dryRun}
              onChange={(k) => { setKildeFejl(null); if (!p.vedKilde?.(k, { vaerdi, dato: egetDatofelt ? dato : '' })) saet({ kilde: k }); }} />
          </fieldset>
          {spaerret && <div role="alert" style={{ marginTop: 10, color: T.danger }}>{spaerret}</div>}
          <div aria-live="polite" data-testid="laeserne-ser" style={{ marginTop: 12, padding: '8px 11px', background: T.surfaceSunken, borderRadius: 7 }}>
            {!svar ? <span style={NOTE}>Når oplysning og kilde er udfyldt, står her, hvad læserne ser.</span>
              : laeserne && (
                <>
                  <div>{laeserne.tekst}</div>
                  {laeserne.mistet.map((t) => <div key={t} style={{ marginTop: 4, color: T.bordeaux }}>{t}</div>)}
                </>
              )}
          </div>
        </>
      )}
      {fejl && <p role="alert" style={{ margin: '8px 0 0', color: T.danger }}>{fejl}</p>}
      <div style={{ display: 'flex', gap: 8, marginTop: 12 }}>
        {/* aria-disabled: en slået fra knap ville miste fokus, mens der gemmes. */}
        <button type="button" aria-disabled={!svar || gemmer} onClick={() => { void gem(); }}
          style={{ ...KNAP, background: T.bordeaux, color: T.onBordeaux, opacity: svar && !gemmer ? 1 : 0.45, cursor: svar && !gemmer ? 'pointer' : 'not-allowed' }}>Gem</button>
        <button type="button" onClick={() => kontrakt.forladSikkert(p.onLuk)} style={KNAP}>Annullér</button>
      </div>
    </div>
  );
}
