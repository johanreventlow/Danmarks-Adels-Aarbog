// Kortredaktøren (#602): listens rækker (steder og godser) afledt af red_kortredaktoer_liste.
// Ren logik uden DOM, så filtre og afledninger kan testes uden kort.
import { effektivKoordinat, UDEN_NAVN, type RawPlace } from '@daa/core';
import { soegRaekker } from '../../data/redaktionLister';
import { kortStatus, laanendeBoern, type KortListe, type KortStatus } from '../../data/kortredaktoer';

export type Raekke = {
  noegle: string; // `sted:<id>` / `gods:<id>`
  kind: 'sted' | 'gods';
  id: string;
  navn: string;
  sub: string;
  status: KortStatus;
  laantFra: string | null;
  sikkerhed: 'sikker' | 'omtrentlig' | null;
  lat: number | null; // rækkens EGET punkt (for et gods: stedets)
  lon: number | null;
  koordSikkerhed: string | null; // rækkens rå værdi, til versionsvagten (sikkerhed er normaliseret)
  center: [number, number] | null; // [lon, lat]: eget punkt, ellers forælderens
  laast: boolean;
  brug: number;
  fakta: number;
  godser: number;
  laanende: number;
  qid: string | null;
};

export type Filter = 'mangler' | 'laant' | 'omtrentlige' | 'alle';

const UDEN_PUNKT = new Set(['land', 'region']);

export function byggRaekker(liste: KortListe): Raekke[] {
  const kort = new Map<string, RawPlace>(liste.steder.map((s) => [s.id, s]));
  const eget = (id: string | null): [number, number] | null => {
    const s = id == null ? null : kort.get(id);
    return s && s.lat != null && s.lon != null ? [s.lon, s.lat] : null;
  };
  const sikkerhedAf = (v: string | null): 'sikker' | 'omtrentlig' | null => (v === 'omtrentlig' ? 'omtrentlig' : v === 'sikker' ? 'sikker' : null);
  const steder: Raekke[] = liste.steder
    .filter((s) => !(s.type && UDEN_PUNKT.has(s.type)))
    .map((s) => {
      const { status, laantFra } = kortStatus(s.id, kort);
      return {
        noegle: `sted:${s.id}`, kind: 'sted', id: s.id, navn: s.navn ?? UDEN_NAVN, sub: s.type ?? 'sted',
        status, laantFra, sikkerhed: sikkerhedAf(s.koord_sikkerhed), lat: s.lat, lon: s.lon, koordSikkerhed: s.koord_sikkerhed,
        center: eget(s.id) ?? eget(s.parent_id), laast: s.laast_7b, brug: s.fakta + s.godser,
        fakta: s.fakta, godser: s.godser, laanende: laanendeBoern(s.id, liste), qid: s.wikidata_qid,
      };
    });
  // Listen rummer kun godser uden godssted; de vises ved sognet (stedet de ligger i), som kortet gør (buildGeo):
  // sognets effektive punkt (eget, ellers lånt fra dets forælder) — samme afledning som kortStatus/effektivKoordinat.
  const godser: Raekke[] = liste.godser.map((g) => {
    const sogn = g.sted_id != null ? kort.get(g.sted_id) : undefined;
    const e = g.sted_id != null ? effektivKoordinat(g.sted_id, kort) : null;
    return {
      noegle: `gods:${g.id}`, kind: 'gods', id: g.id, navn: g.navn ?? UDEN_NAVN, sub: g.slags ?? 'gods',
      status: e ? 'laant' : 'mangler', laantFra: e ? (e.laantFra ?? sogn?.navn ?? '') : null, sikkerhed: null,
      lat: null, lon: null, koordSikkerhed: null, center: e ? [e.lon, e.lat] : null, laast: g.laast_7b, brug: g.ejerforhold,
      fakta: 0, godser: 0, laanende: 0, qid: null,
    };
  });
  return [...godser, ...steder];
}

export function passerFilter(r: Raekke, filter: Filter): boolean {
  if (filter === 'alle') return true;
  if (filter === 'mangler') return r.status === 'mangler';
  if (filter === 'laant') return r.status === 'laant';
  return r.status === 'eget' && r.sikkerhed === 'omtrentlig';
}

/** Søger med redaktionens fælles regler, også i stedernes navneformer (sted-id → navneformer). */
export function filtrerOgSorter(raekker: Raekke[], filter: Filter, soeg: string, navneformer?: ReadonlyMap<string, string[]>): Raekke[] {
  const mulige = raekker.filter((r) => passerFilter(r, filter))
    .map((r) => ({ r, aar: [], soegetekst: [r.navn, ...((r.kind === 'sted' && navneformer?.get(r.id)) || [])] }));
  return soegRaekker(mulige, soeg, 'steder').map((x) => x.r)
    .sort((a, b) => b.brug - a.brug || a.navn.localeCompare(b.navn, 'da'));
}

// Serverfejl: »KODE: forklaring« vises uden koden.
export function fjernKode(tekst: string): string {
  return tekst.replace(/^[A-Z0-9_]+: /, '');
}
