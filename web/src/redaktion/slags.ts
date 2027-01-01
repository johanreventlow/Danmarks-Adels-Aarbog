// Den fælles beskrivelse pr. slags post i redaktionen (#552, etape 3): menu, lister og søgning læser herfra. Hentningen
// ligger i data/redaktionLister.ts, så menuen kan bruge filen uden datalaget.

export type Plads = 'personer' | 'godser' | 'steder' | 'billeder' | 'overblik' | 'mere';
export type ListeRaekke = {
  id: string; navn: string;
  noegle: string;      // nøgleoplysning: »1710–1780«, »baroni«
  sted: string;        // hvor posten står eller bruges
  maerker: string[];   // nøgler i Slags.liste.maerker
  soegetekst: string[]; // det, der søges i
  aar: number[];       // til søgning og sortering; tom, når posten intet årstal har
};
export type Valg = { key: string; label: string };
export type Slags = {
  key: string; ental: string; flertal: string; ikon: string; plads: Plads; iMenu: boolean;
  bedstPaaComputer: boolean;
  /** null: skærmen har sin egen liste. Første sortering er standard. */
  liste: null | { maerker: Valg[]; sorteringer: Valg[] };
};

export const FORAELDRE_MAERKE = 'foraeldre-ikke-afgjort';
const EFTER_NAVN: Valg = { key: 'navn', label: 'A–Å' };
const KUN_NAVN = { maerker: [], sorteringer: [EFTER_NAVN] };
const GODSLISTE = { maerker: [{ key: 'uden-sted', label: 'Uden sted' }], sorteringer: [EFTER_NAVN] };
const FAELLES = { iMenu: true, bedstPaaComputer: true };

// »Narrativer« er ude af menuen (rå bogtekst-rækker uden navn; teksterne redigeres på deres subjekt, #557), men nøglen
// bevares, så dybe links som /redaktion/narrative/:id (fx fra SletHeltDialog) stadig virker.
export const SLAGS: readonly Slags[] = [
  { ...FAELLES, key: 'person', ental: 'Person', flertal: 'Personer', ikon: '☗', plads: 'personer', liste: {
    maerker: [{ key: FORAELDRE_MAERKE, label: 'Forældre ikke afgjort' }, { key: 'ikke-publiceret', label: 'Ikke publiceret' },
      { key: 'levende', label: 'Levende' }, { key: 'privat', label: 'Privat' }],
    sorteringer: [EFTER_NAVN, { key: 'aar', label: 'Født' }] } },
  { ...FAELLES, key: 'family', ental: 'Familie', flertal: 'Familier', ikon: '⚭', plads: 'personer', liste: {
    maerker: [], sorteringer: [EFTER_NAVN, { key: 'aar', label: 'Vielsesår' }] } },
  { ...FAELLES, key: 'slaegt', ental: 'Slægt', flertal: 'Slægten', ikon: '⚘', plads: 'mere', liste: { maerker: [], sorteringer: [] } },
  { ...FAELLES, key: 'narrative', ental: 'Narrativ', flertal: 'Narrativer', ikon: '¶', plads: 'mere', iMenu: false, liste: null },
  { ...FAELLES, key: 'estate', ental: 'Gods', flertal: 'Godser', ikon: '⌂', plads: 'godser', liste: GODSLISTE },
  { ...FAELLES, key: 'steder', ental: 'Sted', flertal: 'Steder', ikon: '⌖', plads: 'steder', liste: null },
  { ...FAELLES, key: 'majorat', ental: 'Majorat', flertal: 'Majorater', ikon: '⚜', plads: 'godser', liste: GODSLISTE },
  { ...FAELLES, key: 'org', ental: 'Organisation', flertal: 'Organisationer', ikon: '◈', plads: 'mere', liste: KUN_NAVN },
  { ...FAELLES, key: 'arms', ental: 'Våben', flertal: 'Våben', ikon: '⛨', plads: 'mere', liste: KUN_NAVN },
  { ...FAELLES, key: 'source', ental: 'Kilde', flertal: 'Kilder', ikon: '§', plads: 'mere', liste: {
    maerker: [], sorteringer: [EFTER_NAVN, { key: 'aar', label: 'År' }] } },
  { ...FAELLES, key: 'media', ental: 'Medie', flertal: 'Billeder', ikon: '▦', plads: 'billeder', liste: null },
  { ...FAELLES, key: 'foraeldre-konflikter', ental: 'Forældre-konflikt', flertal: 'Forældre-konflikter', ikon: '⚠', plads: 'overblik', liste: null },
  { ...FAELLES, key: 'kildepersonaer', ental: 'Kildepersona', flertal: 'Kildepersonaer', ikon: '⌕', plads: 'overblik', liste: null },
  { ...FAELLES, key: 'sammenlign', ental: 'Sammenlign udgaver', flertal: 'Sammenlign udgaver', ikon: '⇄', plads: 'overblik', liste: null },
  { ...FAELLES, key: 'feed', ental: 'Feed-styring', flertal: 'Feed-styring', ikon: '⚑', plads: 'mere', liste: null },
  // Review 37 P11: fortrydelige sletninger, også efter genindlæsning.
  { ...FAELLES, key: 'slettede-personer', ental: 'Slettet person', flertal: 'Slettede personer', ikon: '↺', plads: 'mere', liste: null },
];
export const slagsFor = (key: string): Slags | undefined => SLAGS.find((s) => s.key === key);
