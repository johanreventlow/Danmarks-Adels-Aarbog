// Minimal indlejret Reventlow-seed — offline-fallback hvis Supabase-hentning fejler.
// Lille men struktur-gyldig (samme shapes som live-data), så UI'et kan rendere uden net.
// Ikke autoritativt: live-data er kilden (README §8). Udvides ikke — det er kun en sikkerheds-net.
import { EMPTY_GEO } from '@daa/core';
import type { Aux, Db } from './types';
import type { UdgaveLag } from './udgaveLag';

const db: Db = {
  persons: [
    { id: 's1', name: 'Conrad Reventlow', born: 1644, died: 1708, years: '1644–1708', title: 'Storkansler', bio: 'Dansk statsmand og storkansler under Christian V og Frederik IV. Stamfar til den holstenske linje. (Offline-seed — fuld biografi i live-basen.)', privat: false },
    { id: 's2', name: 'Christian Ditlev Reventlow', born: 1671, died: 1738, years: '1671–1738', title: 'Greve', bio: 'Søn af Conrad Reventlow. Ophøjet til greve i 1673; fortsatte slægtens position i den danske adel gennem hele sit liv. (Offline-seed.)', privat: false },
    { id: 's3', name: 'Anna Sophie Reventlow', born: 1693, died: 1743, years: '1693–1743', title: 'Dronning', bio: 'Datter af Conrad Reventlow; blev senere dronning af Danmark og Norge som gift med Frederik IV fra 1721 og til sin død. (Offline-seed.)', privat: false },
    { id: 's4', name: 'Conrad Detlev Reventlow', born: 1704, died: 1750, years: '1704–1750', title: 'Greve', bio: 'Søn af Christian Ditlev Reventlow. Førte den holstenske grevelinje videre gennem første halvdel af 1700-tallet. (Offline-seed.)', privat: false },
    { id: 's5', name: 'Christian Ditlev Reventlow', born: 1748, died: 1827, years: '1748–1827', title: 'Statsminister', bio: 'Reformator og statsminister, kendt for landboreformerne omkring 1788. Søn af Conrad Detlev Reventlow, sønnesøn af Christian Ditlev. (Offline-seed.)', privat: false },
  ],
  unions: [
    { id: 'f1', p1: 's1', p2: null, p2_name: 'Anna Margrethe Gabel', year: null },
    { id: 'f2', p1: 's2', p2: null, p2_name: 'Benedicte Margrethe von Brockdorff', year: null },
    { id: 'f3', p1: 's4', p2: null, p2_name: 'Wilhelmine Augusta von Lente', year: null },
  ],
  parentChild: [
    { child: 's2', parent: 's1', union: 'f1' },
    { child: 's3', parent: 's1', union: 'f1' },
    { child: 's4', parent: 's2', union: 'f2' },
    { child: 's5', parent: 's4', union: 'f3' },
  ],
};

const aux: Aux = {
  sourcesBy: {
    s1: [{ ref: 'Linje I, nr. 1', work: 'Danmarks Adels Aarbog' }],
  },
  estatesBy: {},
  officesBy: {},
  mediaBy: {},
  mediaById: {},
  mediaByObjekt: {},
  ownersByEstate: {},
  estateList: [],
  estateById: {},
  kildeListe: [],
  orgListe: [],
  medieListe: [],
  medieKoeTaellere: { rettigheder: 0, loese: 0, strandede: 0, papirkurv: 0, dubletter: 0 },
  godsListe: [],
  vaabenListe: [],
  vaaben: [],
  vaabenKoblinger: [],
  vaabenLinjer: [],
  slaegtIdBySlug: {},
};

// Linjelaget som en uden skemaer (ingen udgaver, trykt kode som nøgle) — samme form som en live-base, hvor
// skematabellerne ikke kunne hentes.
const udgaveLag: UdgaveLag = {
  lineage: {
    byPerson: { s1: ['I'], s2: ['I'], s3: ['I'], s4: ['I'], s5: ['I'] },
    list: [{ linje: 'I', count: 5, headId: 's1', navn: 'Den holstenske linje' }],
    navn: { I: 'Den holstenske linje' },
  },
  sourcesBy: { s1: [{ ref: 'Linje I, nr. 1', work: 'Danmarks Adels Aarbog' }] },
  linjeRaekkerBy: {},
  udgaver: [],
  udgaveForPersonRaekke: {},
  bogNrBy: {},
};

export const SEED = {
  db,
  aux,
  udgaveLag,
  // Offline-seed har ingen berigede koordinater → tomt geo-lag (kort viser ingen markører offline).
  geo: EMPTY_GEO,
  rootId: 's1',
  focusId: 's2',
  relAId: 's3',
  relBId: 's5',
};
