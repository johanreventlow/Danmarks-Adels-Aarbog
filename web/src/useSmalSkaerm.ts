// Smal skærm (telefon): stamtræet skifter til mobiltegningens fokusvisning, og personpanelet vises ikke
// (fokuskortet har selv »Åbn personsiden«). Uden matchMedia (jsdom, ældre browsere) regnes skærmen bred.
import { useEffect, useState } from 'react';

export const SMAL_SKAERM = '(max-width: 720px)';

const matcher = (graense: string): boolean =>
  typeof window !== 'undefined' && typeof window.matchMedia === 'function' && window.matchMedia(graense).matches;

export function useSmalSkaerm(graense = SMAL_SKAERM): boolean {
  const [smal, setSmal] = useState(() => matcher(graense));
  useEffect(() => {
    if (typeof window === 'undefined' || typeof window.matchMedia !== 'function') return;
    const mq = window.matchMedia(graense);
    const opdater = () => setSmal(mq.matches);
    opdater();
    mq.addEventListener?.('change', opdater);
    return () => mq.removeEventListener?.('change', opdater);
  }, [graense]);
  return smal;
}
