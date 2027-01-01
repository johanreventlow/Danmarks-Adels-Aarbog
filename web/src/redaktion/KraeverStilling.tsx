import { useEffect, useState } from 'react';
import { LINJER, type Linje, type Tal } from '../data/overblik';
import { Link } from '../Link';
import { T } from '../theme';
import { redaktionPath } from './adresse';

const raekke = { display: 'flex', flexWrap: 'wrap', alignItems: 'baseline', gap: '2px 14px', padding: '10px 0', borderBottom: `1px solid ${T.line}`, fontSize: 14.5 } as const;

// Hver linje henter for sig: én, der fejler eller er langsom, holder ikke de andre tilbage.
function TalLinje({ linje, revision }: { linje: Linje; revision: number }) {
  const [svar, setSvar] = useState<Tal | null>(null);
  const [forsoeg, setForsoeg] = useState(0);
  useEffect(() => {
    let alive = true;
    void linje.hent().then((t) => { if (alive) setSvar(t); });
    return () => { alive = false; };
  }, [linje, revision, forsoeg]);
  if (linje.kunNaarNogen && (!svar || (svar.slags === 'tal' && svar.antal === 0))) return null;
  return (
    <li style={raekke}>
      <Link href={linje.til} style={{ flex: 1, minWidth: 220, fontWeight: 600, color: T.bordeaux }}>{linje.label}</Link>
      {!svar ? <span style={{ color: T.inkMuted }}>Henter…</span>
        : svar.slags === 'fejl' ? <span role="alert" style={{ color: T.danger }}>Kunne ikke hentes. <button type="button" onClick={() => { setSvar(null); setForsoeg((n) => n + 1); }}>Prøv igen</button></span>
          : svar.antal === 0 ? <span style={{ color: T.inkMuted }}>Ingen lige nu</span>
            : <span style={{ fontWeight: 600 }}>{svar.mindst ? `${svar.antal} eller flere` : svar.antal}</span>}
    </li>
  );
}

/** Det, der venter på redaktøren (#552). Kun det, der kan tælles pålideligt. */
export function KraeverStilling({ revision }: { revision: number }) {
  return (
    <>
      <ul style={{ listStyle: 'none', margin: 0, padding: 0 }}>{LINJER.map((l) => <TalLinje key={l.key} linje={l} revision={revision} />)}</ul>
      <p style={{ margin: '12px 0 0', fontSize: 14 }}><Link href={redaktionPath('sammenlign', null)} style={{ fontWeight: 600, color: T.bordeaux }}>Sammenlign udgaver</Link></p>
    </>
  );
}
