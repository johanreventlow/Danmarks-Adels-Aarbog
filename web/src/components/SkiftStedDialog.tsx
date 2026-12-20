import { useEffect, useId, useMemo, useState } from 'react';
import type { Change } from '../data/redaktionWrite';
import { hentStedRegister, type RegisterSted } from '../data/kortredaktoer';
import { T } from '../theme';
import { Dialog, dialogFelt, dialogLabel } from './kortredaktoer/Dialog';
import { StedVaelger } from './kortredaktoer/StedVaelger';
import { erRelativOrdlyd } from './kortredaktoer/stedNavneTjek';

// Stedtyper, der ikke kan være et faktums sted (som i Steder-redaktionens flytning).
const UDELAD_TYPER = new Set(['land', 'region', 'relativ_henvisning']);

/**
 * #775: skift stedet på ét faktum fra personsiden. Ingen kilde kræves (stedet er en kobling på faktummet, ikke en påstand);
 * skriver red_flyt_fakta_sted gennem det almindelige dry-run/LIVE-flow og kan fortrydes i målstedets historik.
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
  const [skriver, setSkriver] = useState(false);

  useEffect(() => {
    let aktuel = true;
    hentStedRegister().then(
      (liste) => { if (aktuel) setRegister(new Map(liste.map((s) => [s.id, s]))); },
      () => { if (aktuel) setLaesFejl(true); },
    );
    return () => { aktuel = false; };
  }, []);

  const udelad = useMemo(() => new Set(stedId != null ? [String(stedId)] : []), [stedId]);
  const til = tilId !== null ? register?.get(tilId) : undefined;
  const kanSende = !!til && !UDELAD_TYPER.has(til.type ?? '') && !skriver;
  const luk = () => { if (!skriver) onLuk(); };

  async function skift() {
    if (!kanSende || !til) return;
    setSkriver(true);
    try {
      await send({
        art: 'flytFaktaSted', subjektType: 'place', subjektId: til.id,
        payload: { factIds: [String(factId)], tilId: til.id, navneform: navneform.trim() || null, detalje: null },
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
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8, marginTop: 14 }}>
          <button type="button" onClick={luk}>Annullér</button>
          <button type="button" disabled={!kanSende} onClick={() => void skift()}>Skift sted</button>
        </div>
      </fieldset>
    </Dialog>
  );
}
