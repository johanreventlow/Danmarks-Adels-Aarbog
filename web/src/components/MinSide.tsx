// Min side (/min-side): læserens egne valg. »Det er mig« flyttede hertil fra personsiden — markeringen gemmes
// kun i denne browser (localStorage, intet login). Står læseren ikke selv i bogen, kan det være en forfar. Valget bruges til slægtskabslinjen over navnet på personsiderne og
// som første person i »Er vi i familie?«. Bogmærkerne har deres egen side (/min-side/bogmaerker); her er kun linket.
import { useState, type CSSProperties } from 'react';
import { T } from '../theme';
import { Link } from '../Link';
import { useErForfar, type MigRolle } from '../data/migRolle';
import { personPath } from '../data/nav';
import type { Model } from '../data/types';
import { useSmalSkaerm } from '../useSmalSkaerm';
import { PersonVaelger } from './PersonVaelger';

const etiket: CSSProperties = { margin: 0, fontFamily: T.mono, fontSize: 11, lineHeight: '14px', fontWeight: 500, letterSpacing: '0.16em', textTransform: 'uppercase', color: T.goldInk };
const sektion: CSSProperties = { display: 'flex', flexDirection: 'column', gap: 12, background: T.surfaceRaised, border: `1px solid ${T.line}`, borderRadius: 14, padding: 24, maxWidth: 640 };
const overskrift: CSSProperties = { margin: 0, fontFamily: T.serif, fontSize: 24, lineHeight: 1.15, fontWeight: 500, color: T.ink };
const tekst: CSSProperties = { margin: 0, fontSize: 15, lineHeight: '24px', color: T.inkSecondary };

export function MinSide({ model, meId, onSaetMig }: {
  model: Model | null;
  meId: string | null; // kanonisk id for »Det er mig«
  onSaetMig: (id: string | null, rolle?: MigRolle) => void;
}) {
  const smal = useSmalSkaerm();
  const erForfar = useErForfar();
  const [naeste, setNaeste] = useState<MigRolle>('mig'); // før en person er valgt
  if (!model) return <div style={{ padding: '40px clamp(16px, 4vw, 40px)', color: T.inkMuted }}>Henter …</div>;
  const me = meId ? model.byId[meId] ?? null : null;
  const rolle = me ? (erForfar ? 'forfar' : 'mig') : naeste;
  return (
    <div style={{ maxWidth: 1240, margin: '0 auto', padding: smal ? '24px 16px 48px' : '40px 24px 64px', display: 'flex', flexDirection: 'column', gap: smal ? 20 : 28, fontFamily: T.sans, color: T.ink }}>
      <header style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
        <p style={etiket}>Dine valg</p>
        <h1 style={{ margin: 0, fontFamily: T.serif, fontSize: smal ? 36 : 48, lineHeight: 1.05, fontWeight: 500 }}>Min side</h1>
      </header>

      <section aria-labelledby="min-side-mig" style={sektion}>
        <h2 id="min-side-mig" style={overskrift}>Din plads i Aarbogen</h2>
        <p style={tekst}>
          Vælg dig selv. Står du ikke i bogen, så vælg din nærmeste forfar, der gør, fx din farfar eller oldemor. Valget gemmes
          kun i denne browser. Stamtræet, kortet, personsiderne og »Er vi i familie?« tager udgangspunkt i det.
        </p>
        <fieldset style={{ margin: 0, padding: 0, border: 0, display: 'flex', flexWrap: 'wrap', gap: '4px 24px' }}>
          <legend style={{ ...etiket, color: T.inkMuted, padding: 0, marginBottom: 4 }}>Hvem er personen?</legend>
          {([['mig', 'Det er mig'], ['forfar', 'Det er min forfar']] as const).map(([r, navn]) => (
            <label key={r} style={{ display: 'inline-flex', alignItems: 'center', gap: 8, minHeight: 44, fontSize: 15, color: T.ink, cursor: 'pointer' }}>
              <input type="radio" name="mig-rolle" checked={rolle === r} onChange={() => { setNaeste(r); if (me) onSaetMig(me.id, r); }} style={{ width: 18, height: 18, margin: 0, accentColor: T.bordeaux }} />
              {navn}
            </label>
          ))}
        </fieldset>
        <p data-testid="min-side-valgt" style={{ ...tekst, color: T.ink }}>
          {me ? (
            <>{erForfar ? 'Din forfar i Aarbogen:' : 'Du er valgt som'}{' '}
              <Link href={personPath(me.id)} style={{ fontWeight: 600, color: T.bordeaux, textDecoration: 'underline' }}>
                {me.name}{me.years ? ` (${me.years})` : ''}
              </Link>
            </>
          ) : 'Ingen valgt'}
        </p>
        <PersonVaelger label="Vælg eller skift person" smal={smal} model={model} valgtId={me?.id ?? null} valgt={me} onVaelg={(id) => onSaetMig(id, rolle)} />
        {me && (
          <button type="button" onClick={() => onSaetMig(null)}
            style={{ alignSelf: 'flex-start', minHeight: smal ? 44 : undefined, fontFamily: T.sans, fontSize: 14, lineHeight: '20px', fontWeight: 600, padding: '10px 16px', borderRadius: 11, border: `1px solid ${T.lineStrong}`, background: T.surfaceRaised, color: T.ink, cursor: 'pointer' }}>
            Fjern markeringen
          </button>
        )}
      </section>

      <section aria-labelledby="min-side-bogmaerker" style={sektion}>
        <h2 id="min-side-bogmaerker" style={overskrift}>Bogmærker</h2>
        <p style={tekst}>De personer, du har gemt. Siden beder dig om at logge ind, hvis du ikke allerede er det.</p>
        <Link href="/min-side/bogmaerker" style={{ alignSelf: 'flex-start', display: 'inline-flex', alignItems: 'center', minHeight: 44, fontSize: 15, fontWeight: 600, color: T.bordeaux, textDecoration: 'underline' }}>Mine bogmærker</Link>
      </section>
    </div>
  );
}
