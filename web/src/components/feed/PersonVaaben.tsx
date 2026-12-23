// Våbnet foran navnet på forsidens personkort: linjens eget, ellers slægtens (decisions 2026-12-23). Dekorativt, navnet
// står ved siden af. Pladsen holdes kun, mens våbnene hentes; findes intet, står navnet alene.
import { STANDARD_SLAEGT, findSlaegt } from '../../data/nav';
import { useSlaegtsVaaben } from '../../data/useSlaegtsVaaben';
import { SlaegtsMaerke } from '../SlaegtsMaerke';

const STOERRELSE = 42;

export function PersonVaaben({ linjeIder }: { linjeIder: readonly string[] }) {
  const henter = useSlaegtsVaaben(STANDARD_SLAEGT) === null;
  const slaegt = findSlaegt(STANDARD_SLAEGT);
  if (!slaegt) return null;
  return <SlaegtsMaerke slaegt={slaegt} linjeIder={linjeIder} size={STOERRELSE}
    monogram={henter ? <span data-testid="vaaben-pladsholder" aria-hidden="true" style={{ width: STOERRELSE, height: STOERRELSE, flex: 'none' }} /> : null} />;
}
