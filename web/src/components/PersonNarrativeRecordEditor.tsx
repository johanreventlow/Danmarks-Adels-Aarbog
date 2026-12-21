import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import type { Change } from '../data/redaktionWrite';
import { forladSikkert, useMeldGemt } from '../data/ugemt';
import type { BekraeftValg } from './BekraeftDialog';
import { UgemtFelt } from './UgemtFelt';
import {
  fetchOverviewMarks,
  fetchPersonNarrativeRecords,
  type LegacyNarrativePublication,
  type PersonNarrativeRecord,
  type PersonNarrativeRecordRead,
} from '../data/redaktionRead';

// Et hop fra en hændelse (»Ret i kilden« eller klik på klausulen): find den tekst fra hændelsens udgave, der
// indeholder klausulen, og markér den. noegle skifter ved hvert hop, så samme hændelse kan hoppes til igen.
export type NarrativFokus = { sourceId: number | null; narrativeId: number; klausul: string; noegle: number };

type Props = {
  personId: number;
  // Tæller op, når posterne kan være ændret udefra (fx en fortrudt publicering): de hentes igen, og ugemte rettelser står.
  revision?: number;
  advar?: boolean; // ugemte rettelser meldes kun for redaktionen
  onChange: (change: Change, title: string) => Promise<boolean>;
  fokus?: NarrativFokus | null;
  onFokus?: (fundet: boolean) => void;
  // Required (#552): Kassér kladde spørger først. Ejeren (Arbejdsbord) viser dialogen; for medlemmer udfører den straks.
  spoerg: (valg: BekraeftValg) => void;
};

// Én post (kildepost eller overgangsbiografi) er altid i præcis ét trin (#552):
//   intet trin     hvile: serverens tekst eller en ugemt rettelse; feltet kan redigeres
//   'skriver'      skrivningen er sendt: feltet er låst og viser den sendte tekst
//   'henter'       gemt, og serverens udgave hentes: feltet er låst og viser den gemte tekst; den kendte status er forældet
//   'hentFejlet'   gemt, men hentningen fejlede: kun besked og »Hent igen«
type Trin = 'skriver' | 'henter' | 'hentFejlet';
type Posttilstand = {
  trin?: Trin;
  // Feltets tekst, når den ikke (endnu) er serverens: ugemt rettelse, eller det netop gemte.
  tekst?: string;
  // Posten er ændret på serveren, siden tekst blev skrevet. Teksten kan ikke sendes, før redaktøren har set serverens og valgt;
  // ellers ville den overskrive den andens rettelse i det stille, for posten har nu serverens nye stateSha256.
  konflikt?: true;
};

const erIGang = (t: Posttilstand | undefined) => t?.trin !== undefined && t.trin !== 'hentFejlet';

const statusLabel: Record<PersonNarrativeRecord['status'], string> = {
  none: 'Intet narrativ',
  draft: 'Kladde',
  published: 'Publiceret',
  stale_published: 'Publicering kræver genvalidering',
  withdrawn: 'Tilbagetrukket',
  blocked: 'Blokeret',
};

export function recordId(record: Pick<PersonNarrativeRecord, 'sourceId' | 'recordKey'>): string {
  return `${record.sourceId}:${record.recordKey}`;
}
// Nøgler i registret over ugemte formularer.
export const kildepostNoegle = (id: string) => `kildepost:${id}`;
const overgangNoegle = (ref: string) => kildepostNoegle(`overgang:${ref}`);
const postNavn = (post: PersonNarrativeRecord | undefined) =>
  (post ? `Biografi: ${post.recordLabel || post.citationLabel} (${post.sourceLabel})` : 'Biografi: en post, der ikke findes længere');
const kanRedigeres = (post: PersonNarrativeRecord) => post.allowedActions.some((action) =>
  action === 'create_draft' || action === 'save_draft' || action === 'publish_revision');

// Posternes tilstand efter en hentning af ALLE poster. De, der ventede på serverens udgave, har den nu, og en skrivning i gang
// røres ikke. En ugemt rettelse bliver stående; er posten ændret på serveren imens (stateSha256), vises konflikten, så
// rettelsen aldrig overskriver serverens tekst i det stille.
function efterHentning(
  tilstande: Record<string, Posttilstand>, foer: PersonNarrativeRecordRead | null, nu: PersonNarrativeRecordRead,
): Record<string, Posttilstand> {
  const find = (laest: PersonNarrativeRecordRead | null, id: string) => laest?.records.find((r) => recordId(r) === id);
  return Object.fromEntries(Object.entries(tilstande).flatMap(([id, t]): [string, Posttilstand][] => {
    if (t.trin === 'skriver') return [[id, t]];
    if (t.trin || t.tekst === undefined) return [];
    const [gammel, ny] = [find(foer, id), find(nu, id)];
    if (gammel && ny && gammel.stateSha256 === ny.stateSha256) return [[id, t]];
    if (t.tekst === gammel?.text || t.tekst === ny?.text) return []; // intet ugemt: vis serverens tekst
    return [[id, { ...t, konflikt: true }]];
  }));
}

const kopier = (tekst: string) => { void navigator.clipboard?.writeText?.(tekst); };

function pageOrder(record: PersonNarrativeRecord): number {
  const match = record.citationLabel.match(/\bs\.\s*(\d+)/i);
  return match ? Number(match[1]) : Number.POSITIVE_INFINITY;
}

function sortRecords(records: readonly PersonNarrativeRecord[]): PersonNarrativeRecord[] {
  return [...records].sort((a, b) => {
    const aYear = a.sourceYear ?? Number.NEGATIVE_INFINITY;
    const bYear = b.sourceYear ?? Number.NEGATIVE_INFINITY;
    if (aYear !== bYear) return bYear - aYear;
    if (a.sourceId !== b.sourceId) return a.sourceId - b.sourceId;
    const aPage = pageOrder(a);
    const bPage = pageOrder(b);
    if (aPage !== bPage) return aPage - bPage;
    return a.recordKey.localeCompare(b.recordKey, 'da');
  });
}

function changeForRecord(
  personId: number,
  record: PersonNarrativeRecord,
  action: string,
  text?: string,
): Change {
  return {
    art: 'narrativRecord',
    subjektType: 'person',
    subjektId: String(personId),
    payload: {
      action,
      sourceId: record.sourceId,
      recordKey: record.recordKey,
      expectedStateSha256: record.stateSha256,
      ...(text === undefined ? {} : { tekst: text, privat: false }),
    },
  };
}

export function PersonNarrativeRecordEditor({ personId, revision = 0, advar = true, onChange, fokus, onFokus, spoerg }: Props) {
  const [read, setRead] = useState<PersonNarrativeRecordRead | null>(null);
  const [readPersonId, setReadPersonId] = useState<number | null>(null);
  const [error, setError] = useState<string | null>(null);
  // Nøgle = postens id (eller overgangsbiografiens reference). En post uden indgang er uændret.
  const [tilstande, setTilstande] = useState<Record<string, Posttilstand>>({});
  const saet = (noegle: string, aendring: Posttilstand) => {
    setTilstande((c) => ({ ...c, [noegle]: { ...c[noegle], ...aendring } }));
  };
  const glemLokalTekst = (id: string) => setTilstande((c) => Object.fromEntries(Object.entries(c).filter(([k]) => k !== id)));
  const tilstandeRef = useRef(tilstande); // til svar, der kommer efter en senere render
  tilstandeRef.current = tilstande;
  // Én skrivning/hentning ad gangen: ellers kan et ældre svar lande sidst og vise forældede poster som friske.
  const optaget = Object.values(tilstande).some(erIGang);
  const [legacyWithdrawal, setLegacyWithdrawal] = useState<LegacyNarrativePublication | null>(null);
  const [legacyReason, setLegacyReason] = useState('');
  const [legacyConfirmed, setLegacyConfirmed] = useState(false);
  // source_id -> detail_person_id for udgaver, hvor personens tekst er en oversigtsomtale (kun mærke).
  const [overview, setOverview] = useState<Map<number, number>>(new Map());
  // narrative_id -> detail_person_id: overgangsbiografier mærkes på deres egen narrativ, ikke på udgaven (der kan være
  // flere overgangsnarrativer for samme kilde, og kun den markerede er en oversigtsomtale).
  const [overviewNarratives, setOverviewNarratives] = useState<Map<number, number>>(new Map());
  const currentPersonId = useRef(personId);
  currentPersonId.current = personId;
  const meldGemt = useMeldGemt();

  // Den sidst viste hentning: sammenlignes med den næste, så en ændret post kan kendes (efterHentning).
  const vistRef = useRef<PersonNarrativeRecordRead | null>(null);
  // Kun den nyeste hentning vises. En ældre venter på den nyeste, så den, der har gemt, ikke melder »hentet« for tidligt.
  const nyesteHentning = useRef<Promise<void> | undefined>(undefined);
  const hentningNr = useRef(0);
  const load = useCallback((): Promise<void> => {
    if (currentPersonId.current === personId) setError(null);
    const nr = ++hentningNr.current;
    const hentning = (async (): Promise<void> => {
      let next: PersonNarrativeRecordRead;
      try {
        next = await fetchPersonNarrativeRecords(personId);
      } catch (e) {
        if (hentningNr.current !== nr) return nyesteHentning.current;
        throw e;
      }
      if (hentningNr.current !== nr) return nyesteHentning.current;
      if (currentPersonId.current !== personId) return undefined;
      const foer = vistRef.current;
      vistRef.current = next;
      setRead(next);
      setReadPersonId(personId);
      setTilstande((c) => efterHentning(c, foer, next));
      return undefined;
    })();
    nyesteHentning.current = hentning;
    return hentning;
  }, [personId]);

  useEffect(() => {
    let current = true;
    setRead(null);
    vistRef.current = null;
    setReadPersonId(null);
    setTilstande({});
    setLegacyWithdrawal(null);
    setLegacyReason('');
    setLegacyConfirmed(false);
    load().catch((e) => {
      if (current) setError(String((e as Error)?.message ?? e));
    });
    return () => { current = false; };
  }, [load]);

  const hentetRevision = useRef(revision);
  useEffect(() => {
    if (hentetRevision.current === revision) return;
    hentetRevision.current = revision;
    load().catch((e) => setError(`Biografierne kunne ikke hentes igen, så status og tekst kan være forældede: ${String((e as Error)?.message ?? e)}`));
  }, [revision, load]);

  useEffect(() => {
    let current = true;
    setOverview(new Map());
    setOverviewNarratives(new Map());
    fetchOverviewMarks(personId).then(({ bySource, byNarrative }) => {
      if (current) {
        setOverview(bySource);
        setOverviewNarratives(byNarrative);
      }
    }).catch((e) => {
      console.warn('Oversigtsmærker kunne ikke hentes', e);
    });
    return () => { current = false; };
  }, [personId]);

  const records = useMemo(() => sortRecords(read?.records ?? []), [read]);
  // Nedtagningsformularen følger den hentede biografi: er den ændret imens, skal den bekræftes igen; kan den ikke længere tages
  // ned, lukkes formularen, og en påbegyndt begrundelse nævnes. Under formularens egen skrivning røres intet.
  useEffect(() => {
    if (!legacyWithdrawal || !read || tilstande[legacyWithdrawal.legacyPublicationRef]?.trin === 'skriver') return;
    const nu = read.legacyPublications.find((l) => l.legacyPublicationRef === legacyWithdrawal.legacyPublicationRef);
    if (nu === legacyWithdrawal) return;
    if (nu?.allowedActions.includes('withdraw_legacy')) {
      setLegacyWithdrawal(nu);
      if (nu.stateSha256 !== legacyWithdrawal.stateSha256) setLegacyConfirmed(false);
      return;
    }
    if (legacyReason.trim()) setError(`Overgangsbiografien kan ikke længere tages ned herfra. Din begrundelse er ikke gemt: »${legacyReason.trim()}«`);
    setLegacyWithdrawal(null); setLegacyReason(''); setLegacyConfirmed(false);
  }, [read, legacyWithdrawal, legacyReason, tilstande]);

  // Elementerne, et hop kan lande på: tekstfeltet (eller teksten) pr. kildepost og overgangsbiografierne.
  const fokusMaal = useRef(new Map<string, HTMLElement>());
  const fokusRef = (noegle: string) => (el: HTMLElement | null) => {
    if (el) fokusMaal.current.set(noegle, el); else fokusMaal.current.delete(noegle);
  };
  const behandletFokus = useRef<number | null>(null);
  useEffect(() => {
    if (!fokus || !read || readPersonId !== personId || behandletFokus.current === fokus.noegle) return;
    behandletFokus.current = fokus.noegle;
    const post = records.find((r) => (fokus.sourceId == null || r.sourceId === fokus.sourceId)
      && (tilstande[recordId(r)]?.tekst ?? r.text).includes(fokus.klausul));
    const legacy = post ? null : read.legacyPublications.find((l) => l.narrativeId === fokus.narrativeId && l.text.includes(fokus.klausul));
    const el = post ? fokusMaal.current.get(`post:${recordId(post)}`) : legacy ? fokusMaal.current.get(`legacy:${legacy.legacyPublicationRef}`) : undefined;
    if (!el) { onFokus?.(false); return; }
    el.scrollIntoView({ behavior: 'smooth', block: 'center' });
    if (el instanceof HTMLTextAreaElement) {
      const start = el.value.indexOf(fokus.klausul);
      el.focus();
      if (start >= 0) el.setSelectionRange(start, start + fokus.klausul.length);
    }
    onFokus?.(true);
  }, [fokus, read, readPersonId, personId, records, tilstande, onFokus]);

  // Efter en gemt skrivning (og ved »Hent igen«): load() rydder posten, når den lykkes. Fejler den, er det stadig gemt,
  // men visningen er forældet og skjules.
  const hentEfterGem = async (noegle: string) => {
    saet(noegle, { trin: 'henter' });
    try {
      await load();
    } catch {
      if (currentPersonId.current === personId) saet(noegle, { trin: 'hentFejlet' });
    }
  };

  // Posten er ændret på serveren, og intet blev gemt: er der en ugemt tekst, skal redaktøren vælge; ellers er der intet at vælge
  // mellem, og serverens tekst vises. Svarer, om der er en konflikt.
  const visServerensPost = (id: string): boolean => {
    const ugemt = tilstandeRef.current[id]?.tekst;
    const konflikt = ugemt !== undefined && ugemt !== vistRef.current?.records.find((r) => recordId(r) === id)?.text;
    if (konflikt) saet(id, { trin: undefined, konflikt: true }); else glemLokalTekst(id);
    return konflikt;
  };
  // En skrivning er slut, uden at noget blev gemt. En hentning imens har ladet posten være (efterHentning), så her ses det, om den
  // blev ændret på serveren.
  const slutUdenGem = (id: string, sendt: PersonNarrativeRecord) => {
    const nu = vistRef.current?.records.find((r) => recordId(r) === id);
    if (nu?.stateSha256 === sendt.stateSha256) saet(id, { trin: undefined }); else visServerensPost(id);
  };

  const submitRecord = async (
    record: PersonNarrativeRecord,
    action: string,
    title: string,
    text?: string,
  ) => {
    const id = recordId(record);
    saet(id, { trin: 'skriver' });
    setError(null);
    try {
      const committed = await onChange(changeForRecord(personId, record, action, text), title);
      if (currentPersonId.current !== personId) return;
      if (!committed) { slutUdenGem(id, record); return; }
    } catch (e) {
      if (currentPersonId.current !== personId) return;
      const message = String((e as Error)?.message ?? e);
      if (!message.includes('NARRATIVE_RECORD_STATE_STALE')) {
        setError(message);
        slutUdenGem(id, record);
        return;
      }
      try {
        await load();
        if (currentPersonId.current !== personId) return;
        if (!visServerensPost(id)) {
          setError(`»${record.recordLabel || record.citationLabel}« var ændret på serveren, så handlingen er ikke udført. Serverens tekst vises nu.`);
        }
      } catch (reloadError) {
        if (currentPersonId.current !== personId) return;
        setError(String((reloadError as Error)?.message ?? reloadError));
        slutUdenGem(id, record);
      }
      return;
    }
    // Teksten på serveren er nu den sendte; efter kassér er den ukendt (tomt felt); ellers er serverens tekst uændret.
    saet(id, { trin: 'henter', tekst: action === 'discard_draft' ? '' : text, konflikt: undefined });
    if (text !== undefined) meldGemt(kildepostNoegle(id));
    await hentEfterGem(id);
  };

  // »Publicér«, »Træk tilbage« og »Genvalidér« sender ikke feltets tekst: er der en ugemt rettelse i posten, spørges der først.
  const submitUdenTekst = (record: PersonNarrativeRecord, action: string, title: string) =>
    forladSikkert(() => { void submitRecord(record, action, title); }, kildepostNoegle(recordId(record)));

  // Kassering sletter kladdens tekst for altid, så der spørges først. Posten er den, der blev vist; udfoer rammer præcis den.
  const spoergKassering = (record: PersonNarrativeRecord) => spoerg({
    titel: 'Kassér kladden?',
    tekst: <><div>Kladden til »{record.recordLabel || record.citationLabel}« ({record.sourceLabel}) kasseres. Teksten går tabt.</div></>,
    knap: 'Kassér kladden', fortrydelse: 'Kan ikke fortrydes.', farlig: true,
    udfoer: () => submitRecord(record, 'discard_draft', 'Kassér kladde'),
  });

  const overviewNote = (detail: number | undefined) => detail !== undefined
    ? <div role="note">Oversigtsomtale — vises ikke som biografi (detaljepost: person {detail})</div>
    : null;
  const aabnLegacy = (legacy: LegacyNarrativePublication | null) => {
    setLegacyWithdrawal(legacy);
    setLegacyReason('');
    setLegacyConfirmed(false);
  };
  const openLegacyWithdrawal = (legacy: LegacyNarrativePublication) => {
    if (legacyWithdrawal?.legacyPublicationRef === legacy.legacyPublicationRef) return; // allerede åben
    forladSikkert(() => aabnLegacy(legacy), overgangNoegle(''));
  };

  const submitLegacyWithdrawal = async () => {
    if (!legacyWithdrawal || !legacyReason.trim() || !legacyConfirmed) return;
    const ref = legacyWithdrawal.legacyPublicationRef;
    saet(ref, { trin: 'skriver' });
    setError(null);
    try {
      const committed = await onChange({
        art: 'narrativRecord',
        subjektType: 'person',
        subjektId: String(personId),
        payload: {
          action: 'withdraw_legacy',
          legacyPublicationRef: ref,
          expectedStateSha256: legacyWithdrawal.stateSha256,
          begrundelse: legacyReason.trim(),
        },
      }, 'Tag biografi ned');
      if (currentPersonId.current !== personId) return;
      if (!committed) { saet(ref, { trin: undefined }); return; }
    } catch (e) {
      if (currentPersonId.current !== personId) return;
      setError(String((e as Error)?.message ?? e));
      saet(ref, { trin: undefined });
      return;
    }
    aabnLegacy(null);
    saet(ref, { trin: 'henter' });
    meldGemt(overgangNoegle(ref));
    await hentEfterGem(ref);
  };

  // En indlæsningsfejl uden data står alene; en skrivefejl vises ved siden af editoren, så den tekst, redaktøren har
  // skrevet, ikke forsvinder (#552).
  const harData = !!read && readPersonId === personId;
  if (error && !harData) return <div role="alert">{error}</div>;
  if (!harData) return <div>Henter kildenarrativer…</div>;

  return (
    <section aria-label="Kildenarrativer">
      <h2>Narrativ · biografi</h2>
      {error && <div role="alert">{error}</div>}
      {Object.entries(tilstande).map(([id, t]) => {
        const post = records.find((r) => recordId(r) === id);
        // 'henter' og 'hentFejlet': teksten er gemt.
        const aendret = advar && t.tekst !== undefined && t.tekst !== post?.text && t.trin !== 'henter' && t.trin !== 'hentFejlet';
        return <UgemtFelt key={id} noegle={kildepostNoegle(id)} navn={postNavn(post)} aendret={aendret} nulstil={() => glemLokalTekst(id)} />;
      })}
      {legacyWithdrawal && <UgemtFelt noegle={overgangNoegle(legacyWithdrawal.legacyPublicationRef)} navn="Begrundelse for nedtagning af overgangsbiografi"
        aendret={advar && (legacyReason !== '' || legacyConfirmed)} nulstil={() => aabnLegacy(null)} />}
      {records.map((record) => {
        const id = recordId(record);
        const tilstand = tilstande[id];
        const text = tilstand?.tekst ?? record.text;
        const laast = erIGang(tilstand);
        const henter = tilstand?.trin === 'henter';
        const editable = kanRedigeres(record);
        if (tilstand?.trin === 'hentFejlet') return <article key={id} aria-label={`${record.sourceLabel} — ${record.recordLabel || record.citationLabel}`}>
          <h3>{record.recordLabel || record.citationLabel}</h3>
          <div role="alert">Gemt, men kunne ikke genindlæses. Teksten og status ovenfor kan være forældede, så de er skjult.</div>
          <button type="button" disabled={optaget} onClick={() => { void hentEfterGem(id); }}>Hent igen</button>
        </article>;
        return (
          <article key={id} aria-label={`${record.sourceLabel} — ${record.recordLabel || record.citationLabel}`}>
            <h3>{record.recordLabel || record.citationLabel}</h3>
            {henter ? <div>Gemt. Henter igen …</div> : null}
            <div>{record.sourceLabel}</div>
            <div>{record.citationLabel}</div>
            {henter ? null : <div>{statusLabel[record.status]}</div>}
            {overviewNote(overview.get(record.sourceId))}
            {record.blockingReason && !henter ? <div role="status">{record.blockingReason}</div> : null}
            {editable ? (
              <textarea
                ref={fokusRef(`post:${id}`)}
                aria-label={`Tekst for ${record.recordLabel || record.citationLabel}`}
                value={text}
                readOnly={laast}
                onChange={(event) => { if (!laast) saet(id, { tekst: event.target.value }); }}
              />
            ) : record.text ? <p ref={fokusRef(`post:${id}`)}>{record.text}</p> : null}
            {!editable && !tilstand?.trin && !tilstand?.konflikt && tilstand?.tekst !== undefined && tilstand.tekst !== record.text ? <div role="status">
              Posten kan ikke længere redigeres, så din rettelse er ikke gemt.{' '}
              <button type="button" onClick={() => kopier(tilstand.tekst!)}>Kopiér lokal tekst</button>
            </div> : null}
            {tilstand?.konflikt ? <section role="alert" aria-label="Stale konflikt">
              <h4>»{record.recordLabel || record.citationLabel}« er ændret på serveren</h4>
              <p>Din tekst kan ikke gemmes, før du har valgt. Beholder du den, erstatter den serverens tekst, når du gemmer.</p>
              <div>Din lokale tekst</div>
              <pre>{text}</pre>
              <div>Seneste servertekst</div>
              <pre>{record.text}</pre>
              <button type="button" onClick={() => kopier(text)}>Kopiér lokal tekst</button>
              {editable ? <button type="button" disabled={laast} onClick={() => saet(id, { konflikt: undefined })}>Behold min tekst</button> : null}
              <button type="button" disabled={laast} onClick={() => glemLokalTekst(id)}>Brug teksten fra serveren</button>
            </section> : null}
            {!henter && record.status === 'published' && record.allowedActions.includes('publish_revision') && text !== record.text ? <section aria-label="Publiceringskonsekvens">
              <div>Før publicering</div>
              <pre>{record.text}</pre>
              <div>Efter publicering</div>
              <pre>{text}</pre>
            </section> : null}
            <div>
              {record.allowedActions.includes('create_draft') ? <button type="button" disabled={optaget || !!tilstand?.konflikt} onClick={() => submitRecord(record, 'create_draft', 'Opret kladde', text)}>Opret kladde</button> : null}
              {record.allowedActions.includes('save_draft') ? <button type="button" disabled={optaget || !!tilstand?.konflikt} onClick={() => submitRecord(record, 'save_draft', 'Gem kladde', text)}>Gem kladde</button> : null}
              {record.allowedActions.includes('discard_draft') ? <button type="button" disabled={optaget} onClick={() => spoergKassering(record)}>Kassér kladde</button> : null}
              {record.allowedActions.includes('publish') ? <button type="button" disabled={optaget} onClick={() => submitUdenTekst(record, 'publish', 'Publicér')}>Publicér</button> : null}
              {record.allowedActions.includes('publish_revision') ? <button type="button" disabled={optaget || !!tilstand?.konflikt} onClick={() => submitRecord(record, 'publish_revision', 'Publicér ændring', text)}>Publicér ændring</button> : null}
              {record.allowedActions.includes('revalidate') ? <button type="button" disabled={optaget} onClick={() => submitUdenTekst(record, 'revalidate', 'Genvalidér publicering')}>Genvalidér publicering</button> : null}
              {record.allowedActions.includes('withdraw') ? <button type="button" disabled={optaget} onClick={() => submitUdenTekst(record, 'withdraw', 'Træk publicering tilbage')}>Træk publicering tilbage</button> : null}
            </div>
          </article>
        );
      })}

      {read.legacyPublications.length ? <section aria-label="Overgangsdata">
        <h3>Overgangsdata — kildepost ikke fastlagt</h3>
        {read.legacyPublications.map((legacy) => {
          const trin = tilstande[legacy.legacyPublicationRef]?.trin;
          const henter = trin === 'henter';
          return trin === 'hentFejlet' ? <article key={legacy.legacyPublicationRef} aria-label="Overgangsbiografi">
            <div role="alert">Gemt, men kunne ikke genindlæses. Biografien og dens status er skjult, fordi de kan være forældede.</div>
            <button type="button" disabled={optaget} onClick={() => { void hentEfterGem(legacy.legacyPublicationRef); }}>Hent igen</button>
          </article> : <article key={legacy.legacyPublicationRef} aria-label="Overgangsbiografi">
            {henter ? <div>Gemt. Henter igen …</div> : null}
            <p ref={fokusRef(`legacy:${legacy.legacyPublicationRef}`)}>{legacy.text}</p>
            {overviewNote(overviewNarratives.get(legacy.narrativeId))}
            {henter ? null : <div>{legacy.status === 'legacy_active' ? 'Aktiv overgangsbiografi' : 'Tilbagetrukket overgangsbiografi'}</div>}
            {legacy.blockingReason && !henter ? <div role="status">{legacy.blockingReason}</div> : null}
            {legacy.allowedActions.includes('withdraw_legacy') ? <button type="button" disabled={optaget} onClick={() => openLegacyWithdrawal(legacy)}>Tag biografi ned</button> : null}
          </article>;
        })}
      </section> : null}

      {legacyWithdrawal ? <section aria-label="Bekræft nedtagning">
        <p>Dette tager kun den valgte overgangsbiografi ned. Andre biografier for personen ændres ikke.</p>
        <p>Valgt biografi: {legacyWithdrawal.text}</p>
        <fieldset disabled={erIGang(tilstande[legacyWithdrawal.legacyPublicationRef])} style={{ border: 0, padding: 0, margin: 0, minWidth: 0 }}>
        <label>
          Begrundelse for nedtagning
          <textarea aria-label="Begrundelse for nedtagning" value={legacyReason} onChange={(event) => setLegacyReason(event.target.value)} />
        </label>
        <label>
          <input type="checkbox" checked={legacyConfirmed} onChange={(event) => setLegacyConfirmed(event.target.checked)} />
          Jeg bekræfter nedtagning af netop denne overgangsbiografi
        </label>
        </fieldset>
        <button type="button" disabled={!legacyReason.trim() || !legacyConfirmed || optaget} onClick={submitLegacyWithdrawal}>Bekræft nedtagning</button>
      </section> : null}

      {/* En post, der ikke findes længere, har ingen artikel at vise den ugemte tekst i. */}
      {Object.entries(tilstande).map(([id, { konflikt, tekst = '' }]) => (konflikt && !records.some((r) => recordId(r) === id)
        ? <section key={id} role="alert" aria-label="Stale konflikt">
          <h3>En kildepost findes ikke længere</h3>
          <div>Din lokale tekst er ikke gemt</div>
          <pre>{tekst}</pre>
          <button type="button" onClick={() => kopier(tekst)}>Kopiér lokal tekst</button>
          <button type="button" onClick={() => forladSikkert(() => glemLokalTekst(id), kildepostNoegle(id))}>Fjern teksten</button>
        </section> : null))}
    </section>
  );
}
