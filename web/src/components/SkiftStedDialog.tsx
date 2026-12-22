import { useEffect, useId, useMemo, useState } from 'react';
import { erRelativOrdlyd, kanFortrydesTekst } from '@daa/core';
import type { Change } from '../data/redaktionWrite';
import { hentFaktaDetaljer, hentNavneformer, hentStedRegister, type Navneform, type RegisterSted } from '../data/kortredaktoer';
import { T } from '../theme';
import { Dialog, dialogFelt, dialogLabel } from './kortredaktoer/Dialog';
import { StedVaelger } from './kortredaktoer/StedVaelger';
import { forventetDetaljeVedFlyt } from './kortredaktoer/stedRedaktion';

// Stedtyper, der ikke kan være et faktums sted (som i Steder-redaktionens flytning).
const UDELAD_TYPER = new Set(['land', 'region', 'relativ_henvisning']);
const STEDER_HREF = '/redaktion/steder'; // Steder-redaktionen har ingen rute pr. sted

/**
 * #775: skift stedet på ét faktum fra personsiden. Ingen kilde kræves (stedet er en kobling på faktummet, ikke en påstand);
 * skriver red_flyt_fakta_sted gennem det almindelige dry-run/LIVE-flow og kan fortrydes i kvitteringen og under Historik.
 * Kun oplysninger UDEN præcisering (detalje) kan skiftes her: har faktummet en præcisering, henvises til Steder-redaktionen,
 * hvor den følger med (FlytDialog). `send` er personsidens runOgLuk: den lukker dialogen, når skrivningen er gemt.
 */
export function SkiftStedDialog({ factId, stedId, stedNavn, label, send, onLuk }: {
  factId: number;
  stedId: number | null;
  stedNavn: string | null;
  label: string;
  send: (change: Change) => Promise<void>;
  onLuk: () => void;
}) {
  const feltId = useId();
  const [register, setRegister] = useState<Map<string, RegisterSted> | null>(null);
  const [laesFejl, setLaesFejl] = useState(false);
  const [tilId, setTilId] = useState<string | null>(null);
  const [navneform, setNavneform] = useState(() => (stedNavn && !erRelativOrdlyd(stedNavn) ? stedNavn : ''));
  // Nuværende præcisering: undefined = læses, null = ingen, string = præciseringen, 'fejl' = kunne ikke læses.
  const [nu, setNu] = useState<string | null | undefined | 'fejl'>(undefined);
  const [maal, setMaal] = useState<{ id: string; former: Navneform[] | null } | null>(null);
  const [skriver, setSkriver] = useState(false);

  useEffect(() => {
    let aktuel = true;
    hentStedRegister().then(
      (liste) => { if (aktuel) setRegister(new Map(liste.map((s) => [s.id, s]))); },
      () => { if (aktuel) setLaesFejl(true); },
    );
    return () => { aktuel = false; };
  }, []);

  useEffect(() => {
    let aktuel = true;
    hentFaktaDetaljer([String(factId)]).then(
      (m) => { if (aktuel) setNu(m.get(String(factId)) ?? null); },
      () => { if (aktuel) setNu('fejl'); },
    );
    return () => { aktuel = false; };
  }, [factId]);

  useEffect(() => {
    if (tilId === null) return;
    let aktuel = true;
    hentNavneformer(tilId).then(
      (former) => { if (aktuel) setMaal({ id: tilId, former }); },
      () => { if (aktuel) setMaal({ id: tilId, former: null }); },
    );
    return () => { aktuel = false; };
  }, [tilId]);

  const udelad = useMemo(() => new Set(stedId != null ? [String(stedId)] : []), [stedId]);
  const til = tilId !== null ? register?.get(tilId) : undefined;
  const feltNavneform = navneform.trim() || null;
  const former = maal?.id === tilId ? maal?.former : undefined; // undefined = læses, null = fejlet
  const formerFejlet = !!til && !!feltNavneform && former === null;
  // Faktummet har ingen præcisering, men målet har navneformen med en: faktummet overtager den.
  const overtaget = til && feltNavneform && former ? forventetDetaljeVedFlyt(feltNavneform, null, former) : null;
  const kanSende = !!til && !UDELAD_TYPER.has(til.type ?? '') && nu === null && (!feltNavneform || !!former) && !skriver;
  const luk = () => { if (!skriver) onLuk(); };

  async function skift() {
    if (!kanSende || !til) return;
    setSkriver(true);
    try {
      await send({
        art: 'flytFaktaSted', subjektType: 'place', subjektId: til.id,
        payload: { factIds: [String(factId)], tilId: til.id, navneform: feltNavneform, detalje: null },
      });
    } finally {
      setSkriver(false);
    }
  }

  if (typeof nu === 'string' && nu !== 'fejl') {
    return (
      <Dialog titel="Skift sted" onLuk={luk}>
        <div style={{ fontSize: 13 }}>
          <p>Denne oplysning har præciseringen ›{nu}‹. Skift sted i Steder-redaktionen, så præciseringen følger med.</p>
          <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 14 }}>
            <button type="button" onClick={luk}>Luk</button>
            <a href={STEDER_HREF} target="_blank" rel="noopener noreferrer">Åbn Steder-redaktionen</a>
          </div>
        </div>
      </Dialog>
    );
  }

  return (
    <Dialog titel="Skift sted" onLuk={luk}>
      <fieldset disabled={skriver} style={{ border: 0, padding: 0, margin: 0, minWidth: 0, fontSize: 13 }}>
        <p style={{ margin: '6px 0 0' }}>
          {label}: {stedNavn ? `nu ${stedNavn}` : 'intet sted nu'}. Ingen kilde kræves. {kanFortrydesTekst('sted_flyt_fakta')}
        </p>
        {nu === undefined ? <p role="status">Henter præciseringen…</p> : null}
        {nu === 'fejl' ? <p role="alert" style={{ color: T.danger }}>Præciseringen kunne ikke læses. Luk og prøv igen.</p> : null}
        {register
          ? <StedVaelger label="Nyt sted" register={register} udelad={udelad} udeladTyper={UDELAD_TYPER} valgt={tilId} onVaelg={setTilId} />
          : laesFejl
            ? <p role="alert" style={{ color: T.danger }}>Stedlisten kunne ikke hentes. Luk og prøv igen.</p>
            : <p role="status">Henter stedlisten…</p>}
        <label htmlFor={`${feltId}-form`} style={dialogLabel}>Navneform (bogens ordlyd, valgfri)</label>
        <input id={`${feltId}-form`} aria-describedby={`${feltId}-form-hjaelp`} style={dialogFelt} value={navneform}
          onChange={(e) => setNavneform(e.target.value)} />
        <p id={`${feltId}-form-hjaelp`} style={{ marginTop: 4 }}>
          Navneformen bruges af importen til at genkende stedet. Den er stedtekst og kan blive vist offentligt — skriv aldrig noget om en person her.
        </p>
        {til && feltNavneform && former === undefined ? <p role="status">Henter målets navneformer…</p> : null}
        {formerFejlet ? <p role="alert" style={{ color: T.danger }}>Stedets navneformer kunne ikke læses. Vælg stedet igen, eller ryd navneformen.</p> : null}
        {overtaget ? <p>Stedet har allerede navneformen med præciseringen ›{overtaget}‹; den følger med.</p> : null}
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 14 }}>
          <button type="button" onClick={luk}>Annullér</button>
          <button type="button" disabled={!kanSende} onClick={() => void skift()}>Skift sted</button>
        </div>
      </fieldset>
    </Dialog>
  );
}
