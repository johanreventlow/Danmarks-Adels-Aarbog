// Personsidens detaljer (biografi, fakta, embeder, godser, billeder), gemt kort tid (#607 pkt 3c og 3d):
// - 3d: går læseren tilbage til en person, vises detaljen straks i stedet for at blive hentet forfra.
// - 3c: siden kan begynde på detaljen, før modellen eller personens kreds er hentet (forhåndsHent), og den egentlige hentning
//   genbruger den, når medlemslisten er den samme.
// Nøglen er personen, dens medlems-id'er (samme_som-foldning) og om kalderen er redaktør. Udgave-konteksten indgår ikke:
// den bruges kun til faktaInput, som sættes ind ved hvert opslag. Kilderne (»Kilde i Aarbogen« for personer uden
// bogens nummer) hentes for sig og lægges til, så en forhåndshentning ikke er spildt, fordi modellen kræver dem.
//
// Billederne (R38-23), embedernes og godsernes navne og kilderne (#622 trin 4) kan komme efter teksten: null i svaret og et løfte i
// …Senere. De sættes ind i den gemte post, når de lander, i hvilken orden det end sker.
//
// Kun hele resultater gemmes: et resultat med fejlede fakta, kildeopslag, steder, navne eller billeder gives videre, men gemmes ikke, så næste
// besøg prøver igen. Fejlede kilder hentes igen for sig. En detalje er højst LEVETID_MS gammel: billedernes signerede adresser har mindst 5 min tilbage, når de
// udleveres (media.ts), og <SignedImg> fornyer en udløbet adresse. ryd() glemmer alt, også svar, der er på vej; siden
// kalder den, når modellen ryddes eller hentes forfra, og når brugeren skifter (Folgesvend). »Prøv igen« behøver den
// ikke: en fejl gemmes aldrig.
import type { Udgave } from '@daa/core';
import { fetchPersonDetail, hentPersonKilder, type KildeSvar, type SideDetalje } from './public';

export type UdgaveKontekst = { udgaver: Udgave[]; udgaveForPersonRaekke: Record<string, string> };
export const LEVETID_MS = 5 * 60_000;
// En redaktør kan have rettet personen i en anden fane (redaktionen). Er den gemte detalje ældre end dette, vises den
// straks, men siden henter en frisk i baggrunden og skifter den ud (skalFornyes + hent(…, { forny: true })). Kort nok til
// at dække en rettelse; langt nok til, at forhåndshentningen (3c) genbruges, når modellen lander.
export const REDAKTOER_FRISK_MS = 10_000;
export const MAKS_POSTER = 30;

type Hent = (id: string, medlemmer: string[], medKilder: boolean, kontekst: undefined, redaktoer: boolean, delt: true) => Promise<SideDetalje>;
type HentKilder = typeof hentPersonKilder;

const noegle = (id: string, medlemmer: readonly string[], redaktoer: boolean) =>
  `${id}|${[...medlemmer].sort().join(',')}|${redaktoer ? 'r' : 'g'}`;

const medKontekst = (d: SideDetalje, k: UdgaveKontekst | undefined): SideDetalje =>
  (k && d.faktaInput ? { ...d, faktaInput: { ...d.faktaInput, udgaver: k.udgaver, udgaveForPersonRaekke: k.udgaveForPersonRaekke } } : d);

type Kilder = NonNullable<SideDetalje['sources']>;
const medKilder = (d: SideDetalje, sources: Kilder): SideDetalje => ({ ...d, sources, kilderSenere: undefined, kilderFejl: false });
type Post = { data: SideDetalje; tid: number };
type KildePost = { kilder: Kilder; tid: number };

/** Kalder `cb` med hver del, der kommer efter teksten, når den lander. */
export function naarSenere(d: SideDetalje, cb: (del: Partial<SideDetalje>) => void): void {
  void d.mediaSenere?.then((svar) => cb({ ...svar, mediaSenere: undefined }));
  void d.navneSenere?.then((svar) => cb({ ...svar, navneSenere: undefined }));
  void d.kilderSenere?.then((svar) => cb({ ...svar, kilderSenere: undefined }));
}

/** Et nyt svar for den person, der allerede vises: dele, der er på vej eller fejlede, beholder det viste. */
export function beholdViste(ny: SideDetalje, vist: SideDetalje | null): SideDetalje {
  if (!vist) return ny;
  return {
    ...ny,
    ...((ny.media === null || ny.mediaFejl) && vist.media?.length ? { media: vist.media, mediaFejl: false } : null),
    ...(!ny.offices && vist.offices ? { offices: vist.offices, estates: vist.estates, navneFejl: false } : null),
    ...(!ny.sources && vist.sources ? { sources: vist.sources, kilderFejl: false } : null),
    // uden kildeopslaget kendes redaktionens oplysninger ikke, og mærkerne ville forsvinde (#552); næste besøg henter igen
    ...(ny.faktaInput?.kildeopslagFejlet && vist.faktaInput && !vist.faktaInput.kildeopslagFejlet ? { faktaInput: vist.faktaInput, facts: vist.facts } : null),
  };
}

export function lavPersonDetaljeCache(o: { hent?: Hent; hentKilder?: HentKilder; nu?: () => number } = {}) {
  const hent = o.hent ?? fetchPersonDetail;
  const hentKilderFn = o.hentKilder ?? hentPersonKilder;
  const nu = o.nu ?? Date.now;
  let generation = 0;
  const faerdige = new Map<string, Post>();
  const kildeFaerdige = new Map<string, KildePost>();
  const igang = new Map<string, Promise<SideDetalje>>();
  const kilderIgang = new Map<string, Promise<Kilder>>();
  // Opslag pr. (post, kontekst, kilder), så siden får det samme objekt ved hver render.
  const visninger = new WeakMap<Post, { k: UdgaveKontekst | undefined; kilder: Kilder | null; d: SideDetalje }>();

  const frisk = <T extends { tid: number }>(m: Map<string, T>, n: string): T | null => {
    const p = m.get(n);
    if (!p) return null;
    if (nu() - p.tid > LEVETID_MS) { m.delete(n); return null; }
    return p;
  };
  const vis = (p: Post, k: UdgaveKontekst | undefined, kilder: Kilder | null): SideDetalje => {
    const v = visninger.get(p);
    if (v && v.k === k && v.kilder === kilder) return v.d;
    const base = medKontekst(p.data, k);
    const d = kilder ? medKilder(base, kilder) : base;
    visninger.set(p, { k, kilder, d });
    return d;
  };
  const gem = <T,>(m: Map<string, T>, n: string, p: T) => {
    m.delete(n);
    m.set(n, p);
    while (m.size > MAKS_POSTER) m.delete(m.keys().next().value as string);
  };

  // ogKilder: en NY hentning tager kilderne med i samme kald (som før cachen); en forhåndshentning kun, når den, der gætter, ved, at de skal bruges.
  // forny: spring en gemt detalje over (en igangværende hentning deles stadig).
  const grund = (id: string, medlemmer: string[], redaktoer: boolean, ogKilder = false, forny = false): Promise<SideDetalje> => {
    const n = noegle(id, medlemmer, redaktoer);
    const p = forny ? null : frisk(faerdige, n);
    if (p) return Promise.resolve(p.data);
    const loebende = igang.get(n);
    if (loebende) return loebende;
    const gen = generation;
    const loefte = hent(id, medlemmer, ogKilder, undefined, redaktoer, true).then((d) => {
      if (gen !== generation) return d;
      const gemKilder = (k: Kilder | null | undefined) => { if (ogKilder && k) gem(kildeFaerdige, n, { kilder: k, tid: nu() }); };
      gemKilder(d.sources);
      let post: Post | null = null;
      if (!d.factsError && !d.faktaInput?.kildeopslagFejlet && !d.stederUkendt && !d.mediaFejl) gem(faerdige, n, (post = { data: d, tid: nu() }));
      naarSenere(d, (del) => {
        if (gen !== generation) return;
        gemKilder(del.sources);
        // Kun i netop denne post: er den ryddet eller afløst imens, røres den nye ikke. Samme tid og plads i køen.
        if (!post || faerdige.get(n) !== post) return;
        if (del.mediaFejl || del.navneFejl) { faerdige.delete(n); return; }
        faerdige.set(n, (post = { data: { ...post.data, ...del }, tid: post.tid }));
      });
      return d;
    }).finally(() => { if (igang.get(n) === loefte) igang.delete(n); });
    igang.set(n, loefte);
    // Beder siden om kilderne imens, venter den på dem, der allerede er på vej.
    if (ogKilder) {
      kilderPaaVej(n, loefte.then((d) => d.sources ?? (d.kilderSenere ?? Promise.resolve(null)).then((s) => {
        if (!s?.sources) throw new Error('kilderne fulgte ikke med');
        return s.sources;
      }))).catch(() => {});
    }
    return loefte;
  };
  const kilderPaaVej = (n: string, k: Promise<Kilder>): Promise<Kilder> => {
    const loefte = k.finally(() => { if (kilderIgang.get(n) === loefte) kilderIgang.delete(n); });
    kilderIgang.set(n, loefte);
    return loefte;
  };
  const kilder = (id: string, medlemmer: string[], redaktoer: boolean): Promise<Kilder> => {
    const n = noegle(id, medlemmer, redaktoer);
    const p = frisk(kildeFaerdige, n);
    if (p) return Promise.resolve(p.kilder);
    const loebende = kilderIgang.get(n);
    if (loebende) return loebende;
    const gen = generation;
    return kilderPaaVej(n, hentKilderFn(medlemmer).then((s) => {
      if (gen === generation) gem(kildeFaerdige, n, { kilder: s, tid: nu() });
      return s;
    }));
  };

  return {
    // Synkront opslag til render: kun en frisk, hel detalje (med kilderne, når de kræves, eller med løftet om dem).
    slaaOp(id: string, medlemmer: string[], hentKilder: boolean, redaktoer: boolean, k?: UdgaveKontekst): SideDetalje | null {
      const n = noegle(id, medlemmer, redaktoer);
      const p = frisk(faerdige, n);
      const s = hentKilder ? frisk(kildeFaerdige, n) : null;
      if (!p || (hentKilder && !s && !p.data.kilderSenere)) return null;
      return vis(p, k, s?.kilder ?? null);
    },
    // Skal en gemt detalje hentes frisk i baggrunden? Kun for redaktøren, når den er ældre end REDAKTOER_FRISK_MS.
    skalFornyes(id: string, medlemmer: string[], redaktoer: boolean): boolean {
      const p = redaktoer ? frisk(faerdige, noegle(id, medlemmer, redaktoer)) : null;
      return !!p && nu() - p.tid > REDAKTOER_FRISK_MS;
    },
    async hent(id: string, medlemmer: string[], hentKilder: boolean, k: UdgaveKontekst | undefined, redaktoer: boolean, o: { forny?: boolean } = {}): Promise<SideDetalje> {
      const n = noegle(id, medlemmer, redaktoer);
      // Uden en gemt eller igangværende detalje: ét kald med kilderne med, præcis som før cachen. Med en (fx en
      // forhåndshentning uden kilder): kilderne hentes for sig ved siden af, og teksten venter ikke på dem.
      const enKald = hentKilder && !o.forny && !frisk(faerdige, n) && !igang.has(n) && !frisk(kildeFaerdige, n);
      let kilderNu: Kilder | null = null;
      const senere = hentKilder && !enKald ? kilder(id, medlemmer, redaktoer).then(
        (s): KildeSvar => { kilderNu = s; return { sources: s, kilderFejl: false }; },
        (e): KildeSvar => { console.warn('[personDetalje] kilderne kunne ikke hentes:', e); return { sources: null, kilderFejl: true }; },
      ) : null;
      const d = await grund(id, medlemmer, redaktoer, enKald, o.forny);
      if (senere) { // kilder, der lander sammen med teksten, vises sammen med den
        await null;
        kilderNu ??= frisk(kildeFaerdige, n)?.kilder ?? null;
      }
      const p = frisk(faerdige, n);
      const base = p && p.data === d ? vis(p, k, kilderNu ?? (enKald ? d.sources : null)) : medKontekst(kilderNu ? medKilder(d, kilderNu) : d, k);
      return senere && !kilderNu ? { ...base, sources: null, kilderFejl: false, kilderSenere: senere } : base;
    },
    // 3c: begynd på detaljen for et gæt på medlemslisten; fejl sluges (siden henter selv, når modellen er klar).
    forhaandsHent(id: string, medlemmer: string[], redaktoer: boolean, ogKilder = false): void {
      grund(id, medlemmer, redaktoer, ogKilder).catch(() => {});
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
