// Sandt, fra elementet første gang er tæt på skærmen (R38-22): kort og steder hentes først, når læseren er på vej ned til
// dem. Siden ruller i sin egen beholder (data-scroll), og en margen virker kun på observatørens rod, så beholderen er roden.
// Uden IntersectionObserver (jsdom, meget gamle browsere) regnes elementet som nær med det samme, så intet mangler.
import { useEffect, useState, type RefObject } from 'react';

export const NAER_PX = 400;
const kanObservere = () => typeof window !== 'undefined' && typeof window.IntersectionObserver === 'function';

export function useNaerSkaermen(ref: RefObject<Element | null>): boolean {
  const [naer, setNaer] = useState(() => !kanObservere());
  useEffect(() => {
    const el = ref.current;
    if (naer || !el) return;
    const io = new IntersectionObserver((e) => { if (e.some((x) => x.isIntersecting)) setNaer(true); }, { root: el.closest('[data-scroll]'), rootMargin: `${NAER_PX}px` });
    io.observe(el);
    return () => io.disconnect();
  }, [naer, ref]);
  return naer;
}
