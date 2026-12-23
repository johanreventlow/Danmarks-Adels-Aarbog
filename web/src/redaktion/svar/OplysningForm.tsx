// Formularen til en ny oplysning med kilde (#552): værdi, evt. dato, kilde og det, læserne vil se. Fælles for »Jeg har en bedre
// oplysning« og »Tilføj«; de afgør selv, hvilket faktum den skriver på.
import { useEffect, useMemo, useRef, useState, type ReactNode } from 'react';
import type { NyPaastand, PublicPersonFactRow } from '@daa/core';
import { DatoHint, datoPayload, harEgetDatofelt } from '../../components/DatoHint';
import { KildeFelt, TOM_KILDE, kildeErUdfyldt, kildeFejlTekst, kildeTilAendring, sammeKilde, type KildeValg } from '../../components/KildeFelt';
import { DATE_FELT, oversaetFejl, planCall, type Change } from '../../data/redaktionWrite';
import { useMeldGemt, useUgemt } from '../../data/ugemt';
import { T } from '../../theme';
import type { SideProps } from '../HvadErGalt';
import { svarTekst } from '../laeserneSer';
import type { Samlet } from '../samletData';
import { KNAP, NOTE } from '../udseende';
import { aendretImens } from './beskeder';
import { tekstAf } from './kildebogen';

/** Faktummet, der skrives på. `gammel`: rækken med den valgte påstand (ved `ret`). `aftryk` skifter, når det viste er ændret. */
export type Skrivemaal = { noegle: string; aftryk: string; personId: string; felt: string; faktatype: string; gammel: PublicPersonFactRow | null };
export type Skrevet = { vaerdi: string; dato: string };
type Kladde = Skrevet & { kilde: KildeValg; start: Skrevet; noegle: string; aftryk: string; valgNr: number };

// Som den gamle formular: er værdien mere end datoen, har datoen sit eget felt.
export const erSkilt = (m: Skrivemaal): boolean => m.gammel !== null && tekstAf(m.gammel) !== (m.gammel.date_raw ?? '');
const startFor = (m: Skrivemaal): Skrevet => (m.gammel ? { vaerdi: tekstAf(m.gammel), dato: m.gammel.date_raw ?? '' } : { vaerdi: '', dato: '' });
const erAendret = (k: Kladde): boolean => k.vaerdi !== k.start.vaerdi || k.dato !== k.start.dato || !sammeKilde(k.kilde, TOM_KILDE);

function byg(m: Skrivemaal, vaerdi: string, dato: string, kilde: KildeValg): Change {
  const faelles = { subjektType: 'person', subjektId: m.personId, felt: m.felt, vaerdi: vaerdi.trim(), ...kildeTilAendring(kilde), ...datoPayload(m.felt, erSkilt(m), dato) };
  return m.gammel ? { art: 'redigerOplysning', ...faelles, assertionId: String(m.gammel.assertion_id) } : { art: 'opretFakta', ...faelles };
}

// Bygges af selve kaldet, så det, der står om læserne, gælder præcis det, der sendes.
function nyPaastand(m: Skrivemaal, c: Change, kilde: KildeValg): NyPaastand {
  const a = planCall(c, 'redaktion').args as { p_vaerdi?: string | null; p_date_raw?: string; p_date_min?: string | null; p_date_max?: string | null };
  return { slags: m.gammel ? 'ret' : 'opret', personId: m.personId, factId: m.gammel ? String(m.gammel.fact_id) : null, faktatype: m.faktatype,
    vaerdiTekst: a.p_vaerdi ?? null, dato: a.p_date_raw ? { raw: a.p_date_raw, min: a.p_date_min ?? null, max: a.p_date_max ?? null } : null,
    kilde, erstatEgen: false };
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
  // Ændret imens. `foer` = det viste, da det blev opdaget; null = forskellen er set i det genhentede.
  const [aendret, setAendret] = useState<{ foer: Samlet | null } | null>(null);
  const [fejl, setFejl] = useState<string | null>(null);
  const [kildeFejl, setKildeFejl] = useState<string | null>(null);
  const [gemmer, setGemmer] = useState(false);
  const gemmerRef = useRef(false);
  const monteret = useRef(true);
  useEffect(() => { monteret.current = true; return () => { monteret.current = false; }; }, []);

  useEffect(() => {
    if (!maal) return;
    if (kladde?.noegle === maal.noegle && kladde.aftryk === maal.aftryk && kladde.valgNr === p.valgNr) return;
    const start = startFor(maal);
    const skrevet = kladde !== null && erAendret(kladde);
    // Det skrevne bliver stående, et urørt felt følger med det nye mål.
    setKladde({ noegle: maal.noegle, aftryk: maal.aftryk, valgNr: p.valgNr, start, kilde: kladde?.kilde ?? TOM_KILDE,
      vaerdi: skrevet && kladde.vaerdi !== kladde.start.vaerdi ? kladde.vaerdi : start.vaerdi,
      dato: skrevet && kladde.dato !== kladde.start.dato ? kladde.dato : start.dato });
    if (kladde && kladde.valgNr === p.valgNr) setAendret((a) => a ?? { foer: null });
  }, [maal, kladde, p.valgNr]);
  const aktuel = maal && kladde?.noegle === maal.noegle && kladde.aftryk === maal.aftryk ? kladde : null;

  const skilt = maal !== null && erSkilt(maal);
  const egetDatofelt = maal !== null && harEgetDatofelt(maal.felt, skilt);
  const skrevetTekst = kladde ? [kladde.vaerdi, kladde.dato !== kladde.start.dato ? kladde.dato : '', kladde.kilde.sideTrykt, kladde.kilde.note].filter((t) => t.trim()).join(' · ') : '';
  const meldGemt = useMeldGemt();
  useUgemt({ noegle: ugemt.noegle, navn: ugemt.navn, tekst: skrevetTekst, aendret: kladde !== null && erAendret(kladde),
    nulstil: () => setKladde((k) => k && { ...k, ...k.start, kilde: TOM_KILDE }) });

  const spaerret = aktuel ? p.spaerretKilde?.(aktuel.kilde, { vaerdi: aktuel.vaerdi, dato: egetDatofelt ? aktuel.dato : '' }) ?? null : null;
  const klar = aktuel !== null && aktuel.vaerdi.trim() !== '' && kildeErUdfyldt(aktuel.kilde, kontrakt.sources) && spaerret === null;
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
    if (!svar || !maal || gemmerRef.current) return;
    gemmerRef.current = true; setGemmer(true); setFejl(null); setKildeFejl(null); setAendret(null);
    try {
      let status: 'uaendret' | 'aendret';
      try {
        status = await p.tjek(maal);
      } catch (e) {
        setFejl(`Det kunne ikke kontrolleres, om oplysningen er ændret imens, så intet er sendt. ${oversaetFejl(String((e as Error)?.message ?? e))}`);
        return;
      }
      if (!monteret.current) return; // forladt imens: så skal intet gemmes
      if (status === 'aendret') { setAendret({ foer: samlet }); p.genhent(); return; }
      const virkning = laeserne && udsat === svar ? laeserne : svarTekst(svar.ny, svar.grundlag, udgaveNavn);
      const gemt = await kontrakt.gem(svar.change, p.titel, { onKonflikt: () => { if (!monteret.current) return false; setAendret({ foer: samlet }); return true; } });
      if (!gemt || gemt.dryRun) return; // fejlen er vist af arbejdsbordet; i øvetilstand er intet gemt
      gemt.suppler(virkning.tekst);
      if (virkning.kanSes) p.maalLeveaar(gemt.suppler);
      // Svarede gemmet et ventende spørgsmål, er redaktøren på vej et andet sted hen, og intet skal lukkes.
      if (monteret.current && !meldGemt(ugemt.noegle)) await p.onGemt();
    } catch (e) {
      const besked = String((e as Error)?.message ?? e);
      const vedKilden = kildeFejlTekst(besked);
      if (vedKilden) setKildeFejl(vedKilden); else setFejl(oversaetFejl(besked));
    } finally {
      gemmerRef.current = false; setGemmer(false);
    }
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
      {aendret && <p role="alert" style={{ margin: '10px 0 0', color: T.bordeaux }}>{aendretImens(p.genhentFejl, aendret.foer === samlet)}</p>}
      {!aktuel && kladde && erAendret(kladde) && <p style={{ margin: '8px 0 0', userSelect: 'text' }}>Det, du skrev: {skrevetTekst}</p>}
      {aktuel && maal && (
        <>
          <fieldset disabled={gemmer} style={{ border: 0, margin: 0, padding: 0, minWidth: 0 }}>
            {felt('Oplysning', vaerdi, (v) => saet({ vaerdi: v }), kunDato ? 'Dato, som kilden skriver den (fx 1801 (3. maj))' : undefined)}
            {egetDatofelt && felt('Dato', dato, (v) => saet({ dato: v }), DATE_FELT.has(maal.felt) ? 'Dato, som kilden skriver den' : 'Dato, som kilden skriver den — valgfri')}
            <DatoHint felt={maal.felt} vaerdi={vaerdi} dato={dato} skilt={skilt}
              gammel={maal.gammel ? { dateRaw: maal.gammel.date_raw, min: maal.gammel.date_min, max: maal.gammel.date_max } : undefined} />
            <KildeFelt sources={kontrakt.sources} kildelisteFejl={kontrakt.kildelisteFejl} vaerdi={kilde} fejl={kildeFejl} dryRun={kontrakt.dryRun}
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
