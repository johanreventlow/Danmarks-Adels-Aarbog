// Slægterne, brugeren kan se, fra databasen (docs/superpowers/specs/2026-12-25-flere-slaegter-visning-design.md, 2.1 A). Ét kald for hele appen, delt med våbnene.
// Reventlow står i koden (nav.ts), så siden kan tegnes, før listen er hentet. Listen gemmes ikke i browseren og hentes igen
// ved login og logout.
import { createContext, useContext, useMemo, useSyncExternalStore } from 'react';
import { synligeSlaegter, type SlaegtRaekke } from '@daa/core';
import { supabase } from '../supabase';
import { SLAEGTER, STANDARD_SLAEGT, type Slaegt } from './nav';
import { saetOffentligeSlaegter } from './slaegtLager';
import { glemSlaegtRaekker, hentSlaegtRaekker } from './slaegtRaekker';

export type Slaegtsliste = {
  slaegter: readonly Slaegt[];
  klar: boolean; // listen er hentet og kan bruges
  fejl: boolean; // den kunne ikke hentes, eller svaret kan ikke bruges: kun standardslægten vises
  proevIgen: () => void;
};

type Tilstand = { raekker: SlaegtRaekke[] | null; fejl: boolean };
const TOM: Tilstand = { raekker: null, fejl: false };
let tilstand = TOM;
let igang = 0; // nummeret på den hentning, hvis svar gælder; 0 = ingen
let numre = 0;
let brugerId: string | null | undefined;
const lyttere = new Set<() => void>();
const saet = (ny: Tilstand) => { tilstand = ny; lyttere.forEach((l) => l()); };

function hent(): void {
  if (igang) return;
  const nr = ++numre;
  igang = nr;
  hentSlaegtRaekker().then(
    (raekker) => {
      if (igang !== nr) return;
      const offentlige = synligeSlaegter(raekker, false, STANDARD_SLAEGT);
      saetOffentligeSlaegter(offentlige);
      if (!offentlige) { console.warn('[slaegter] listen er tom eller mangler standardslægten'); glemSlaegtRaekker(); }
      saet({ raekker: offentlige ? raekker : null, fejl: !offentlige });
    },
    (e) => {
      if (igang !== nr) return;
      console.warn('[slaegter] kunne ikke hentes:', e);
      saet({ raekker: null, fejl: true });
    },
  );
}

function forfra(): void {
  igang = 0;
  glemSlaegtRaekker();
  saetOffentligeSlaegter(null);
  saet(TOM);
}

function proevIgen(): void { forfra(); hent(); }

supabase.auth.onAuthStateChange((event, session) => {
  const id = session?.user.id ?? null;
  if (event === 'INITIAL_SESSION' && brugerId === undefined) { brugerId = id; return; }
  if (id === brugerId && event !== 'SIGNED_OUT' && event !== 'USER_UPDATED') return;
  brugerId = id;
  forfra();
  // Supabase-kald må først starte, når auth-callbacken er afsluttet.
  if (lyttere.size) setTimeout(() => { if (lyttere.size) hent(); }, 0);
});

function abonner(opdater: () => void) {
  lyttere.add(opdater);
  hent();
  return () => { lyttere.delete(opdater); };
}
// Uden behov for listen lyttes der ikke, og intet hentes; er den hentet, bruges den.
const afvent = () => () => {};
const snapshot = () => tilstand;

/** `aktiv`: siden har brug for listen. `redaktoer`: ser også slægter, der ikke er udgivet; er rollen ukendt, er man læser. */
export function useSlaegtsliste(aktiv: boolean, redaktoer: boolean): Slaegtsliste {
  const { raekker, fejl } = useSyncExternalStore(aktiv ? abonner : afvent, snapshot);
  return useMemo(() => {
    const synlige = raekker && synligeSlaegter(raekker, redaktoer, STANDARD_SLAEGT);
    return {
      slaegter: synlige?.map(({ id, slug, navn, ikkeUdgivet }) => ({ id, slug, navn, ...(ikkeUdgivet ? { ikkeUdgivet } : {}) })) ?? SLAEGTER,
      klar: !!synlige, fejl, proevIgen,
    };
  }, [raekker, redaktoer, fejl]);
}

const SlaegterContext = createContext<Slaegtsliste>({ slaegter: SLAEGTER, klar: false, fejl: false, proevIgen: () => {} });
export const SlaegterProvider = SlaegterContext.Provider;
/** Slægterne på den viste side. Uden for læserfladen (Redaktionen): kun standardslægten. */
export const useSlaegter = (): Slaegtsliste => useContext(SlaegterContext);
