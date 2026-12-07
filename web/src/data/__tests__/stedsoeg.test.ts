import { beforeEach, expect, it, vi } from 'vitest';

let api: typeof import('../stedsoeg');
beforeEach(async () => {
  vi.resetModules();
  api = await import('../stedsoeg');
});

const svar = {
  name: 'Testgård', display_name: 'Testgård, Testsogn, Testkommune, Danmark',
  category: 'historic', type: 'manor', lat: '55.5', lon: '11.25',
};
const fejlbesked = 'Søgningen svarer ikke lige nu. Prøv igen om lidt.';

it('sender trimmet tekst og et valgfrit, vejledende udsnit', async () => {
  const fetchFn = vi.fn<typeof fetch>().mockResolvedValue(Response.json([]));
  await api.soegSted(' Testgård ', { fetchFn, naer: [11, 55] });
  const url = new URL(String(fetchFn.mock.calls[0][0]));
  expect(url.origin + url.pathname).toBe('https://nominatim.openstreetmap.org/search');
  expect(Object.fromEntries(url.searchParams)).toEqual({
    format: 'jsonv2', countrycodes: 'dk,de,se', limit: '8', 'accept-language': 'da',
    q: 'Testgård', viewbox: '10,56,12,54',
  });
});

it('sender ingen blank søgning', async () => {
  const fetchFn = vi.fn<typeof fetch>();
  expect(await api.soegSted('  ', { fetchFn })).toEqual([]);
  expect(fetchFn).not.toHaveBeenCalled();
});

it('oversætter resultater og bruger første adresseled når navnet mangler', async () => {
  const fetchFn = vi.fn<typeof fetch>().mockResolvedValue(Response.json([svar, { ...svar, name: '' }]));
  const hit = { navn: 'Testgård', type: 'herregård', omraade: 'Testsogn, Testkommune, Danmark', lat: 55.5, lon: 11.25 };
  expect(await api.soegSted('Testgård', { fetchFn })).toEqual([hit, hit]);
});

it.each([
  ['historic', 'manor', 'herregård'], ['building', 'manor', 'herregård'],
  ['amenity', 'place_of_worship', 'kirke'], ['building', 'church', 'kirke'],
  ['place', 'village', 'landsby'], ['place', 'hamlet', 'landsby'],
  ['place', 'town', 'by'], ['place', 'city', 'by'],
  ['place', 'farm', 'gård'], ['place', 'isolated_dwelling', 'gård'],
  ['testkategori', 'testtype', 'testtype'],
])('oversætter %s/%s til %s', (category, type, etiket) => {
  expect(api.typeEtiket(category, type)).toBe(etiket);
});

it.each(['HTTP 503', 'netværksfejl'])('viser en dansk fejl ved %s', async (situation) => {
  const fetchFn = vi.fn<typeof fetch>();
  if (situation === 'HTTP 503') fetchFn.mockResolvedValue(new Response(null, { status: 503 }));
  else fetchFn.mockRejectedValue(new Error('offline'));
  await expect(api.soegSted('Testgård', { fetchFn })).rejects.toEqual(new api.StedsoegFejl(fejlbesked));
});

it('genbruger svaret på en ens søgning (Nominatims regler kræver cache)', async () => {
  const fetchFn = vi.fn<typeof fetch>().mockImplementation(async () => Response.json([svar]));
  const vent = vi.fn(async () => {});
  const foerste = await api.soegSted('Testgård', { fetchFn, vent, naer: [11, 55] });
  const anden = await api.soegSted(' Testgård ', { fetchFn, vent, naer: [11, 55] });
  expect(anden).toEqual(foerste);
  expect(fetchFn).toHaveBeenCalledTimes(1);
  await api.soegSted('Testgård', { fetchFn, vent });
  expect(fetchFn).toHaveBeenCalledTimes(2);
});

it('et fejlet opslag caches ikke og spærrer ikke næste søgning', async () => {
  const fetchFn = vi.fn<typeof fetch>()
    .mockRejectedValueOnce(new Error('offline'))
    .mockImplementation(async () => Response.json([svar]));
  const vent = vi.fn(async () => {});
  await expect(api.soegSted('Testgård', { fetchFn, vent })).rejects.toBeInstanceOf(api.StedsoegFejl);
  expect(await api.soegSted('Testgård', { fetchFn, vent })).toHaveLength(1);
  expect(fetchFn).toHaveBeenCalledTimes(2);
});

it('venter før næste fetch og sender ikke samtidige forespørgsler', async () => {
  let afslutFoerste!: (response: Response) => void;
  let startVent!: () => void;
  const venter = new Promise<void>((resolve) => { startVent = resolve; });
  let afslutVent!: () => void;
  const fetchFn = vi.fn<typeof fetch>()
    .mockImplementationOnce(() => new Promise((resolve) => { afslutFoerste = resolve; }))
    .mockImplementation(async () => Response.json([]));
  const nu = vi.fn<() => number>().mockReturnValueOnce(1000).mockReturnValue(1300);
  const vent = vi.fn(() => new Promise<void>((resolve) => { afslutVent = resolve; startVent(); }));
  const foerste = api.soegSted('Testgård', { fetchFn, nu, vent });
  const anden = api.soegSted('Testsogn', { fetchFn, nu, vent });
  await Promise.resolve();
  expect(fetchFn).toHaveBeenCalledTimes(1);
  afslutFoerste(Response.json([]));
  await venter;
  expect(vent).toHaveBeenCalledWith(700);
  expect(fetchFn).toHaveBeenCalledTimes(1);
  afslutVent();
  await Promise.all([foerste, anden]);
  expect(fetchFn).toHaveBeenCalledTimes(2);
});
