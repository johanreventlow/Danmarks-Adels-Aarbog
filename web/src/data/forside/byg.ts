// Bygger forsidens færdigpakkede fil som gæst og afgør, hvor længe CDN'et må gemme den (spec
// 2026-11-24-forside-data-cache-design.md). De rå svar, skåret ned til det, bladene kan vise
// (slank.ts); browseren kører de eksisterende bygge-funktioner.
import { FORSIDE_DATA_VERSION, type Del, type ForsideData } from './format';
import { hentBioKontrakt, hentBioRaekker } from '../feedAux';
import { bladrHaendelser } from '../haendelser';
import { hentForsideKandidater } from './kandidater';
import { maaneder, slankBios, slankHaendelser, slankLivsdato } from './slank';
import { hentHistorieRaekker, hentLivsdatoRaekker, hentNaevntSubjekter, hentPersonerMedBilledeRaa, type Sb } from './kilder';

const del = <T>(r: PromiseSettledResult<T>, komplet: (v: T) => boolean = () => true): Del<T> =>
  r.status === 'fulfilled' ? { komplet: komplet(r.value), data: r.value } : { komplet: false, data: null };

export async function byggForsideData(sb: Sb, nu: Date): Promise<ForsideData> {
  // Hændelserne afhænger ikke af personlisten og starter straks. Kaster personlisten nedenfor, når allSettled aldrig at
  // tage imod hændelsernes udfald; den tomme handler forhindrer da en ubehandlet afvisning (allSettled ser stadig fejlen).
  const haendelserLoefte = bladrHaendelser(sb);
  haendelserLoefte.catch(() => {});
  // Biografier og livsdatoer kun for personer, der kan komme på forsiden (kandidater.ts; et års margen for nytår).
  const { personIder, kandidater, gruppe } = await hentForsideKandidater(sb, nu.getUTCFullYear() + 1);
  const [bios, haendelser, livsdato, historier, naevnt, billeder] = await Promise.allSettled([
    hentBioKontrakt(sb).then((k) => hentBioRaekker(sb, k, kandidater)),
    haendelserLoefte,
    hentLivsdatoRaekker(sb, new Set(kandidater.map(String))),
    hentHistorieRaekker(sb),
    // Nævnt-grundlaget behøver kun subjekt-id'et; hændelsernes fulde rækker står allerede i `haendelser`.
    hentNaevntSubjekter(sb, haendelserLoefte)
      .then((grupper) => grupper.map((g) => g.map((r) => ({ subjekt_id: r.subjekt_id })))),
    hentPersonerMedBilledeRaa(sb),
  ]);
  // Kun det, bladene kan vise (slank.ts). Nævnt-grundlaget ovenfor er regnet af alle hændelser.
  const i = maaneder(nu);
  const bioRaekker = bios.status === 'fulfilled' ? bios.value : null;
  // Kan historierne ikke hentes, viser siden ingen, og så mangler deres hændelser ikke.
  const historiers = new Set(historier.status === 'fulfilled' ? historier.value.rows.map((r) => String(r.haendelse_id)) : []);
  if (haendelser.status === 'fulfilled') haendelser.value = slankHaendelser(haendelser.value, bioRaekker, new Set(kandidater.map(String)), gruppe, i, historiers);
  if (livsdato.status === 'fulfilled') livsdato.value = slankLivsdato(livsdato.value, gruppe, i);
  if (bios.status === 'fulfilled') bios.value = slankBios(bios.value, gruppe);
  return {
    version: FORSIDE_DATA_VERSION,
    genereret: nu.toISOString(),
    personIder: personIder.map(String),
    bios: del(bios, (b) => b.fejlede.length === 0),
    haendelser: del(haendelser),
    livsdato: del(livsdato),
    historier: del(historier),
    naevnt: del(naevnt),
    billeder: del(billeder),
  };
}

export type ForsideDataSvar = { status: number; headers: Record<string, string>; body: string };

const JSON_TYPE = 'application/json; charset=utf-8';

// Cache-regel: alt komplet → en time (+ op til et døgn med den gamle fil, mens en ny bygges — projektejeren 24/11: hellere
// en langsommere opdatering end en langsom forside; en person gjort privat kan derfor stå i filen op til ~25 t);
// noget mangler eller er delvist → 5 min (browseren pakker ud fail-closed, og en fejl
// skal ikke give en ny generering ved hvert besøg); personlisten kan ikke hentes → 503 uden cache.
export async function forsideDataSvar(sb: Sb, nu: Date): Promise<ForsideDataSvar> {
  let fd: ForsideData;
  try {
    fd = await byggForsideData(sb, nu);
  } catch (e) {
    console.warn('[forside-data] kunne ikke bygges:', e);
    return { status: 503, headers: { 'content-type': JSON_TYPE, 'cache-control': 'no-store' }, body: JSON.stringify({ fejl: 'utilgængelig' }) };
  }
  const dele = [fd.bios, fd.haendelser, fd.livsdato, fd.historier, fd.naevnt, fd.billeder];
  const cache = dele.every((d) => d.komplet && d.data !== null)
    ? 'public, s-maxage=3600, stale-while-revalidate=86400'
    : 'public, s-maxage=300, stale-while-revalidate=300';
  return {
    status: 200,
    headers: { 'content-type': JSON_TYPE, 'cache-control': cache },
    body: JSON.stringify(fd),
  };
}
