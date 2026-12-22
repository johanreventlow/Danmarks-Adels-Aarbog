// Hjælp til tekst, der kun er til skærmlæsere (#820, R38-30).
import { useEffect, type CSSProperties } from 'react';

export const kunSkaermlaeser: CSSProperties = { position: 'absolute', width: 1, height: 1, margin: -1, padding: 0, overflow: 'hidden', clipPath: 'inset(50%)', whiteSpace: 'nowrap', border: 0 };

/** Sender teksten op til et statusfelt, der bliver stående, og tømmer det, når komponenten fjernes. */
export function useMeldOp(tekst: string, meld: (tekst: string) => void) {
  useEffect(() => { meld(tekst); return () => meld(''); }, [tekst, meld]);
}
