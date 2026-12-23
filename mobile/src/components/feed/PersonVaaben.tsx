// Våbnet foran navnet på forsidens personkort: linjens eget, ellers slægtens (decisions 2026-12-23; som web). Dekorativt,
// navnet står ved siden af. Pladsen holdes kun, mens billedet signeres; findes intet, står navnet alene.
import { View } from 'react-native';
import { STANDARD_SLAEGT } from '../../data/slaegter';
import { usePersonVaaben } from '../../data/vaaben';
import { useStore } from '../../store/useStore';
import { SignedImage } from '../SignedImage';

const stoerrelse = { width: 42, height: 42, flexShrink: 0 } as const;

export function PersonVaaben({ linjeIder }: { linjeIder: readonly string[] }) {
  const aux = useStore((s) => s.aux);
  const { maerke, henter } = usePersonVaaben(aux, STANDARD_SLAEGT, linjeIder);
  if (maerke) return <SignedImage uri={maerke.thumbUri || maerke.uri} style={stoerrelse} contentFit="contain" accessible={false} />;
  return henter ? <View testID="vaaben-pladsholder" style={stoerrelse} /> : null;
}
