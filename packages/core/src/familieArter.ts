// Forholdets art (family.type), som redaktøren kan vælge. En familie fra bogen kan også have 'union' eller ingen art; den vises som ægteskab.
export const FAMILIE_ARTER: readonly { type: string; tekst: string }[] = [
  { type: 'vielse', tekst: 'gift' },
  { type: 'partnerskab', tekst: 'partnerskab' },
  { type: 'ugift union', tekst: 'uden for ægteskab' },
];
