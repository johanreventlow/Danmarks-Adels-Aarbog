import { useEffect, useRef, useState } from 'react';
import { PERSONA_STATUS } from '../redaktion/adresse';
import { fetchRedaktionPersoner, type RedPerson } from '../data/redaktionRead';
import { describeCall } from '../data/redaktionWrite';
import {
  buildSourcePersonaDecisionCall, decideSourcePersona, fetchSourcePersonaDetail, fetchSourcePersonaHistory, fetchSourcePersonaQueue,
  type SourcePersonaAction, type SourcePersonaDetail, type SourcePersonaHistoryRow, type SourcePersonaQueueRow,
} from '../data/sourcePersona';
import { forladSikkert, useMeldGemt, useUgemt } from '../data/ugemt';
import { T } from '../theme';

const PAGE_SIZE = 50;
// Køen sorteres inden for siden efter maskinens bedste tier; uden kandidat sidst.
const TIER: Record<string, number> = { auto: 0, review: 1, none: 2 };

function sourceIdFromInput(value: string): number | null {
  const parsed = Number(value);
  return Number.isSafeInteger(parsed) && parsed > 0 ? parsed : null;
}

// Dansk tekst for en afgørelse: (udført, hvad der ville ske).
const AFGOERELSE_TEKST: Record<SourcePersonaAction, [string, string]> = {
  same: ['Kildepersonen er koblet til en person', 'koble kildepersonen til en person'],
  different: ['Kildepersonen er markeret som en anden person', 'markere kildepersonen som en anden person'],
  unresolved: ['Kildepersonen er markeret som uafklaret', 'markere kildepersonen som uafklaret'],
  new_person_needed: ['Kildepersonen er markeret som »ny person nødvendig«', 'markere, at kildepersonen kræver en ny person'],
};

// Denne flade behandler kildepersoner; den viser eller muterer aldrig den
// offentlige personprojektion. Et menneske vælger kun "samme" efter at have
// åbnet og set mindst én ordret kildemention.
// dryRun (øvetilstand, #552): en afgørelse sendes aldrig; kvitteringen siger, hvad der ville ske, og begrundelse og valg
// bliver stående. onKvittering viser kvitteringen (slags, udført tekst, »ville«-tekst, teknisk).
export function KildepersonaKo({ role, dryRun, onKvittering, onBegynd, filter = 'proposed', onFilter }: {
  role?: string;
  dryRun: boolean;
  onBegynd?: () => void; // en ny skrivning rydder den forrige kvittering
  onKvittering?: (slags: 'gemt' | 'oevelse', udfoert: string, villeGoere: string, teknisk: string) => void;
  filter?: string; // status fra adressen; onFilter kaldes først, når der er svaret ja til at forlade det skrevne
  onFilter?: (status: string) => void;
}) {
  const [rows, setRows] = useState<SourcePersonaQueueRow[]>([]);
  const [status, setStatus] = useState(filter);
  useEffect(() => setStatus(filter), [filter]);
  const [mentionRole, setMentionRole] = useState('');
  const [sourceIdInput, setSourceIdInput] = useState('');
  const [hasMore, setHasMore] = useState(false);
  const [error, setError] = useState('');
  const [busy, setBusy] = useState<string | null>(null);
  const [detail, setDetail] = useState<SourcePersonaDetail | null>(null);
  const [candidates, setCandidates] = useState<RedPerson[]>([]);
  const [pickedPersonId, setPickedPersonId] = useState('');
  const [note, setNote] = useState('');
  const [history, setHistory] = useState<SourcePersonaHistoryRow[]>([]);
  const [personFilter, setPersonFilter] = useState('');
  // Løbenummer for kildegrundlags-opslag: kun svaret på det SENEST valgte opslag må vises,
  // ellers kan et langsomt svar for en tidligere persona overskrive panelet (og dens knapper).
  const evidenceRequest = useRef(0);
  const sourceId = sourceIdFromInput(sourceIdInput);

  const noegle = `kildepersona:${detail?.persona.sourcePersonaId ?? ''}`;
  const meldGemt = useMeldGemt();
  useUgemt({
    noegle, navn: `Begrundelse: ${detail?.persona.personaKey ?? ''}`, tekst: note, aendret: !!detail && (!!note.trim() || !!pickedPersonId),
    nulstil: () => { setNote(''); setPickedPersonId(''); },
  });
  // Et andet filter eller en anden kildeperson lukker kildegrundlaget med begrundelsen, så der spørges først.
  const skift = (fortsaet: () => void) => forladSikkert(fortsaet, 'kildepersona');

  // Kun svaret på den seneste hentning af køen må vises, ellers kan et gammelt filter overskrive det nye.
  const koeRequest = useRef(0);
  const load = async (cursor: string | null = null, append = false) => {
    const request = ++koeRequest.current;
    try {
      setError('');
      const page = await fetchSourcePersonaQueue(status, sourceId, cursor, mentionRole || null);
      if (request !== koeRequest.current) return;
      setRows((previous) => append ? [...previous, ...page] : page);
      setHasMore(page.length === PAGE_SIZE);
    } catch (e) {
      if (request === koeRequest.current) setError(String(e instanceof Error ? e.message : e));
    }
  };
  const seneste = useRef(load); // med det filter, der er valgt nu
  useEffect(() => { seneste.current = load; });

  useEffect(() => {
    if (role !== 'redaktion') return;
    evidenceRequest.current++;   // et udestående opslag hører til den gamle kø
    setDetail(null);
    setCandidates([]);
    setPickedPersonId('');
    setNote('');
    void load();
  }, [role, status, sourceIdInput, mentionRole]);

  if (role !== 'redaktion') return <div style={{ padding: 24 }}>Kun redaktionen kan se kildepersonaer.</div>;

  const showEvidence = async (row: SourcePersonaQueueRow) => {
    const request = ++evidenceRequest.current;
    try {
      setError('');
      setDetail(null);
      const [loadedDetail, loadedCandidates, loadedHistory] = await Promise.all([
        fetchSourcePersonaDetail(row.sourcePersonaId), fetchRedaktionPersoner(), fetchSourcePersonaHistory(row.sourcePersonaId),
      ]);
      if (request !== evidenceRequest.current) return;
      setDetail(loadedDetail);
      setCandidates(loadedCandidates);
      setHistory(loadedHistory);
      setPersonFilter('');
      setPickedPersonId('');
      setNote('');
    } catch (e) {
      if (request === evidenceRequest.current) setError(String(e instanceof Error ? e.message : e));
    }
  };

  const decide = async (
    row: SourcePersonaQueueRow, action: SourcePersonaAction,
    personId: number | null = null, candidate: { candidateId: string; runId: string } | null = null,
    noteSuffix = '',
  ) => {
    if (!detail || detail.persona.sourcePersonaId !== row.sourcePersonaId || !detail.mentions.length) {
      setError('Åbn først den ordrette kildevisning; uden synligt grundlag må der ikke afgøres.');
      return;
    }
    const target = action === 'same' ? (personId ?? sourceIdFromInput(pickedPersonId)) : null;
    if (action === 'same' && target === null) {
      setError('Vælg en kanonisk kandidat før samme-afgørelsen.');
      return;
    }
    if (!note.trim()) {
      setError('Skriv en begrundelse med det synlige kildegrundlag.');
      return;
    }
    const tekst = `${note.trim()}${noteSuffix}`;
    onBegynd?.();
    setError(''); // en gammel fejl står ikke ved siden af den nye kvittering
    const [udfoert, villeGoere] = AFGOERELSE_TEKST[action];
    if (dryRun) {
      const call = buildSourcePersonaDecisionCall(row.sourcePersonaId, row.version, action, target, tekst, candidate);
      onKvittering?.('oevelse', udfoert, villeGoere, call ? describeCall(call) : '');
      return;
    }
    setBusy(row.sourcePersonaId);
    const { current: evidens } = evidenceRequest;
    try {
      await decideSourcePersona(row.sourcePersonaId, row.version, action, target, tekst, candidate);
      onKvittering?.('gemt', udfoert, villeGoere, '');
      // Er en anden kildeperson åbnet imens, bliver dens kildegrundlag og begrundelse stående.
      if (evidens === evidenceRequest.current) {
        setDetail(null);
        setCandidates([]);
        setHistory([]);
        setPickedPersonId('');
        setNote('');
      }
      meldGemt(noegle);
      await seneste.current();
    } catch (e) {
      const om = evidens === evidenceRequest.current ? '' : `${row.personaKey}: `;
      setError(om + String(e instanceof Error ? e.message : e));
    } finally {
      setBusy((nu) => (nu === row.sourcePersonaId ? null : nu));
    }
  };

  const shown = [...rows].sort((a, b) => (TIER[a.bestTier ?? ''] ?? 3) - (TIER[b.bestTier ?? ''] ?? 3));

  return <section style={{ padding: 24, maxWidth: 920 }}>
    <h1 style={{ marginTop: 0 }}>Kildepersonaer</h1>
    <p>Forekomster i en bogkilde. En afgørelse ændrer ikke den offentlige visning og er altid versionskontrolleret.</p>
    <div style={{ display: 'flex', gap: 12, flexWrap: 'wrap' }}>
      <label>Status <select value={status} onChange={(e) => { const { value } = e.target; skift(() => { setStatus(value); onFilter?.(value); }); }}>
        {PERSONA_STATUS.map((item) => <option key={item}>{item}</option>)}
      </select></label>
      <label>Rolle <select value={mentionRole} onChange={(e) => { const { value } = e.target; skift(() => setMentionRole(value)); }}>
        <option value="">alle</option><option value="primary">hovedperson</option><option value="spouse">ægtefælle</option>
      </select></label>
      <label>Kilde-id <input value={sourceIdInput} inputMode="numeric" onChange={(e) => { const { value } = e.target; skift(() => setSourceIdInput(value)); }} /></label>
    </div>
    {error && <p role="alert" style={{ color: T.danger }}>{error}</p>}
    {shown.map((row) => <article key={row.sourcePersonaId} style={{ marginTop: 12, padding: 12, border: '1px solid #cabfa9', borderRadius: 8 }}>
      <strong>{row.personaKey}</strong> · kilde {row.sourceId} · {row.mentionCount} omtaler · v{row.version}
      {' · '}{row.bestTier ?? 'ingen kandidat'}{row.reason === 'new_person_needed' ? ' · ny person nødvendig' : ''}
      {row.reason === 'duplicate_unresolved' ? ' · dublet uafklaret' : ''}
      {row.reason === 'ikke en person' ? ' · ikke en person' : ''}
      <div style={{ marginTop: 8, display: 'flex', gap: 8 }}>
        <button disabled={busy === row.sourcePersonaId} onClick={() => skift(() => void showEvidence(row))}>Vis kildegrundlag</button>
        <button disabled={busy === row.sourcePersonaId} onClick={() => void decide(row, 'same')}>Samme person</button>
        <button disabled={busy === row.sourcePersonaId} onClick={() => void decide(row, 'different')}>Forskellig</button>
        <button disabled={busy === row.sourcePersonaId} onClick={() => void decide(row, 'unresolved')}>Uafklaret</button>
        <button disabled={busy === row.sourcePersonaId} onClick={() => void decide(row, 'new_person_needed')}>Ny person nødvendig</button>
      </div>
    </article>)}
    {hasMore && <button style={{ marginTop: 12 }} onClick={() => void load(rows[rows.length - 1]?.sourcePersonaId ?? null, true)}>Hent næste side</button>}
    {detail && <aside style={{ marginTop: 16, padding: 12, background: T.surfaceGround, borderRadius: 8 }}>
      {detail.familyContext && <div>ægtefælle nr. {detail.familyContext.marriageOrdinal} i {detail.familyContext.principalRecordKey}</div>}
      {detail.reviewReason && <div role="status" style={{ fontWeight: 600 }}>{{
        context_unavailable: 'Hovedpersonens identitet eller ægteskab er ikke entydigt',
        principal_no_family: 'Hovedpersonen har ingen familie i databasen',
        partner_is_candidate: 'Partneren er kandidat nr. 1 (undtagelse fra arket)',
        partner_not_candidate: 'Hovedpersonens partner er ikke blandt kandidaterne',
      }[detail.reviewReason]}</div>}
      {detail.principalPartners.length > 0 && <div style={{ marginTop: 8 }}>
        <strong>Hovedpersonens partnere i databasen</strong>
        {detail.principalPartners.map((p) => <div key={`${p.familyId}-${p.personId}`} style={{ marginTop: 4 }}>
          {p.name} · #{p.personId} · {p.born ?? '?'}–{p.died ?? '?'} · familie {p.familyId} nr. {p.ordinal ?? '?'}
          {p.konfidens.length > 0 ? ` · ${p.konfidens.join(', ')}` : ''}
          {' '}<button disabled={busy === detail.persona.sourcePersonaId}
            onClick={() => { const r = rows.find((x) => x.sourcePersonaId === detail.persona.sourcePersonaId);
              if (r) void decide(r, 'same', p.personId, null, ` (partner i familie ${p.familyId})`); }}>
            Samme som denne partner</button>
        </div>)}
      </div>}
      <strong>Kildegrundlag for {detail.persona.personaKey}</strong> <span style={{ fontSize: 12 }}>(ordret)</span>
      {detail.mentions.map((mention, index) => <div key={index} style={{ marginTop: 8 }}>
        <q>{mention.verbatimText}</q> · s. {mention.pageFrom}{mention.pageTo !== mention.pageFrom ? `–${mention.pageTo}` : ''}
        {mention.textVersions.map((version) => <div key={version.version} style={{ fontSize: 12 }}>tekst v{version.version}: {version.verbatimText}</div>)}
      </div>)}
      {detail.interpretations.map((interpretation, index) => <div key={index} style={{ marginTop: 8, fontSize: 12 }}>
        Fortolkning: {interpretation.predicate} · {interpretation.status} · sikkerhed {interpretation.confidence}
      </div>)}
        {detail.candidates.length ? <div style={{ marginTop: 12 }}>
          <strong>Maskinens kandidater</strong>
          {detail.candidates.map((c) => {
            const kollision = detail.collisions.find((k) => k.personId === c.personId);
            return <div key={c.candidateId} style={{ marginTop: 6, padding: 8, border: '1px solid #cabfa9', borderRadius: 6 }}>
              {c.rank}. {c.personName} · #{c.personId} · {c.born ?? '?'}–{c.died ?? '?'} · score {c.score} · {c.tier} · [{c.signals.join(', ')}]
              {(c.titles.length > 0 || c.ownPostKey || c.familyId != null) && <div style={{ fontSize: 12 }}>
                {[c.titles.join(', ') || null, c.ownPostKey ? `egen post ${c.ownPostKey}` : null,
                  c.familyId != null ? `familie ${c.familyId} nr. ${c.ordinal ?? '?'}` : null].filter(Boolean).join(' · ')}
              </div>}
              {kollision && <div role="note" style={{ color: '#8a5a00', fontSize: 12 }}>Obs: allerede accepteret for {kollision.personaKey}</div>}
              <div><button disabled={busy === detail.persona.sourcePersonaId}
                onClick={() => { const r = rows.find((x) => x.sourcePersonaId === detail.persona.sourcePersonaId); if (r) void decide(r, 'same', c.personId, { candidateId: c.candidateId, runId: c.runId }); }}>
                Samme som kandidat {c.rank}</button></div>
            </div>;
          })}
        </div> : <p style={{ fontSize: 12 }}>Ingen kandidater fra generatoren.</p>}
        {history.length > 0 && <div style={{ marginTop: 12, fontSize: 12 }}>
          <strong>Historik</strong>
          {history.map((h) => <div key={h.version}>v{h.version} · {h.decisionStatus}{h.canonicalPersonId ? ` · #${h.canonicalPersonId}` : ''} · {h.basis ?? 'migration'}{h.candidateId ? ' · kandidat fulgt' : ''}{h.reason === 'new_person_needed' ? ' · ny person nødvendig' : ''}{h.reason === 'ikke en person' ? ' · ikke en person' : ''} · {h.decidedByName ?? ''}</div>)}
        </div>}
      <fieldset disabled={busy === detail.persona.sourcePersonaId} style={{ border: 0, padding: 0, margin: '12px 0 0', minWidth: 0, display: 'grid', gap: 8 }}>
        <label>Søg person <input aria-label="Søg person" value={personFilter} onChange={(e) => setPersonFilter(e.target.value)} /></label>
        <label>Kanonisk kandidat <select value={pickedPersonId} onChange={(e) => setPickedPersonId(e.target.value)}>
          <option value="">Vælg kun ved “samme”</option>
          {candidates.filter((p) => !personFilter.trim() || p.navn.toLowerCase().includes(personFilter.trim().toLowerCase()) || String(p.id) === personFilter.trim())
            .slice(0, 50).map((candidate) => <option key={candidate.id} value={candidate.id}>{candidate.navn} · #{candidate.id} · {candidate.aar}</option>)}
        </select></label>
        <label>Begrundelse <textarea value={note} onChange={(e) => setNote(e.target.value)} /></label>
      </fieldset>
    </aside>}
    {!rows.length && !error && <p>Ingen forekomster i denne kø.</p>}
  </section>;
}
