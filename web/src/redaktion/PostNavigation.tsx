import type { CSSProperties } from 'react';
import { Link } from '../Link';
import { T } from '../theme';
import { plads } from './listeRaekkefoelge';

const knap: CSSProperties = { border: 0, background: 'transparent', padding: '3px 4px', font: 'inherit', fontWeight: 600, color: T.bordeaux, cursor: 'pointer' };

/** »2 af 7 · Forrige · Næste · Tilbage til listen« over en post, der er åbnet fra en liste (#552). */
export function PostNavigation({ entity, id, onGaa }: { entity: string; id: string; onGaa: (id: string, listensAdresse: string) => void }) {
  const p = plads(entity, id);
  if (!p) return null;
  const gaa = (til: string | null, tekst: string) => (
    <button type="button" disabled={!til} onClick={() => til && onGaa(til, p.tilbage)} style={til ? knap : { ...knap, color: T.inkMuted, cursor: 'default' }}>{tekst}</button>
  );
  return (
    <nav aria-label="Listen" style={{ display: 'flex', flexWrap: 'wrap', alignItems: 'center', gap: 10, padding: '8px 26px', borderBottom: `1px solid ${T.line}`, fontSize: 13, color: T.inkMuted }}>
      <span>{p.nr} af {p.af}</span>
      {gaa(p.forrige, 'Forrige')}
      {gaa(p.naeste, 'Næste')}
      <Link href={p.tilbage} style={{ ...knap, marginLeft: 'auto', textDecoration: 'none' }}>Tilbage til listen</Link>
    </nav>
  );
}
