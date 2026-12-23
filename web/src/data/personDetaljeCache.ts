// Personsidens detaljer (biografi, fakta, embeder, godser, billeder), gemt kort tid (#607 pkt 3c og 3d):
// - 3d: går læseren tilbage til en person, vises detaljen straks i stedet for at blive hentet forfra.
// - 3c: siden kan begynde på detaljen, før modellen er hentet (forhåndsHent), og modellens egen hentning genbruger den,
//   når medlemslisten er den samme.
// Nøglen er personen, dens medlems-id'er (samme_som-foldning) og om kalderen er redaktør. Udgave-konteksten indgår ikke:
// den bruges kun til faktaInput, som sættes ind ved hvert opslag. Kilderne (»Kilde i Aarbogen« for personer uden
// bogens nummer) hentes for sig og lægges til, så en forhåndshentning ikke er spildt, fordi modellen kræver dem.
//
// Billederne kan komme efter teksten (media: null + mediaSenere, R38-23); de sættes ind i den gemte post, når de lander.
//
// Kun hele resultater gemmes: et resultat med fejlede fakta, steder eller billeder gives videre, men gemmes ikke, så næste
// besøg prøver igen. En detalje er højst LEVETID_MS gammel: billedernes signerede adresser har mindst 5 min tilbage, når de
// udleveres (media.ts), og <SignedImg> fornyer en udløbet adresse. ryd() glemmer alt, også svar, der er på vej; siden
// kalder den, når modellen ryddes eller hentes forfra, og når brugeren skifter (Folgesvend). »Prøv igen« behøver den
// ikke: en fejl gemmes aldrig.
import type { Udgave } from '@daa/core';
import { fetchPersonDetail, hentPersonKilder, type PersonDetailData } from './public';

export type UdgaveKontekst = { udgaver: Udgave[]; udgaveForPersonRaekke: Record<string, string> };
export const LEVETID_MS = 5 * 60_000;
// En redaktør kan have rettet personen i en anden fane (redaktionen). Er den gemte detalje ældre end dette, vises den
// straks, men siden henter en frisk i baggrunden og skifter den ud (skalFornyes + hent(…, { forny: true })). Kort nok til
// at dække en rettelse; langt nok til, at forhåndshentningen (3c) genbruges, når modellen lander.
export const REDAKTOER_FRISK_MS = 10_000;
export const MAKS_POSTER = 30;

type Hent = typeof fetchPersonDetail;
type HentKilder = typeof hentPersonKilder;

const noegle = (id: string, medlemmer: readonly string[], redaktoer: boolean) =>
  `${id}|${[...medlemmer].sort().join(',')}|${redaktoer ? 'r' : 'g'}`;

const medKontekst = (d: PersonDetailData, k: UdgaveKontekst | undefined): PersonDetailData =>
  (k && d.faktaInput ? { ...d, faktaInput: { ...d.faktaInput, udgaver: k.udgaver, udgaveForPersonRaekke: k.udgaveForPersonRaekke } } : d);

type Kilder = PersonDetailData['sources'];
type Post = { data: PersonDetailData; tid: number };
type KildePost = { kilder: Kilder; tid: number };

export function lavPersonDetaljeCache(o: { hent?: Hent; hentKilder?: HentKilder; nu?: () => number } = {}) {
  const hent = o.hent ?? fetchPersonDetail;
  const hentKilderFn = o.hentKilder ?? hentPersonKilder;
  const nu = o.nu ?? Date.now;
  let generation = 0;
  const faerdige = new Map<string, Post>();
  const kildeFaerdige = new Map<string, KildePost>();
  const igang = new Map<string, Promise<PersonDetailData>>();
  const kilderIgang = new Map<string, Promise<Kilder>>();
  // Opslag pr. (post, kontekst, kilder), så siden får det samme objekt ved hver render.
  const visninger = new WeakMap<Post, { k: UdgaveKontekst | undefined; kilder: Kilder | null; d: PersonDetailData }>();

  const frisk = <T extends { tid: number }>(m: Map<string, T>, n: string): T | null => {
    const p = m.get(n);
    if (!p) return null;
    if (nu() - p.tid > LEVETID_MS) { m.delete(n); return null; }
    return p;
  };
  const vis = (p: Post, k: UdgaveKontekst | undefined, kilder: Kilder | null): PersonDetailData => {
    const v = visninger.get(p);
    if (v && v.k === k && v.kilder === kilder) return v.d;
    const base = medKontekst(p.data, k);
    const d = kilder ? { ...base, sources: kilder } : base;
    visninger.set(p, { k, kilder, d });
    return d;
  };
  const gem = <T,>(m: Map<string, T>, n: string, p: T) => {
    m.delete(n);
    m.set(n, p);
    while (m.size > MAKS_POSTER) m.delete(m.keys().next().value as string);
  };

  // medKilder: en NY hentning tager kilderne med i samme kald (som før cachen); en forhåndshentning gør ikke.
  // forny: spring en gemt detalje over (en igangværende hentning deles stadig).
  const grund = (id: string, medlemmer: string[], redaktoer: boolean, medKilder = false, forny = false): Promise<PersonDetailData> => {
    const n = noegle(id, medlemmer, redaktoer);
    const p = forny ? null : frisk(faerdige, n);
    if (p) return Promise.resolve(p.data);
    const loebende = igang.get(n);
    if (loebende) return loebende;
    const gen = generation;
    const loefte = hent(id, medlemmer, medKilder, undefined, redaktoer).then((d) => {
      if (gen === generation && medKilder) gem(kildeFaerdige, n, { kilder: d.sources, tid: nu() });
      if (gen === generation && !d.factsError && !d.stederUkendt && !d.mediaFejl) {
        const post = { data: d, tid: nu() };
        gem(faerdige, n, post);
        // Kun i netop denne post: er den ryddet eller afløst imens, røres den nye ikke. Samme tid og plads i køen.
        void d.mediaSenere?.then((svar) => {
          if (faerdige.get(n) !== post) return;
          if (svar.mediaFejl) faerdige.delete(n);
          else faerdige.set(n, { data: { ...d, ...svar, mediaSenere: undefined }, tid: post.tid });
        });
      }
      return d;
    }).finally(() => { if (igang.get(n) === loefte) igang.delete(n); });
    igang.set(n, loefte);
    return loefte;
  };
  const kilder = (id: string, medlemmer: string[], redaktoer: boolean): Promise<Kilder> => {
    const n = noegle(id, medlemmer, redaktoer);
    const p = frisk(kildeFaerdige, n);
    if (p) return Promise.resolve(p.kilder);
    const loebende = kilderIgang.get(n);
    if (loebende) return loebende;
    const gen = generation;
    const loefte = hentKilderFn(medlemmer).then((s) => {
      if (gen === generation) gem(kildeFaerdige, n, { kilder: s, tid: nu() });
      return s;
    }).finally(() => { if (kilderIgang.get(n) === loefte) kilderIgang.delete(n); });
    kilderIgang.set(n, loefte);
    return loefte;
  };

  return {
    // Synkront opslag til render: kun en frisk, hel detalje (med kilderne, når de kræves).
    slaaOp(id: string, medlemmer: string[], hentKilder: boolean, redaktoer: boolean, k?: UdgaveKontekst): PersonDetailData | null {
      const n = noegle(id, medlemmer, redaktoer);
      const p = frisk(faerdige, n);
      const s = hentKilder ? frisk(kildeFaerdige, n) : null;
      if (!p || (hentKilder && !s)) return null;
      return vis(p, k, s?.kilder ?? null);
    },
    // Skal en gemt detalje hentes frisk i baggrunden? Kun for redaktøren, når den er ældre end REDAKTOER_FRISK_MS.
    skalFornyes(id: string, medlemmer: string[], redaktoer: boolean): boolean {
      const p = redaktoer ? frisk(faerdige, noegle(id, medlemmer, redaktoer)) : null;
      return !!p && nu() - p.tid > REDAKTOER_FRISK_MS;
    },
    async hent(id: string, medlemmer: string[], hentKilder: boolean, k: UdgaveKontekst | undefined, redaktoer: boolean, o: { forny?: boolean } = {}): Promise<PersonDetailData> {
      const n = noegle(id, medlemmer, redaktoer);
      if (o.forny) {
        const [d, s] = await Promise.all([grund(id, medlemmer, redaktoer, false, true), hentKilder ? kilder(id, medlemmer, redaktoer) : null]);
        const base = medKontekst(d, k);
        return s ? { ...base, sources: s } : base;
      }
      // Uden en gemt eller igangværende detalje: ét kald med kilderne med, præcis som før cachen. Med en (fx en
      // forhåndshentning uden kilder): kilderne hentes for sig ved siden af.
      const enKald = hentKilder && !frisk(faerdige, n) && !igang.has(n) && !frisk(kildeFaerdige, n);
      const [d, s] = enKald
        ? [await grund(id, medlemmer, redaktoer, true), null]
        : await Promise.all([grund(id, medlemmer, redaktoer), hentKilder ? kilder(id, medlemmer, redaktoer) : null]);
      const kilderNu = s ?? (hentKilder ? d.sources : null);
      const p = frisk(faerdige, n);
      if (p && p.data === d) return vis(p, k, kilderNu);
      const base = medKontekst(d, k);
      return kilderNu ? { ...base, sources: kilderNu } : base;
    },
    // 3c: begynd på detaljen for et gæt på medlemslisten; fejl sluges (siden henter selv, når modellen er klar).
    forhaandsHent(id: string, medlemmer: string[], redaktoer: boolean): void {
      grund(id, medlemmer, redaktoer).catch(() => {});
    },
    ryd(): void {
      generation += 1;
      faerdige.clear();
      kildeFaerdige.clear();
      igang.clear();
      kilderIgang.clear();
    },
  };
}

export type PersonDetaljeCache = ReturnType<typeof lavPersonDetaljeCache>;
