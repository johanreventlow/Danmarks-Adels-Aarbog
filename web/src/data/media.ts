// Medie-læsning (mediehåndtering Slice 0). Delt af person-portræt/-galleri + objekt-billeder
// (gods/våben). RLS på 'media' + storage.objects skjuler ikke-offentlige rækker/objekter, så en
// almindelig select/signering returnerer kun det den aktuelle rolle må se (fail-closed i basen).
import { supabase } from '../supabase';
import { erPortraetSlags, getAll } from '@daa/core';
import { orThrow } from './orThrow';

export type MediaItem = {
  id: string;
  slags: string;
  titel: string;
  kunstner: string;
  datering: string;
  url: string | null; // kortlivet signed URL til FULD størrelse ('large' — media-rækkens egen storage_path)
  thumbUrl: string | null; // 'thumb'-variant (billedstørrelser 2026-07-05, Slice B3); falder tilbage til url hvis ingen findes
  primaer?: boolean;
  personId?: string; // kun sat, når flere personrækkers billeder er lagt sammen
  maerke?: boolean;
  // Medie-metadata (Task 6): berigelse fra fetchMediaFakta, joinet ind i loadMediaItems — se
  // mediaFaktaFelter herunder. RLS betyder en tom berigelse (alle null) er normal for et
  // upubliceret medie (anon ser ingen fakta-rækker for det).
  altTekst: string | null;
  kreditlinje: string | null;
  kildeUrl: string | null;
  kildeInstitution: string | null;
  beskrivelse: string | null;
  teknik: string | null;
  fysiskeMaal: string | null;
  dateringFakt: string | null; // Global Constraint: vinder ALTID over `datering`-kolonnen i visning.
};

type RawMediaRow = {
  id: number; slags: string | null; titel: string | null;
  kunstner: string | null; datering: string | null; storage_path: string | null;
};

// Portræt-slags, portræt-test og billedtekstens formel bor i @daa/core (delt med mobil).
export { PORTRAIT_SLAGS, erPortraetSlags, mediaCaption } from '@daa/core';
// Portrætrammerne (4:5 / 4:3) beskærer; et segl, en medalje eller et våben som hovedbillede vises helt.
export const portraetTilpasning = (m: { slags: string | null }): { objectFit: 'cover' | 'contain' } =>
  ({ objectFit: erPortraetSlags(m.slags) ? 'cover' : 'contain' });

const SIGN_TTL = 600; // sek. — dækker en detalje-visnings-session.
const CACHE_TTL = SIGN_TTL / 2; // sek. — en genbrugt URL har altid mindst 5 min tilbage.

// TTL-cache (spejler mobile/src/lib/media.ts): genbrug stabile signed URLs mellem visninger, så
// gentagne åbninger hverken re-signerer ELLER får browseren til at re-downloade billed-bytes (ny
// URL-token = cache-miss). Ryddes ved auth-skift — signed URLs er bærer-tokens der virker uafhængigt
// af session indtil udløb, så en bruger efter rolle-skift må ikke genbruge en tidligere brugers URLs.
//
// Review 37 W7: en URL, der først indlæses efter udløb (fx Lightbox efter 10 min), gav et brudt billede. Derfor:
// cachen udleverer kun URL'er med mindst halvdelen af levetiden tilbage (CACHE_TTL), og urlTilSti husker stien bag
// hver udleveret URL, så <SignedImg> kan signere forfra via fornyUrl, når browseren afviser en udløbet URL.
const cache = new Map<string, { url: string; exp: number }>();
const urlTilSti = new Map<string, string>();
let mediaBrugerId: string | null | undefined;
let mediaGeneration = 0;
supabase.auth.onAuthStateChange((event, session) => {
  const id = session?.user.id ?? null;
  if (event === 'INITIAL_SESSION' && mediaBrugerId === undefined) {
    mediaBrugerId = id;
    return;
  }
  if (id === mediaBrugerId && event !== 'SIGNED_OUT' && event !== 'USER_UPDATED') return;
  mediaBrugerId = id;
  mediaGeneration++;
  cache.clear();
  urlTilSti.clear();
});

// Mint signed URLs for en batch stier; returnér path→url. Cache-hits springer signering over.
// Tolerant (fejl → udeladt). Eksporteret: redaktionRead.ts's fetchRedPersonMedia genbruger den
// (redaktørens session ser via redaktion_read/media_obj_redaktion-politikkerne ALLE upload_status,
// signering går derfor bare på storage_path uanset offentlig-gating).
export async function signPaths(paths: string[]): Promise<Map<string, string>> {
  const out = new Map<string, string>();
  const now = Date.now();
  const need: string[] = [];
  for (const p of new Set(paths.filter(Boolean))) {
    const c = cache.get(p);
    if (c && c.exp > now) out.set(p, c.url);
    else need.push(p);
  }
  if (!need.length) return out;
  const generation = mediaGeneration;
  try {
    const { data, error } = await supabase.storage.from('media').createSignedUrls(need, SIGN_TTL);
    if (generation !== mediaGeneration) return new Map();
    if (error) { console.warn('[media] signering fejlede:', error); return out; }
    for (const row of data ?? []) {
      if (row.signedUrl && row.path) {
        out.set(row.path, row.signedUrl);
        cache.set(row.path, { url: row.signedUrl, exp: now + CACHE_TTL * 1000 });
        urlTilSti.set(row.signedUrl, row.path);
      }
    }
  } catch (e) {
    if (generation !== mediaGeneration) return new Map();
    console.warn('[media] signering kastede:', e);
  }
  return out;
}

// Signér stien bag en (udløbet) URL forfra, uden om cachen. null, hvis URL'en ikke er signeret her (eller er
// glemt ved et auth-skift), eller hvis signeringen fejler. Kaldes af <SignedImg> ved en indlæsningsfejl.
export async function fornyUrl(url: string): Promise<string | null> {
  const sti = urlTilSti.get(url);
  if (!sti) return null;
  // Er stien allerede signeret forfra (fx af en anden komponent), genbruges den nye URL; kun den fejlede smides ud.
  const c = cache.get(sti);
  if (c && c.url !== url && c.exp > Date.now()) return c.url;
  cache.delete(sti);
  return (await signPaths([sti])).get(sti) ?? null;
}

// Billedstørrelser (2026-07-05, Slice B3+C): variant-stien pr. media-id for én tier. Delt af
// loadMediaItems (thumb), redaktionRead.ts's mediaFromRelPairs (thumb) og fetchMediaByIds (medium,
// Slice C — narrativ-indlejrede billeder) — én forespørgselsform, parametriseret på tier, i stedet
// for at hver tier får sin egen kopi (/simplify-fund, Slice B3, udvidet her til at dække tier som
// parameter fremfor kun 'thumb').
async function fetchVariantPathByMediaId(mediaIds: Array<number | string>, tier: 'thumb' | 'medium'): Promise<Map<string, string>> {
  if (!mediaIds.length) return new Map();
  const variants = await getAll<{ media_id: number | string; storage_path: string }>(() =>
    supabase.from('media_variant').select('media_id,storage_path').eq('tier', tier).in('media_id', mediaIds).order('id'));
  return new Map(variants.map((v) => [String(v.media_id), v.storage_path]));
}

export function fetchThumbPathByMediaId(mediaIds: Array<number | string>): Promise<Map<string, string>> {
  return fetchVariantPathByMediaId(mediaIds, 'thumb');
}

// Fælles: hent media-rækker for et sæt id'er, signér, og map til MediaItem (rækkefølge = mediaIds).
// Rækker fra FØR Slice B har ingen variant-række; thumbUrl falder da tilbage til den fulde url.
// Medie-metadata (Task 6): fetchMediaFakta batches parallelt med de to øvrige queries — den fælles
// hale for BÅDE fetchPersonMedia og fetchObjectMedia (begge løber gennem fetchMediaByRelation →
// loadMediaItems), så én berigelse her dækker begge retninger uden dublering.
async function loadMediaItems(mediaIds: number[]): Promise<MediaItem[]> {
  if (!mediaIds.length) return [];
  // Signeringen behøver kun stierne og venter derfor ikke på metadata (R38-23).
  const hentOgSigner = async () => {
    const [rows, thumbPathByMediaId] = await Promise.all([
      getAll<RawMediaRow>(() =>
        supabase.from('media').select('id,slags,titel,kunstner,datering,storage_path').in('id', mediaIds).order('id')),
      fetchThumbPathByMediaId(mediaIds),
    ]);
    const signed = await signPaths([
      ...rows.map((r) => r.storage_path ?? ''),
      ...thumbPathByMediaId.values(),
    ].filter(Boolean));
    return { rows, thumbPathByMediaId, signed };
  };
  const [{ rows, thumbPathByMediaId, signed }, faktaByMediaId] = await Promise.all([hentOgSigner(), fetchMediaFakta(mediaIds)]);
  const byId = new Map(rows.map((r) => [r.id, r]));
  return mediaIds
    .map((id) => byId.get(id))
    .filter((r): r is RawMediaRow => !!r)
    .map((r) => {
      const url = r.storage_path ? signed.get(r.storage_path) ?? null : null;
      const thumbPath = thumbPathByMediaId.get(String(r.id));
      return {
        id: String(r.id), slags: r.slags ?? '', titel: r.titel ?? '',
        kunstner: r.kunstner ?? '', datering: r.datering ?? '',
        url, thumbUrl: (thumbPath ? signed.get(thumbPath) : null) ?? url,
        ...mediaFaktaFelter(faktaByMediaId.get(String(r.id))),
      };
    });
}

// Én batchet primitiv for BEGGE retninger af 'afbildet' (retningen er en parameter, ikke en forket
// funktion): returnér ankerId → MediaItem[] i ÉN relation+media+sign-triade. Selv-tolerant: en
// medie-/storage-fejl må ikke vælte en safe()-ombrudt forælder (som ville blanke bio/embeder/godser).
//   · person→media (mediaSide='objekt'): media_afbilder_skjult forudsætter denne retning (GDPR).
//   · media→objekt (mediaSide='subjekt'): gods/våben/… (intet person-gating).
async function fetchMediaByRelation(opts: {
  mediaSide: 'subjekt' | 'objekt'; ankerType: string; ankerIds: number[]; kastVedFejl?: boolean;
  vedKoblinger?: (antal: number) => void; // kaldes, så snart det vides, om der er billeder; selve billederne kommer senere
}): Promise<Map<string, MediaItem[]>> {
  const byAnker = new Map<string, MediaItem[]>();
  if (!opts.ankerIds.length) return byAnker;
  const ankerSide = opts.mediaSide === 'objekt' ? 'subjekt' : 'objekt'; // ankeret sidder modsat media
  try {
    const rels = await getAll<{ subjekt_id: number; objekt_id: number; kvalifikator: { primaer?: boolean; maerke?: boolean } | null }>(() =>
      supabase.from('relation').select('subjekt_id,objekt_id,kvalifikator')
        .eq(`${ankerSide}_type`, opts.ankerType).in(`${ankerSide}_id`, opts.ankerIds)
        .eq(`${opts.mediaSide}_type`, 'media').eq('rolle', 'afbildet').order('id'));
    opts.vedKoblinger?.(rels.length);
    const mediaIdOf = (r: { subjekt_id: number; objekt_id: number }) => opts.mediaSide === 'objekt' ? r.objekt_id : r.subjekt_id;
    const ankerIdOf = (r: { subjekt_id: number; objekt_id: number }) => opts.mediaSide === 'objekt' ? r.subjekt_id : r.objekt_id;
    const items = await loadMediaItems([...new Set(rels.map(mediaIdOf))]);
    const itemById = new Map(items.map((it) => [it.id, it]));
    for (const r of rels) {
      const it = itemById.get(String(mediaIdOf(r)));
      if (!it) continue;
      const k = String(ankerIdOf(r));
      const arr = byAnker.get(k) ?? [];
      const primaer = r.kvalifikator?.primaer === true;
      const maerke = opts.ankerType === 'coat_of_arms' && r.kvalifikator?.maerke === true;
      arr.push(primaer || maerke ? {
        ...it,
        ...(primaer && { primaer: true }),
        ...(maerke && { maerke: true }),
      } : it);
      byAnker.set(k, arr);
    }
  } catch (e) {
    if (opts.kastVedFejl) throw e;
    console.warn('[media] fetchMediaByRelation fejlede:', e);
  }
  return byAnker;
}

// Dedup pr. media-id, men lad 'primaer:true' ALDRIG tabes til rækkefølge. Baggrund: samme medie kan
// have en separat 'afbildet'-relationsrække pr. foldet samme_som-alias (relation_afbildet_uidx
// håndhæver kun unikhed pr. enkelt (person,media)-par, ikke på tværs af en foldet persongruppe) — én
// alias kan have kvalifikator.primaer=true, den anden ikke, og der er ingen ORDER BY der garanterer
// hvilken af de to kommer først fra fetchMediaByRelation. Et naivt "første forekomst vinder"-filter
// kan derfor stille slette redaktørens portræt-valg, hvis den ikke-primaer kopi behandles først.
// Løsning: en forekomst med primaer=true overskriver altid en tidligere ikke-primaer forekomst af
// samme id — men en senere ikke-primaer forekomst overskriver ALDRIG en allerede-set primaer=true.
export function dedupPreferPrimaer(items: MediaItem[]): MediaItem[] {
  const byId = new Map<string, MediaItem>();
  for (const it of items) {
    const existing = byId.get(it.id);
    if (!existing || (it.primaer === true && existing.primaer !== true)) byId.set(it.id, it);
  }
  return [...byId.values()];
}

type VaabenAfbildning = { subjekt_id: number; kvalifikator: { maerke?: boolean } | null };

// Slå reelt synlige våbenafbildninger op på medie-id. Samme medie kan afbilde flere våben.
export async function fetchVaabenAfbildninger(mediaIds: number[]): Promise<VaabenAfbildning[]> {
  const afbildninger: VaabenAfbildning[] = [];
  const batchStoerrelse = 200;
  for (let i = 0; i < mediaIds.length; i += batchStoerrelse) {
    const ids = mediaIds.slice(i, i + batchStoerrelse);
    afbildninger.push(...await getAll<VaabenAfbildning>(() =>
      supabase.from('relation').select('subjekt_id,kvalifikator')
        .eq('subjekt_type', 'media').eq('objekt_type', 'coat_of_arms').eq('rolle', 'afbildet')
        .in('subjekt_id', ids).order('id')));
  }
  return afbildninger;
}

// Alle synlige medier af én slags, i id-orden (importens sideorden). Boggalleriet
// bruger de aktuelle afbildninger, da sessionscachen kan være ældre end galleriet.
export async function fetchMediaAfSlags(slags: string, { udeladVaabenAfbildninger = false } = {}): Promise<MediaItem[]> {
  const rows = await getAll<{ id: number }>(() => supabase.from('media').select('id').eq('slags', slags).order('id'));
  const ids = rows.map((r) => Number(r.id));
  const afbildninger = udeladVaabenAfbildninger ? await fetchVaabenAfbildninger(ids) : [];
  const tilknyttede = new Set(afbildninger.map((r) => Number(r.subjekt_id)));
  const items = await loadMediaItems(ids.filter((id) => !tilknyttede.has(id)));
  return [...items].sort((a, b) => Number(a.id) - Number(b.id));
}

// Personens billeder (portræt+materiale): union over foldede medlems-id'er, dedup pr. media-id.
export async function fetchPersonMedia(numIds: number[], o: { vedKoblinger?: (antal: number) => void; kastVedFejl?: boolean } = {}): Promise<MediaItem[]> {
  const byPerson = await fetchMediaByRelation({ mediaSide: 'objekt', ankerType: 'person', ankerIds: numIds, ...o });
  // Er flere rækker foldet sammen, mærkes billedet med sin række, så redaktionens »Ret« rammer den (#552).
  const maerket = numIds.length > 1 ? [...byPerson].map(([id, liste]) => liste.map((m) => ({ ...m, personId: String(id) }))) : [...byPerson.values()];
  return dedupPreferPrimaer(maerket.flat());
}

// Objekt-billeder (gods/våben/…), batchet: ankerId → MediaItem[].
export function fetchObjectMedia(objektType: string, objektIds: number[], { kastVedFejl = false } = {}): Promise<Map<string, MediaItem[]>> {
  return fetchMediaByRelation({ mediaSide: 'subjekt', ankerType: objektType, ankerIds: objektIds, kastVedFejl });
}

// Første viste (signerbare) billede — delt "brug det første brugbare"-kontrakt.
export function firstSignable(media: MediaItem[]): MediaItem | null {
  return media.find((m) => m.url) ?? null;
}

// Filtrér til rækker med en signeret url + typesnævr til ikke-null url. Delt af pickPortrait
// herunder og af Lightbox-kaldere (Folgesvend.tsx/Redaktion.tsx), der skal bygge en navigerbar,
// url-bærende liste uden hver at gentage den samme type-guard (/simplify-fund, Slice A).
export function withUrl<T extends { url: string | null }>(items: (T | null | undefined)[]): (T & { url: string })[] {
  return items.filter((m): m is T & { url: string } => !!m?.url);
}

// Vælg hovedbillede: eksplicit portræt-valg (primaer, fase 4/M10) → slags-heuristik → første med URL.
export function pickPortrait(media: MediaItem[]): MediaItem | null {
  const signable = withUrl(media);
  return signable.find((m) => m.primaer === true)
    ?? signable.find((m) => erPortraetSlags(m.slags))
    ?? signable[0] ?? null;
}

// Billeder indlejret i narrativer (billedstørrelser 2026-07-05, Slice C). Et [[media:ID|...]]-
// token kan pege på ET VILKÅRLIGT media-id — ikke nødvendigvis en del af den viste subjekts egen
// portræt/galleri-liste (fx et linje-våben nævnt inde i en persons bio) — derfor et selvstændigt
// opslag i stedet for at genbruge fetchPersonMedia/fetchObjectMedia (som begge forudsætter en
// relations-sti til et kendt anker). RLS gør resten: et id der er slettet/skjult kommer bare ikke
// tilbage fra `media`-selectet og udelades stille (renderer'en viser det som inaktiv gråtekst).
export type EmbeddedMedia = { titel: string; mediumUrl: string; largeUrl: string };

// Medie-fakta (medie-metadata, Task 2): strukturerede fakta på 'media' som subjekt — kildeoplysninger,
// fotograf, kreditlinje, teknik osv. SKRIVE-whitelist (12 koder — de 3 rettigheds-koder skrives
// fortsat via red_set_media_rettigheder, se redaktionWrite.ts) + LÆSE-union (MM-03: 12 + de 3
// eksisterende rettigheds-koder, så et redigerings-overlay kan præudfylde dem sammen).
export const MEDIA_FAKTATYPER = ['kilde_url', 'kilde_institution', 'ekstern_objekt_id', 'hentedato',
  'fotograf', 'rettighedshaver', 'kreditlinje', 'beskrivelse', 'alt_tekst', 'teknik', 'fysiske_maal', 'datering'] as const;
export const MEDIA_FAKTA_LAES = [...MEDIA_FAKTATYPER, 'licens', 'kildehenvisning', 'gengivelsestilladelse'] as const;
export type MediaFaktatype = typeof MEDIA_FAKTATYPER[number];
export type MediaFaktaLaesKode = typeof MEDIA_FAKTA_LAES[number];
export type MediaFaktaVaerdi = {
  factId: string; vaerdi: string | null;
  dateMin: string | null; dateMax: string | null; dateQualifier: string | null; dateRaw: string | null;
};
export type MediaFakta = Partial<Record<MediaFaktaLaesKode, MediaFaktaVaerdi>>;

// Ren mapper: MediaFakta → MediaItem's berigelses-felter. Delt af loadMediaItems (person-/objekt-
// medier) og feedMedia.ts's fetchFeedMediaCandidates (kun altTekst-feltet derfra) — udtrukket så
// felt-til-felt-mapningen (og dateringFakt's dateRaw??vaerdi-forrang) testes ét sted, uafhængigt af
// Supabase. `fakta` er undefined når mediet ikke har nogen (RLS-gatede/upublicerede medier — normalt).
export function mediaFaktaFelter(fakta: MediaFakta | undefined): {
  altTekst: string | null; kreditlinje: string | null; kildeUrl: string | null;
  kildeInstitution: string | null; beskrivelse: string | null;
  teknik: string | null; fysiskeMaal: string | null; dateringFakt: string | null;
} {
  return {
    altTekst: fakta?.alt_tekst?.vaerdi ?? null,
    kreditlinje: fakta?.kreditlinje?.vaerdi ?? null,
    kildeUrl: fakta?.kilde_url?.vaerdi ?? null,
    kildeInstitution: fakta?.kilde_institution?.vaerdi ?? null,
    beskrivelse: fakta?.beskrivelse?.vaerdi ?? null,
    teknik: fakta?.teknik?.vaerdi ?? null,
    fysiskeMaal: fakta?.fysiske_maal?.vaerdi ?? null,
    dateringFakt: fakta?.datering?.dateRaw ?? fakta?.datering?.vaerdi ?? null,
  };
}

type RawMediaFact = { id: number; subjekt_id: number; faktatype: string };
type RawMediaAssert = {
  id: number; target_id: number; vaerdi_tekst: string | null;
  date_min: string | null; date_max: string | null; date_qualifier: string | null; date_raw: string | null;
};
type RawMediaConc = { target_id: number; valgt_assertion_id: number | null; status?: string };

// Ren/testbar: joiner fact→assertion via conclusion.valgt_assertion_id, gruppér pr. media-id
// (fact.subjekt_id) → faktatype. MM-02: en conclusion-række med status sat men ≠ 'afklaret'
// ignoreres defensivt — fetchMediaFakta filtrerer allerede i selecten, men join-funktionen skal
// ikke stole blindt på det (fx hvis kaldt med ufiltrerede rows fra et andet sted).
export function joinMediaFakta(
  facts: RawMediaFact[], assertions: RawMediaAssert[], conclusions: RawMediaConc[],
): Map<string, MediaFakta> {
  const out = new Map<string, MediaFakta>();
  const assertById = new Map(assertions.map((a) => [a.id, a]));
  const concByFact = new Map(conclusions.map((c) => [c.target_id, c]));
  for (const f of facts) {
    const conc = concByFact.get(f.id);
    if (!conc || conc.valgt_assertion_id == null) continue;
    if (conc.status != null && conc.status !== 'afklaret') continue;
    const a = assertById.get(conc.valgt_assertion_id);
    if (!a) continue;
    const faktatype = f.faktatype as MediaFaktaLaesKode;
    const mediaId = String(f.subjekt_id);
    const fakta = out.get(mediaId) ?? {};
    fakta[faktatype] = {
      factId: String(f.id), vaerdi: a.vaerdi_tekst,
      dateMin: a.date_min, dateMax: a.date_max, dateQualifier: a.date_qualifier, dateRaw: a.date_raw,
    };
    out.set(mediaId, fakta);
  }
  return out;
}

// Henter medie-fakta for et sæt media-id'er. Spejler fetchPersonEvidence-mønsteret
// (redaktionRead.ts:129-142): fact-select på subjekt_type='media' → assertion/conclusion på
// target_type='fact'. MM-02: conclusion-selecten filtrerer eksplicit .eq('status','afklaret') —
// red_tilbagetraek_fakta beholder valgt_assertion_id (schema.sql:1379-1380), så uden filteret
// ville "fjernede" værdier fortsat vises. RLS afgør synlighed (anon ser kun publicerede mediers fakta).
export async function fetchMediaFakta(mediaIds: number[]): Promise<Map<string, MediaFakta>> {
  if (!mediaIds.length) return new Map();
  const facts = orThrow(await supabase
    .from('fact').select('id,subjekt_id,faktatype')
    .eq('subjekt_type', 'media').in('subjekt_id', mediaIds).in('faktatype', MEDIA_FAKTA_LAES), 'fetchMediaFakta/fact');
  const factIds = (facts ?? []).map((f: RawMediaFact) => f.id);
  if (!factIds.length) return new Map();
  const [assertionsRes, conclusionsRes] = await Promise.all([
    supabase.from('assertion').select('id,target_id,vaerdi_tekst,date_min,date_max,date_qualifier,date_raw')
      .eq('target_type', 'fact').in('target_id', factIds),
    supabase.from('conclusion').select('target_id,valgt_assertion_id,status')
      .eq('target_type', 'fact').in('target_id', factIds).eq('status', 'afklaret'),
  ]);
  const assertions = orThrow(assertionsRes, 'fetchMediaFakta/assertion');
  const conclusions = orThrow(conclusionsRes, 'fetchMediaFakta/conclusion');
  return joinMediaFakta(
    (facts ?? []) as RawMediaFact[],
    (assertions ?? []) as RawMediaAssert[],
    (conclusions ?? []) as RawMediaConc[],
  );
}

export async function fetchMediaByIds(mediaIds: number[]): Promise<Map<string, EmbeddedMedia>> {
  const out = new Map<string, EmbeddedMedia>();
  if (!mediaIds.length) return out;
  const [rows, mediumPathByMediaId] = await Promise.all([
    getAll<{ id: number; titel: string | null; storage_path: string | null }>(() =>
      supabase.from('media').select('id,titel,storage_path').in('id', mediaIds).order('id')),
    fetchVariantPathByMediaId(mediaIds, 'medium'),
  ]);
  const signed = await signPaths([
    ...rows.map((r) => r.storage_path ?? ''),
    ...mediumPathByMediaId.values(),
  ].filter(Boolean));
  for (const r of rows) {
    if (!r.storage_path) continue; // uden storage_path er der intet at vise uanset variant
    const largeUrl = signed.get(r.storage_path);
    if (!largeUrl) continue; // ikke signerbar (fx storage-fejl) → udelades, renderes som inaktiv
    const mediumPath = mediumPathByMediaId.get(String(r.id));
    const mediumUrl = (mediumPath ? signed.get(mediumPath) : null) ?? largeUrl;
    out.set(String(r.id), { titel: r.titel ?? '', mediumUrl, largeUrl });
  }
  return out;
}
