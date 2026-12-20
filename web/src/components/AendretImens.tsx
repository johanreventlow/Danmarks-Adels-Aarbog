// Ved et felt, der er ændret både her og i databasen (data/fletning.ts): formularen kan først gemmes, når der er valgt.
import { T } from '../theme';

export function AendretImens({ nu, laast, onBehold, onBrugNy }: { nu: string; laast?: boolean; onBehold: () => void; onBrugNy: () => void }) {
  return (
    <div role="alert" style={{ fontSize: 13, color: T.danger, marginTop: 5 }}>
      <span>Ændret imens: nu {nu}. Vælg, før du gemmer.</span>{' '}
      <button type="button" disabled={laast} onClick={onBehold}>Behold min</button>{' '}
      <button type="button" disabled={laast} onClick={onBrugNy}>Brug den nye</button>
    </div>
  );
}
