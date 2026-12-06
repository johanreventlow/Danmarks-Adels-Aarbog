export type SampleCategory =
  | 'modern-arms' | 'historic-arms' | 'painted-portrait' | 'photo-portrait' | 'building' | 'engraving'
  | 'medal' | 'seal' | 'reference' | 'synthetic' | 'webapp';

export interface Sample {
  id: string;
  title: string;
  category: SampleCategory;
  file: string;
  license: string;
  author: string;
  sourceUrl: string;
  note: string;
  aspectRatio?: number;
}

export const categoryLabel: Record<SampleCategory, string> = {
  'modern-arms': 'Moderne våben',
  'historic-arms': 'Historisk våben',
  'painted-portrait': 'Malet portræt',
  'photo-portrait': 'Fotoportræt',
  building: 'Bygning',
  engraving: 'Kobberstik',
  medal: 'Medalje',
  seal: 'Segl',
  reference: 'Reference',
  synthetic: 'Syntetisk',
  webapp: 'Web-appen',
};

export const sampleUrl = (file: string): string => `${import.meta.env.BASE_URL}samples/${file}`;

/** Standardbilledet: web-appens »Den grevelige linje af 1673« (media 8), når det er hentet lokalt. */
export const PREFERRED_DEFAULT_ID = 'webapp-8';

// Medfølgende testbilleder (i git). Licenser: public/samples/KILDER.md.
export const samples: Sample[] = [
  {
    id: 'reventlow', title: 'Reventlows grundvåben', category: 'modern-arms',
    file: 'reventlow.png', license: 'Projektets eget', author: 'Tegnet til projektet', sourceUrl: '',
    note: 'Slægtens grundvåben, tegnet 2026 · kun 256 px', aspectRatio: 1,
  },
  {
    id: 'reventlow-sepia', title: 'Reventlow i sepia', category: 'reference',
    file: 'reventlow-sepia.png', license: 'Projektets eget', author: 'AI-genereret', sourceUrl: '',
    note: 'AI-genereret reference — vises kun som visuel reference', aspectRatio: 1,
  },
  {
    id: 'commons-sivert', title: 'Siwert von Reventlows våben 1557', category: 'historic-arms',
    file: 'commons/sivert-reventlow-coa.jpg', license: 'Public domain', author: 'Ukendt',
    sourceUrl: 'https://commons.wikimedia.org/wiki/File:Sivert_Reventlow_COA.jpg',
    note: 'Historisk malet våben på papir',
  },
  {
    id: 'commons-cajensen', title: 'C. D. Reventlow (C. A. Jensen)', category: 'painted-portrait',
    file: 'commons/reventlow-christian-ditlev-av-christian-albrecht-jensen.jpg', license: 'Public domain',
    author: 'Christian Albrecht Jensen',
    sourceUrl: 'https://commons.wikimedia.org/wiki/File:Reventlow,_Christian_Ditlev_(av_Christian_Albrecht_Jensen).jpg',
    note: 'Malet portræt, tidligt 1800-tal',
  },
  {
    id: 'commons-foto-1917', title: 'Count E. von Reventlow, 1917', category: 'photo-portrait',
    file: 'commons/count-e-von-reventlow-lccn2014704604.jpg', license: 'Public domain', author: 'Bain News Service',
    sourceUrl: 'https://commons.wikimedia.org/wiki/File:Count_E._Von_Reventlow_LCCN2014704604.tif',
    note: 'Historisk fotoportræt (glasplade)',
  },
  {
    id: 'commons-pederstrup', title: 'Pederstrup', category: 'building',
    file: 'commons/pederstrup-reventlow-museet.jpg', license: 'CC BY-SA 3.0', author: 'Hubertus',
    sourceUrl: 'https://commons.wikimedia.org/wiki/File:Pederstrup_-_Reventlow_Museet.jpg',
    note: 'Fotografi 2011 · CC BY-SA 3.0, Hubertus',
  },
  {
    id: 'commons-lahde', title: 'J. L. Reventlow (kobberstik, Lahde)', category: 'engraving',
    file: 'commons/gerhard-ludvig-lahde-johan-ludvig-reventlow-kks12245-statens.jpg', license: 'Public domain',
    author: 'Gerhard Ludvig Lahde',
    sourceUrl: 'https://commons.wikimedia.org/wiki/File:Gerhard_Ludvig_Lahde,_Johan_Ludvig_Reventlow,_,_KKS12245,_Statens_Museum_for_Kunst.jpg',
    note: 'Original kobberstiksgravering (SMK KKS12245)',
  },
  {
    id: 'syntetisk-tinkturer', title: 'Tinkturer (syntetisk)', category: 'synthetic',
    file: 'syntetisk-tinkturer.svg', license: 'Ingen ophavsret', author: 'Laboratoriet', sourceUrl: '',
    note: 'De syv tinkturer + usikre farver — til metode F', aspectRatio: 2,
  },
];

// Lokale, gitignorerede mapper med eget manifest.json (se KILDER.md).
const EXTRA_MANIFESTS = ['webapp/manifest.json', 'lokal/manifest.json'];

function isSample(value: unknown): value is Sample {
  const v = value as Partial<Sample> | null;
  return !!v && typeof v.id === 'string' && typeof v.title === 'string' && typeof v.file === 'string';
}

/** Indlæser de lokale manifester; manglende mapper ignoreres stille. */
export async function loadExtraSamples(): Promise<Sample[]> {
  const lists = await Promise.all(EXTRA_MANIFESTS.map(async path => {
    try {
      const response = await fetch(sampleUrl(path), { cache: 'no-cache' });
      if (!response.ok || !(response.headers.get('content-type') ?? '').includes('json')) return [];
      const data: unknown = await response.json();
      return Array.isArray(data) ? data.filter(isSample).map((s): Sample => ({
        ...s,
        license: s.license ?? '', author: s.author ?? '', sourceUrl: s.sourceUrl ?? '', note: s.note ?? '',
        category: s.category in categoryLabel ? s.category : 'webapp',
      })) : [];
    } catch {
      return [];
    }
  }));
  return lists.flat();
}
