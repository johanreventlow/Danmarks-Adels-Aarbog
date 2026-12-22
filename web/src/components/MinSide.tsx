// Min side (/min-side): læserens egne valg. »Det er mig« flyttede hertil fra personsiden — markeringen gemmes
// kun i denne browser (localStorage, intet login) og bruges til slægtskabslinjen over navnet på personsiderne og
// som første person i »Er vi i familie?«. Bogmærkerne har deres egen side (/min-side/bogmaerker); her er kun linket.
import type { CSSProperties } from 'react';
import { T } from '../theme';
import { Link } from '../Link';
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
  onSaetMig: (id: string | null) => void;
}) {
  const smal = useSmalSkaerm();
  if (!model) return <div style={{ padding: '40px clamp(16px, 4vw, 40px)', color: T.inkMuted }}>Henter …</div>;
  const me = meId ? model.byId[meId] ?? null : null;
  return (
    <div style={{ maxWidth: 1240, margin: '0 auto', padding: smal ? '24px 16px 48px' : '40px 24px 64px', display: 'flex', flexDirection: 'column', gap: smal ? 20 : 28, fontFamily: T.sans, color: T.ink }}>
      <header style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
        <p style={etiket}>Dine valg</p>
        <h1 style={{ margin: 0, fontFamily: T.serif, fontSize: smal ? 36 : 48, lineHeight: 1.05, fontWeight: 500 }}>Min side</h1>
      </header>

      <section aria-labelledby="min-side-mig" style={sektion}>
        <h2 id="min-side-mig" style={overskrift}>Det er mig</h2>
        <p style={tekst}>
          Vælg den person i Aarbogen, der er dig. Valget gemmes kun i denne browser. Det bruges til at vise dit slægtskab
          øverst på personsiderne og som første person i »Er vi i familie?«.
        </p>
        <p data-testid="min-side-valgt" style={{ ...tekst, color: T.ink }}>
          {me ? (
            <>Du er valgt som{' '}
              <Link href={personPath(me.id)} style={{ fontWeight: 600, color: T.bordeaux, textDecoration: 'underline' }}>
                {me.name}{me.years ? ` (${me.years})` : ''}
              </Link>
            </>
          ) : 'Ingen valgt'}
        </p>
        <PersonVaelger label="Vælg eller skift person" smal={smal} model={model} valgtId={me?.id ?? null} valgt={me} onVaelg={(id) => onSaetMig(id)} />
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
