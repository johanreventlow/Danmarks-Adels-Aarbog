// Stamtræet tegnes af slægtens udsnit, mens hele registret er på vej (#622 punkt 1b, trin 2). Det, der kræver resten, venter som data og ikke som en
// funktion: den ville bruge den gamle model. Udføres af StortTrae (»midte« af Folgesvend) efter den første tegning med hele registret.
export type Ventende =
  | { slags: 'vaelg' | 'veje' | 'midte'; id: string }
  | { slags: 'gren'; vej: string[] }
  | { slags: 'iFamilie'; a: string | null; b: string }; // a: null er »mig«, som udsnittet ikke kender
export type Resten = {
  helt: boolean; // hele registret er hentet
  kender: (id: string) => boolean; // personen er hentet med hele sin familie
  venter: Ventende | null;
  henter: boolean; // noget, læseren har bedt om, venter på resten; også en adresse
  fejlede: boolean;
  vent: (v: Ventende | null) => void;
  proevIgen: () => void;
};
/** Siden har hele registret fra begyndelsen. */
export const HELE: Resten = { helt: true, kender: () => true, venter: null, henter: false, fejlede: false, vent: () => {}, proevIgen: () => {} };
