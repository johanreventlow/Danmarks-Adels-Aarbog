import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import type { Change } from '../data/redaktionWrite';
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
};

type Conflict = {
  recordId: string;
  localText: string;
  serverText: string;
};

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

export function PersonNarrativeRecordEditor({ personId, onChange, fokus, onFokus }: Props) {
  const [read, setRead] = useState<PersonNarrativeRecordRead | null>(null);
  const [readPersonId, setReadPersonId] = useState<number | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState<string | null>(null);
  const [texts, setTexts] = useState<Record<string, string>>({});
  const [conflict, setConflict] = useState<Conflict | null>(null);
  // Poster, hvor skrivningen lykkedes, men genindlæsningen bagefter fejlede: den viste tekst, status og knapper er så
  // forældede og må ikke stå som aktuelle (#552). Nøgle = postens id (eller overgangsbiografiens reference).
  const [gemtMenIkkeGenlaest, setGemtMenIkkeGenlaest] = useState<Set<string>>(new Set());
  // Poster, der lige er gemt, og hvor genindlæsningen kører: neutral besked, ingen fejl og ingen afmontering (fokus bevares).
  const [henterIgen, setHenterIgen] = useState<Set<string>>(new Set());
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
      // En vellykket genindlæsning henter ALLE poster, så ingen post er længere forældet.
      setGemtMenIkkeGenlaest(new Set());
    }
    return next;
  }, [personId]);

  useEffect(() => {
    let current = true;
    setRead(null);
    setReadPersonId(null);
    setBusy(null);
    setTexts({});
    setGemtMenIkkeGenlaest(new Set());
    setHenterIgen(new Set());
    setConflict(null);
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
      && (texts[recordId(r)] ?? r.text).includes(fokus.klausul));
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
  }, [fokus, read, readPersonId, personId, records, texts, onFokus]);

  // Efter en gemt skrivning: hent igen. Fejler det, markeres posten, så den gamle visning skjules (skrivefejl er noget andet).
  const genlaesEfterGem = useCallback(async (noegle: string) => {
    setHenterIgen((c) => new Set(c).add(noegle));
    try {
      await load(); // rydder alle markeringer ved succes
    } catch {
      // Først nu er det en fejl: skrivningen er gemt, men visningen er forældet. »Hent igen« prøver på ny.
      if (currentPersonId.current === personId) setGemtMenIkkeGenlaest((c) => new Set(c).add(noegle));
    } finally {
      setHenterIgen((c) => { const n = new Set(c); n.delete(noegle); return n; });
    }
  }, [load, personId]);

  const submitRecord = useCallback(async (
    record: PersonNarrativeRecord,
    action: string,
    title: string,
    text?: string,
  ) => {
    const id = recordId(record);
    setBusy(id);
    setError(null);
    try {
      const committed = await onChange(changeForRecord(personId, record, action, text), title);
      if (currentPersonId.current !== personId) return;
      if (!committed) return;
      setTexts((current) => {
        const { [id]: _discarded, ...rest } = current;
        return rest;
      });
      setConflict(null);
      await genlaesEfterGem(id);
    } catch (e) {
      if (currentPersonId.current !== personId) return;
      const message = String((e as Error)?.message ?? e);
      if (message.includes('NARRATIVE_RECORD_STATE_STALE')) {
        const localText = text ?? texts[id] ?? record.text;
        try {
          const latest = await fetchPersonNarrativeRecords(personId);
          if (currentPersonId.current === personId) {
            setRead(latest);
            setReadPersonId(personId);
          }
          if (currentPersonId.current === personId) {
            const latestRecord = latest.records.find((candidate) => candidate.sourceId === record.sourceId && candidate.recordKey === record.recordKey);
            setConflict({ recordId: id, localText, serverText: latestRecord?.text ?? '' });
          }
        } catch (reloadError) {
          if (currentPersonId.current === personId) setError(String((reloadError as Error)?.message ?? reloadError));
        }
      } else {
        setError(message);
      }
    } finally {
      if (currentPersonId.current === personId) setBusy(null);
    }
  }, [genlaesEfterGem, onChange, personId, texts]);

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
    setBusy(legacyWithdrawal.legacyPublicationRef);
    setError(null);
    try {
      const committed = await onChange({
        art: 'narrativRecord',
        subjektType: 'person',
        subjektId: String(personId),
        payload: {
          action: 'withdraw_legacy',
          legacyPublicationRef: legacyWithdrawal.legacyPublicationRef,
          expectedStateSha256: legacyWithdrawal.stateSha256,
          begrundelse: legacyReason.trim(),
        },
      }, 'Tag biografi ned');
      if (currentPersonId.current !== personId) return;
      if (!committed) return;
      const ref = legacyWithdrawal.legacyPublicationRef;
      setLegacyWithdrawal(null);
      await genlaesEfterGem(ref);
    } catch (e) {
      if (currentPersonId.current === personId) setError(String((e as Error)?.message ?? e));
    } finally {
      if (currentPersonId.current === personId) setBusy(null);
    }
  };

  const copyLocalText = () => {
    if (conflict) void navigator.clipboard?.writeText?.(conflict.localText);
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
        const text = texts[id] ?? record.text;
        const editable = record.allowedActions.some((action) =>
          action === 'create_draft' || action === 'save_draft' || action === 'publish_revision',
        );
        const isBusy = busy === id;
        if (gemtMenIkkeGenlaest.has(id)) return <article key={id} aria-label={`${record.sourceLabel} — ${record.recordLabel || record.citationLabel}`}>
          <h3>{record.recordLabel || record.citationLabel}</h3>
          <div role="alert">Gemt, men kunne ikke genindlæses. Teksten og status ovenfor kan være forældede, så de er skjult.</div>
          <button type="button" disabled={isBusy} onClick={() => { void genlaesEfterGem(id); }}>Hent igen</button>
        </article>;
        return (
          <article key={id} aria-label={`${record.sourceLabel} — ${record.recordLabel || record.citationLabel}`}>
            <h3>{record.recordLabel || record.citationLabel}</h3>
            {henterIgen.has(id) ? <div>Gemt. Henter igen …</div> : null}
            <div>{record.sourceLabel}</div>
            <div>{record.citationLabel}</div>
            <div>{statusLabel[record.status]}</div>
            {overviewNote(overview.get(record.sourceId))}
            {record.blockingReason ? <div role="status">{record.blockingReason}</div> : null}
            {editable ? (
              <textarea
                ref={fokusRef(`post:${id}`)}
                aria-label={`Tekst for ${record.recordLabel || record.citationLabel}`}
                value={text}
                onChange={(event) => setTexts((current) => ({ ...current, [id]: event.target.value }))}
              />
            ) : record.text ? <p ref={fokusRef(`post:${id}`)}>{record.text}</p> : null}
            {record.status === 'published' && record.allowedActions.includes('publish_revision') && text !== record.text ? <section aria-label="Publiceringskonsekvens">
              <div>Før publicering</div>
              <pre>{record.text}</pre>
              <div>Efter publicering</div>
              <pre>{text}</pre>
            </section> : null}
            <div>
              {record.allowedActions.includes('create_draft') ? <button type="button" disabled={isBusy} onClick={() => submitRecord(record, 'create_draft', 'Opret kladde', text)}>Opret kladde</button> : null}
              {record.allowedActions.includes('save_draft') ? <button type="button" disabled={isBusy} onClick={() => submitRecord(record, 'save_draft', 'Gem kladde', text)}>Gem kladde</button> : null}
              {record.allowedActions.includes('discard_draft') ? <button type="button" disabled={isBusy} onClick={() => submitRecord(record, 'discard_draft', 'Kassér kladde')}>Kassér kladde</button> : null}
              {record.allowedActions.includes('publish') ? <button type="button" disabled={isBusy} onClick={() => submitRecord(record, 'publish', 'Publicér')}>Publicér</button> : null}
              {record.allowedActions.includes('publish_revision') ? <button type="button" disabled={isBusy} onClick={() => submitRecord(record, 'publish_revision', 'Publicér ændring', text)}>Publicér ændring</button> : null}
              {record.allowedActions.includes('revalidate') ? <button type="button" disabled={isBusy} onClick={() => submitRecord(record, 'revalidate', 'Genvalidér publicering')}>Genvalidér publicering</button> : null}
              {record.allowedActions.includes('withdraw') ? <button type="button" disabled={isBusy} onClick={() => submitRecord(record, 'withdraw', 'Træk publicering tilbage')}>Træk publicering tilbage</button> : null}
            </div>
          </article>
        );
      })}

      {read.legacyPublications.length ? <section aria-label="Overgangsdata">
        <h3>Overgangsdata — kildepost ikke fastlagt</h3>
        {read.legacyPublications.map((legacy) => (
          gemtMenIkkeGenlaest.has(legacy.legacyPublicationRef) ? <article key={legacy.legacyPublicationRef} aria-label="Overgangsbiografi">
            <div role="alert">Gemt, men kunne ikke genindlæses. Biografien og dens status er skjult, fordi de kan være forældede.</div>
            <button type="button" onClick={() => { void genlaesEfterGem(legacy.legacyPublicationRef); }}>Hent igen</button>
          </article> : <article key={legacy.legacyPublicationRef} aria-label="Overgangsbiografi">
            {henterIgen.has(legacy.legacyPublicationRef) ? <div>Gemt. Henter igen …</div> : null}
            <p ref={fokusRef(`legacy:${legacy.legacyPublicationRef}`)}>{legacy.text}</p>
            {overviewNote(overviewNarratives.get(legacy.narrativeId))}
            <div>{legacy.status === 'legacy_active' ? 'Aktiv overgangsbiografi' : 'Tilbagetrukket overgangsbiografi'}</div>
            {legacy.blockingReason ? <div role="status">{legacy.blockingReason}</div> : null}
            {legacy.allowedActions.includes('withdraw_legacy') ? <button type="button" disabled={busy === legacy.legacyPublicationRef} onClick={() => openLegacyWithdrawal(legacy)}>Tag biografi ned</button> : null}
          </article>
        ))}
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
        <button type="button" disabled={!legacyReason.trim() || !legacyConfirmed || busy === legacyWithdrawal.legacyPublicationRef} onClick={submitLegacyWithdrawal}>Bekræft nedtagning</button>
      </section> : null}

      {conflict ? <section role="alert" aria-label="Stale konflikt">
        <h3>Tilstanden er ændret på serveren</h3>
        <div>Din lokale tekst</div>
        <pre>{conflict.localText}</pre>
        <div>Seneste servertekst</div>
        <pre>{conflict.serverText}</pre>
        <button type="button" onClick={copyLocalText}>Kopiér lokal tekst</button>
        <button type="button" onClick={() => {
          const conflictRecordId = conflict.recordId;
          setTexts((current) => {
            const { [conflictRecordId]: _discarded, ...rest } = current;
            return rest;
          });
          setConflict(null);
          void load().catch((e) => setError(String((e as Error)?.message ?? e)));
        }}>Genindlæs</button>
      </section> : null}
    </section>
  );
}
