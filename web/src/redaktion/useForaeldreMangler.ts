import { useEffect, useState } from 'react';
import { fetchForaeldreKonflikter, manglerAfgoerelse } from '../data/redaktionRead';

/** Personer, hvis forældre ikke er afgjort (#552). null = henter eller ikke brugt; en fejl er aldrig en tom mængde. */
export function useForaeldreMangler(bruges: boolean, revision: number) {
  const [mangler, setMangler] = useState<ReadonlySet<string> | 'fejl' | null>(null);
  const [forsoeg, setForsoeg] = useState(0);
  useEffect(() => {
    if (!bruges) return;
    let alive = true;
    fetchForaeldreKonflikter({ medNavne: false })
      .then((r) => { if (alive) setMangler(new Set(r.filter(manglerAfgoerelse).map((k) => String(k.personId)))); }, () => { if (alive) setMangler('fejl'); });
    return () => { alive = false; };
  }, [bruges, revision, forsoeg]);
  return { mangler: bruges ? mangler : null, proevIgen: () => { setMangler(null); setForsoeg((n) => n + 1); } };
}
