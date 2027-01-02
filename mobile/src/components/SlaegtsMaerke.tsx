// Slægtens lille våben (forsidens slægter og søgningen); uden våben slægtens bogstav.
import type { Slaegt } from '../data/slaegter';
import { useSlaegtsVaaben } from '../data/vaaben';
import { useStore } from '../store/useStore';
import { NavigationSize } from '../theme/tokens';
import { CrestRing } from './CrestRing';
import { SignedImage } from './SignedImage';

export function SlaegtsMaerke({ slaegt, storrelse = NavigationSize.pressTarget }: { slaegt: Slaegt; storrelse?: number }) {
  const aux = useStore((s) => s.aux);
  const maerke = useSlaegtsVaaben(aux, slaegt.slug)?.maerke;
  return maerke ? (
    <SignedImage uri={maerke.thumbUri} style={{ width: storrelse, height: storrelse }} contentFit="contain" accessible={false} />
  ) : (
    <CrestRing letter={slaegt.navn[0]} size={storrelse} />
  );
}
