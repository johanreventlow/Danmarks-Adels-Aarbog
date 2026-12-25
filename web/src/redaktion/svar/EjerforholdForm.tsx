// Ret et ejerforhold (#552): rolle og periode, når bogen er læst forkert; kilden følger med. Databasen kontrollerer ikke, om
// forholdet er ændret imens, så formularen læser det igen lige før »Gem«.
import { useEffect, useState } from 'react';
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

type Forhold = { rolle: string; periode: string };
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
const kladdeFor = (r: PersonRelation): Kladde => ({ ...afRaekke(r), start: afRaekke(r), relationId: r.relationId, aftryk: ejerforholdAftryk(r) });

export function RetEjerforhold({ raekker, navn, synlige, samlet, kontrakt, grundlag, udgaveNavn, genhentFejl, genhent, onGemt, onLuk, onGammel }: SideProps & {
  raekker: PersonRelation[]; // personens forhold til godset, som siden viser dem nu
  navn: string; synlige: string[]; // de af personens rækker, gæster kan se
}) {
  const [flere] = useState(raekker.length > 1);
  const [valgtId, setValgtId] = useState<number | null>(flere ? null : raekker[0].relationId);
  const r = raekker.find((x) => x.relationId === valgtId) ?? null;
  const lukket = r && ejerforholdLukket(r);
  const [kladde, setKladde] = useState<Kladde | null>(() => (r && !lukket ? kladdeFor(r) : null));
  const g = useGem(samlet);
  const nu = r && !lukket ? ejerforholdAftryk(r) : null;
  useEffect(() => {
    if (!r || nu === null || (kladde?.relationId === r.relationId && kladde.aftryk === nu)) return;
    const ny = kladdeFor(r);
    if (kladde?.relationId !== r.relationId) { setKladde(ny); return; }
    // Hentet igen med noget andet: det skrevne bliver stående, et urørt felt følger med.
    setKladde({ ...ny, rolle: kladde.rolle === kladde.start.rolle ? ny.rolle : kladde.rolle, periode: kladde.periode === kladde.start.periode ? ny.periode : kladde.periode });
    g.genhentetMedAndet();
    // eslint-disable-next-line react-hooks/exhaustive-deps -- rækken er et nyt objekt ved hver hentning; aftrykket bærer den
  }, [valgtId, nu, kladde]);
  const aktuel = r && nu !== null && kladde?.relationId === r.relationId && kladde.aftryk === nu ? kladde : null;

  const [noegle] = useState(`samlet:ejerforhold:${raekker[0].relationId}`);
  const aendret = kladde !== null && !ens(kladde, kladde.start);
  const skrevet = kladde ? forholdNavn(kladde) : '';
  useUgemt({ noegle, navn: `Ejerforholdet til ${navn}`, tekst: skrevet, aendret, nulstil: () => setKladde((k) => k && { ...k, ...k.start }) });
  const klar = aktuel !== null && aendret;
  const virkning = r && aktuel ? ejerforholdTekst(r, aktuel, navn, samlet.relationer, synlige, grundlag, udgaveNavn) : null;

  async function gem() {
    if (!klar || !r || !virkning) return;
    await g.koer(async () => {
      let status: 'uaendret' | 'aendret';
      try {
        status = await gentjekEjerforhold(r);
      } catch (e) {
        g.setFejl(`Det kunne ikke kontrolleres, om ejerforholdet er ændret imens, så intet er sendt. ${oversaetFejl(besked(e))}`);
        return;
      }
      if (!g.monteret.current) return; // forladt imens: så skal intet gemmes
      if (status === 'aendret') { g.erAendret(); genhent(); return; }
      const gemt = await kontrakt.gem({ art: 'retEjerforhold', subjektType: 'person', subjektId: r.personId, relationId: String(r.relationId),
        payload: { rolle: aktuel.rolle, periodeRaw: aktuel.periode } }, 'Ret ejerforhold', { onKonflikt: g.onKonflikt });
      if (!gemt || gemt.dryRun) return; // fejlen er vist af arbejdsbordet; i øvetilstand er intet gemt
      gemt.suppler(virkning);
      await g.luk(noegle, onGemt);
    }, (e) => g.setFejl(oversaetFejl(besked(e))));
  }
  const vaelg = (id: number) => kontrakt.forladSikkert(() => { setKladde(null); g.nulstil(); setValgtId(id); });
  const etiket = (x: PersonRelation) => `${forholdNavn(afRaekke(x)) || 'rolle ikke angivet'}${udgaveNavn(x.personId) ? ` (${udgaveNavn(x.personId)})` : ''}`;
  const valgNavn = (x: PersonRelation) => {
    const samme = raekker.filter((y) => etiket(y) === etiket(x));
    return samme.length > 1 ? `${etiket(x)}, nr. ${samme.indexOf(x) + 1}` : etiket(x);
  };
  const saet = (del: Partial<Forhold>) => setKladde((k) => k && { ...k, ...del });
  const gammelId = r?.personId ?? raekker[0].personId;
  return (
    <Panel titel={`Ret: ${navn}`} onLuk={() => kontrakt.forladSikkert(onLuk)}>
      {flere && (
        <fieldset disabled={g.gemmer} style={{ ...FELTER, marginTop: 10 }}>
          <legend style={{ padding: 0, fontWeight: 600 }}>Hvilket ejerforhold?</legend>
          {raekker.map((x) => {
            const grund = ejerforholdLukket(x);
            return (
              <div key={x.relationId} style={{ marginTop: 6 }}>
                <label style={{ display: 'flex', gap: 8, color: grund ? T.inkMuted : T.ink }}>
                  <input type="radio" name="ejerforhold" checked={x.relationId === valgtId} disabled={grund !== null} onChange={() => vaelg(x.relationId)} />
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
      {g.aendret && <div role="alert" style={{ margin: '10px 0 0', color: T.bordeaux }}>{aendretImens(genhentFejl, g.venter, 'Ejerforholdet')}</div>}
      {g.aendret && !g.venter && r && <p style={{ margin: '4px 0 0' }}>Nu står der: {forholdNavn(afRaekke(r))}</p>}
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
          {virkning && <LaeserneSer tekst={virkning} />}
        </>
      )}
      {g.fejl && <p role="alert" style={{ margin: '8px 0 0', color: T.danger }}>{g.fejl}</p>}
      <Knapper klar={klar} gemmer={g.gemmer} onGem={() => { void gem(); }} onAnnuller={() => kontrakt.forladSikkert(onLuk)} />
      <div style={{ marginTop: 14, paddingTop: 10, borderTop: `1px solid ${T.line}` }}>
        <Link href={redaktionPersonPath(gammelId)} onNavigate={() => onGammel(gammelId)} style={LINK}>Se ejerforholdet i den gamle visning</Link>
      </div>
    </Panel>
  );
}
