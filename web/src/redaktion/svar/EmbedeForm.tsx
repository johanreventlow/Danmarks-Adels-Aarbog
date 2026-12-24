// Tilføj og ret et embede (#552). Et nyt embede kræver bog og bogens ordlyd. »Ret« retter vores afskrift af bogen og sender den
// tilstand, formularen blev åbnet med, så en andens ændring ikke bliver overskrevet.
import { useEffect, useId, useState, type CSSProperties } from 'react';
import { periodeTekst, samlEmbeder } from '@daa/core';
import { KildeFelt, TOM_KILDE, sammeKilde, type KildeValg } from '../../components/KildeFelt';
import { Link } from '../../Link';
import { redaktionPersonPath } from '../../data/nav';
import { fetchEmbedeRoller, fetchEntityRecords, type EntityRecord, type OprindeligPaastand, type PersonRelation } from '../../data/redaktionRead';
import { oversaetFejl } from '../../data/redaktionWrite';
import { useUgemt } from '../../data/ugemt';
import { T } from '../../theme';
import type { SideProps } from '../HvadErGalt';
import { embedeTekst } from '../laeserneSer';
import { Panel } from '../Panel';
import type { SamletKontrakt } from '../SamletPerson';
import { KNAP, LINK, NOTE } from '../udseende';
import { aendretImens } from './beskeder';
import { useGem } from './useGem';

type Embede = { rolle: string; periode: string; naevnt: boolean };
const TOMT: Embede = { rolle: '', periode: '', naevnt: false };
const NAEVNT = 'floruit';
const ensEmbede = (a: Embede, b: Embede) => a.rolle.trim() === b.rolle.trim() && a.periode.trim() === b.periode.trim() && a.naevnt === b.naevnt;
const afRaekke = (r: PersonRelation): Embede => ({ rolle: r.rolleRaa ?? '', periode: r.periodeRaa ?? '', naevnt: r.periodType === NAEVNT });
const besked = (e: unknown) => String((e as Error)?.message ?? e);

/** Embedet, som det står på siden hos redaktionen og læserne. */
export function embedeNavn(organisation: string, e: Embede): string {
  const [l] = samlEmbeder([{ relationId: null, personId: '', rolle: e.rolle.trim() || null, organisation, organisationId: '', periode: e.periode.trim() || null, periodType: e.naevnt ? NAEVNT : null }]);
  return [l.label === '#' ? '(uden navn)' : l.label, periodeTekst(l.periode)].filter(Boolean).join(', ');
}
/** Slog navneopslaget fejl, står der databasens id: det hører ikke til på siden. */
export const organisationsNavn = (r: PersonRelation) => (r.navn === `#${r.objektId}` ? '' : r.navn);

const I_FORVEJEN = 'Embedet stod der i forvejen med samme kilde. Intet er ændret.';
export const UDEN_KILDE = 'Embedet har ingen kilde og kan ikke rettes. Fjern det, og tilføj det igen med kilde.';
/** Grunden, når embedet ikke kan rettes; ellers null. */
export function embedeLukket(r: PersonRelation): string | null {
  if (r.oprindelse === 'ingen') return UDEN_KILDE;
  if (r.valgtAssertionId === undefined) return 'Embedets kilde kunne ikke hentes, så det kan ikke rettes lige nu. Hent siden igen.';
  return r.valgtAssertionId === null ? oversaetFejl('EMBEDE_KILDE_UKLAR: ingen valgt påstand') : null; // databasens egen sætning
}

/** De oprindelige påstande, når en rettelse gælder i stedet; tom = ikke rettet, null = det vides ikke. */
export function foerRettelsen(r: PersonRelation): OprindeligPaastand[] | null {
  if (!r.oprindelige?.length || r.valgtAssertionId == null) return null;
  return r.oprindelige.some((o) => o.assertionId === r.valgtAssertionId) ? [] : r.oprindelige;
}
function foerTekst(r: PersonRelation): string[] {
  const foer = foerRettelsen(r);
  if (!foer) return ['Det kunne ikke hentes, hvad bogen står med. Hent siden igen for at se det.'];
  return foer.map((o) => `${r.oprindelse === 'bog' ? 'Bogen står med' : 'Før rettelsen stod der'}: ${o.naevnt ? 'nævnt som ' : ''}${o.rolle?.trim() || '(uden rolle)'}, ${o.periode?.trim() || 'uden periode'}`);
}

export const INDTAST: CSSProperties = { display: 'block', width: '100%', boxSizing: 'border-box', marginTop: 4, font: 'inherit', fontWeight: 400, padding: '6px 9px', border: `1px solid ${T.lineStrong}`, borderRadius: 7 };
export const ETIKET: CSSProperties = { display: 'block', marginTop: 10, fontWeight: 600 };
export const FELTER: CSSProperties = { border: 0, margin: 0, padding: 0, minWidth: 0 };

function useRoller(): string[] {
  const [roller, setRoller] = useState<string[]>([]);
  useEffect(() => {
    let alive = true;
    fetchEmbedeRoller().then((r) => { if (alive) setRoller(r); }, (e) => { console.warn('[embede] rolleforslagene kunne ikke hentes:', e); }); // kun forslag
    return () => { alive = false; };
  }, []);
  return roller;
}

function EmbedeFelter({ v, saet }: { v: Embede; saet: (del: Partial<Embede>) => void }) {
  const liste = useId();
  const roller = useRoller();
  return (
    <>
      <label style={ETIKET}>Rolle<input value={v.rolle} list={liste} placeholder="fx amtmand" onChange={(e) => saet({ rolle: e.target.value })} style={INDTAST} /></label>
      <datalist id={liste}>{roller.map((r) => <option key={r} value={r} />)}</datalist>
      <label style={ETIKET}>Periode, som bogen skriver den (valgfri)<input value={v.periode} placeholder="fx 1730–47" onChange={(e) => saet({ periode: e.target.value })} style={INDTAST} /></label>
      <label style={{ display: 'flex', gap: 8, marginTop: 10 }}>
        <input type="checkbox" checked={v.naevnt} onChange={(e) => saet({ naevnt: e.target.checked })} />
        Nævnt som: bogen siger kun, at personen havde embedet på det tidspunkt
      </label>
    </>
  );
}

export function Knapper({ klar, gemmer, onGem, onAnnuller }: { klar: boolean; gemmer: boolean; onGem: () => void; onAnnuller: () => void }) {
  const kan = klar && !gemmer;
  return (
    <div style={{ display: 'flex', gap: 8, marginTop: 12 }}>
      {/* aria-disabled: en slået fra knap ville miste fokus, mens der gemmes. */}
      <button type="button" aria-disabled={!kan} onClick={() => { if (kan) onGem(); }}
        style={{ ...KNAP, background: T.bordeaux, color: T.onBordeaux, opacity: kan ? 1 : 0.45, cursor: kan ? 'pointer' : 'not-allowed' }}>Gem</button>
      <button type="button" onClick={onAnnuller} style={KNAP}>Annullér</button>
    </div>
  );
}
export const LaeserneSer = ({ tekst }: { tekst: string }) => <div aria-live="polite" style={{ marginTop: 12, padding: '8px 11px', background: T.surfaceSunken, borderRadius: 7 }}>{tekst}</div>;

export function TilfoejEmbede({ kontrakt, personId, noegle, udgave, findes, laeserne, onGemt, onLuk }: {
  kontrakt: Pick<SamletKontrakt, 'sources' | 'kildelisteFejl' | 'dryRun' | 'gem' | 'forladSikkert'>;
  personId: string; // rækken, embedet lægges på
  noegle: string; // i registret over ugemt tekst
  udgave: string | null; // rækkens udgave, når personen har flere
  findes: PersonRelation[]; // rækkens embeder i dag
  laeserne: ((vist: string) => string) | null; // null: skærmen ved ikke, hvad læserne ser
  onGemt: () => Promise<void> | void; onLuk: () => void; // spørger ikke selv
}) {
  const [v, setV] = useState(TOMT);
  const [org, setOrg] = useState<EntityRecord | null>(null);
  const [soeg, setSoeg] = useState(''); // søgeteksten er ikke en ændring; den valgte organisation er
  const [kilde, setKilde] = useState<KildeValg>(TOM_KILDE);
  const [citat, setCitat] = useState('');
  const [kildeFejl, setKildeFejl] = useState<string | null>(null);
  const g = useGem(null);
  const [organisationer, setOrganisationer] = useState<EntityRecord[] | 'fejl' | null>(null);
  const [forsoeg, setForsoeg] = useState(0);
  useEffect(() => {
    let alive = true;
    fetchEntityRecords('org').then((r) => { if (alive) setOrganisationer(r); }, (e) => { console.warn('[embede] organisationerne kunne ikke hentes:', e); if (alive) setOrganisationer('fejl'); });
    return () => { alive = false; };
  }, [forsoeg]);

  useUgemt({
    noegle, navn: 'Nyt embede', tekst: [org?.label ?? '', v.rolle, v.periode, kilde.sideTrykt, citat].filter((t) => t.trim()).join(' · '),
    aendret: org !== null || !ensEmbede(v, TOMT) || !sammeKilde(kilde, TOM_KILDE) || citat.trim() !== '',
    nulstil: () => { setV(TOMT); setOrg(null); setSoeg(''); setKilde(TOM_KILDE); setCitat(''); },
  });
  const q = soeg.trim().toLocaleLowerCase('da');
  const fundne = org || q.length < 2 || !Array.isArray(organisationer) ? [] : organisationer.filter((o) => o.label.toLocaleLowerCase('da').includes(q));
  const udenAar = v.periode.trim() !== '' && !/\d{3,4}/.test(v.periode); // som databasens krav til et nyt embede
  const klar = org !== null && v.rolle.trim() !== '' && !udenAar && kilde.sourceId !== null && citat.trim() !== '';
  const vist = org && v.rolle.trim() ? embedeNavn(org.label, v) : null;
  const iForvejen = org !== null && findes.some((r) => r.objektId === org.id && ensEmbede(afRaekke(r), v));

  async function gem() {
    if (!klar || !vist) return;
    await g.koer(async () => {
      setKildeFejl(null);
      const gemt = await kontrakt.gem({ art: 'tilfoejEmbede', subjektType: 'person', subjektId: personId,
        payload: { organisationId: org.id, rolle: v.rolle, periodeRaw: v.periode, naevntSom: v.naevnt, sourceId: kilde.sourceId, sideTrykt: kilde.sideTrykt, citat } }, 'Tilføj embede');
      if (!gemt || gemt.dryRun) return; // fejlen er vist af arbejdsbordet; i øvetilstand er intet gemt
      // Samme embede med samme kilde: databasen svarer med den række, der var der.
      if (gemt.svar != null && findes.some((r) => String(r.relationId) === String(gemt.svar))) gemt.erstat(I_FORVEJEN);
      else {
        if (laeserne) gemt.suppler(laeserne(vist));
        // Listen her kan være ældre end databasen (en anden fane). Der ventes ikke på svaret, før formularen lukker.
        void gemt.antalSaet.then((antal) => { if (antal === 0) gemt.erstat(I_FORVEJEN); });
      }
      await g.luk(noegle, onGemt);
    }, (e) => {
      const tekst = oversaetFejl(besked(e)); // kernens sætning, også for KILDE_-fejl
      if (/^KILDE_/.test(besked(e))) setKildeFejl(tekst); else g.setFejl(tekst);
    });
  }

  return (
    <Panel titel="Tilføj et embede" onLuk={() => kontrakt.forladSikkert(onLuk)}>
      {udgave && <div style={{ ...NOTE, marginTop: 8 }}>Embedet lægges på personens post i {udgave}.</div>}
      <fieldset disabled={g.gemmer} style={FELTER}>
        <label style={ETIKET}>Organisation<input value={org?.label ?? soeg} placeholder="Skriv mindst to bogstaver" onChange={(e) => { setSoeg(e.target.value); setOrg(null); }} style={INDTAST} /></label>
        {organisationer === 'fejl' && (
          <p role="alert" style={{ ...NOTE, margin: '6px 0 0', color: T.danger }}>
            Organisationerne kunne ikke hentes. <button type="button" onClick={() => { setOrganisationer(null); setForsoeg((n) => n + 1); }} style={KNAP}>Prøv igen</button>
          </p>
        )}
        {!org && q.length >= 2 && organisationer === null && <p role="status" style={{ ...NOTE, margin: '6px 0 0' }}>Henter organisationerne…</p>}
        {fundne.length > 0 && (
          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6, marginTop: 8 }}>
            {fundne.slice(0, 12).map((o) => <button key={o.id} type="button" onClick={() => setOrg(o)} style={KNAP}>{o.label} <span style={{ fontWeight: 400 }}>· {o.sub}</span></button>)}
          </div>
        )}
        {fundne.length > 12 && <p style={{ ...NOTE, margin: '6px 0 0' }}>{fundne.length - 12} flere passer. Skriv mere af navnet.</p>}
        {!org && q.length >= 2 && Array.isArray(organisationer) && !fundne.length && <p role="status" style={{ ...NOTE, margin: '6px 0 0' }}>Ingen organisation med det navn. Nye kan ikke oprettes her endnu.</p>}
        <EmbedeFelter v={v} saet={(del) => setV((f) => ({ ...f, ...del }))} />
        {udenAar && <p role="status" style={{ ...NOTE, margin: '6px 0 0', color: T.danger }}>{oversaetFejl('EMBEDE_PERIODE: intet årstal')}</p>}
        <KildeFelt kunBog sources={kontrakt.sources} kildelisteFejl={kontrakt.kildelisteFejl} vaerdi={kilde} fejl={kildeFejl} dryRun={kontrakt.dryRun}
          onChange={(k) => { setKildeFejl(null); setKilde(k); }} />
        <label style={ETIKET}>Bogens ordlyd<textarea value={citat} rows={2} placeholder="det, bogen skriver om embedet" onChange={(e) => setCitat(e.target.value)} style={INDTAST} /></label>
      </fieldset>
      <div style={{ ...NOTE, marginTop: 6 }}>Organisation, rolle, kilde og bogens ordlyd er påkrævet, så embedet kan efterprøves.</div>
      {iForvejen && <p role="status" style={{ margin: '10px 0 0', color: T.bordeaux }}>Embedet står allerede på personen. Er kilden også den samme, ændres intet; ellers tilføjes det igen med den nye kilde.</p>}
      {laeserne && vist && <LaeserneSer tekst={laeserne(vist)} />}
      {g.fejl && <p role="alert" style={{ margin: '8px 0 0', color: T.danger }}>{g.fejl}</p>}
      <Knapper klar={klar} gemmer={g.gemmer} onGem={() => { void gem(); }} onAnnuller={() => kontrakt.forladSikkert(onLuk)} />
    </Panel>
  );
}

type Kladde = Embede & { relationId: number; aftryk: string; forventet: Record<string, string | null>; start: Embede };
const aftryk = (r: PersonRelation) => JSON.stringify([r.rolleRaa, r.periodeRaa, r.periodType, r.valgtAssertionId]);
const kladdeFor = (r: PersonRelation): Kladde => ({ ...afRaekke(r), start: afRaekke(r), relationId: r.relationId, aftryk: aftryk(r),
  forventet: { rolle: r.rolleRaa, periode_raw: r.periodeRaa, period_type: r.periodType, valgt_assertion_id: r.valgtAssertionId ?? null } });

export function RetEmbede({ raekker, navn, synlige, samlet, kontrakt, udgaveNavn, genhentFejl, onGemt, onLuk, onGammel }: SideProps & {
  raekker: PersonRelation[]; // linjens rækker, som siden viser dem nu
  navn: string; synlige: string[]; // de af personens rækker, gæster kan se
}) {
  const [flere] = useState(raekker.length > 1); // samlet af flere udgaver: vælg først
  const [valgtId, setValgtId] = useState<number | null>(flere ? null : raekker[0].relationId);
  const r = raekker.find((x) => x.relationId === valgtId) ?? null;
  const lukket = r && embedeLukket(r);
  const [kladde, setKladde] = useState<Kladde | null>(() => (r && !lukket ? kladdeFor(r) : null));
  const g = useGem(samlet);
  const nu = r && !lukket ? aftryk(r) : null;
  useEffect(() => {
    if (!r || nu === null || (kladde?.relationId === r.relationId && kladde.aftryk === nu)) return;
    const ny = kladdeFor(r);
    if (kladde?.relationId !== r.relationId) { setKladde(ny); return; }
    // Hentet igen med noget andet: det skrevne bliver stående, et urørt felt følger med.
    const med = <K extends keyof Embede>(k: K): Embede[K] => (kladde[k] === kladde.start[k] ? ny[k] : kladde[k]);
    setKladde({ ...ny, rolle: med('rolle'), periode: med('periode'), naevnt: med('naevnt') });
    g.genhentetMedAndet();
    // eslint-disable-next-line react-hooks/exhaustive-deps -- rækken er et nyt objekt ved hver hentning; aftrykket bærer den
  }, [valgtId, nu, kladde]);
  const aktuel = r && nu !== null && kladde?.relationId === r.relationId && kladde.aftryk === nu ? kladde : null;

  const noegle = `samlet:embede:${raekker[0].relationId}`;
  const aendret = kladde !== null && !ensEmbede(kladde, kladde.start);
  const skrevet = kladde && [kladde.rolle, kladde.periode, kladde.naevnt !== kladde.start.naevnt ? (kladde.naevnt ? 'nævnt som' : 'ikke nævnt som') : ''].filter((t) => t.trim()).join(' · ');
  useUgemt({ noegle, navn: `Embedet ${navn}`, tekst: skrevet ?? '', aendret, nulstil: () => setKladde((k) => k && { ...k, ...k.start }) });

  const klar = aktuel !== null && aendret && aktuel.rolle.trim() !== '';
  const andre = raekker.filter((x) => x !== r && synlige.includes(x.personId)).map((x) => udgaveNavn(x.personId) ?? 'en anden post');
  const vist = r && aktuel && aktuel.rolle.trim() ? embedeNavn(organisationsNavn(r), aktuel) : null;
  const virkning = r && vist ? embedeTekst(r.personId, synlige, udgaveNavn(r.personId), vist, aendret ? [...new Set(andre)] : []) : null;

  async function gem() {
    if (!klar || !r || !virkning) return;
    await g.koer(async () => {
      const gemt = await kontrakt.gem({ art: 'retEmbede', subjektType: 'person', subjektId: r.personId, relationId: String(r.relationId),
        payload: { rolle: aktuel.rolle, periodeRaw: aktuel.periode, naevntSom: aktuel.naevnt, forventet: aktuel.forventet } }, 'Ret embede', { onKonflikt: g.onKonflikt });
      if (!gemt || gemt.dryRun) return; // fejlen er vist af arbejdsbordet; i øvetilstand er intet gemt
      gemt.suppler(virkning);
      await g.luk(noegle, onGemt);
    }, (e) => g.setFejl(oversaetFejl(besked(e))));
  }
  const vaelg = (id: number) => kontrakt.forladSikkert(() => { setKladde(null); g.nulstil(); setValgtId(id); });
  const valgNavn = (x: PersonRelation) => {
    const udgave = udgaveNavn(x.personId) ?? 'Uden udgave';
    const ens = raekker.filter((y) => y.personId === x.personId);
    return ens.length > 1 ? `${udgave} (nr. ${ens.indexOf(x) + 1})` : udgave;
  };
  const gammelId = r?.personId ?? raekker[0].personId;
  return (
    <Panel titel={`Ret: ${navn}`} onLuk={() => kontrakt.forladSikkert(onLuk)}>
      {flere && (
        <fieldset disabled={g.gemmer} style={{ ...FELTER, marginTop: 10 }}>
          <legend style={{ padding: 0, fontWeight: 600 }}>Hvilken udgave?</legend>
          {raekker.map((x) => {
            const grund = embedeLukket(x);
            return (
              <div key={x.relationId} style={{ marginTop: 6 }}>
                <label style={{ display: 'flex', gap: 8, color: grund ? T.inkMuted : T.ink }}>
                  <input type="radio" name="embede-udgave" checked={x.relationId === valgtId} disabled={grund !== null} onChange={() => vaelg(x.relationId)} />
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
      <p style={{ ...NOTE, margin: '6px 0 0' }}>Har du en bedre kilde? Det kan først rettes senere.</p>
      {flere && valgtId !== null && !r && <p role="alert" style={{ ...NOTE, color: T.danger }}>Den valgte udgaves embede står her ikke længere.</p>}
      {lukket && !flere && <p role="alert" style={{ ...NOTE, color: T.danger }}>{lukket}</p>}
      {g.aendret && (
        <div role="alert" style={{ margin: '10px 0 0', color: T.bordeaux }}>{aendretImens(genhentFejl, g.venter, 'Embedet')}</div>
      )}
      {g.aendret && !g.venter && r && <p style={{ margin: '4px 0 0' }}>Nu står der: {embedeNavn(organisationsNavn(r), afRaekke(r))}</p>}
      {!aktuel && aendret && <p style={{ margin: '8px 0 0', userSelect: 'text' }}>Det, du skrev: {skrevet}</p>}
      {aktuel && (
        <>
          <p style={{ ...NOTE, margin: '10px 0 0' }}>Retter vores afskrift, så den svarer til den trykte bog. Kilden er den samme.</p>
          {r && foerTekst(r).map((t, i) => <p key={i} style={{ margin: '8px 0 0' }}>{t}</p>)}
          <fieldset disabled={g.gemmer} style={FELTER}>
            <EmbedeFelter v={aktuel} saet={(del) => setKladde({ ...aktuel, ...del })} />
          </fieldset>
          {virkning && <LaeserneSer tekst={virkning} />}
        </>
      )}
      {g.fejl && <p role="alert" style={{ margin: '8px 0 0', color: T.danger }}>{g.fejl}</p>}
      <Knapper klar={klar} gemmer={g.gemmer} onGem={() => { void gem(); }} onAnnuller={() => kontrakt.forladSikkert(onLuk)} />
      <div style={{ marginTop: 14, paddingTop: 10, borderTop: `1px solid ${T.line}` }}>
        <div style={NOTE}>Er det en forkert organisation? Den kan ikke rettes her endnu.</div>
        <Link href={redaktionPersonPath(gammelId)} onNavigate={() => onGammel(gammelId)} style={LINK}>Se embedet i den gamle visning</Link>
      </div>
    </Panel>
  );
}
