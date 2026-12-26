// Våbnet foran navnet på forsidens personkort: linjens eget, ellers personens egen slægts (decisions 2026-12-23). Dekorativt, navnet
// står ved siden af. Pladsen holdes kun, mens våbnene hentes; findes intet, står navnet alene.
import type { Slaegt } from '../../data/nav';
import { useSlaegtsVaaben } from '../../data/useSlaegtsVaaben';
import { SlaegtsMaerke } from '../SlaegtsMaerke';

const STOERRELSE = 42;

export function PersonVaaben({ slaegt, linjeIder }: { slaegt: Slaegt; linjeIder: readonly string[] }) {
  const henter = useSlaegtsVaaben(slaegt.slug) === null;
  return <SlaegtsMaerke slaegt={slaegt} linjeIder={linjeIder} size={STOERRELSE}
    monogram={henter ? <span data-testid="vaaben-pladsholder" aria-hidden="true" style={{ width: STOERRELSE, height: STOERRELSE, flex: 'none' }} /> : null} />;
}
