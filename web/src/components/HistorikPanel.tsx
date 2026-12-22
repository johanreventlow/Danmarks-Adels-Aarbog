// Ændringshistorikken for én post i almindeligt dansk (#552), med »Fortryd«. Panelet henter selv sin liste (`red_historik`)
// men skriver aldrig selv: fortrydelsen går gennem `useFortryd`. 'konflikt' er B9-divergensen (»nyere ændring rører samme
// data«) og vises som et eksplicit valg om tvang; tavs overskrivning findes ikke.
import { useEffect, useRef, useState } from 'react';
import { fortrydValg, historikTekst, type HistorikSaet } from '@daa/core';
import { T } from '../theme';
import { formatTidspunkt } from '../data/format';
import { hentHistorik, type HistorikType } from '../data/historik';
import { oversaetFejl } from '../data/redaktionWrite';
import type { useFortryd } from './useFortryd';

/** Nyeste først; et sæt, der allerede står der, lægges ikke til igen. */
function laegTil(foer: HistorikSaet[], nye: HistorikSaet[]): HistorikSaet[] {
  const kendte = new Set(foer.map((s) => s.id));
  return [...foer, ...nye.filter((s) => !kendte.has(s.id))];
}

const fejlTekst = (e: unknown) => oversaetFejl(String((e as Error)?.message ?? e));
const linkKnap: React.CSSProperties = { fontSize: 12, fontWeight: 600, cursor: 'pointer', border: 0, background: 'transparent', padding: 0 };

export function HistorikPanel({ type, id, revision, travl = false, fortryd }: {
  type: HistorikType;
  id: string;
  /** Tæller op efter hver skrivning: listen hentes igen, uden at de viste rækker forsvinder imens. */
  revision: number;
  travl?: boolean;
  /** Panelet behøver den ikke selv: i øvetilstand skrives intet, så revision tæller ikke op. */
  dryRun?: boolean;
  fortryd: ReturnType<typeof useFortryd>['fortryd'];
}) {
  const noegle = `${type}:${id}`;
  const [liste, setListe] = useState<{ noegle: string; saet: HistorikSaet[]; naeste: number | null } | null>(null);
  const [fejl, setFejl] = useState<{ noegle: string; tekst: string } | null>(null);
  const [konfliktId, setKonfliktId] = useState<number | null>(null);
  const [busyId, setBusyId] = useState<number | null>(null);
  const [henterAeldre, setHenterAeldre] = useState(false);
  // Mens listen hentes igen, er »Vis ældre« spærret: dens markør hører til den gamle liste.
  const [genhenter, setGenhenter] = useState(false);
  // Kun svar til den nyeste hentning for den viste post må sætte state: ellers kunne en forrige posts historik (og dens
  // »Fortryd«) lande her (review 37 W2).
  const gen = useRef(0);
  const sider = useRef({ noegle, antal: 1 });
  if (sider.current.noegle !== noegle) sider.current = { noegle, antal: 1 };
  const noegleRef = useRef(noegle);
  noegleRef.current = noegle;

  useEffect(() => { setKonfliktId(null); setBusyId(null); setFejl(null); }, [noegle]);
  useEffect(() => {
    const min = ++gen.current;
    setHenterAeldre(false);
    setGenhenter(true);
    (async () => {
      let saet: HistorikSaet[] = [];
      let naeste: number | null = null;
      // Lige så mange sider, som der var vist.
      for (let side = 0; side < sider.current.antal; side++) {
        const svar: Awaited<ReturnType<typeof hentHistorik>> = await hentHistorik(type, id, naeste);
        if (min !== gen.current) return;
        saet = laegTil(saet, svar.saet);
        naeste = svar.naeste_foer_id;
        if (naeste === null) break;
      }
      setListe({ noegle, saet, naeste });
      setFejl(null);
      // Et åbent konfliktvalg bliver stående: det forsvinder selv, hvis sættet ikke længere kan fortrydes.
    })().catch((e) => { if (min === gen.current) setFejl({ noegle, tekst: fejlTekst(e) }); })
      .finally(() => { if (min === gen.current) setGenhenter(false); });
    // gen er en tæller, ikke et DOM-element: den nyeste værdi er netop den, der skal tælles op.
    // eslint-disable-next-line react-hooks/exhaustive-deps
    return () => { gen.current++; };
  // type og id indgår i noegle.
  // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [noegle, revision]);

  const vist = liste?.noegle === noegle ? liste : null;
  const vistFejl = fejl?.noegle === noegle ? fejl.tekst : '';
  const optaget = travl || busyId !== null;

  async function visAeldre() {
    if (!vist || vist.naeste === null || henterAeldre || genhenter) return;
    const min = gen.current;
    setHenterAeldre(true);
    try {
      const svar = await hentHistorik(type, id, vist.naeste);
      if (min !== gen.current) return;
      sider.current.antal += 1;
      setListe({ noegle, saet: laegTil(vist.saet, svar.saet), naeste: svar.naeste_foer_id });
      setFejl(null);
    } catch (e) {
      if (min === gen.current) setFejl({ noegle, tekst: fejlTekst(e) });
    } finally {
      if (min === gen.current) setHenterAeldre(false);
    }
  }

  async function start(s: HistorikSaet, force: boolean) {
    if (optaget) return;
    setKonfliktId(null);
    setBusyId(s.id);
    const udfald = await fortryd(s, { type, id: Number(id) }, force);
    if (noegleRef.current !== noegle) return; // posten er skiftet undervejs
    setBusyId(null);
    if (udfald === 'konflikt') setKonfliktId(s.id);
  }

  function handling(s: HistorikSaet) {
    const valg = fortrydValg(s);
    if (valg.slags === 'ingen') {
      return valg.tekst ? <div style={{ fontSize: 11, color: T.inkMuted, marginTop: 5 }}>{oversaetFejl(valg.tekst)}</div> : null;
    }
    if (konfliktId === s.id) {
      return (
        <div style={{ marginTop: 7, padding: '8px 10px', background: T.surfaceSunken, border: '1px solid rgba(34,31,26,.15)', borderRadius: 8 }}>
          <div style={{ fontSize: 12.5, color: T.ink, marginBottom: 6 }}>
            Nyere ændring rører samme data — fortrydes der alligevel, overskrives den.
          </div>
          <button type="button" disabled={optaget} onClick={() => void start(s, true)} style={{ ...linkKnap, color: T.bordeaux, marginRight: 14 }}>
            Fortryd alligevel
          </button>
          <button type="button" disabled={optaget} onClick={() => setKonfliktId(null)} style={{ ...linkKnap, color: T.inkMuted }}>
            Annullér
          </button>
        </div>
      );
    }
    return (
      <button type="button" disabled={optaget} onClick={() => void start(s, false)}
        style={{ ...linkKnap, display: 'inline-block', marginTop: 5, color: T.bordeaux, cursor: busyId !== null ? 'wait' : 'pointer', opacity: busyId === s.id ? 0.5 : 1 }}>
        Fortryd
      </button>
    );
  }

  return (
    <div style={{ background: T.surfaceGround, border: `1px solid ${T.line}`, borderRadius: 12, padding: '14px 15px' }}>
      {!vist && !vistFejl ? <div style={{ fontSize: 13.5, color: T.inkMuted }}>Henter historik…</div> : null}
      {vistFejl ? <div role="alert" style={{ fontSize: 13, color: T.bordeaux }}>{vistFejl}</div> : null}
      {vist && vist.saet.length === 0 ? <div style={{ fontSize: 12.5, color: T.inkMuted }}>Ingen ændringer registreret.</div> : null}
      {vist?.saet.map((s) => {
        const { overskrift, linjer, flere } = historikTekst(s);
        return (
          <div key={s.id} data-testid="historik-raekke" style={{ padding: '9px 0', borderBottom: '1px solid rgba(34,31,26,.07)', opacity: s.reverteret_af !== null ? 0.55 : 1 }}>
            <div style={{ fontSize: 13.5, color: T.ink }}>{overskrift}</div>
            {linjer.map((linje, i) => <div key={i} style={{ fontSize: 13, color: T.ink }}>{linje}</div>)}
            {flere > 0 ? <div style={{ fontSize: 12.5, color: T.inkMuted }}>+ {flere} {flere === 1 ? 'ændring' : 'ændringer'} mere</div> : null}
            <div style={{ fontSize: 11.5, color: T.inkMuted, marginTop: 3, fontFamily: 'ui-monospace, monospace' }}>
              {s.aktoer ?? 'ukendt'} · {formatTidspunkt(s.tidspunkt)}
            </div>
            {handling(s)}
          </div>
        );
      })}
      {vist && vist.naeste !== null ? (
        <button type="button" disabled={henterAeldre || genhenter} onClick={() => void visAeldre()} style={{ ...linkKnap, color: T.bordeaux, marginTop: 8 }}>
          {henterAeldre ? 'Henter…' : 'Vis ældre'}
        </button>
      ) : null}
    </div>
  );
}
