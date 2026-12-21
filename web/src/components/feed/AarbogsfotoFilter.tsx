import { useMemo } from 'react';
import { AARBOGSFOTO_KORN, aarbogsfotoTabeller } from '@daa/feed';
import { T } from '../../theme';

export const AARBOGSFOTO_FILTER_ID = 'daa-aarbogsfoto';

const LUMA_MATRIX = '0.2126 0.7152 0.0722 0 0  0.2126 0.7152 0.0722 0 0  0.2126 0.7152 0.0722 0 0  0 0 0 1 0';

// id: feedet bruger standard-id'et; andre steder (slægtens mærke) giver deres eget, så et id aldrig defineres to gange.
// korn: slås fra på små billeder, hvor kornet kun ville ligne støj.
export function AarbogsfotoFilter({ id = AARBOGSFOTO_FILTER_ID, korn = true }: { id?: string; korn?: boolean } = {}) {
  // surfaceRaised er papiret med normal blanding som i laboratoriet.
  // Billedet står som et lyst tryk på strimlens surfaceSunken-ramme.
  const tabeller = useMemo(() => aarbogsfotoTabeller({
    ink: T.ink,
    inkMuted: T.inkMuted,
    inkMutedOnInverse: T.inkMutedOnInverse,
    papir: T.surfaceRaised,
  }), []);

  return (
    <svg width="0" height="0" aria-hidden="true" style={{ position: 'absolute' }}>
      <filter id={id} colorInterpolationFilters="sRGB" x="0%" y="0%" width="100%" height="100%">
        <feColorMatrix type="matrix" result="luma" values={LUMA_MATRIX} />
        {korn && <>
          <feTurbulence type="fractalNoise" baseFrequency={AARBOGSFOTO_KORN.frekvens} numOctaves={2} seed={7} result="noise" />
          <feColorMatrix in="noise" type="matrix" result="grain" values="1 0 0 0 0  1 0 0 0 0  1 0 0 0 0  0 0 0 0 1" />
          <feComposite in="luma" in2="grain" operator="arithmetic" k1={0} k2={1} k3={2 * AARBOGSFOTO_KORN.styrke} k4={-AARBOGSFOTO_KORN.styrke} />
        </>}
        <feComposite in2="SourceAlpha" operator="in" />
        <feComponentTransfer>
          <feFuncR type="table" tableValues={tabeller[0]} />
          <feFuncG type="table" tableValues={tabeller[1]} />
          <feFuncB type="table" tableValues={tabeller[2]} />
        </feComponentTransfer>
      </filter>
    </svg>
  );
}
