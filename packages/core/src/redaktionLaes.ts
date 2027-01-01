// Regler for det, redaktionen læser, ens på web og mobil (#860 R39-21). Hentningen selv ligger i hver app.
import { BARN_ROLLER } from './personNavn';
import type { Model } from './types';

export type PersonNarrativ = { id: number; sourceId: number | null; sourceTitel: string | null; udgave: string | null; side: string | null; tekst: string; privat: boolean };
export type RawNarrativRow = { id: number; source_id: number | null; side: string | null; tekst: string | null; privat: boolean | null; source: { titel: string | null; udgave: string | null } | null };

export function mapNarrativer(rows: RawNarrativRow[]): PersonNarrativ[] {
  return rows
    .map((r) => ({
      id: r.id, sourceId: r.source_id, sourceTitel: r.source?.titel ?? null,
      udgave: r.source?.udgave ?? null, side: r.side, tekst: r.tekst ?? '', privat: Boolean(r.privat),
    }))
    .sort((a, b) => (a.sourceId ?? Infinity) - (b.sourceId ?? Infinity) || a.id - b.id);
}

export type HaendelsePost = {
  id: number; klausul: string; kategori: string | null;
  dato: { min: string | null; max: string | null; qualifier: string | null; raw: string | null };
  feedStatus: 'kandidat' | 'interessant' | 'skjult';
  narrativeId: number; spanStart: number | null; spanLaengde: number | null;
  sourceId?: number; sourceTitel?: string; side?: string;
  factId: number | null; relationId: number | null;
};
export type RawHaendelseRow = {
  id: number; klausul: string; kategori: string | null;
  date_min: string | null; date_max: string | null; date_qualifier: string | null; date_raw: string | null;
  feed_status: 'kandidat' | 'interessant' | 'skjult'; narrative_id: number;
  span_start: number | null; span_laengde: number | null; fact_id: number | null; relation_id: number | null;
  narrative: { side: string | null; source: { id: number; titel: string | null; udgave: string | null } | null } | null;
};

export function mapHaendelser(rows: RawHaendelseRow[]): HaendelsePost[] {
  return rows.map((r) => ({
    id: Number(r.id), klausul: r.klausul, kategori: r.kategori,
    dato: { min: r.date_min, max: r.date_max, qualifier: r.date_qualifier, raw: r.date_raw },
    feedStatus: r.feed_status, narrativeId: Number(r.narrative_id),
    spanStart: r.span_start, spanLaengde: r.span_laengde,
    sourceId: r.narrative?.source?.id != null ? Number(r.narrative.source.id) : undefined,
    sourceTitel: r.narrative?.source?.titel ?? r.narrative?.source?.udgave ?? undefined,
    side: r.narrative?.side ?? undefined,
    factId: r.fact_id == null ? null : Number(r.fact_id),
    relationId: r.relation_id == null ? null : Number(r.relation_id),
  }));
}

export type TidslinjePost = {
  art: 'haendelse' | 'rygrad'; id: string;
  dato: HaendelsePost['dato']; klausul: string; kategori: string | null;
  sourceId?: number; sourceTitel?: string; side?: string; narrativeId?: number;
  spanStart?: number | null; spanLaengde?: number | null;
  haendelseId?: number; feedStatus?: HaendelsePost['feedStatus']; factId?: number;
};

/** Den del af personens oplysninger, tidslinjen bruger. */
export type TidslinjeEvidens = { felter: Record<string, { factId: number; faktatype: string; oplysninger: {
  erKonklusion: boolean; vaerdi: string; dato?: HaendelsePost['dato'] | null;
  kilder: { sourceId: number | null; sourceTitel?: string; side?: string }[];
}[] }[]> };

export function buildTidslinje(haendelser: HaendelsePost[], evidens: TidslinjeEvidens): TidslinjePost[] {
  const poster: TidslinjePost[] = [];
  const linked = new Set<number>();
  for (const feltFacts of Object.values(evidens.felter)) for (const fact of feltFacts) {
    const valgt = fact.oplysninger.find((o) => o.erKonklusion && o.dato);
    if (!valgt?.dato) continue;
    const h = haendelser.find((x) => x.factId === fact.factId);
    if (h) linked.add(h.id);
    const kilde = valgt.kilder[0];
    poster.push({
      art: 'rygrad', id: `f:${fact.factId}`, factId: fact.factId, dato: valgt.dato,
      klausul: h?.klausul ?? valgt.vaerdi, kategori: h?.kategori ?? fact.faktatype,
      sourceId: h?.sourceId ?? kilde?.sourceId ?? undefined,
      sourceTitel: h?.sourceTitel ?? kilde?.sourceTitel, side: h?.side ?? kilde?.side,
      narrativeId: h?.narrativeId, spanStart: h?.spanStart, spanLaengde: h?.spanLaengde,
    });
  }
  for (const h of haendelser) if (!linked.has(h.id)) poster.push({
    art: 'haendelse', id: `h:${h.id}`, haendelseId: h.id, dato: h.dato,
    klausul: h.klausul, kategori: h.kategori, sourceId: h.sourceId,
    sourceTitel: h.sourceTitel, side: h.side,
    narrativeId: h.narrativeId, spanStart: h.spanStart, spanLaengde: h.spanLaengde,
    feedStatus: h.feedStatus, factId: h.factId ?? undefined,
  });
  return poster.sort((a, b) => {
    const ad = a.dato.min; const bd = b.dato.min;
    if (ad == null && bd != null) return 1;
    if (ad != null && bd == null) return -1;
    if (ad != null && bd != null && ad !== bd) return ad.localeCompare(bd);
    const ai = Number(a.id.slice(2)); const bi = Number(b.id.slice(2));
    return ai - bi || a.art.localeCompare(b.art);
  });
}

// Forudfyldning af story-editoren fra en hændelses-post (fase3-spec §7.2): klausulen er
// startpunkt; dato og narrativets kilde følger ankeret.
export function storyPrefillFraPost(post: TidslinjePost): {
  tekst: string; haendelseId: number | null;
  dateMin: string | null; dateMax: string | null;
  dateQualifier: string | null; dateRaw: string | null;
  kilder: { sourceId: number; side?: string }[];
} {
  return {
    tekst: post.klausul,
    haendelseId: post.haendelseId ?? null,
    dateMin: post.dato.min, dateMax: post.dato.max,
    dateQualifier: post.dato.qualifier, dateRaw: post.dato.raw,
    kilder: post.sourceId != null
      ? [{ sourceId: post.sourceId, ...(post.side != null ? { side: post.side } : {}) }]
      : [],
  };
}

export type StoryPost = {
  id: number; titel: string | null; tekst: string;
  dato: { min: string | null; max: string | null; qualifier: string | null; raw: string | null };
  status: 'kladde' | 'klar' | 'publiceret' | 'arkiveret';
  publiceretDato: string | null; privat: boolean;
  haendelseId: number | null; factId: number | null; relationId: number | null;
  historicalEventId: number | null;
  kilder: { sourceId: number; side: string | null; sourceTitel?: string }[];
};
export type RawStoryRow = {
  id: number; titel: string | null; tekst: string;
  date_min: string | null; date_max: string | null; date_qualifier: string | null; date_raw: string | null;
  status: StoryPost['status']; publiceret_dato: string | null; privat: boolean | null;
  haendelse_id: number | null; fact_id: number | null; relation_id: number | null;
  historical_event_id: number | null;
  story_kilde: Array<{ id: number; source_id: number; side: string | null;
    source: { titel: string | null; udgave: string | null } | null }> | null;
};

export function mapStories(rows: RawStoryRow[]): StoryPost[] {
  return rows.map((r) => ({
    id: Number(r.id), titel: r.titel, tekst: r.tekst,
    dato: { min: r.date_min, max: r.date_max, qualifier: r.date_qualifier, raw: r.date_raw },
    status: r.status, publiceretDato: r.publiceret_dato, privat: Boolean(r.privat),
    haendelseId: r.haendelse_id == null ? null : Number(r.haendelse_id),
    factId: r.fact_id == null ? null : Number(r.fact_id),
    relationId: r.relation_id == null ? null : Number(r.relation_id),
    historicalEventId: r.historical_event_id == null ? null : Number(r.historical_event_id),
    kilder: [...(r.story_kilde ?? [])].sort((a, b) => a.id - b.id).map((k) => ({
      sourceId: Number(k.source_id), side: k.side,
      sourceTitel: k.source?.titel ?? k.source?.udgave ?? undefined,
    })),
  }));
}

export type FamiliePartner = { personId: string; navn: string; aar: string; konfidens: string | null; ordinal: number | null };
export type FamilieBarn = { personId: string; navn: string; aar: string; rolle: string; konfidens: string | null; ordinal: number | null };
export type FamilieUnion = { familyId: string; type: string; partnere: FamiliePartner[]; boern: FamilieBarn[] };
export type SomBarn = { familyId: string; rolle: string; konfidens: string | null; foraeldre: { personId: string; navn: string }[] };
export type PersonFamilie = { somPartner: FamilieUnion[]; somBarn: SomBarn[] };
export type RawFamRow = { family_id: number; person_id: number; rolle: string; ordinal: number | null; konfidens: string | null };
export type RawFamilyMeta = { id: number; type: string | null };

export function mapFamilieRows(personId: string, families: RawFamilyMeta[], members: RawFamRow[], model: Model | null): PersonFamilie {
  const navnAf = (pid: number) => model?.byId?.[String(pid)]?.name ?? `#${pid}`;
  // Fødsels/dødsår slås op fra samme cache som navnet (model.byId[pid].years, fx "1650–1700",
  // "* 1675") — ingen ekstra query. Tom streng når personen ikke er i model (graceful).
  const aarAf = (pid: number) => model?.byId?.[String(pid)]?.years ?? '';
  const typeAf = new Map(families.map((f) => [String(f.id), f.type ?? '']));
  const byFamily = new Map<string, RawFamRow[]>();
  members.forEach((m) => {
    const k = String(m.family_id);
    if (!byFamily.has(k)) byFamily.set(k, []);
    byFamily.get(k)!.push(m);
  });
  const somPartner: FamilieUnion[] = [];
  const somBarn: SomBarn[] = [];
  byFamily.forEach((rows, familyId) => {
    // Bucket ALLE fokus-personens medlemskaber (PK inkl. rolle → flere barn-roller muligt).
    const migRows = rows.filter((r) => String(r.person_id) === personId);
    if (!migRows.length) return;
    if (migRows.some((r) => r.rolle === 'partner')) {
      somPartner.push({
        familyId, type: typeAf.get(familyId) ?? '',
        partnere: rows.filter((r) => r.rolle === 'partner' && String(r.person_id) !== personId)
          .map((r) => ({ personId: String(r.person_id), navn: navnAf(r.person_id), aar: aarAf(r.person_id), konfidens: r.konfidens, ordinal: r.ordinal })),
        boern: rows.filter((r) => (BARN_ROLLER as readonly string[]).includes(r.rolle) && String(r.person_id) !== personId)
          .map((r) => ({ personId: String(r.person_id), navn: navnAf(r.person_id), aar: aarAf(r.person_id), rolle: r.rolle, konfidens: r.konfidens, ordinal: r.ordinal })),
      });
    }
    migRows.filter((r) => (BARN_ROLLER as readonly string[]).includes(r.rolle)).forEach((mig) => {
      somBarn.push({
        familyId, rolle: mig.rolle, konfidens: mig.konfidens,
        foraeldre: rows.filter((r) => r.rolle === 'partner')
          .map((r) => ({ personId: String(r.person_id), navn: navnAf(r.person_id) })),
      });
    });
  });
  return { somPartner, somBarn };
}

export type SammeSomLink = { relationId: string; retning: 'alias' | 'kanonisk'; modpartId: string };

// Klassificér rå samme_som-rækker set fra personId: alias hvis personen er subjekt (peger på en
// kanonisk), kanonisk hvis personen er objekt (andre peger på den). Ren/testbar.
export function mapSammeSomLinks(
  personId: string,
  rows: { id: number | string; subjekt_id: number | string; objekt_id: number | string }[],
): SammeSomLink[] {
  return rows.map((r) =>
    String(r.subjekt_id) === personId
      ? { relationId: String(r.id), retning: 'alias' as const, modpartId: String(r.objekt_id) }
      : { relationId: String(r.id), retning: 'kanonisk' as const, modpartId: String(r.subjekt_id) },
  );
}

const TIME = 60 * 60 * 1000;
const DAG = 24 * TIME;
const UGE = 7 * DAG;
const MAANED = 30 * DAG;

export function formatMedieAlder(createdAt: string | null, nu: Date = new Date()): string {
  if (!createdAt) return 'ukendt alder';
  const oprettet = Date.parse(createdAt);
  const nuTid = nu.getTime();
  if (!Number.isFinite(oprettet) || !Number.isFinite(nuTid) || oprettet > nuTid) return 'ukendt alder';
  const alder = nuTid - oprettet;
  if (alder < TIME) return 'under 1 time — muligvis i gang';
  if (alder < DAG) {
    const timer = Math.floor(alder / TIME);
    return `${timer} ${timer === 1 ? 'time' : 'timer'}`;
  }
  if (alder < UGE) {
    const dage = Math.floor(alder / DAG);
    return `${dage} ${dage === 1 ? 'dag' : 'dage'}`;
  }
  if (alder < MAANED) {
    const uger = Math.floor(alder / UGE);
    return `${uger} ${uger === 1 ? 'uge' : 'uger'}`;
  }
  const maaneder = Math.floor(alder / MAANED);
  return `${maaneder} ${maaneder === 1 ? 'måned' : 'måneder'}`;
}

export type MedieDubletGrundlag = {
  id: number | string;
  upload_status?: string | null;
  byte_size?: number | null;
  bredde?: number | null;
  hoejde?: number | null;
};

export function findMedieDubletKandidatIds(mediaRows: MedieDubletGrundlag[]): ReadonlySet<string> {
  const idsByNoegle = new Map<string, Set<string>>();
  for (const media of mediaRows) {
    if (media.upload_status !== 'klar'
      || media.byte_size == null || media.bredde == null || media.hoejde == null) continue;
    // Fase 3 bruger empirisk den planlagte 3-feltsnøgle. mime_type medtages ikke: testen
    // bevarer et signal på tværs af containerformat, mens køen fortsat kun er en mistanke.
    const noegle = JSON.stringify([media.byte_size, media.bredde, media.hoejde]);
    const ids = idsByNoegle.get(noegle) ?? new Set<string>();
    ids.add(String(media.id));
    idsByNoegle.set(noegle, ids);
  }
  const kandidater = new Set<string>();
  for (const ids of idsByNoegle.values()) {
    if (ids.size > 1) ids.forEach((id) => kandidater.add(id));
  }
  return kandidater;
}

export type UdrensPreview = {
  uploadStatus: string;
  kanUdrenses: boolean;
  blokeringer: string[];
  antalTilknytninger: number;
  antalMentions: number;
  antalFakta: number;
  antalStories: number;
  antalNarrativer: number;
  antalNoter: number;
  antalForslag: number;
  tilknytninger: { relationId: string; retning: 'ud' | 'ind'; modpartType: string; modpartId: string }[];
  mentions: { kildeType: string; kildeId: string }[];
  fakta: string[];
  stories: string[];
  narrativer: string[];
  noter: string[];
  forslag: string[];
  stier: { bucket: string; sti: string; kilde: string }[];
};

export function mapUdrensPreview(raw: unknown): UdrensPreview {
  const r = (raw ?? {}) as Record<string, unknown>;
  const arr = (value: unknown): unknown[] => (Array.isArray(value) ? value : []);
  const ids = (value: unknown): string[] => arr(value).map(String);
  return {
    uploadStatus: String(r.upload_status ?? ''),
    kanUdrenses: r.kan_udrenses === true,
    blokeringer: arr(r.blokeringer).map(String),
    antalTilknytninger: Number(r.antal_tilknytninger ?? 0),
    antalMentions: Number(r.antal_mentions ?? 0),
    antalFakta: Number(r.antal_fakta ?? 0),
    antalStories: Number(r.antal_stories ?? 0),
    antalNarrativer: Number(r.antal_narrativer ?? 0),
    antalNoter: Number(r.antal_noter ?? 0),
    antalForslag: Number(r.antal_forslag ?? 0),
    tilknytninger: arr(r.tilknytninger).map((tilknytning) => {
      const x = tilknytning as Record<string, unknown>;
      return {
        relationId: String(x.relation_id),
        retning: x.retning === 'ud' ? 'ud' as const : 'ind' as const,
        modpartType: String(x.modpart_type),
        modpartId: String(x.modpart_id),
      };
    }),
    mentions: arr(r.mentions).map((mention) => {
      const x = mention as Record<string, unknown>;
      return { kildeType: String(x.kilde_type), kildeId: String(x.kilde_id) };
    }),
    fakta: ids(r.fakta),
    stories: ids(r.stories),
    narrativer: ids(r.narrativer),
    noter: ids(r.noter),
    forslag: ids(r.forslag),
    stier: arr(r.stier).map((sti) => {
      const x = sti as Record<string, unknown>;
      return { bucket: String(x.bucket), sti: String(x.sti), kilde: String(x.kilde ?? 'media') };
    }),
  };
}
