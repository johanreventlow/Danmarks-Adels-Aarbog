// Kan årstallene passe sammen? (R40-02) Bruges lige før et gem: redaktøren bliver spurgt, men kan altid gemme, for kilden kan
// skrive det sådan. Kun hele, kendte årstal sammenlignes; »før 1700« og ulæselige datoer giver aldrig et spørgsmål.
import { datoGraenserFor, eraAdvarsel, normaliserOcrDato, type Model, type PersonFamilie } from '@daa/core';
import type { Change } from '../data/redaktionWrite';
import type { RedPerson } from '../data/redaktionRead';

type Medlem = { personId: string; rolle?: string };
export type AarstalsGrundlag = {
  persons: RedPerson[];
  model?: Model | null;
  aabenFamilie?: { personId: string; familie: PersonFamilie }; // nyere end modellen
  familier: { familyId: string; partnere: Medlem[]; boern: Medlem[] }[]; // familiesidens, også nyere end modellen
};
type Familie = { id: string; foraeldre: string[]; boern: string[] };
type Person = { navn: string; foedsel: number | null; doed: number | null };

const foedte = (boern: Medlem[]) => boern.filter((b) => b.rolle === 'barn').map((b) => b.personId);

function familierFra({ model, aabenFamilie, familier }: AarstalsGrundlag): Familie[] {
  const nye: Familie[] = familier.map((f) => ({ id: f.familyId, foraeldre: f.partnere.map((p) => p.personId), boern: foedte(f.boern) }));
  if (aabenFamilie) {
    const { personId, familie } = aabenFamilie;
    familie.somPartner.forEach((f) => nye.unshift({ id: f.familyId, foraeldre: [personId, ...f.partnere.map((p) => p.personId)], boern: foedte(f.boern) }));
    familie.somBarn.filter((f) => f.rolle === 'barn').forEach((f) => nye.unshift({ id: f.familyId, foraeldre: f.foraeldre.map((p) => p.personId), boern: [personId] }));
  }
  const kendte = new Set(nye.map((f) => f.id));
  const gamle = Object.values(model?.indexes.unionById ?? {}).map((u): Familie => ({
    id: u.id.replace(/^f/, ''), foraeldre: [u.p1, u.p2].filter((p): p is string => p != null), boern: model?.indexes.childrenByUnion[u.p1]?.[u.id] ?? [],
  })).filter((f) => !kendte.has(f.id) && !(aabenFamilie && [...f.foraeldre, ...f.boern].includes(aabenFamilie.personId)));
  return [...nye, ...gamle];
}

function aarAf(raw: unknown): number | null {
  const tekst = String(raw ?? '');
  const g = datoGraenserFor(tekst);
  // »ca. 1700« og »1700?« har også grænser inden for ét år, men året er ikke sikkert.
  if (g?.qualifier || ['uncertain', 'ambiguous'].includes(normaliserOcrDato(tekst.trim()).certainty ?? '')) return null;
  const [min, max] = [g?.min?.slice(0, 4), g?.max?.slice(0, 4)];
  return min && min === max ? Number(min) : null;
}

function foraeldreOgBarn(foraelder: Person, barn: Person): string[] {
  if (!eraAdvarsel(barn.foedsel, [foraelder])) return [];
  const aar = [foraelder.foedsel != null && `født ${foraelder.foedsel}`, foraelder.doed != null && `død ${foraelder.doed}`].filter(Boolean).join(' og ');
  return [`${barn.navn} er født ${barn.foedsel}, men forælderen ${foraelder.navn} er ${aar}.`];
}

// kobling: den ændring, der følger lige efter en oprettelse; den nye person har tomt id i den.
export function aarstalslinjer(c: Change, grundlag: AarstalsGrundlag, kobling?: Change): string[] {
  const p = c.payload ?? {};
  const aendret = new Map<string, Person>();
  const person = (id: string): Person => {
    const r = aendret.get(id) ?? grundlag.persons.find((x) => x.id === id);
    if (!r) return { navn: '', foedsel: null, doed: null };
    return 'foedsel' in r ? r : { navn: r.fuldtNavn ?? r.navn, foedsel: r.born, doed: r.doed ?? null };
  };
  const egne = (id: string) => {
    const { navn, foedsel, doed } = person(id);
    return foedsel != null && doed != null && foedsel > doed ? [`${navn} er født ${foedsel} og død ${doed}.`] : [];
  };
  const par = (foraeldre: string[], boern: string[]) => foraeldre.flatMap((f) => boern.flatMap((b) => foraeldreOgBarn(person(f), person(b))));
  const koblet = (k: Change): string[] => {
    const familie = (id: unknown) => familierFra(grundlag).find((f) => f.id === String(id));
    if (k.art === 'tilfoejBarn') return par(familie(k.payload?.familyId)?.foraeldre ?? [], [String(k.payload?.barnId)]);
    if (k.art === 'tilfoejPartner') return par([String(k.payload?.personId)], familie(k.payload?.familyId)?.boern ?? []);
    if (k.art === 'flytBarn' && k.rolle === 'barn') return par(familie(k.tilFamilyId)?.foraeldre ?? [], [String(k.personId)]);
    return [];
  };

  if (c.art === 'opretPerson') {
    aendret.set('', { navn: String(p.navn ?? ''), foedsel: aarAf(p.foedtRaw), doed: aarAf(p.doedRaw) });
    return [...egne(''), ...(kobling ? koblet(kobling) : [])];
  }
  const skriverAar = ['redigerOplysning', 'tilfoejOplysning', 'opretFakta', 'fakta', 'retLaesefejl'].includes(c.art)
    && c.subjektType === 'person' && (c.felt === 'foedt' || c.felt === 'doed');
  if (!skriverAar) return koblet(c);
  const id = String(c.subjektId);
  // En rettet læsefejl har den nye dato i payload.ny (byggOcrPaastand).
  const aar = aarAf(p.dateRaw ?? (p.ny as { date_raw?: unknown } | undefined)?.date_raw ?? c.vaerdi);
  if (aar == null) return [];
  // Kun det år, der skrives: en gammel uoverensstemmelse i det andet felt er ikke det, der bliver gemt nu.
  aendret.set(id, { ...person(id), [c.felt === 'foedt' ? 'foedsel' : 'doed']: aar });
  const familier = familierFra(grundlag);
  return [...new Set([
    ...egne(id),
    ...(c.felt === 'foedt' ? familier.filter((f) => f.boern.includes(id)).flatMap((f) => par(f.foraeldre, [id])) : []),
    ...familier.filter((f) => f.foraeldre.includes(id)).flatMap((f) => par([id], f.boern)),
  ])];
}
