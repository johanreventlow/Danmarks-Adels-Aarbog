import { useEffect, useId, useMemo, useRef, useState } from 'react';
import { erRelativOrdlyd } from '@daa/core';
import type { Change } from '../data/redaktionWrite';
import { hentFaktaDetaljer, hentNavneformer, hentStedRegister, type Navneform, type RegisterSted } from '../data/kortredaktoer';
import { T } from '../theme';
import { Dialog, dialogFelt, dialogLabel } from './kortredaktoer/Dialog';
import { StedVaelger } from './kortredaktoer/StedVaelger';
import { forventetDetaljeVedFlyt } from './kortredaktoer/stedRedaktion';

// Stedtyper, der ikke kan være et faktums sted (som i Steder-redaktionens flytning).
const UDELAD_TYPER = new Set(['land', 'region', 'relativ_henvisning']);

/**
 * #775: skift stedet på ét faktum fra personsiden. Ingen kilde kræves (stedet er en kobling på faktummet, ikke en påstand);
 * skriver red_flyt_fakta_sted gennem det almindelige dry-run/LIVE-flow og kan fortrydes i målstedets historik.
 * Faktummets nuværende præcisering (detalje på navneformen) vises og sendes med, når der er en navneform, som i Steder-
 * redaktionens FlytDialog; en detalje kræver en navneform, så uden navneform forsvinder præciseringen (advares om).
 * `send` er personsidens runOgLuk: den lukker dialogen, når skrivningen er gemt, og viser fejl/øvesvar selv.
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
  const [detalje, setDetalje] = useState('');
  // Nuværende præcisering: undefined = læses, null = ingen, string = præciseringen. 'fejl' = kunne ikke læses.
  const [nu, setNu] = useState<string | null | undefined | 'fejl'>(undefined);
  const [maal, setMaal] = useState<{ id: string; former: Navneform[] | null } | null>(null);
  const [skriver, setSkriver] = useState(false);
  const redigeret = useRef(false); // redaktøren har selv rørt navneformen: forudfyldning fra den gamle form må ikke overskrive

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
    (async () => {
      try {
        const nuvaerende = (await hentFaktaDetaljer([String(factId)])).get(String(factId)) ?? null;
        if (!aktuel) return;
        setNu(nuvaerende);
        setDetalje(nuvaerende ?? '');
        if (nuvaerende !== null && stedId !== null) {
          // Præciseringen skal stå i navneformen: forudfyld med den nuværende form, der bærer den.
          const former = await hentNavneformer(String(stedId)).catch(() => [] as Navneform[]);
          const bærer = former.find((f) => f.detalje === nuvaerende);
          if (aktuel && bærer && !redigeret.current) setNavneform(bærer.navneform);
        }
      } catch {
        if (aktuel) setNu('fejl');
      }
    })();
    return () => { aktuel = false; };
  }, [factId, stedId]);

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
  const feltDetalje = feltNavneform ? detalje.trim() || null : null;
  const former = maal?.id === tilId ? maal?.former : undefined; // undefined = læses, null = fejlet
  const nuLaest = nu !== undefined && nu !== 'fejl';
  const forventet = !nuLaest || !til ? undefined
    : !feltNavneform ? null : former ? forventetDetaljeVedFlyt(feltNavneform, feltDetalje, former) : undefined;
  const aendring = nuLaest && nu !== null && forventet !== undefined && forventet !== nu
    ? (forventet === null ? `Præciseringen »${nu}« forsvinder.` : `Præciseringen ændres fra »${nu}« til »${forventet}«.`)
    : null;
  const kanSende = !!til && !UDELAD_TYPER.has(til.type ?? '') && nuLaest && (!feltNavneform || !!former) && !skriver;
  const luk = () => { if (!skriver) onLuk(); };

  async function skift() {
    if (!kanSende || !til) return;
    setSkriver(true);
    try {
      await send({
        art: 'flytFaktaSted', subjektType: 'place', subjektId: til.id,
        payload: { factIds: [String(factId)], tilId: til.id, navneform: feltNavneform, detalje: feltDetalje },
      });
    } finally {
      setSkriver(false);
    }
  }

  return (
    <Dialog titel="Skift sted" onLuk={luk}>
      <fieldset disabled={skriver} style={{ border: 0, padding: 0, margin: 0, minWidth: 0, fontSize: 13 }}>
        <p style={{ margin: '6px 0 0' }}>
          {label}: {stedNavn ? `nu ${stedNavn}` : 'intet sted nu'}. Ingen kilde kræves; ændringen kan fortrydes i det nye steds historik.
        </p>
        {nu === undefined ? <p role="status">Henter præciseringen…</p> : null}
        {nu === 'fejl' ? <p role="alert" style={{ color: T.danger }}>Præciseringen kunne ikke læses. Luk og prøv igen.</p> : null}
        {nuLaest && nu !== null ? <p>Præcisering: {nu}</p> : null}
        {register
          ? <StedVaelger label="Nyt sted" register={register} udelad={udelad} udeladTyper={UDELAD_TYPER} valgt={tilId} onVaelg={setTilId} />
          : laesFejl
            ? <p role="alert" style={{ color: T.danger }}>Stedlisten kunne ikke hentes. Luk og prøv igen.</p>
            : <p role="status">Henter stedlisten…</p>}
        <label htmlFor={`${feltId}-form`} style={dialogLabel}>Navneform (bogens ordlyd, valgfri)</label>
        <input id={`${feltId}-form`} aria-describedby={`${feltId}-form-hjaelp`} style={dialogFelt} value={navneform}
          onChange={(e) => { redigeret.current = true; setNavneform(e.target.value); }} />
        <p id={`${feltId}-form-hjaelp`} style={{ marginTop: 4 }}>
          Navneformen bruges af importen til at genkende stedet. Den er stedtekst og kan blive vist offentligt — skriv aldrig noget om en person her.
        </p>
        <label htmlFor={`${feltId}-detalje`} style={dialogLabel}>Præcisering (kræver en navneform)</label>
        <input id={`${feltId}-detalje`} style={dialogFelt} value={feltNavneform ? detalje : ''} disabled={!feltNavneform}
          onChange={(e) => setDetalje(e.target.value)} />
        {til && feltNavneform && !former ? <p role="status">Henter målets navneformer…</p> : null}
        {aendring ? <p role="alert">{aendring}</p> : null}
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 14 }}>
          <button type="button" onClick={luk}>Annullér</button>
          <button type="button" disabled={!kanSende} onClick={() => void skift()}>Skift sted</button>
        </div>
      </fieldset>
    </Dialog>
  );
}
