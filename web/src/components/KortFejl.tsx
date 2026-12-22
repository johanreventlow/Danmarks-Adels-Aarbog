// Stederne til et kort kunne ikke hentes (R38-22): sig det, og lad læseren prøve igen, frem for at påstå, at der ingen er.
import { T } from '../theme';

export function KortFejl({ tekst = 'Kortet kunne ikke hentes.', onProevIgen }: { tekst?: string; onProevIgen?: () => void }) {
  return (
    <p role="status" style={{ margin: 0, fontSize: 15, lineHeight: '22px', color: T.inkMuted }}>
      {tekst}{' '}
      {onProevIgen && (
        <button type="button" onClick={onProevIgen}
          style={{ font: 'inherit', fontWeight: 600, color: T.bordeaux, background: 'none', border: 0, padding: 0, cursor: 'pointer', textDecoration: 'underline' }}>
          Prøv igen
        </button>
      )}
    </p>
  );
}
