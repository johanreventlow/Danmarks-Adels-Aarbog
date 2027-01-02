// »Følg«: en fulgt slægt står først på forsiden. Huskes kun i denne browser, som »Det er mig«.
import { useState } from 'react';
import { skiftFulgt } from '@daa/core';
import { radius } from '@daa/theme';
import { gemFulgte, laesFulgte } from '../data/egneSlaegter';
import { T } from '../theme';

export function FoelgKnap({ slug }: { slug: string }) {
  const [fulgte, setFulgte] = useState(laesFulgte);
  const foelger = fulgte.includes(slug);
  const skift = () => { const ny = skiftFulgt(laesFulgte(), slug); gemFulgte(ny); setFulgte(ny); };
  return (
    <button type="button" aria-pressed={foelger} onClick={skift} title="Slægter, du følger, står først på forsiden"
      style={{ alignSelf: 'flex-start', minHeight: 44, padding: '0 18px', fontFamily: T.sans, fontSize: 14, fontWeight: 600, borderRadius: radius.field, border: `1px solid ${foelger ? T.bordeaux : T.lineStrong}`, background: foelger ? T.bordeauxTint : T.surfaceRaised, color: foelger ? T.bordeaux : T.ink, cursor: 'pointer' }}>
      {foelger ? 'Følger ✓' : 'Følg'}
    </button>
  );
}
