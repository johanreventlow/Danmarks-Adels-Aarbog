import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import type { Change } from '../data/redaktionWrite';
import type { BekraeftValg } from './BekraeftDialog';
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
//   'genindlaeser' »Genindlæs« ved en konflikt: feltet er låst, og intet er gemt
type Trin = 'skriver' | 'henter' | 'hentFejlet' | 'genindlaeser';
type Posttilstand = {
  trin?: Trin;
  // Feltets tekst, når den ikke (endnu) er serverens: ugemt rettelse, eller det netop gemte.
  tekst?: string;
  // Den lokale tekst, serveren afviste, fordi posten var ændret i mellemtiden.
  konflikt?: string;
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

function recordId(record: PersonNarrativeRecord): string {
  return `${record.sourceId}:${record.recordKey}`;
}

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

export function PersonNarrativeRecordEditor({ personId, onChange, fokus, onFokus, spoerg }: Props) {
  const [read, setRead] = useState<PersonNarrativeRecordRead | null>(null);
  const [readPersonId, setReadPersonId] = useState<number | null>(null);
  const [error, setError] = useState<string | null>(null);
  // Nøgle = postens id (eller overgangsbiografiens reference). En post uden indgang er uændret.
  const [tilstande, setTilstande] = useState<Record<string, Posttilstand>>({});
  const saet = (noegle: string, aendring: Posttilstand) => {
    setTilstande((c) => ({ ...c, [noegle]: { ...c[noegle], ...aendring } }));
  };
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

  const load = useCallback(async () => {
    if (currentPersonId.current === personId) setError(null);
    const next = await fetchPersonNarrativeRecords(personId);
    if (currentPersonId.current === personId) {
      setRead(next);
      setReadPersonId(personId);
      // Hentningen omfatter ALLE poster: de, der ventede på serverens udgave, har den nu. Ugemte rettelser i andre
      // poster (intet trin) og en skrivning i gang røres ikke.
      setTilstande((c) => Object.fromEntries(Object.entries(c).filter(([, t]) => !t.trin || t.trin === 'skriver')));
    }
    return next;
  }, [personId]);

  useEffect(() => {
    let current = true;
    setRead(null);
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

  const submitRecord = async (
    record: PersonNarrativeRecord,
    action: string,
    title: string,
    text?: string,
  ) => {
    const id = recordId(record);
    const localText = text ?? tilstande[id]?.tekst ?? record.text;
    saet(id, { trin: 'skriver' });
    setError(null);
    try {
      const committed = await onChange(changeForRecord(personId, record, action, text), title);
      if (currentPersonId.current !== personId) return;
      if (!committed) { saet(id, { trin: undefined }); return; }
    } catch (e) {
      if (currentPersonId.current !== personId) return;
      const message = String((e as Error)?.message ?? e);
      if (!message.includes('NARRATIVE_RECORD_STATE_STALE')) {
        setError(message);
        saet(id, { trin: undefined });
        return;
      }
      try {
        await load();
        if (currentPersonId.current === personId) saet(id, { trin: undefined, konflikt: localText });
      } catch (reloadError) {
        if (currentPersonId.current !== personId) return;
        setError(String((reloadError as Error)?.message ?? reloadError));
        saet(id, { trin: undefined });
      }
      return;
    }
    // Teksten på serveren er nu den sendte; efter kassér er den ukendt (tomt felt); ellers er serverens tekst uændret.
    saet(id, { tekst: action === 'discard_draft' ? '' : text, konflikt: undefined });
    await hentEfterGem(id);
  };

  // Kassering sletter kladdens tekst for altid, så der spørges først. Posten er den, der blev vist; udfoer rammer præcis den.
  const spoergKassering = (record: PersonNarrativeRecord) => spoerg({
    titel: 'Kassér kladden?',
    tekst: <><div>Kladden til »{record.recordLabel || record.citationLabel}« ({record.sourceLabel}) kasseres. Teksten går tabt.</div></>,
    knap: 'Kassér kladden', fortrydelse: 'Kan ikke fortrydes.', farlig: true,
    udfoer: () => submitRecord(record, 'discard_draft', 'Kassér kladde'),
  });

  // »Genindlæs« ved en konflikt: den lokale tekst og konflikten forsvinder først, når serverens udgave er hentet.
  const genindlaesKonflikt = async (id: string) => {
    saet(id, { trin: 'genindlaeser' });
    try {
      await load();
    } catch (e) {
      if (currentPersonId.current !== personId) return;
      setError(String((e as Error)?.message ?? e));
      saet(id, { trin: undefined });
    }
  };

  const overviewNote = (detail: number | undefined) => detail !== undefined
    ? <div role="note">Oversigtsomtale — vises ikke som biografi (detaljepost: person {detail})</div>
    : null;
  const openLegacyWithdrawal = (legacy: LegacyNarrativePublication) => {
    setLegacyWithdrawal(legacy);
    setLegacyReason('');
    setLegacyConfirmed(false);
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
    setLegacyWithdrawal(null);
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
      {records.map((record) => {
        const id = recordId(record);
        const tilstand = tilstande[id];
        const text = tilstand?.tekst ?? record.text;
        const laast = erIGang(tilstand);
        const henter = tilstand?.trin === 'henter';
        const editable = record.allowedActions.some((action) =>
          action === 'create_draft' || action === 'save_draft' || action === 'publish_revision',
        );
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
            {!henter && record.status === 'published' && record.allowedActions.includes('publish_revision') && text !== record.text ? <section aria-label="Publiceringskonsekvens">
              <div>Før publicering</div>
              <pre>{record.text}</pre>
              <div>Efter publicering</div>
              <pre>{text}</pre>
            </section> : null}
            <div>
              {record.allowedActions.includes('create_draft') ? <button type="button" disabled={optaget} onClick={() => submitRecord(record, 'create_draft', 'Opret kladde', text)}>Opret kladde</button> : null}
              {record.allowedActions.includes('save_draft') ? <button type="button" disabled={optaget} onClick={() => submitRecord(record, 'save_draft', 'Gem kladde', text)}>Gem kladde</button> : null}
              {record.allowedActions.includes('discard_draft') ? <button type="button" disabled={optaget} onClick={() => spoergKassering(record)}>Kassér kladde</button> : null}
              {record.allowedActions.includes('publish') ? <button type="button" disabled={optaget} onClick={() => submitRecord(record, 'publish', 'Publicér')}>Publicér</button> : null}
              {record.allowedActions.includes('publish_revision') ? <button type="button" disabled={optaget} onClick={() => submitRecord(record, 'publish_revision', 'Publicér ændring', text)}>Publicér ændring</button> : null}
              {record.allowedActions.includes('revalidate') ? <button type="button" disabled={optaget} onClick={() => submitRecord(record, 'revalidate', 'Genvalidér publicering')}>Genvalidér publicering</button> : null}
              {record.allowedActions.includes('withdraw') ? <button type="button" disabled={optaget} onClick={() => submitRecord(record, 'withdraw', 'Træk publicering tilbage')}>Træk publicering tilbage</button> : null}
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
        <label>
          Begrundelse for nedtagning
          <textarea aria-label="Begrundelse for nedtagning" value={legacyReason} onChange={(event) => setLegacyReason(event.target.value)} />
        </label>
        <label>
          <input type="checkbox" checked={legacyConfirmed} onChange={(event) => setLegacyConfirmed(event.target.checked)} />
          Jeg bekræfter nedtagning af netop denne overgangsbiografi
        </label>
        <button type="button" disabled={!legacyReason.trim() || !legacyConfirmed || optaget} onClick={submitLegacyWithdrawal}>Bekræft nedtagning</button>
      </section> : null}

      {Object.entries(tilstande).map(([id, { konflikt }]) => {
        if (konflikt === undefined) return null;
        const post = records.find((r) => recordId(r) === id);
        return <section key={id} role="alert" aria-label="Stale konflikt">
          <h3>Tilstanden er ændret på serveren</h3>
          {post ? <div>{post.sourceLabel} — {post.recordLabel || post.citationLabel}</div> : null}
          <div>Din lokale tekst</div>
          <pre>{konflikt}</pre>
          <div>Seneste servertekst</div>
          <pre>{post?.text ?? ''}</pre>
          <button type="button" onClick={() => { void navigator.clipboard?.writeText?.(konflikt); }}>Kopiér lokal tekst</button>
          <button type="button" disabled={optaget} onClick={() => { void genindlaesKonflikt(id); }}>Genindlæs</button>
        </section>;
      })}
    </section>
  );
}
