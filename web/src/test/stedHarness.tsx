// Steder-ruden sammen med den fælles kvittering, som Arbejdsbordet viser den. Fortrydelse og »Se historik« hører til
// Arbejdsbordet og prøves i Redaktion.stederKvittering.test.tsx.
import { useState, type ComponentProps } from 'react';
import { SkriveKvittering, kvitteringFraSvar, type Kvittering } from '../components/SkriveKvittering';
import { StedPlacering, type StedOnske } from '../components/kortredaktoer/StedPlacering';

export function StedSide(props: Omit<ComponentProps<typeof StedPlacering>, 'onSvar' | 'onske' | 'onOnskeBrugt'>) {
  const [kvittering, setKvittering] = useState<Kvittering | null>(null);
  const [onske, setOnske] = useState<StedOnske | null>(null);
  return (
    <>
      <StedPlacering {...props} onske={onske} onOnskeBrugt={() => setOnske(null)}
        onBegynd={() => { setKvittering(null); return props.onBegynd?.(); }}
        onSvar={(change, res, { sted, linjer, vis }) => setKvittering({ ...kvitteringFraSvar(change, res), post: sted, linjer, vis })} />
      <SkriveKvittering kvittering={kvittering} onLuk={() => setKvittering(null)} onVis={(p) => setOnske({ id: p.id, historik: false })} />
    </>
  );
}
