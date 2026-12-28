// Dødskorset efter en uddød slægts navn (forsiden, menuen og registret; aldrig ved personer). Tegnet selv, fordi skriftens † er pyntet.
import { erUddoed } from '@daa/core';
import { T } from '../theme';

/** `stor`: tynd streg ved det store navn på forsiden; i små størrelser bliver den for utydelig (projektejeren 28/12). */
export function Doedskors({ slug, stor = false }: { slug: string; stor?: boolean }) {
  if (!erUddoed(slug)) return null;
  return (
    <>
      {' '}
      <svg role="img" aria-label="uddød slægt" viewBox="0 0 40 64" style={{ height: '.6em', width: '.375em', overflow: 'visible' }}>
        <title>Uddød slægt</title>
        <path d="M20 0V64M2 20H38" stroke={T.inkMuted} strokeWidth={stor ? 4 : 5.5} fill="none" />
      </svg>
    </>
  );
}
