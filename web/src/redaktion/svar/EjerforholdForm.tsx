// Ret et ejerforhold (#552): rolle og periode, når bogen er læst forkert; kilden følger med. Databasen kontrollerer ikke, om
// forholdet er ændret imens, så formularen læser det igen lige før »Gem«. EjerforholdForm er selve formularen; personsiden
// (RetEjerforhold) og godsets side giver den læsningen og skrivningen.
import { useEffect, useState, type ReactNode } from 'react';
import { EJERFORHOLD_ROLLER, periodeTekst } from '@daa/core';
import { Link } from '../../Link';
import { redaktionPersonPath } from '../../data/nav';
import type { PersonRelation } from '../../data/redaktionRead';
import { oversaetFejl } from '../../data/redaktionWrite';
import { useUgemt } from '../../data/ugemt';
import { T } from '../../theme';
import type { SideProps } from '../HvadErGalt';
import { ejerforholdTekst } from '../laeserneSer';
import { Panel } from '../Panel';
import { ejerforholdAftryk, gentjekEjerforhold } from '../samletData';
import { LINK, NOTE } from '../udseende';
import { aendretImens } from './beskeder';
import { ETIKET, FELTER, INDTAST, Knapper, LaeserneSer } from './EmbedeForm';
import { useGem } from './useGem';

export type Forhold = { rolle: string; periode: string };
const ens = (a: Forhold, b: Forhold) => a.rolle === b.rolle && a.periode.trim() === b.periode.trim();
const afRaekke = (r: PersonRelation): Forhold => ({ rolle: r.rolleRaa ?? '', periode: r.periodeRaa ?? '' });
const forholdNavn = (f: Forhold) => [f.rolle, periodeTekst(f.periode)].filter(Boolean).join(', ');
const besked = (e: unknown) => String((e as Error)?.message ?? e);

/** Grunden, når ejerforholdet ikke kan rettes; ellers null. */
export function ejerforholdLukket(r: PersonRelation): string | null {
  if (r.ikkeGods) return 'Det er ikke et gods, så ejerforholdet kan ikke rettes.';
  if (r.oprindelse === 'ingen') return 'Ejerforholdet har ingen kilde og kan ikke rettes her.';
  return EJERFORHOLD_ROLLER.some((x) => x.kode === r.rolleRaa) ? null : 'Rollen kan ikke rettes her.';
}

type Kladde = Forhold & { relationId: number; aftryk: string; start: Forhold };
/** Forholdet, der kan rettes, som det står nu; `aftryk` skifter, når noget ved det gør. */
export type EjerforholdMaal = Forhold & { relationId: number; aftryk: string };
const kladdeFor = ({ relationId, aftryk, rolle, periode }: EjerforholdMaal): Kladde =>
  ({ rolle, periode, start: { rolle, periode }, relationId, aftryk });

export function EjerforholdForm({ noegle, navn, maal, nuStaar, vist, genlaes, genhent, genhentFejl = false, henter = false, gem, virkning, over, onGemt, onAnnuller }: {
  noegle: string; // i registret over ugemt tekst
  navn: string; // formularens navn i samme register
  maal: EjerforholdMaal | null; // null: intet valgt, eller forholdet kan ikke (længere) rettes
  nuStaar: Forhold | null; // det, der står nu; vises efter »ændret imens«
  vist: unknown; // det, skærmen viser; skifter det efter »ændret imens«, er der hentet igen
  genlaes: () => Promise<'uaendret' | 'aendret'>; // frisk læsning, før noget sendes
  genhent: () => void; // forholdet er ændret imens
  genhentFejl?: boolean;
  henter?: boolean; // kalderen henter lige nu, og `vist` rummer imens hverken det gamle eller det nye
  gem: (f: Forhold, onKonflikt: () => boolean) => Promise<boolean>; // sand: gemt (ikke øvetilstand eller fejl)
  virkning?: (f: Forhold) => string; // hvad læserne kommer til at se
  over?: (laast: boolean, nulstil: () => void) => ReactNode; // det, kalderen viser over felterne
  onGemt: () => Promise<void> | void; onAnnuller: () => void;
}) {
  const [kladde, setKladde] = useState<Kladde | null>(() => (maal ? kladdeFor(maal) : null));
  const g = useGem(vist);
  const venter = g.venter || (g.aendret && henter);
  const id = maal?.relationId ?? null;
  const nu = maal?.aftryk ?? null;
  useEffect(() => {
    if (!maal || (kladde?.relationId === maal.relationId && kladde.aftryk === maal.aftryk)) return;
    const ny = kladdeFor(maal);
    if (kladde?.relationId !== maal.relationId) { setKladde(ny); return; }
    // Hentet igen med noget andet: det skrevne bliver stående, et urørt felt følger med.
    setKladde({ ...ny, rolle: kladde.rolle === kladde.start.rolle ? ny.rolle : kladde.rolle, periode: kladde.periode === kladde.start.periode ? ny.periode : kladde.periode });
    g.genhentetMedAndet();
    // eslint-disable-next-line react-hooks/exhaustive-deps -- målet er et nyt objekt ved hver tegning; aftrykket bærer det
  }, [id, nu, kladde]);
  const aktuel = maal && kladde?.relationId === maal.relationId && kladde.aftryk === maal.aftryk ? kladde : null;

  const aendret = kladde !== null && !ens(kladde, kladde.start);
  const skrevet = kladde ? forholdNavn(kladde) : '';
  useUgemt({ noegle, navn, tekst: skrevet, aendret, nulstil: () => setKladde((k) => k && { ...k, ...k.start }) });
  const klar = aktuel !== null && aendret;
  const laeserne = aktuel && virkning ? virkning(aktuel) : null;

  async function send() {
    if (!klar) return;
    await g.koer(async () => {
      let status: 'uaendret' | 'aendret';
      try {
        status = await genlaes();
      } catch (e) {
        g.setFejl(`Det kunne ikke kontrolleres, om ejerforholdet er ændret imens, så intet er sendt. ${oversaetFejl(besked(e))}`);
        return;
      }
      if (!g.monteret.current) return; // forladt imens: så skal intet gemmes
      if (status === 'aendret') { g.erAendret(); genhent(); return; }
      if (!(await gem({ rolle: aktuel.rolle, periode: aktuel.periode }, g.onKonflikt))) return; // fejlen er vist af arbejdsbordet; i øvetilstand er intet gemt
      await g.luk(noegle, onGemt);
    }, (e) => g.setFejl(oversaetFejl(besked(e))));
  }
  const saet = (del: Partial<Forhold>) => setKladde((k) => k && { ...k, ...del });
  return (
    <>
      {over?.(g.gemmer, () => { setKladde(null); g.nulstil(); })}
      {g.aendret && <div role="alert" style={{ margin: '10px 0 0', color: T.bordeaux }}>{aendretImens(genhentFejl, venter, 'Ejerforholdet')}</div>}
      {g.aendret && !venter && nuStaar && <p style={{ margin: '4px 0 0' }}>Nu står der: {forholdNavn(nuStaar)}</p>}
      {!aktuel && aendret && <p style={{ margin: '8px 0 0', userSelect: 'text' }}>Det, du skrev: {skrevet}</p>}
      {aktuel && (
        <>
          <p style={{ ...NOTE, margin: '10px 0 0' }}>Retter vores afskrift, så den svarer til den trykte bog. Kilden er den samme.</p>
          <fieldset disabled={g.gemmer} style={FELTER}>
            <label style={ETIKET}>Rolle
              <select value={aktuel.rolle} onChange={(e) => saet({ rolle: e.target.value })} style={INDTAST}>
                {EJERFORHOLD_ROLLER.map((x) => <option key={x.kode} value={x.kode}>{x.label}</option>)}
              </select>
            </label>
            <label style={ETIKET}>Periode, som bogen skriver den (valgfri)<input value={aktuel.periode} placeholder="fx 1730–47" onChange={(e) => saet({ periode: e.target.value })} style={INDTAST} /></label>
          </fieldset>
          {laeserne && <LaeserneSer tekst={laeserne} />}
        </>
      )}
      {g.fejl && <p role="alert" style={{ margin: '8px 0 0', color: T.danger }}>{g.fejl}</p>}
      <Knapper klar={klar} gemmer={g.gemmer} onGem={() => { void send(); }} onAnnuller={onAnnuller} />
    </>
  );
}

export function RetEjerforhold({ raekker, navn, synlige, samlet, kontrakt, grundlag, udgaveNavn, genhentFejl, genhent, onGemt, onLuk, onGammel }: SideProps & {
  raekker: PersonRelation[]; // personens forhold til godset, som siden viser dem nu
  navn: string; synlige: string[]; // de af personens rækker, gæster kan se
}) {
  const [flere] = useState(raekker.length > 1);
  const [valgtId, setValgtId] = useState<number | null>(flere ? null : raekker[0].relationId);
  const r = raekker.find((x) => x.relationId === valgtId) ?? null;
  const lukket = r && ejerforholdLukket(r);
  const [noegle] = useState(`samlet:ejerforhold:${raekker[0].relationId}`);
  const virkning = (f: Forhold) => ejerforholdTekst(r!, f, navn, samlet.relationer, synlige, grundlag, udgaveNavn);
  const etiket = (x: PersonRelation) => `${forholdNavn(afRaekke(x)) || 'rolle ikke angivet'}${udgaveNavn(x.personId) ? ` (${udgaveNavn(x.personId)})` : ''}`;
  const valgNavn = (x: PersonRelation) => {
    const samme = raekker.filter((y) => etiket(y) === etiket(x));
    return samme.length > 1 ? `${etiket(x)}, nr. ${samme.indexOf(x) + 1}` : etiket(x);
  };
  const gammelId = r?.personId ?? raekker[0].personId;
  return (
    <Panel titel={`Ret: ${navn}`} onLuk={() => kontrakt.forladSikkert(onLuk)}>
      <EjerforholdForm noegle={noegle} navn={`Ejerforholdet til ${navn}`} vist={samlet}
        maal={r && !lukket ? { relationId: r.relationId, ...afRaekke(r), aftryk: ejerforholdAftryk(r) } : null}
        nuStaar={r ? afRaekke(r) : null} genhent={genhent} genhentFejl={genhentFejl} virkning={virkning}
        genlaes={() => gentjekEjerforhold(r!)}
        gem={async (f, onKonflikt) => {
          const tekst = virkning(f);
          const gemt = await kontrakt.gem({ art: 'retEjerforhold', subjektType: 'person', subjektId: r!.personId, relationId: String(r!.relationId),
            payload: { rolle: f.rolle, periodeRaw: f.periode } }, 'Ret ejerforhold', { onKonflikt });
          if (!gemt || gemt.dryRun) return false;
          gemt.suppler(tekst);
          return true;
        }}
        onGemt={onGemt} onAnnuller={() => kontrakt.forladSikkert(onLuk)}
        over={(laast, nulstil) => (
          <>
            {flere && (
              <fieldset disabled={laast} style={{ ...FELTER, marginTop: 10 }}>
                <legend style={{ padding: 0, fontWeight: 600 }}>Hvilket ejerforhold?</legend>
                {raekker.map((x) => {
                  const grund = ejerforholdLukket(x);
                  return (
                    <div key={x.relationId} style={{ marginTop: 6 }}>
                      <label style={{ display: 'flex', gap: 8, color: grund ? T.inkMuted : T.ink }}>
                        <input type="radio" name="ejerforhold" checked={x.relationId === valgtId} disabled={grund !== null}
                          onChange={() => kontrakt.forladSikkert(() => { nulstil(); setValgtId(x.relationId); })} />
                        {valgNavn(x)}
                      </label>
                      {grund && <div style={{ ...NOTE, marginLeft: 24 }}>{grund}</div>}
                    </div>
                  );
                })}
              </fieldset>
            )}
            <fieldset style={{ ...FELTER, marginTop: 10 }}>
              <legend style={{ padding: 0, fontWeight: 600 }}>Hvad er galt?</legend>
              <label style={{ display: 'flex', gap: 8, marginTop: 7 }}><input type="radio" name="hvad-er-galt" checked readOnly />Vi har læst bogen forkert</label>
            </fieldset>
            {flere && valgtId !== null && !r && <p role="alert" style={{ ...NOTE, color: T.danger }}>Det valgte ejerforhold står her ikke længere.</p>}
            {lukket && !flere && <p role="alert" style={{ ...NOTE, color: T.danger }}>{lukket}</p>}
          </>
        )} />
      <div style={{ marginTop: 14, paddingTop: 10, borderTop: `1px solid ${T.line}` }}>
        <Link href={redaktionPersonPath(gammelId)} onNavigate={() => onGammel(gammelId)} style={LINK}>Se ejerforholdet i den gamle visning</Link>
      </div>
    </Panel>
  );
}
