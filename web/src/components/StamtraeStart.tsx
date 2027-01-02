// Menuens Stamtræ, når intet er valgt: træet spørger, hvem man vil begynde med, og gætter aldrig på en stamfader (decisions 2027-01-01).
import { radius } from '@daa/theme';
import { Link } from '../Link';
import type { Model } from '../data/types';
import { T } from '../theme';
import { useSmalSkaerm } from '../useSmalSkaerm';
import { PersonVaelger } from './PersonVaelger';

const link = { display: 'inline-flex', alignItems: 'center', minHeight: 44, fontFamily: T.sans, fontSize: 15, fontWeight: 600, color: T.bordeaux } as const;

export function StamtraeStart({ model, onVaelg }: { model: Model; onVaelg: (id: string) => void }) {
  return (
    <div style={{ padding: 'clamp(24px, 6vw, 72px) clamp(16px, 4vw, 44px) 54px', maxWidth: 640, margin: '0 auto' }}>
      <h1 style={{ margin: 0, fontFamily: T.serif, fontSize: 'clamp(32px, 5vw, 44px)', lineHeight: 1.1, fontWeight: 600, color: T.ink }}>Hvem vil du begynde med?</h1>
      <p style={{ margin: '14px 0 24px', fontFamily: T.sans, fontSize: 16, lineHeight: 1.5, color: T.inkSecondary }}>
        Find en person, og se familien og anerne. Er du ikke selv med, så begynd med en slægtning, du kender.
      </p>
      <div style={{ background: T.surfaceRaised, border: `1px solid ${T.line}`, borderRadius: radius.card, padding: 20 }}>
        <PersonVaelger label="Søg efter navn eller årstal" smal={useSmalSkaerm()} model={model} valgtId={null} valgt={null} onVaelg={onVaelg} />
      </div>
      <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'flex-start', marginTop: 20 }}>
        <Link href="/slaegtskab" style={link}>Er vi i familie? Sammenlign to personer →</Link>
        <Link href="/min-side" style={link}>Vælg dig selv eller din nærmeste forfar →</Link>
        <Link href="/slaegter" style={link}>Begynd med en slægt →</Link>
      </div>
    </div>
  );
}
