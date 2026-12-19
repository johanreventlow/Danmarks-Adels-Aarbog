// Delt geo-datalag (kort), i @daa/core. Samme mønster som buildAux: én ren funktion der
// bygger generiske kortpunkter, som de fire kort-flader (godskort, livskort, overblik,
// nærhed) blot filtrerer over.
//
// Datakilder:
//   * estate.sted_id → place    ⇒ gods-punkt (offentligt)
//   * fact.sted_id  (subjekt_type='person', faktatype∈{fødsel,dåb,død,begravelse,bisættelse})
//   * fact.sted_id  (subjekt_type='family', faktatype='vielse') ⇒ ægteskabs-punkt, indekseret på begge partnere
//
// RLS: koordinater er ikke følsomme, men PERSON-punkter må kun dannes for personer der
// er med i den collapsed + privat-filtrerede db (`persons`) — en privat/levende person er
// allerede sorteret fra dér, så deres fakta giver intet punkt.
//
// Årsspænd kommer fra personens livsdatoer, faktaenes valgte påstande og synlige ejeres ejerskaber.
import { begivenhedsSpaend, ejerskabsSpaend } from './aarSpaend';
import { effektivKoordinat, type EffektivKoordinat } from './effektivKoordinat';
import { skyggeRadiusM } from './skygge';
import type { AppPerson, Geo, GeoDato, GeoEjerskab, GeoKind, GeoPoint, RawEstate, RawFact, RawPlace, Union } from './types';

// Person-faktatype → GeoKind. Nye "location-tags" tilføjes her (og i GeoKind).
const PERSON_FAKTA: Record<string, GeoKind> = {
  fødsel: 'fødsel',
  dåb: 'dåb',
  død: 'død',
  begravelse: 'begravelse',
  bisættelse: 'bisættelse',
};

type BuildGeoInput = {
  facts: RawFact[];
  estates: RawEstate[];
  places: RawPlace[];
  persons: AppPerson[]; // COLLAPSED + privat-filtreret db.persons (RLS-gate + fødsels-/døds-år)
  unions: Union[]; // family_id → partnere (til vielse-punkter); union.id = 'f' + family_id
  datoer?: Record<string, GeoDato>; // Tilvælger begivenhedsspænd. Nøgle = fact-id som streng.
  detaljer?: Record<string, string>; // Stedsdetaljer med faktum-id som nøgle.
  ejerskaber?: GeoEjerskab[];
  estateIdKanonisk?: (id: string) => string;
};

export function buildGeo(
  { facts, estates, places, persons, unions, datoer, detaljer, ejerskaber = [], estateIdKanonisk = (id) => id }: BuildGeoInput,
  // samme_som-collapse: fakta-subjekter kanoniseres, så et punkt for et foldet alias
  // havner på den kanoniske person. Default {} for bagudkompat i tests.
  canonicalIdById: Record<string, string> = {},
): Geo {
  const cid = (id: string) => canonicalIdById[id] ?? id;

  // Alle steder (også koordinatløse) til effektiv-koordinat-opslaget: et koordinatløst sted
  // kan låne sit overordnede steds punkt (ét led), land/region giver aldrig et punkt.
  const stedMap = new Map<string, RawPlace>((places || []).map((p) => [String(p.id), p]));
  const eff = (stedId: number | string) => effektivKoordinat(String(stedId), stedMap);

  // Synlige personer i ét opslag: RLS-membership (`has`) + fødsels-/døds-år (`get`).
  const personById = new Map((persons || []).map((p) => [p.id, p]));

  // family_id → union (union.id = 'f' + family_id). p1/p2 er allerede kanoniske efter collapse.
  const unionByFamilyId: Record<string, Union> = {};
  (unions || []).forEach((u) => {
    unionByFamilyId[String(u.id).replace(/^f/, '')] = u;
  });

  const points: GeoPoint[] = [];
  const byPerson: Record<string, GeoPoint[]> = {};
  const byEstate: Record<string, GeoPoint> = {};

  // Byg et GeoPoint med fælles standardværdier; kun de relevante felter overskrives pr. kind.
  // Ét sted at redigere når GeoPoint får et nyt felt eller et nyt kind tilføjes.
  const mkPoint = (
    placeId: string,
    pl: EffektivKoordinat,
    over: Partial<Omit<GeoPoint, 'stedType' | 'omtrentlig' | 'laantFra' | 'skyggeM'>> & { kind: GeoKind },
  ): GeoPoint => ({
    placeId,
    navn: pl.navn,
    factId: null,
    detalje: null,
    lat: pl.lat,
    lon: pl.lon,
    personId: null,
    estateId: null,
    unionId: null,
    year: null,
    aar: [],
    aarUfuldstaendig: false,
    stedType: pl.type,
    omtrentlig: pl.omtrentlig,
    laantFra: pl.laantFra,
    skyggeM: pl.skyggeM,
    ...over,
  });

  // Gods-punkter (offentlige — ikke person-gated). Rækkefølge: 1) godsstedets effektive koordinat;
  // 2) ellers sognets (sted_id) effektive koordinat, altid mærket omtrentlig + lånt fra;
  // 3) godssted af typen region/land → intet punkt (ikke fald tilbage til sognet).
  (estates || []).forEach((e) => {
    let placeId: string | null = null;
    let pl: EffektivKoordinat | null = null;
    if (e.godssted_id != null) {
      const gt = stedMap.get(String(e.godssted_id))?.type;
      if (gt === 'region' || gt === 'land') return;
      pl = eff(e.godssted_id);
      if (pl) placeId = String(e.godssted_id);
    }
    if (!pl && e.sted_id != null) {
      const sted = eff(e.sted_id);
      if (sted) {
        // Godset ligger et sted i sognet: sognets egen radius, også når sognets punkt selv er et lille redaktørpunkt;
        // låner sognet selv sit punkt, følger skyggen långiveren.
        pl = {
          ...sted, omtrentlig: true, laantFra: sted.laantFra ?? sted.navn,
          skyggeM: sted.laantFra ? sted.skyggeM : skyggeRadiusM(sted.type),
        };
        placeId = String(e.sted_id);
      }
    }
    if (!pl || placeId == null) return;
    const pt = mkPoint(placeId, pl, { kind: 'estate', estateId: String(e.id), navn: e.navn ?? pl.navn });
    points.push(pt);
    byEstate[String(e.id)] = pt;
  });

  for (const e of ejerskaber) {
    const ejer = personById.get(cid(e.personId)); // samme_som: et alias' ejerskab tæller på den kanoniske ejer
    if (!ejer) continue;
    const punkt = byEstate[estateIdKanonisk(e.estateId)];
    if (!punkt) continue;
    const spaend = ejerskabsSpaend(e, ejer);
    if (spaend) punkt.aar.push(spaend);
    else punkt.aarUfuldstaendig = true;
  }

  const begivenhedsAar = (f: RawFact, kind: GeoKind, person?: AppPerson) => {
    if (!datoer || f.id == null) return [];
    const spaend = begivenhedsSpaend(kind, datoer[String(f.id)], person);
    return spaend ? [spaend] : [];
  };

  // Person- og familie-fakta-punkter.
  (facts || []).forEach((f) => {
    if (f.sted_id == null) return;
    const pl = eff(f.sted_id);
    if (!pl) return;
    const ft = (f.faktatype || '').toLowerCase();
    const factId = f.id == null ? null : String(f.id);
    const stedDetalje = factId == null ? undefined : detaljer?.[factId];
    const detalje = stedDetalje?.trim() ? stedDetalje : null;

    if (f.subjekt_type === 'person') {
      const kind = PERSON_FAKTA[ft];
      if (!kind) return;
      const pid = cid(String(f.subjekt_id));
      const person = personById.get(pid);
      if (!person) return; // RLS: privat/foldet-væk person → intet punkt
      const year = kind === 'fødsel' ? person.born : kind === 'død' ? person.died : null;
      const pt = mkPoint(String(f.sted_id), pl, {
        kind, personId: pid, year, aar: begivenhedsAar(f, kind, person), factId, detalje,
      });
      points.push(pt);
      (byPerson[pid] = byPerson[pid] || []).push(pt);
    } else if (f.subjekt_type === 'family' && ft === 'vielse') {
      const fid = String(f.subjekt_id);
      const u = unionByFamilyId[fid];
      if (!u) return; // ukendt familie → intet punkt
      // RLS: emittér KUN hvis mindst én partner er synlig. Er begge private/filtreret fra,
      // droppes punktet helt — ellers ville et privat pars vielsessted lække på overbliks-/
      // nærhedskortet (personId er null dér, så byPerson-gaten alene beskytter ikke `points`).
      // Set() afduplikerer p1===p2, som kan opstå hvis samme_som-collapse folder begge til én.
      const visible = [...new Set([u.p1, u.p2].filter((pp): pp is string => !!pp && personById.has(pp)))];
      if (!visible.length) return;
      const pt = mkPoint(String(f.sted_id), pl, {
        kind: 'vielse',
        factId,
        detalje,
        unionId: u.id, // app-konvention: 'f' + family_id (→ buildModel.unionById)
        year: u.year ?? null,
        aar: begivenhedsAar(f, 'vielse'),
        partnere: [...visible].sort(), // kun de synlige (invariant 8)
      });
      points.push(pt);
      // Livskort: ægteskabet hører til begge synlige partnere.
      visible.forEach((pp) => (byPerson[pp] = byPerson[pp] || []).push(pt));
    }
  });

  return { points, byPerson, byEstate };
}

// Tom geo — offline-seed-fallback + default før load.
export const EMPTY_GEO: Geo = { points: [], byPerson: {}, byEstate: {} };
