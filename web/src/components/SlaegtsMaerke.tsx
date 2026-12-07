// Slægtens lille mærke (slægtsbjælken, slægtsregistret, personsidens slægtskort).
// Dekorativt: navnet står altid ved siden af, så billedet har tom alt og aria-hidden.
// Mærket tegnes gennem årbogsfiltret (brun tone), så ét farvebillede kan være både våben og mærke (projektejeren 7/12).
// Hvert mærke definerer sit eget filter: et url(#…) til et filter, der ikke findes, kan få billedet til at forsvinde.
import { useId, type ReactNode } from 'react';
import type { Slaegt } from '../data/nav';
import { useSlaegtsVaaben } from '../data/useSlaegtsVaaben';
import { SignedImg } from './SignedImg';
import { AarbogsfotoFilter } from './feed/AarbogsfotoFilter';

export function SlaegtsMaerke({ slaegt, size, monogram }: { slaegt: Slaegt; size: number; monogram: ReactNode }) {
  const filterId = `daa-maerke-${useId().replace(/[^a-zA-Z0-9_-]/g, '')}`;
  const maerke = useSlaegtsVaaben(slaegt.slug)?.slaegt?.maerke;
  // Mærket er 32-56 px: den lille billedudgave rækker (thumbUrl falder selv tilbage til url).
  const src = maerke?.thumbUrl ?? maerke?.url;
  if (!src) return <>{monogram}</>;
  return (
    <>
      <AarbogsfotoFilter id={filterId} korn={false} />
      <SignedImg src={src} alt="" aria-hidden="true" width={size} height={size}
        style={{ display: 'block', width: size, height: size, objectFit: 'contain', flex: 'none', filter: `url(#${filterId})` }} />
    </>
  );
}
