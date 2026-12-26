// #556: familiearket — familien som egen indgang i redaktionen. Viser begge parter, vielse og skilsmisse med alle
// påstande (den valgte markeret), sted og kilde, børnene i rækkefølge og tvillingerne (samme par i en anden udgave).
// Børnene kan ordnes, have tillid sat og fjernes, og der kan tilføjes et barn — med de samme skrivekald som
// person-editoren. Vielse og skilsmisse kan rettes, have en påstand tilføjet, få valgt konklusion og oprettes, med
// kildevælger og datogrænser som personens fakta (#564). Redaktørens egne påstande kan slettes; importerede kan ikke,
// og heller ikke en begivenheds eneste påstand: red_slet_oplysning lader faktummet stå, og læseren regner en familie
// med et skilsmisse-faktum som skilt, også uden påstand (fail-closed i @daa/core skilsmisse.ts).
// Et sted, der allerede er der, kan skiftes (»Skift sted«, dialogen ejes af arbejdsbordet). Et manglende sted kan ikke
// tilføjes endnu.
// Komponenten skriver aldrig selv; alle kald går gennem `run` (dry-run/LIVE, skrivedialog).
import { useEffect, useRef, useState, type MutableRefObject, type ReactNode } from 'react';
import { kanFortrydesTekst } from '@daa/core';
import { T } from '../theme';
import { datoGraenserFor, type Change } from '../data/redaktionWrite';
import { nudgeOrdinal, type SourceRow } from '../data/redaktionRead';
import type { FamilieArk, FamilieBegivenhed, FamiliePaastand } from '../data/familieArk';
import { forladSikkert, ugemteLinjer, useMeldGemt, useUgemt } from '../data/ugemt';
import { bekraeftLinje, bekraeftUgemt, type BekraeftValg } from './BekraeftDialog';
import { KildeFelt, TOM_KILDE, datoForstaaet, kildeFejlTekst, kildeTilAendring, kildeValgKlar, sammeKilde, type KildeValg } from './KildeFelt';

type Run = (c: Change, titel: string, options?: { kastKildeFejl?: boolean }) => Promise<{ dryRun: boolean } | undefined>;
type Begivenhed = 'vielse' | 'skilsmisse';
const BEGIVENHED_TEKST: Record<Begivenhed, string> = { vielse: 'Vielse', skilsmisse: 'Skilsmisse' };
// Den åbne formular: ret en påstand, tilføj en påstand til en begivenhed, eller opret en ny begivenhed.
type Formular = { art: 'ret'; paastand: FamiliePaastand; felt: Begivenhed }
  | { art: 'tilfoej'; factId: string; felt: Begivenhed }
  | { art: 'opret'; felt: Begivenhed };
const formularNoegle = (f: Formular) => (f.art === 'ret' ? `ret:${f.paastand.assertionId}` : f.art === 'tilfoej' ? `tilfoej:${f.factId}` : `opret:${f.felt}`);
// Har formularen stadig en plads på arket? Påstanden kan være slettet, og begivenheden oprettet, siden den blev åbnet.
const harPlads = (f: Formular, ark: FamilieArk) => (f.art === 'ret' ? ark.begivenheder.some((b) => b.paastande.some((p) => p.assertionId === f.paastand.assertionId))
  : f.art === 'tilfoej' ? ark.begivenheder.some((b) => b.factId === f.factId) : !ark.begivenheder.some((b) => b.faktatype === f.felt));

const KONFIDENSER = ['sikker', 'sandsynlig', 'formodet', 'omstridt'] as const;
const ROLLE_TEKST: Record<string, string> = { barn: 'barn', adopteret_barn: 'adopteret', plejebarn: 'plejebarn', stedbarn: 'stedbarn' };

export function familieTitel(ark: FamilieArk, navn: (id: string) => string): string {
  if (ark.partnere.length === 0) return `Familie #${ark.familyId}`;
  if (ark.partnere.length === 1) return `${navn(ark.partnere[0].personId)} ⚭ (ukendt)`;
  return ark.partnere.map((p) => navn(p.personId)).join(ark.type === 'ugift union' ? ' og ' : ' ⚭ ');
}

export function FamilieArkVisning({ ark, tvillinger, personInfo, kildeNavn, link, kanRedigere, run, spoerg, onTilfoejBarn, onAendret,
  sources = [], kildelisteFejl = false, dryRun = false, hentning = 'ok', onTabt = () => {}, onSkiftSted, historik }: {
  ark: FamilieArk;
  tvillinger: FamilieArk[];
  personInfo: (id: string) => { navn: string; aar: string };
  kildeNavn: (sourceId: number) => string;
  link: (entity: 'person' | 'family', id: string, tekst: string) => ReactNode;
  kanRedigere: boolean;
  run: Run;
  // Sletning af en påstand og fjernelse af et barn spørger først (#552). Ejeren (Arbejdsbord) viser dialogen.
  spoerg: (valg: BekraeftValg) => void;
  onTilfoejBarn: (familyId: string) => void;
  onAendret: () => void;
  sources?: SourceRow[]; kildelisteFejl?: boolean; dryRun?: boolean;
  // Efter en ændring hentes arket igen. Indtil det er sket, kan vielse og skilsmisse ikke åbnes med de gamle værdier.
  hentning?: 'henter' | 'ok' | 'fejl';
  // En ændret formular er lukket, fordi dens plads på arket er væk: linjerne er det, der ikke blev gemt.
  onTabt?: (linjer: string[]) => void;
  // Skift stedet for en begivenhed, der har et. Ejeren viser dialogen og genhenter arket.
  onSkiftSted?: (begivenhed: FamilieBegivenhed & { stedId: number }) => void;
  // Familiens ændringshistorik (#552); ejeren giver den kun til redaktionen.
  historik?: ReactNode;
}) {
  const navn = (id: string) => personInfo(id).navn;
  const skriv = async (c: Change, titel: string) => { const r = await run(c, titel); if (r && !r.dryRun) { onAendret(); return true; } return false; };
  const praefiks = `familie:${ark.familyId}`;
  const [formular, setFormular] = useState<Formular | null>(null);
  const [gemmer, setGemmer] = useState<Formular | null>(null); // den formular, der er ved at blive gemt
  const formularRef = useRef(formular);
  formularRef.current = formular;
  const meldGemt = useMeldGemt();
  const spaerret = hentning !== 'ok';
  const aaben = (f: Formular) => formular != null && formularNoegle(formular) === formularNoegle(f);
  const aabn = (f: Formular) => { if (!spaerret) forladSikkert(() => setFormular(f), praefiks); };
  // Kun den formular, der blev åbnet dengang: et sent svar lukker ikke en, der er åbnet siden.
  const luk = (f: Formular | null) => setFormular((nu) => (nu === f ? null : nu));
  const udkastRef = useRef<string | null>(null); // den åbne formulars ugemte linje; overlever, at dens plads forsvinder
  useEffect(() => {
    if (!formular || gemmer || harPlads(formular, ark)) return;
    if (udkastRef.current !== null) onTabt([udkastRef.current]);
    setFormular(null);
    // Kun nye data (eller et afsluttet gem) udløser kontrollen.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [ark, gemmer]);
  const datoForm = (f: Formular) => {
    const min = formular;
    const noegle = `${praefiks}:${formularNoegle(f)}`;
    return (
      <DatoForm key={formularNoegle(f)} formular={f} noegle={noegle} udkastRef={udkastRef} familyId={ark.familyId} run={run} sources={sources}
        kildelisteFejl={kildelisteFejl} dryRun={dryRun} gemmer={gemmer !== null && gemmer === min} onGemmer={(i) => setGemmer((nu) => (i ? min : nu === min ? null : nu))}
        onAnnuller={() => luk(min)}
        onGemt={() => { const aabenEndnu = formularRef.current === min; luk(min); onAendret(); if (aabenEndnu) meldGemt(noegle); }} />
    );
  };
  // Samme ordlyd som personens side (sletOplysning og sletFamilieLink). Værdierne er dem, der står på skærmen nu; udfoer rammer
  // præcis denne påstand og dette barn i denne familie.
  const spoergSletPaastand = (b: FamilieArk['begivenheder'][number], p: FamiliePaastand) => {
    const assertionId = p.assertionId;
    const familyId = ark.familyId;
    const egen = formular?.art === 'ret' && formular.paastand.assertionId === assertionId ? formular : null; // forsvinder med påstanden
    spoerg({
      titel: 'Slet oplysningen?',
      tekst: <>{bekraeftLinje('Felt', BEGIVENHED_TEKST[b.faktatype])}{bekraeftLinje('Værdi', p.dateRaw || 'uden dato')}
        {bekraeftLinje('Kilde', p.sourceIds.length ? p.sourceIds.map(kildeNavn).join(' · ') : 'Kilde ikke registreret')}
        {egen && bekraeftUgemt(ugemteLinjer(`${praefiks}:${formularNoegle(egen)}`))}</>,
      knap: 'Slet oplysning', fortrydelse: kanFortrydesTekst('red_slet_oplysning'), farlig: true,
      udfoer: async () => {
        const slettet = await skriv({ art: 'sletOplysning', subjektType: 'family', subjektId: familyId, assertionId }, 'Slet påstand');
        if (slettet && egen) luk(egen); // teksten er nævnt ovenfor
      },
    });
  };
  const spoergFjernBarn = (b: FamilieArk['boern'][number]) => {
    const change: Change = { art: 'sletFamilieLink', subjektType: 'person', subjektId: b.personId, familyId: ark.familyId, personId: b.personId, rolle: b.rolle };
    spoerg({
      titel: 'Fjern barnet fra familien?',
      tekst: <>{bekraeftLinje('Barn', navn(b.personId))}
        {bekraeftLinje('Forældre', ark.partnere.map((x) => navn(x.personId)).join(' og ') || '(ukendte forældre)')}
        <div style={{ marginTop: 6 }}>Personen slettes ikke. Kun tilknytningen til familien fjernes.</div></>,
      knap: 'Fjern barnet', fortrydelse: 'Kan fortrydes i historikken på barnets side.', farlig: true,
      udfoer: () => skriv(change, 'Fjern barn'),
    });
  };
  const sektion = (titel: string, mt = 24) => (
    <div style={{ marginTop: mt, fontFamily: T.mono, fontSize: 10, letterSpacing: '.14em', textTransform: 'uppercase', color: T.goldInk, marginBottom: 10 }}>{titel}</div>
  );
  const boks: React.CSSProperties = { background: T.surfaceGround, border: `1px solid ${T.line}`, borderRadius: 12, padding: '10px 15px' };
  const raekke: React.CSSProperties = { display: 'flex', alignItems: 'baseline', gap: 10, padding: '7px 0', borderTop: `1px solid ${T.line}` };
  const lilleKnap = (aktiv = true): React.CSSProperties => ({ border: 0, background: 'transparent', padding: '0 3px', fontSize: 13, color: aktiv ? T.bordeaux : T.inkMuted, cursor: aktiv ? 'pointer' : 'default' });
  const udgaver = ark.sourceIds.map(kildeNavn);

  return (
    <div style={{ padding: '24px 30px 60px', maxWidth: 760 }}>
      <div style={{ fontFamily: T.mono, fontSize: 10, letterSpacing: '.12em', textTransform: 'uppercase', color: T.inkMuted }}>Familie #{ark.familyId}{ark.type ? ` · ${ark.type}` : ''}</div>
      <h1 style={{ margin: '2px 0 0', fontFamily: T.serif, fontSize: 28, fontWeight: 600, lineHeight: 1.1 }}>{familieTitel(ark, navn)}</h1>
      {udgaver.length > 0 && <div style={{ fontSize: 13, color: T.inkMuted, marginTop: 4 }}>Fra {udgaver.join(' · ')}</div>}

      {sektion('Parter')}
      <div style={boks}>
        {ark.partnere.length === 0 && <div style={{ fontSize: 13.5, color: T.inkMuted }}>Ingen parter registreret.</div>}
        {ark.partnere.map((p) => (
          <div key={p.personId} style={raekke}>
            <span style={{ flex: 1, fontSize: 14.5, fontWeight: 600 }}>{link('person', p.personId, navn(p.personId))}</span>
            <span style={{ fontSize: 12.5, color: T.inkMuted }}>{[personInfo(p.personId).aar, p.ordinal ? `${p.ordinal}. ægteskab` : null, p.konfidens].filter(Boolean).join(' · ')}</span>
          </div>
        ))}
        {ark.partnere.length === 1 && <div style={{ fontSize: 12.5, color: T.inkMuted, paddingTop: 6 }}>Den anden part tilføjes på personens side under Familie.</div>}
      </div>

      {sektion('Vielse og skilsmisse')}
      <div style={boks}>
        {ark.begivenheder.length === 0 && <div style={{ fontSize: 13.5, color: T.inkMuted }}>Ingen vielse eller skilsmisse registreret.</div>}
        {ark.begivenheder.map((b) => (
          <div key={b.factId} style={{ padding: '6px 0', borderTop: `1px solid ${T.line}` }}>
            <div style={{ fontSize: 13, fontWeight: 600, color: T.inkSecondary }}>{BEGIVENHED_TEKST[b.faktatype]}{b.sted ? ` · ${b.sted}` : ''}
              {b.tilbagetrukket && <span style={{ fontFamily: T.mono, fontSize: 10, color: T.danger, marginLeft: 8 }}>TRUKKET TILBAGE</span>}
              {kanRedigere && !b.tilbagetrukket && b.stedId != null && onSkiftSted && (
                <button type="button" aria-label={`Skift sted for ${b.faktatype}`} disabled={spaerret} style={{ ...lilleKnap(!spaerret), fontSize: 12.5, marginLeft: 8 }}
                  onClick={() => onSkiftSted({ ...b, stedId: b.stedId! })}>Skift sted</button>
              )}</div>
            {kanRedigere && !b.tilbagetrukket && b.stedId == null && <div style={{ fontSize: 12, color: T.inkMuted, padding: '2px 0 0 10px' }}>
              Stedet mangler. Det kan ikke tilføjes endnu.</div>}
            {b.tilbagetrukket && <div style={{ fontSize: 12, color: T.inkMuted, padding: '2px 0 0 10px' }}>
              Læserne ser den ikke.{kanRedigere ? ' Vælg en påstand for at gøre den gældende igen.' : ''}</div>}
            {b.paastande.map((p) => {
              const ret: Formular = { art: 'ret', paastand: p, felt: b.faktatype };
              return (
                <div key={p.assertionId}>
                  <div style={{ display: 'flex', alignItems: 'baseline', gap: 10, fontSize: 13.5, padding: '3px 0 0 10px', color: p.valgt ? T.ink : T.inkMuted }}>
                    <span style={{ minWidth: 110, fontFamily: T.mono, fontSize: 12.5 }}>{p.dateRaw || 'uden dato'}</span>
                    <span style={{ flex: 1 }}>{p.sourceIds.length ? p.sourceIds.map(kildeNavn).join(' · ') : 'Kilde ikke registreret'}</span>
                    {p.valgt && <span style={{ fontFamily: T.mono, fontSize: 10, color: T.bordeaux }}>VALGT</span>}
                    {kanRedigere && !p.valgt && (
                      <button type="button" aria-label={`Vælg ${p.dateRaw || 'påstanden'} som ${b.faktatype}`} style={lilleKnap(!spaerret)} disabled={spaerret}
                        onClick={() => void skriv({ art: 'setKonklusion', subjektType: 'family', subjektId: ark.familyId, assertionId: p.assertionId }, 'Vælg konklusion')}>Vælg</button>
                    )}
                    {kanRedigere && !aaben(ret) && (
                      <button type="button" aria-label={`Ret ${b.faktatype} ${p.dateRaw ?? ''}`.trim()} style={lilleKnap(!spaerret)} disabled={spaerret}
                        onClick={() => aabn(ret)}>Ret</button>
                    )}
                    {kanRedigere && !p.uforanderlig && b.paastande.length > 1 && (
                      <button type="button" aria-label={`Slet ${b.faktatype} ${p.dateRaw ?? ''}`.trim()} title="Slet din egen påstand"
                        style={{ ...lilleKnap(!spaerret), color: spaerret ? T.inkMuted : T.danger }} disabled={spaerret || (gemmer !== null && aaben(ret))}
                        onClick={() => spoergSletPaastand(b, p)}>Slet</button>
                    )}
                  </div>
                  {aaben(ret) && datoForm(ret)}
                </div>
              );
            })}
            {b.paastande.length > 1 && !b.tilbagetrukket && <div style={{ fontSize: 12, color: T.inkMuted, padding: '4px 0 0 10px' }}>Udgaverne angiver forskellige datoer; den valgte vises for læseren.</div>}
            {kanRedigere && (aaben({ art: 'tilfoej', factId: b.factId, felt: b.faktatype })
              ? datoForm({ art: 'tilfoej', factId: b.factId, felt: b.faktatype })
              : <button type="button" disabled={spaerret} style={{ ...lilleKnap(!spaerret), fontSize: 12.5, fontWeight: 600, padding: '4px 0 0 10px' }}
                  onClick={() => aabn({ art: 'tilfoej', factId: b.factId, felt: b.faktatype })}>+ Tilføj påstand</button>)}
          </div>
        ))}
        {kanRedigere && (['vielse', 'skilsmisse'] as const).filter((felt) => !ark.begivenheder.some((b) => b.faktatype === felt)).map((felt) => (
          aaben({ art: 'opret', felt })
            ? <div key={felt} style={{ borderTop: `1px solid ${T.line}`, paddingTop: 6 }}>{datoForm({ art: 'opret', felt })}</div>
            : <button key={felt} type="button" disabled={spaerret} style={{ ...lilleKnap(!spaerret), fontSize: 12.5, fontWeight: 600, padding: '6px 10px 0 0' }}
                onClick={() => aabn({ art: 'opret', felt })}>+ Tilføj {felt}</button>
        ))}
      </div>

      <div style={{ display: 'flex', alignItems: 'baseline' }}>
        {sektion(`Børn (${ark.boern.length})`)}
        <span style={{ flex: 1 }} />
        {kanRedigere && <button type="button" onClick={() => onTilfoejBarn(ark.familyId)} style={{ ...lilleKnap(), fontWeight: 600, fontSize: 12.5 }}>+ Tilføj barn</button>}
      </div>
      <div style={boks}>
        {ark.boern.length === 0 && <div style={{ fontSize: 13.5, color: T.inkMuted }}>Ingen børn registreret.</div>}
        {ark.boern.map((b, i) => {
          const op = nudgeOrdinal(ark.boern, i, 'op');
          const ned = nudgeOrdinal(ark.boern, i, 'ned');
          const base = { subjektType: 'person', subjektId: b.personId, familyId: ark.familyId, personId: b.personId, rolle: b.rolle } as const;
          return (
            <div key={`${b.personId}:${b.rolle}`} style={{ ...raekke, flexWrap: 'wrap' }}>
              <span style={{ fontFamily: T.mono, fontSize: 11, color: T.inkMuted, minWidth: 18 }}>{i + 1}.</span>
              <span style={{ flex: 1, minWidth: 180, fontSize: 14.5, fontWeight: 600 }}>{link('person', b.personId, navn(b.personId))}</span>
              <span style={{ fontSize: 12.5, color: T.inkMuted }}>{[ROLLE_TEKST[b.rolle] ?? b.rolle, personInfo(b.personId).aar].filter(Boolean).join(' · ')}</span>
              {kanRedigere ? (
                <span style={{ display: 'flex', alignItems: 'center', gap: 4 }}>
                  <button type="button" aria-label={`Flyt ${navn(b.personId)} op`} disabled={op == null} style={lilleKnap(op != null)}
                    onClick={() => op != null && void skriv({ art: 'setFamilieOrdinal', ...base, ordinal: op }, 'Flyt op')}>↑</button>
                  <button type="button" aria-label={`Flyt ${navn(b.personId)} ned`} disabled={ned == null} style={lilleKnap(ned != null)}
                    onClick={() => ned != null && void skriv({ art: 'setFamilieOrdinal', ...base, ordinal: ned }, 'Flyt ned')}>↓</button>
                  <select aria-label={`Tillid til ${navn(b.personId)} som barn`} value={b.konfidens ?? ''}
                    onChange={(e) => void skriv({ art: 'setFamilieKonfidens', ...base, konfidens: e.target.value || null } as Change, 'Tillid')}
                    style={{ fontSize: 12, border: `1px solid ${T.lineStrong}`, borderRadius: 6, padding: '2px 4px', background: '#fff' }}>
                    <option value="">tillid ikke angivet</option>
                    {KONFIDENSER.map((k) => <option key={k} value={k}>{k}</option>)}
                  </select>
                  <button type="button" aria-label={`Fjern ${navn(b.personId)} fra familien`} style={lilleKnap()}
                    onClick={() => spoergFjernBarn(b)}>✕</button>
                </span>
              ) : (b.konfidens ? <span style={{ fontSize: 12, color: T.inkMuted }}>{b.konfidens}</span> : null)}
            </div>
          );
        })}
        {kanRedigere && ark.boern.length > 0 && (
          <div style={{ fontSize: 12, color: T.inkMuted, paddingTop: 6 }}>
            Et barn kan kun have én fødselsfamilie. Forældre-påstande afgøres og børn flyttes til en anden familie på barnets side.
          </div>
        )}
      </div>

      {tvillinger.length > 0 && (
        <>
          {sektion('Samme par i en anden udgave')}
          <div style={boks}>
            {tvillinger.map((t) => (
              <div key={t.familyId} style={raekke}>
                <span style={{ flex: 1, fontSize: 14 }}>{link('family', t.familyId, `Familie #${t.familyId}`)}</span>
                <span style={{ fontSize: 12.5, color: T.inkMuted }}>{[t.sourceIds.map(kildeNavn).join(' · '), `${t.boern.length} børn`].filter(Boolean).join(' · ')}</span>
              </div>
            ))}
            <div style={{ fontSize: 12, color: T.inkMuted, paddingTop: 6 }}>Hver udgave har sin egen familie-post; de flettes ikke, men parterne er koblet som samme person.</div>
          </div>
        </>
      )}

      <div style={{ fontSize: 12, color: T.inkMuted, marginTop: 18 }}>Ændringer af børnene står i historikken på den person, ændringen gjaldt.</div>

      {historik}
    </div>
  );
}

// Formular til én vielses-/skilsmissedato med kilde (#556). Datoen gemmes som datotekst med grænser (FAMILIE_DATO_FELT i
// redaktionWrite); »Forstået som …« viser de grænser, der gemmes. Ved »Ret« beholder databasen de gamle grænser, når
// teksten er uændret og de findes — så de vises i stedet for læserens bud.
type Udkast = { dato: string; kilde: KildeValg };
// »Ret« forudfylder bogen fra påstandens første kilde (aldrig bogens ord / min vurdering, som ved personens fakta).
const startUdkast = (p: FamiliePaastand | null): Udkast => ({ dato: p?.dateRaw ?? '',
  kilde: { ...TOM_KILDE, sourceId: p?.sourceIds[0] ?? null, sideTrykt: p?.sideTrykt ?? '' } });
const sammeUdkast = (a: Udkast, b: Udkast) => a.dato === b.dato && sammeKilde(a.kilde, b.kilde);

function DatoForm({ formular, noegle, udkastRef, familyId, run, sources, kildelisteFejl, dryRun, gemmer, onGemmer, onAnnuller, onGemt }: {
  formular: Formular; noegle: string; udkastRef: MutableRefObject<string | null>; familyId: string; run: Run; sources: SourceRow[]; kildelisteFejl: boolean; dryRun: boolean;
  gemmer: boolean; onGemmer: (igang: boolean) => void; onAnnuller: () => void; onGemt: () => void;
}) {
  const gammel = formular.art === 'ret' ? formular.paastand : null;
  const [start, setStart] = useState(() => startUdkast(gammel));
  const [udkast, setUdkast] = useState(start);
  const aendret = !sammeUdkast(udkast, start);
  // En urørt formular følger de netop hentede værdier; en ændret beholder det skrevne.
  const nyStart = startUdkast(gammel);
  if (!aendret && !gemmer && !sammeUdkast(nyStart, start)) { setStart(nyStart); setUdkast(nyStart); }
  const { dato, kilde } = udkast;
  const setKilde = (k: KildeValg) => setUdkast((u) => ({ ...u, kilde: k }));
  const [fejl, setFejl] = useState('');
  const raw = dato.trim();
  const klar = raw !== '' && kildeValgKlar(kilde, sources) && !gemmer;
  const titel = formular.art === 'ret' ? `Ret ${formular.felt}` : formular.art === 'tilfoej' ? `Ny påstand om ${formular.felt}` : `Ny ${formular.felt}`;
  const tekst = [dato, kilde.sideTrykt, kilde.note].filter((x) => x.trim()).join(' · ');
  useUgemt({ noegle, navn: titel, tekst, aendret, nulstil: () => setUdkast(start) });
  useEffect(() => { udkastRef.current = aendret ? `${titel}: ${tekst}` : null; });
  const stil = { fontSize: 12.5, color: T.inkMuted, marginTop: 6 } as const;
  let hint: ReactNode = null;
  if (raw && gammel && raw === gammel.dateRaw && (gammel.dateMin || gammel.dateMax)) {
    hint = <div style={stil}>Forstået som {datoForstaaet(gammel.dateMin, gammel.dateMax)} (uændret)</div>;
  } else if (raw) {
    const g = datoGraenserFor(raw, formular.felt);
    hint = g ? <div style={stil}>Forstået som {datoForstaaet(g.min, g.max)}</div>
      : <div style={{ ...stil, color: T.danger }}>Kan ikke læses som dato. Den gemmes uden datogrænser og tæller derfor ikke med i fx »på denne dag«.</div>;
  }
  const gem = async () => {
    if (!klar) return;
    onGemmer(true); setFejl('');
    const faelles = { subjektType: 'family', subjektId: familyId, felt: formular.felt, vaerdi: raw, ...kildeTilAendring(kilde) } as const;
    const c: Change = formular.art === 'ret' ? { art: 'redigerOplysning', ...faelles, assertionId: formular.paastand.assertionId }
      : formular.art === 'tilfoej' ? { art: 'tilfoejOplysning', ...faelles, factId: formular.factId }
      : { art: 'opretFakta', ...faelles };
    try {
      const r = await run(c, titel, { kastKildeFejl: true });
      // En fejlet skrivning (undefined) og øvetilstand lukker ikke formularen: det, redaktøren har skrevet, bevares.
      if (r !== undefined && !r.dryRun) onGemt();
    } catch (e) {
      setFejl(kildeFejlTekst(String((e as Error)?.message ?? e)) ?? '');
    } finally {
      onGemmer(false);
    }
  };
  return (
    <div role="group" aria-label={titel} style={{ background: T.surfaceRaised, border: '1px solid rgba(34,31,26,.16)', borderRadius: 10, padding: 12, margin: '6px 0 4px 10px' }}>
      <div style={{ fontFamily: T.mono, fontSize: 10, letterSpacing: '.1em', textTransform: 'uppercase', color: T.bordeaux, marginBottom: 8 }}>{titel}</div>
      <fieldset disabled={gemmer} style={{ border: 0, padding: 0, margin: 0, minWidth: 0 }}>
      <input value={dato} onChange={(e) => setUdkast((u) => ({ ...u, dato: e.target.value }))} aria-label="Dato" placeholder="Dato, som kilden skriver den (fx 1801 (3. maj))"
        style={{ width: '100%', fontSize: 14, color: T.ink, background: '#fff', border: `1px solid ${T.lineStrong}`, borderRadius: 7, padding: '8px 10px', outline: 'none' }} />
      {hint}
      <KildeFelt sources={sources} kildelisteFejl={kildelisteFejl} vaerdi={kilde} onChange={setKilde} fejl={fejl || null} dryRun={dryRun} />
      <div style={{ display: 'flex', gap: 8, marginTop: 9 }}>
        <button type="button" disabled={!klar} onClick={() => void gem()}
          style={{ border: 0, fontSize: 13, fontWeight: 600, color: T.inkOnInverse, background: T.success, borderRadius: 7, padding: '8px 13px', cursor: klar ? 'pointer' : 'not-allowed', opacity: klar ? 1 : 0.45 }}>
          {formular.art === 'ret' ? 'Gem ændring' : 'Registrér'}
        </button>
        <button type="button" disabled={gemmer} onClick={onAnnuller} style={{ border: 0, background: 'none', fontSize: 13, fontWeight: 600, color: T.inkMuted, padding: '8px 10px', cursor: 'pointer' }}>Annullér</button>
      </div>
      </fieldset>
    </div>
  );
}
