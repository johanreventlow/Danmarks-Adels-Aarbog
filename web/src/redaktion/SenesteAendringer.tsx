// »Seneste ændringer« på Overblik (#552, etape 3): de seneste gemte handlinger på tværs af alle poster. Tekst, valg og
// fortrydelse er de samme som i postens egen historik.
import { useCallback, useEffect, useRef, useState } from 'react';
import { historikTekst, UDEN_NAVN } from '@daa/core';
import { FortrydHandling, linkKnap } from '../components/FortrydHandling';
import type { useFortryd } from '../components/useFortryd';
import { formatTidspunkt } from '../data/format';
import { hentSenesteAendringer, type AndenPost, type SenesteRaekke } from '../data/historik';
import { Link } from '../Link';
import { T } from '../theme';
import { useSmalSkaerm } from '../useSmalSkaerm';
import { postSti } from './adresse';

const VIST = 5; // poster nævnt på en række
const ANDEN: Record<AndenPost['type'], string> = { family: 'En familie', source: 'En kilde', coat_of_arms: 'Et våben', lineage: 'En linje', slaegt: 'En slægt' };
const dim = { fontSize: 12.5, color: T.inkMuted } as const;

/** Siderne af handlinger, eller af én handlings ændringer (`noegle`). Efter en ny `revision` hentes lige så mange sider igen. */
function useSeneste(revision: number, noegle?: string) {
  const [liste, setListe] = useState<{ raekker: SenesteRaekke[]; naeste: number | null } | null>(null);
  const [fejl, setFejl] = useState(false);
  const [henter, setHenter] = useState(false);
  const gen = useRef(0); // kun svar til den nyeste hentning må vises
  const sider = useRef(1);
  // En handling, der har fået flere ændringer imens, kan komme igen på næste side.
  const id = useCallback((r: SenesteRaekke) => (noegle ? r.saet.id : r.noegle), [noegle]);
  const hent = useCallback(async (foer: SenesteRaekke[], fra: number | null, antal: number) => {
    const min = ++gen.current;
    setHenter(true);
    try {
      let raekker = foer;
      let naeste = fra;
      for (let side = 0; side < antal; side++) {
        const svar = await hentSenesteAendringer({ foerId: naeste, noegle });
        if (min !== gen.current) return;
        const kendte = new Set(raekker.map(id));
        raekker = [...raekker, ...svar.raekker.filter((r) => !kendte.has(id(r)))];
        naeste = svar.naeste_foer_id;
        if (naeste === null) break;
      }
      if (foer.length) sider.current += 1;
      setListe({ raekker, naeste });
      setFejl(false);
    } catch (e) {
      if (min !== gen.current) return;
      console.warn('[overblik] de seneste ændringer kunne ikke hentes:', e);
      setFejl(true);
    } finally {
      if (min === gen.current) setHenter(false);
    }
  }, [id, noegle]);
  const hentIgen = useCallback(() => { void hent([], null, sider.current); }, [hent]);
  useEffect(() => {
    hentIgen();
    // gen er en tæller, ikke et DOM-element: den nyeste værdi er netop den, der skal tælles op.
    // eslint-disable-next-line react-hooks/exhaustive-deps
    return () => { gen.current++; };
  }, [hentIgen, revision]);
  return { liste, fejl, henter, hentIgen, visFlere: () => { if (liste?.naeste != null) void hent(liste.raekker, liste.naeste, 1); } };
}

/** En persons leveår fra personlisten: databasens svar har kun navnet, og navnebrødre ligner ellers hinanden (R40-13). */
export type AarFor = (personId: number) => string | undefined;

function Poster({ r, aarFor }: { r: SenesteRaekke; aarFor: AarFor }) {
  const { poster, antal_poster: antal } = r.saet;
  const samlet = useSmalSkaerm(); // på en telefon åbnes den samlede personside (R40-11)
  // databasen navngiver kun poster, der findes, så de kan altid åbnes
  const dele = [
    ...poster.map((p) => ({ noegle: `${p.type}:${p.id}`, tekst: p.navn ?? UDEN_NAVN, aar: p.type === 'person' ? aarFor(p.id) : undefined, sti: postSti(p.type, p.id, samlet) })),
    ...r.andre_poster.map((p) => ({ noegle: `${p.type}:${p.id}`, tekst: ANDEN[p.type], aar: undefined, sti: p.findes ? postSti(p.type, p.id) : null })),
  ];
  if (!dele.length) return null;
  const flere = Math.max(antal - poster.length, 0) + Math.max(dele.length - VIST, 0);
  return (
    <div style={{ fontSize: 13.5 }}>
      {dele.slice(0, VIST).map((d, i) => (
        <span key={d.noegle}>{i > 0 && ', '}{d.sti ? <Link href={d.sti} style={{ fontWeight: 600, color: T.bordeaux }}>{d.tekst}{d.aar && <span style={{ fontWeight: 400, color: T.inkMuted }}> {d.aar}</span>}</Link> : d.tekst}</span>
      ))}
      {flere > 0 && ` og ${flere} mere`}
    </div>
  );
}

type Handling = { optaget: boolean; busyId: number | null; konfliktId: number | null; start: (r: SenesteRaekke, force: boolean) => void; annuller: () => void };

function Raekke({ r, revision, h, aarFor }: { r: SenesteRaekke; revision: number; h: Handling; aarFor: AarFor }) {
  const [aaben, setAaben] = useState(false);
  const { overskrift, linjer, flere } = historikTekst(r.saet);
  const samlet = r.antal > 1;
  return (
    <li data-testid="seneste-raekke" style={{ padding: '10px 0', borderBottom: `1px solid ${T.line}` }}>
      <div style={{ opacity: r.saet.reverteret_af !== null && !samlet ? 0.6 : 1 }}>
        <Poster r={r} aarFor={aarFor} />
        <div style={{ fontSize: 14, color: T.ink }}>{samlet ? `${r.antal} ændringer i samme handling` : overskrift}</div>
        {!samlet && linjer.map((l, i) => <div key={i} style={{ fontSize: 13, color: T.ink }}>{l}</div>)}
        {!samlet && flere > 0 && <div style={dim}>+ {flere} {flere === 1 ? 'ændring' : 'ændringer'} mere</div>}
        <div style={{ ...dim, marginTop: 3 }}>{r.saet.aktoer ?? 'ukendt'} · {formatTidspunkt(r.saet.tidspunkt)}</div>
      </div>
      {samlet ? (
        <>
          {r.antal_fortrudt > 0 && <div style={dim}>{r.antal_fortrudt} af {r.antal} fortrudt</div>}
          <button type="button" aria-expanded={aaben} onClick={() => setAaben((v) => !v)} style={{ ...linkKnap, marginTop: 5, color: T.bordeaux }}>{aaben ? 'Skjul ændringerne' : 'Vis ændringerne'}</button>
          {aaben && <div style={{ marginLeft: 14 }}><Liste revision={revision} noegle={r.noegle} h={h} aarFor={aarFor} /></div>}
        </>
      ) : <FortrydHandling s={r.saet} optaget={h.optaget} busy={h.busyId === r.saet.id} konflikt={h.konfliktId === r.saet.id} onFortryd={(force) => h.start(r, force)} onAnnuller={h.annuller} />}
    </li>
  );
}

function Liste({ revision, noegle, h, aarFor }: { revision: number; noegle?: string; h: Handling; aarFor: AarFor }) {
  const { liste, fejl, henter, hentIgen, visFlere } = useSeneste(revision, noegle);
  return (
    <>
      {fejl && <div role="alert" style={{ fontSize: 13.5, color: T.danger }}>Kunne ikke hentes. <button type="button" disabled={henter} onClick={hentIgen}>Prøv igen</button></div>}
      {!liste && !fejl && <div role="status" style={dim}>Henter…</div>}
      {liste && !liste.raekker.length && !fejl && <div style={{ fontSize: 14, color: T.inkMuted }}>Ingen ændringer endnu.</div>}
      {/* En udfoldet ændring er én ændring, også når databasens antal gælder hele handlingen. */}
      {liste && <ul style={{ listStyle: 'none', margin: 0, padding: 0 }}>{liste.raekker.map((r) => <Raekke key={noegle ? r.saet.id : r.noegle} r={noegle ? { ...r, antal: 1 } : r} revision={revision} h={h} aarFor={aarFor} />)}</ul>}
      {liste?.naeste != null && <button type="button" disabled={henter} onClick={visFlere} style={{ ...linkKnap, marginTop: 10, color: T.bordeaux }}>{henter ? 'Henter…' : noegle ? 'Vis flere' : 'Vis ældre'}</button>}
    </>
  );
}

export function SenesteAendringer({ revision, aarFor, fortryd }: { revision: number; aarFor: AarFor; fortryd: ReturnType<typeof useFortryd>['fortryd'] }) {
  const [busyId, setBusyId] = useState<number | null>(null);
  const [konfliktId, setKonfliktId] = useState<number | null>(null);
  const start = async (r: SenesteRaekke, force: boolean) => {
    if (busyId !== null) return;
    setKonfliktId(null);
    setBusyId(r.saet.id);
    const udfald = await fortryd(r.saet, null, force);
    setBusyId(null);
    if (udfald === 'konflikt') setKonfliktId(r.saet.id);
  };
  return (
    <>
      <Liste revision={revision} aarFor={aarFor} h={{ optaget: busyId !== null, busyId, konfliktId, start: (r, force) => void start(r, force), annuller: () => setKonfliktId(null) }} />
      <p style={{ ...dim, margin: '12px 0 0', lineHeight: 1.5 }}>
        Kun ændringer, der er gemt med en knap siden 25. december 2026, er med. Ændringer fra appen kommer med, når den nye app er installeret. Alt andet står i historikken på den enkelte post.
      </p>
    </>
  );
}
