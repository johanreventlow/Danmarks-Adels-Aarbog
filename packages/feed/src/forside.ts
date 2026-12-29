// Forsidens minimumskrav til personer (spec docs/superpowers/specs/2026-11-24-forside-minimumskrav-design.md,
// projektejeren 24/11). Gælder kun forsiden — personsiden viser stadig alle offentlige personer. Anvendes oven på
// GDPR-gaten i levende.ts (kun sikkert døde) og kun når FeedInputs.forsideKrav er sat.
import { UDEN_NAVN, UNAVNGIVET_BARN } from '@daa/core';
import { forsideLivsdatoOk } from './forsideLivsdato';
import type { FeedAux, HaendelserBy, Model } from './types';

// Krav 2 og 3 bor i forsideLivsdato.ts (uden @daa-værdi-importer), så forside-filens Vercel-funktion kan bruge dem.
export * from './forsideLivsdato';

type ModelPerson = Model['persons'][number];

export const FORSIDE_MIN_BIO = 200;

export type ForsideKontekst = {
  dagsAar: number;
  haendelserBy: HaendelserBy;
  officesBy: FeedAux['officesBy'];
  // Krav 4's billed-gren. Web sender det først med spor 2 (billederne fra 2018-20-PDF'en).
  personerMedBillede?: ReadonlySet<string>;
};

// Et rollenavn i parentes (»(Søn)«, »(Hustru)«), »Ukendt«, »N. N.«/»NN« eller visningens pladsholder for en person uden navn (»Unavngivet barn«,
// »(uden navn)«, @daa/core personNavn.ts) er ikke et navn. »(Anna?)« er et usikkert, men rigtigt navn.
// Samme regel som private.tillaeg_har_navn (dubletsøgningen); tests/fixtures/navn-pladsholdere.json prøver begge.
const ROLLENAVN = /^\(\s*(søn|datter|barn|dreng|pige|dødfødt\s+søn|dødfødt\s+datter|hustru|hustruen|mand|ukendt)\s*\)/iu;
// »Ukendt« kun alene: »Ukendtsen« er et navn.
const UKENDT = /^ukendt$/i;
const NN = /^N\.?\s?N(\.|(?!\p{L}))/iu;

export function harRigtigtNavn(name: string): boolean {
  const n = name.trim();
  if (n === '' || n === UNAVNGIVET_BARN || n === UDEN_NAVN) return false;
  return !ROLLENAVN.test(n) && !NN.test(n) && !UKENDT.test(n);
}

// Noget at fortælle: biografi, titel, embede, en hændelse der kan blive et kort (ikke rygrad), eller et billede.
export function harIndhold(p: ModelPerson, k: ForsideKontekst): boolean {
  if (p.bio.trim().length >= FORSIDE_MIN_BIO) return true;
  if (p.title.trim() !== '') return true;
  if ((k.officesBy[p.id]?.length ?? 0) > 0) return true;
  if ((k.haendelserBy[p.id] ?? []).some((h) => !h.rygrad)) return true;
  return k.personerMedBillede?.has(p.id) ?? false;
}

// Krav 1-3: alt, der kan afgøres uden personens biografi, livsdatoer og øvrige indhold. Feedets direkte hentning henter
// kun biografier og livsdatoer for dem, der består (#607 pkt 1c); harIndhold afgøres bagefter.
export function kanBliveForsideVaerdig(p: ModelPerson, dagsAar: number): boolean {
  return harRigtigtNavn(p.name) && forsideLivsdatoOk(p, dagsAar);
}

export function erForsideVaerdig(p: ModelPerson, k: ForsideKontekst): boolean {
  return kanBliveForsideVaerdig(p, k.dagsAar) && harIndhold(p, k);
}

// Som kunSikkertDoede: udtynder persons/byId; indexes røres ikke (slægtskabsstien skal kunne gå gennem alle).
export function kunForsideVaerdige(model: Model, k: ForsideKontekst): Model {
  const persons = model.persons.filter((p) => erForsideVaerdig(p, k));
  const byId: Model['byId'] = {};
  for (const p of persons) byId[p.id] = p;
  return { ...model, persons, byId };
}
