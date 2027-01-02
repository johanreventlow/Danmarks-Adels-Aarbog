// Slægtens lille våben (forsidens slægter og søgningen); uden våben slægtens bogstav.
import { StyleSheet } from 'react-native';
import type { Slaegt } from '../data/slaegter';
import { useSlaegtsVaaben } from '../data/vaaben';
import { useStore } from '../store/useStore';
import { NavigationSize } from '../theme/tokens';
import { CrestRing } from './CrestRing';
import { SignedImage } from './SignedImage';

export function SlaegtsMaerke({ slaegt }: { slaegt: Slaegt }) {
  const aux = useStore((s) => s.aux);
  const maerke = useSlaegtsVaaben(aux, slaegt.slug)?.maerke;
  return maerke ? (
    <SignedImage uri={maerke.thumbUri} style={styles.maerke} contentFit="contain" accessible={false} />
  ) : (
    <CrestRing letter={slaegt.navn[0]} size={NavigationSize.pressTarget} />
  );
}

const styles = StyleSheet.create({ maerke: { width: NavigationSize.pressTarget, height: NavigationSize.pressTarget } });
