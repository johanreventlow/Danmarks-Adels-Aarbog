// Stamtræets fokusvisning (webredesign fase 5c, tegningerne »Stamtræ · fokus (web/mobil)«) som rækker:
// forældre · søskende · gift · børn. Ren funktion over modellen, så reglerne kan testes uden DOM.
//
// Regler (overdragelsen §Stamtræet, invariant 5–7):
// - Hele søskendeflokken: børn af alle viste forældre, ikke kun den primære.
// - Halvsøskende nævnes KUN, når begge fødselsfamilier har en kendt anden forælder, og de to er forskellige.
//   Familie-id'et alene siger intet: efter samme_som-sammenfoldningen kan samme forældrepar have én familie
//   pr. udgave, og en manglende kant er ingen oplysning om halvsøskende.
// - Samme ægtefælle i flere familier (fx én pr. udgave) er ét ægteskab.
// - »Mor/Far ikke registreret« kun med præcis én forælder af kendt køn.
// - Usikre slægtskaber (formodet/omstridt) bærer ordet; komponenten tegner kanten stiplet.
// - Forældre, der ikke var gift, er ikke et ægteskab: de står kun som overskrift over deres fælles børn.
// - Børn grupperes pr. ægteskab, når data knytter dem til ét af personens ægteskaber; ellers samlet med note.
// - Er udgaverne uenige om barnets anden forælder (udgaveUenig.ts), står barnet under HVERT ægteskab, en udgave
//   knytter det til, med uenigheden som mærke; ellers kun under det første.
// - Børn står i Aarbogens rækkefølge (sorterBoernEfterBogen); søskende i dagens rækkefølge.
//
// Flyttet fra web/src/data/fokusTrae.ts (mobil-paritet, batch 6), så mobilens personskærm og fokus-stamtræ bruger
// samme rækker; web re-eksporterer fra den gamle sti.
import type { FamilieModel, ModelPerson } from './types';
import { childrenOf, parentsOf } from './modelTraversering';
import { konfTekst } from './konfTekst';
import { sorterBoernEfterBogen } from './bogensOrden';
import { parSkilsmisse } from './skilsmisse';
import { udgaveUenighed, type UdgaveUenighed } from './udgaveUenig';

// udgaveUenig: kun sat for et barn, som udgaverne er uenige om den anden forælder til.
export type FokusRelation = { person: ModelPerson; konf: string; udgaveUenig?: UdgaveUenighed };
export type FokusForaelder = FokusRelation & { rolle: 'Far' | 'Mor' | 'Forælder' };
export type FokusSoeskende = FokusRelation & { halv: boolean; iFokus: boolean };
export type FokusAegteskab = { unionId: string | null; aegtefaelleId: string | null; navn: string; skilt: boolean; ugift?: true }; // ugift: aegtefaelleId er altid sat
export type FokusBoerneGruppe = { aegteskab: FokusAegteskab | null; boern: FokusRelation[] };
export type FokusRaekker = {
  foraeldre: FokusForaelder[];
  manglendeForaelder: string | null;
  soeskende: FokusSoeskende[];
  aegteskaber: FokusAegteskab[];
  boerneGrupper: FokusBoerneGruppe[];
  boerneNote: string | null;
  antalBoern: number;
  harUsikre: boolean;
};

export const BOERN_UDEN_AEGTESKAB = 'Det er ikke registreret, hvilket ægteskab børnene stammer fra.';

const INGEN_UNION = '__none';

// Den anden forælder i barnets fødselsfamilie under `foraelder` (kanonisk), eller null hvis ukendt. Står barnet i
// flere familier med forskellige andre forældre (udgaverne er uenige om moderen), er den ukendt: ellers afgjorde
// familiernes rækkefølge, hvem der blev kaldt halvsøskende.
function andenForaelder(model: FamilieModel, barn: string, foraelder: string): string | null {
  const canon = (id: string) => model.canonicalIdById?.[id] ?? id;
  const andre = new Set<string>();
  for (const [k, boern] of Object.entries(model.indexes.childrenByUnion[foraelder] ?? {})) {
    if (k === INGEN_UNION || !boern.some((b) => canon(b) === barn)) continue;
    const u = model.indexes.unionById?.[k];
    if (!u) continue;
    const raa = canon(u.p1) === foraelder ? u.p2 : u.p1;
    if (raa) andre.add(canon(raa));
  }
  return andre.size === 1 ? [...andre][0] : null;
}

// Halvsøskende under den fælles forælder `foraelder` (kanoniske id'er): begge børns anden forælder er kendt og
// forskellig. Flertydig eller ukendt anden forælder → falsk.
export function erHalvSoeskende(model: FamilieModel, a: string, b: string, foraelder: string): boolean {
  const egen = andenForaelder(model, a, foraelder);
  const deres = andenForaelder(model, b, foraelder);
  return egen != null && deres != null && egen !== deres;
}

/** Overskriften over en børneflok, eller null, når flokken ikke skal deles op (højst ét ægteskab og ingen børn uden for ægteskab). */
export function boerneGruppeTitel(r: Pick<FokusRaekker, 'aegteskaber' | 'boerneGrupper'>, g: FokusBoerneGruppe): string | null {
  if (r.aegteskaber.length < 2 && !r.boerneGrupper.some((x) => x.aegteskab?.ugift)) return null;
  if (!g.aegteskab) return 'Ægteskab ikke registreret';
  return `Med ${g.aegteskab.navn}${g.aegteskab.ugift ? ' (uden for ægteskab)' : ''}`;
}

export function byggFokusRaekker(model: FamilieModel, focusId: string): FokusRaekker | null {
  const f = model.byId[focusId];
  if (!f) return null;
  const canon = (id: string) => model.canonicalIdById?.[id] ?? id;
  const konf = (barn: string, foraelder: string) => konfTekst(model.indexes.konfByEdge?.[`${barn}|${foraelder}`]);

  // Forældre.
  const foraeldreP = parentsOf(model, focusId);
  const foraeldre: FokusForaelder[] = foraeldreP.map((p) => ({
    person: p, konf: konf(focusId, p.id),
    rolle: p.koen === 'mand' ? 'Far' : p.koen === 'kvinde' ? 'Mor' : 'Forælder',
  }));
  let manglendeForaelder: string | null = null;
  if (foraeldre.length === 1) {
    const r = foraeldre[0].rolle;
    manglendeForaelder = r === 'Far' ? 'Mor ikke registreret' : r === 'Mor' ? 'Far ikke registreret' : 'Den anden forælder er ikke registreret';
  } else if (foraeldre.length === 0) {
    manglendeForaelder = model.parentsUnknownByPerson?.[focusId] ? 'Forældrene kendes ikke ifølge bogen' : 'Forældre ikke registreret';
  }

  // Søskende: hele flokken under alle viste forældre, hver forælders børn i Aarbogens rækkefølge (samme regel som
  // børnelisten og kolonne-stamtræet; før stod de i indlæsningsrækkefølge, prod 392 2026-11-24).
  const set = new Map<string, ModelPerson>();
  if (foraeldreP.length === 0) set.set(f.id, f);
  for (const p of foraeldreP) {
    for (const b of sorterBoernEfterBogen(childrenOf(model, p.id), p.id, model.bogNrBy, model.udgaver)) if (!set.has(b.id)) set.set(b.id, b);
  }
  if (!set.has(f.id)) set.set(f.id, f);
  const soeskende: FokusSoeskende[] = [...set.values()].map((s) => {
    const faelles = foraeldreP.filter((p) => model.indexes.childIdx[p.id]?.has(s.id));
    let halv = false;
    if (s.id !== f.id && faelles.length > 0) {
      const p = faelles[0];
      halv = erHalvSoeskende(model, f.id, s.id, p.id);
    }
    const usikker = faelles.map((p) => konf(s.id, p.id)).find(Boolean) ?? '';
    return { person: s, konf: usikker, halv, iFokus: s.id === f.id };
  });

  // Ægteskaber: fra unionerne (med id), ellers spousesBy; samme ægtefælle er ét ægteskab.
  const aegteskaber: FokusAegteskab[] = [];
  const ugifte: FokusAegteskab[] = [];
  const erSkilt = (aegtefaelleId: string | null) => aegtefaelleId != null && !!parSkilsmisse(model, focusId, aegtefaelleId);
  const findAegteskab = (aegtefaelleId: string | null, navn: string) =>
    aegteskaber.find((a) => (aegtefaelleId ? a.aegtefaelleId === aegtefaelleId : !a.aegtefaelleId && a.navn === navn));
  const unioner = Object.values(model.indexes.unionById ?? {}).filter((u) => canon(u.p1) === focusId || (u.p2 != null && canon(u.p2) === focusId));
  for (const u of unioner) {
    const andenRaa = canon(u.p1) === focusId ? u.p2 : u.p1;
    const anden = andenRaa ? canon(andenRaa) : null;
    // En familie med kun én partner og intet navn er ikke et ægteskab, men børn med ukendt anden forælder.
    if (!anden && !u.p2_name) continue;
    const navn = (anden && model.byId[anden]?.name) || u.p2_name || 'Ægtefælle uden navn';
    const id = anden && model.byId[anden] ? anden : null;
    if (id && model.indexes.medforaeldreBy?.[focusId]?.includes(id)) {
      if (!ugifte.some((a) => a.aegtefaelleId === id)) ugifte.push({ unionId: u.id, aegtefaelleId: id, navn, skilt: false, ugift: true });
    } else if (!findAegteskab(id, navn)) aegteskaber.push({ unionId: u.id, aegtefaelleId: id, navn, skilt: erSkilt(id) });
  }
  if (aegteskaber.length === 0) {
    for (const s of model.indexes.spousesBy[focusId] ?? []) {
      if (!s.name && !s.id) continue;
      if (!findAegteskab(s.id, s.name)) aegteskaber.push({ unionId: null, aegtefaelleId: s.id, navn: s.name || 'Ægtefælle uden navn', skilt: erSkilt(s.id) });
    }
  }

  // Børn: grupperet pr. ægteskab, når der er flere ægteskaber og data knytter børnene til ét af dem.
  // I Aarbogens rækkefølge (stamtavlenummeret); grupperne nedenfor filtrerer boernP og arver den.
  const boernP = sorterBoernEfterBogen(childrenOf(model, focusId), focusId, model.bogNrBy, model.udgaver);
  const uenighed = new Map(boernP.map((b) => [b.id, udgaveUenighed(model, b.id)]));
  const boernRel = (b: ModelPerson): FokusRelation => {
    const u = uenighed.get(b.id);
    return u ? { person: b, konf: konf(b.id, focusId), udgaveUenig: u } : { person: b, konf: konf(b.id, focusId) };
  };
  let boerneGrupper: FokusBoerneGruppe[] = [];
  let boerneNote: string | null = null;
  if ((aegteskaber.length >= 2 || ugifte.length > 0) && boernP.length > 0) {
    const cbu = model.indexes.childrenByUnion[focusId] ?? {};
    const tildelt = new Set<string>();
    for (const a of [...aegteskaber, ...ugifte]) {
      // Samme ægtefælle i flere unioner: børnene fra alle dem samles under ægteskabet.
      const keys = unioner.filter((u) => {
        const andenRaa = canon(u.p1) === focusId ? u.p2 : u.p1;
        const anden = andenRaa ? canon(andenRaa) : null;
        return a.aegtefaelleId ? anden === a.aegtefaelleId : u.id === a.unionId;
      }).map((u) => u.id);
      const ider = new Set(keys.flatMap((k) => (cbu[k] ?? []).map(canon)));
      // Et barn, som udgaverne knytter til forskellige ægteskaber, står under hvert af dem (ikke kun det første).
      const uenigHer = (b: ModelPerson) => !!uenighed.get(b.id)?.foraeldre.some((f) => f.unions.some((k) => keys.includes(k)));
      const boern = boernP.filter((b) => ider.has(b.id) && (!tildelt.has(b.id) || uenigHer(b)));
      boern.forEach((b) => tildelt.add(b.id));
      if (boern.length) boerneGrupper.push({ aegteskab: a, boern: boern.map(boernRel) });
    }
    const rest = boernP.filter((b) => !tildelt.has(b.id));
    if (rest.length) {
      boerneGrupper.push({ aegteskab: null, boern: rest.map(boernRel) });
      boerneNote = BOERN_UDEN_AEGTESKAB;
    }
  } else if (boernP.length > 0) {
    boerneGrupper = [{ aegteskab: null, boern: boernP.map(boernRel) }];
  }

  const harUsikre = foraeldre.some((x) => x.konf) || soeskende.some((x) => x.konf) || boerneGrupper.some((g) => g.boern.some((x) => x.konf));
  return { foraeldre, manglendeForaelder, soeskende, aegteskaber, boerneGrupper, boerneNote, antalBoern: boernP.length, harUsikre };
}
