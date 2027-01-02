import { gaeldendeLinjeRaekker } from './b6Note';
import { foedtISlaegten } from './slaegtsregister';
import type { Model } from './types';

export type VaabenRaekke = { id: string; blasonering: string; note: string };
export type VaabenKobling = { ejerType: 'slaegt' | 'lineage'; ejerId: string; vaabenId: string } | PersonVaabenKobling;
// Et våben sat på en person eller arvet i mandslinjen (databasens public_personvaaben). baerer mangler ved en arving.
export type PersonVaabenKobling = { ejerType: 'person'; ejerId: string; vaabenId: string; baerer?: VaabenBaerer };
export type VaabenBaerer = { relationId: string; navn: string; nedarves: boolean; slaegtIder: string[] };
export type VaabenLinje = { id: string; navn: string; slaegtId?: string | null };
export type VaabenVisning<M> = { vaaben: VaabenRaekke; farve: M | null; maerke: M | null };
export type VaabenOversigt<M> = {
  slaegt: VaabenVisning<M> | null;
  linjer: { linje: VaabenLinje; vaaben: VaabenVisning<M> }[];
  personer: { personId: string; baerer: VaabenBaerer; vaaben: VaabenVisning<M> }[]; // dem, et våben er sat på
  prPerson: Map<string, VaabenVisning<M>>; // også arvingerne
  oevrige: VaabenVisning<M>[];
  maerkeIder: Set<string>;
};

/** Svaret fra public_personvaaben som koblinger. En anden form er en fejl, ikke »ingen våben«. */
export function laesPersonvaaben(svar: unknown): PersonVaabenKobling[] {
  const { baerere, arvinger } = (svar ?? {}) as {
    baerere?: { relation_id: number; person_id: number; vaaben_id: number; nedarves: boolean; navn: string | null; slaegter: number[] }[];
    arvinger?: [number, number][];
  };
  if (!Array.isArray(baerere) || !Array.isArray(arvinger)) throw new Error('PERSONVAABEN_SVAR_UGYLDIGT');
  return [
    ...baerere.map((b): PersonVaabenKobling => ({ ejerType: 'person', ejerId: String(b.person_id), vaabenId: String(b.vaaben_id),
      baerer: { relationId: String(b.relation_id), navn: b.navn ?? 'Person uden navn', nedarves: b.nedarves, slaegtIder: b.slaegter.map(String) } })),
    ...arvinger.map(([person, vaaben]): PersonVaabenKobling => ({ ejerType: 'person', ejerId: String(person), vaabenId: String(vaaben) })),
  ];
}

export const baererTekst = (b: VaabenBaerer): string => b.nedarves ? `${b.navn} og efterkommerne i mandslinjen` : b.navn;

// Farvebilledet er våbnets første brugbare billede, der ikke er et mærke. Har våbnet kun sit eget mærke, er det også
// farvebilledet: ét billede kan være begge dele (projektejeren 7/12); med årbogstonen slået til tegner web det lille
// mærke gennem årbogsfiltret (SlaegtsMaerke, foreløbig slået fra). Et medie, der er mærke for et andet våben (erMaerke), bliver aldrig farve.
export function vaabenFarve<M extends { maerke?: boolean }>(
  medier: readonly M[], brugbar: (m: M) => boolean, erMaerke: (m: M) => boolean = (m) => m.maerke === true,
): M | null {
  return medier.find((m) => !erMaerke(m) && m.maerke !== true && brugbar(m))
    ?? medier.find((m) => m.maerke === true && brugbar(m))
    ?? null;
}

export function vaabenOversigt<M extends { id: string; maerke?: boolean }>({
  vaaben, koblinger, medierPrVaaben, linjer, slaegtId, brugbar = () => true, medOevrige = true,
}: {
  vaaben: VaabenRaekke[]; koblinger: VaabenKobling[]; medierPrVaaben: Record<string, M[]>;
  linjer: VaabenLinje[]; slaegtId: string | null; brugbar?: (m: M) => boolean;
  medOevrige?: boolean; // våben uden kobling hører ikke til en bestemt slægt og vises kun hos standardslægten
}): VaabenOversigt<M> {
  const maerkeIder = new Set(
    Object.values(medierPrVaaben).flat().filter((m) => m.maerke === true).map((m) => m.id),
  );
  const visninger = vaaben.map((raekke) => {
    const medier = medierPrVaaben[raekke.id] ?? [];
    const farve = vaabenFarve(medier, brugbar, (m) => maerkeIder.has(m.id));
    const maerke = medier.find((m) => m.maerke === true && brugbar(m)) ?? farve;
    return { vaaben: raekke, farve, maerke };
  });
  const prId = new Map(visninger.map((v) => [v.vaaben.id, v]));
  const koblet = new Set(koblinger.map((k) => k.vaabenId));
  const slaegtsKobling = koblinger.find((k) => k.ejerType === 'slaegt' && k.ejerId === slaegtId);
  const prLinje = new Map(koblinger.filter((k) => k.ejerType === 'lineage').map((k) => [k.ejerId, k.vaabenId]));

  return {
    slaegt: slaegtsKobling ? prId.get(slaegtsKobling.vaabenId) ?? null : null,
    linjer: linjer.flatMap((linje) => {
      if (slaegtId != null && linje.slaegtId != null && linje.slaegtId !== slaegtId) return [];
      const vaabenId = prLinje.get(linje.id);
      const visning = vaabenId == null ? undefined : prId.get(vaabenId);
      return visning ? [{ linje, vaaben: visning }] : [];
    }),
    personer: koblinger.flatMap((k) => {
      const visning = prId.get(k.vaabenId);
      return k.ejerType === 'person' && k.baerer && visning && slaegtId != null && k.baerer.slaegtIder.includes(slaegtId)
        ? [{ personId: k.ejerId, baerer: k.baerer, vaaben: visning }] : [];
    }),
    prPerson: new Map(koblinger.flatMap((k) => {
      const visning = k.ejerType === 'person' ? prId.get(k.vaabenId) : undefined;
      return visning ? [[k.ejerId, visning] as const] : [];
    })),
    oevrige: medOevrige ? visninger.filter((v) => !koblet.has(v.vaaben.id)) : [],
    maerkeIder,
  };
}

// Våbnet ved en person (personsidens slægtskort): personens eget eller arvede våben (personIder: personen og dens andre poster); ellers linjens eget våben, når personens linjer i den viste udgave peger på
// præcis ét linjevåben; ellers slægtens. Står personen i flere linjer med hver sit våben, vælger visningen ikke selv
// mellem dem. Har linjevåbnet intet brugbart billede, er mærket tomt (monogrammet) — ikke slægtens våben i stedet.
export function personensVaaben<M>(
  oversigt: Pick<VaabenOversigt<M>, 'slaegt' | 'linjer' | 'prPerson'>, linjeIder: readonly string[], personIder: readonly string[] = [],
): VaabenVisning<M> | null {
  for (const id of personIder) {
    const eget = oversigt.prPerson.get(id);
    if (eget) return eget;
  }
  const egne = new Map(oversigt.linjer
    .filter((l) => linjeIder.includes(l.linje.id))
    .map((l) => [l.vaaben.vaaben.id, l.vaaben]));
  return egne.size === 1 ? [...egne.values()][0] : oversigt.slaegt;
}

/** Personens poster (personIder til personensVaaben): våbnet kan være sat på en anden udgaves post for samme person. */
export const vaabenPersonIder = (model: Pick<Model, 'byId'>, id: string): string[] =>
  [...new Set([id, ...(model.byId[id]?.mergedFrom ?? []).map((m) => m.personId)])];

// Forsidens personkort: linjerne, hvis våben personen kan føre (gives til personensVaaben), i den nyeste udgave, der
// placerer personen. Personsiden følger sin valgte udgave, så de to kan afvige, hvis udgaverne er uenige om linjen.
// null = ingen linje i slægten: en indgift får aldrig ægtefællens våben.
export function vaabenLinjeIder(model: Model, id: string): string[] | null {
  if (!foedtISlaegten(model, id)) return null;
  const raekker = model.linjeRaekkerBy?.[id] ?? [];
  const aar = (sourceId: string) => model.udgaver?.find((u) => u.sourceId === sourceId)?.aar ?? Number.NEGATIVE_INFINITY;
  const nyeste = raekker.reduce<string | null>((b, r) => (b == null || aar(r.sourceId) > aar(b) ? r.sourceId : b), null);
  const gaeldende = nyeste == null ? [] : gaeldendeLinjeRaekker(raekker, model.sourcesBy?.[id], nyeste);
  return [...new Set(gaeldende.flatMap((r) => (r.lineageId != null ? [r.lineageId] : [])))];
}
