// Slægtens lille mærke (slægtsbjælken, slægtsregistret, personsidens slægtskort).
// Dekorativt: navnet står altid ved siden af, så billedet har tom alt og aria-hidden.
import type { ReactNode } from 'react';
import type { Slaegt } from '../data/nav';
import { useSlaegtsVaaben } from '../data/useSlaegtsVaaben';
import { SignedImg } from './SignedImg';

export function SlaegtsMaerke({ slaegt, size, monogram }: { slaegt: Slaegt; size: number; monogram: ReactNode }) {
  const maerke = useSlaegtsVaaben(slaegt.slug)?.slaegt?.maerke;
  // Mærket er 32-56 px: den lille billedudgave rækker (thumbUrl falder selv tilbage til url).
  const src = maerke?.thumbUrl ?? maerke?.url;
  if (!src) return <>{monogram}</>;
  return <SignedImg src={src} alt="" aria-hidden="true" width={size} height={size} style={{ display: 'block', width: size, height: size, objectFit: 'contain', flex: 'none' }} />;
}
