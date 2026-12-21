import { cloneElement, useLayoutEffect, useRef, type CSSProperties, type HTMLAttributes, type ReactElement } from 'react';
import { MURVAERK_GAP, placer, spalteAntal } from '../../data/murvaerk';

// Nytilkomne kort er skjult, indtil layout-effekten har målt og placeret dem.
const UMAALT_KORT = { position: 'absolute', visibility: 'hidden' } satisfies CSSProperties;

export function Murvaerk({ children, uddeler, onStoerrelsesaendring }: {
  children: ReactElement<HTMLAttributes<HTMLDivElement>>[];
  uddeler: boolean;
  onStoerrelsesaendring: () => void;
}) {
  const breddeRef = useRef<HTMLDivElement>(null);
  const containerRef = useRef<HTMLDivElement>(null);
  const synkroniserRef = useRef<(() => void) | null>(null);
  // Callbacken læses via en ref, så en ny identitet ikke genskaber observatøren og nulstiller spalterne.
  const onStoerrelsesaendringRef = useRef(onStoerrelsesaendring);
  onStoerrelsesaendringRef.current = onStoerrelsesaendring;
  const kanMaale = typeof ResizeObserver !== 'undefined';

  useLayoutEffect(() => {
    const container = containerRef.current;
    const breddemaaler = breddeRef.current;
    if (!container || !breddemaaler || !kanMaale) return;

    const tildelt = new Map<string, number>();
    const observeret = new Set<HTMLDivElement>();
    let spalter = 0;
    let bredde = 0;

    const maalOgPlacer = () => {
      bredde = container.getBoundingClientRect().width;
      const antal = spalteAntal(bredde);
      if (antal !== spalter) {
        tildelt.clear();
        spalter = antal;
      }

      const spaltebredde = (bredde - (spalter - 1) * MURVAERK_GAP) / spalter;
      const elementer = [...container.children] as HTMLDivElement[];

      // Sæt alle bredder før højderne læses, så også ombrudt tekst måles i den rigtige spaltebredde.
      for (const el of elementer) el.style.width = `${spaltebredde}px`;
      const kort = elementer.map((el) => ({ id: el.dataset.kortId!, hoejde: el.getBoundingClientRect().height }));
      const { placering, hoejde } = placer(kort, tildelt, spalter, MURVAERK_GAP);
      placering.forEach(({ spalte, top }, i) => {
        const { style } = elementer[i];
        style.left = `${spalte * (spaltebredde + MURVAERK_GAP)}px`;
        style.top = `${top}px`;
        style.visibility = '';
      });
      container.style.height = `${hoejde}px`;
    };

    const observer = new ResizeObserver((entries) => {
      if (entries.every((entry) => entry.target === breddemaaler) && bredde === container.getBoundingClientRect().width) return;
      maalOgPlacer();
      onStoerrelsesaendringRef.current();
    });
    // Mål bredden på et bladløst element med samme bredde, så murværkets egen højde
    // ikke udløser en ny måling, hver gang placeringen ændres.
    observer.observe(breddemaaler);

    synkroniserRef.current = () => {
      for (const el of observeret) {
        if (el.parentElement === container) continue;
        observer.unobserve(el);
        observeret.delete(el);
        tildelt.delete(el.dataset.kortId!);
      }
      for (const el of container.children as HTMLCollectionOf<HTMLDivElement>) {
        if (observeret.has(el)) continue;
        observer.observe(el);
        observeret.add(el);
      }
      maalOgPlacer();
    };

    return () => {
      observer.disconnect();
      synkroniserRef.current = null;
    };
  }, [kanMaale]);

  useLayoutEffect(() => {
    // Mål og placér i samme layout-effekt, så både fokus og bundtjek ser den færdige placering.
    synkroniserRef.current?.();
  }, [children, kanMaale]);

  return (
    <>
      {kanMaale ? <div ref={breddeRef} aria-hidden="true" /> : null}
      <div
        ref={containerRef}
        role="feed"
        aria-label="Blade fra Aarbogen"
        aria-busy={uddeler}
        style={kanMaale
          ? { position: 'relative' }
          : { display: 'grid', gridTemplateColumns: 'minmax(0, 1fr)', gap: MURVAERK_GAP }}
      >
        {kanMaale ? children.map((kort) => cloneElement(kort, { style: UMAALT_KORT })) : children}
      </div>
    </>
  );
}
