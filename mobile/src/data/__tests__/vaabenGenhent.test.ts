import { hentVaabenLag } from '../load';
import { medVaabenLag } from '../vaabenGenhent';
import type { Aux, RawMedia } from '../types';

// Falsk Supabase-klient: hver tabel giver sine rækker; relation skelnes på, om kvalifikator hentes (billedkoblingerne)
// eller ej (ejerkoblingerne slægt/linje → våben). Kædekald (eq/in/order) ignoreres; range afslutter.
function falskKlient(rows: Record<string, unknown>, fejl?: string) {
  return {
    rpc: async () => ({ data: rows.personvaaben ?? { baerere: [], arvinger: [] }, error: fejl === 'personvaaben' ? new Error('nede') : null }),
    from(tabel: string) {
      let noegle = tabel;
      const kaede = {
        select(kol: string) { if (tabel === 'relation') noegle = kol.includes('kvalifikator') ? 'relation:billeder' : 'relation:ejere'; return kaede; },
        eq() { return kaede; }, in() { return kaede; }, order() { return kaede; },
        range: async (fra: number) => (fejl === noegle
          ? { data: null, error: new Error('nede') }
          : { data: fra === 0 ? (rows[noegle] as unknown[] | undefined) ?? [] : [], error: null }),
      };
      return kaede;
    },
  } as never;
}

const medie = (id: number, sti: string): RawMedia => ({ id, slags: 'våben', titel: `Våben ${id}`, storage_path: sti } as RawMedia);

const data = {
  coat_of_arms: [{ id: 3, blasonering: '', note: '' }, { id: 1, blasonering: 'Et opdigtet våben', note: '' }],
  'relation:ejere': [
    { subjekt_type: 'slaegt', subjekt_id: 9, objekt_type: 'coat_of_arms', objekt_id: 3, rolle: 'vaaben' },
    { subjekt_type: 'lineage', subjekt_id: 40, objekt_type: 'coat_of_arms', objekt_id: 1, rolle: 'vaaben' },
  ],
  slaegt: [{ id: 9, slug: 'eksempel' }],
  personvaaben: { baerere: [{ relation_id: 70, person_id: 7, vaaben_id: 1, nedarves: true, navn: 'Opdigtet Prøvesen', slaegter: [9] }], arvinger: [[8, 1]] },
  'relation:billeder': [
    { subjekt_type: 'media', subjekt_id: 500, objekt_type: 'coat_of_arms', objekt_id: 3, rolle: 'afbildet', kvalifikator: { maerke: true } },
  ],
  media: [medie(500, 'vaaben/nyt.png')],
  media_variant: [{ media_id: 500, tier: 'thumb', storage_path: 'vaaben/nyt-thumb.webp' }],
};

test('hentVaabenLag bygger våben, koblinger, slægter og våbnenes billeder med mærke og miniature', async () => {
  const lag = await hentVaabenLag(falskKlient(data));
  expect(lag?.vaaben.map((v) => v.id)).toEqual(['1', '3']);
  expect(lag?.vaabenKoblinger).toEqual([
    { ejerType: 'person', ejerId: '7', vaabenId: '1', baerer: { relationId: '70', navn: 'Opdigtet Prøvesen', nedarves: true, slaegtIder: ['9'] } },
    { ejerType: 'person', ejerId: '8', vaabenId: '1' },
    { ejerType: 'slaegt', ejerId: '9', vaabenId: '3' },
    { ejerType: 'lineage', ejerId: '40', vaabenId: '1' },
  ]);
  expect(lag?.slaegtIdBySlug).toEqual({ eksempel: '9' });
  expect(Object.keys(lag?.vaabenMedier ?? {})).toEqual(['coat_of_arms:3']);
  expect(lag?.vaabenMedier['coat_of_arms:3'][0]).toMatchObject({ id: 500, maerke: true, thumb_storage_path: 'vaaben/nyt-thumb.webp' });
});

test('hentVaabenLag giver null ved en fejl, så kalderen beholder de hidtidige våben', async () => {
  const advar = jest.spyOn(console, 'warn').mockImplementation(() => {});
  expect(await hentVaabenLag(falskKlient(data, 'relation:ejere'))).toBeNull();
  expect(await hentVaabenLag(falskKlient(data, 'personvaaben'))).toBeNull();
  expect(await hentVaabenLag(null)).toBeNull();
  advar.mockRestore();
});

test('medVaabenLag erstatter kun våbnenes billeder og beholder gods- og personbilleder', () => {
  const gammel = medie(100, 'vaaben/gammel.png');
  const gods = medie(200, 'gods/x.png');
  const aux = {
    vaaben: [{ id: '3', blasonering: '', note: '' }],
    vaabenKoblinger: [{ ejerType: 'slaegt', ejerId: '9', vaabenId: '3' }],
    slaegtIdBySlug: { eksempel: '9' },
    vaabenLinjer: [{ id: '40', navn: 'Linje' }],
    mediaByObjekt: { 'coat_of_arms:3': [{ ...gammel, maerke: true }], 'estate:7': [gods] },
    mediaById: { 100: gammel, 200: gods },
  } as unknown as Aux;
  const nyt = { ...medie(500, 'vaaben/nyt.png'), maerke: true };
  const ud = medVaabenLag(aux, {
    vaaben: aux.vaaben, vaabenKoblinger: aux.vaabenKoblinger, slaegtIdBySlug: aux.slaegtIdBySlug,
    vaabenMedier: { 'coat_of_arms:3': [nyt] }, mediaById: { 500: nyt },
  });
  expect(ud.mediaByObjekt).toEqual({ 'estate:7': [gods], 'coat_of_arms:3': [nyt] });
  expect(Object.keys(ud.mediaById).sort()).toEqual(['100', '200', '500']);
  expect(ud.vaabenLinjer).toBe(aux.vaabenLinjer);
});
