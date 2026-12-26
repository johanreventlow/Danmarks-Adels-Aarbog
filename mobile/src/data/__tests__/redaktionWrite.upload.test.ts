const events: string[] = [];

jest.mock('../../lib/supabase', () => ({
  supabase: {
    rpc: jest.fn((fn: string) => {
      events.push(`rpc:${fn}`);
      return Object.assign(Promise.resolve({ data: fn === 'red_upload_media' ? 91 : null, error: null }), { setHeader() { return this; } });
    }),
  },
}));

import { erUafklaret, submitChange } from '../redaktionWrite';

beforeEach(() => { events.length = 0; });

it('holder ny media-række som kladde indtil alle varianter er uploadet og registreret', async () => {
  await submitChange({
    art: 'uploadMedia', subjektType: 'person', subjektId: '42',
    payload: {
      afbildetPersonId: '42', slags: 'foto', titel: 'Portræt',
      localUri: 'file:///large.jpg', storagePath: 'large.jpg', mimeType: 'image/jpeg',
      varianter: [{
        tier: 'thumb', uri: 'file:///thumb.jpg', storagePath: 'thumb.jpg',
        mimeType: 'image/jpeg', byteSize: 5, bredde: 300, hoejde: 200,
      }],
    },
  }, { dryRun: false }, {
    performUpload: async (_uri, path) => { events.push(`upload:${path}`); },
  });

  expect(events).toEqual([
    'upload:large.jpg',
    'rpc:red_upload_media',
    'upload:thumb.jpg',
    'rpc:red_registrer_media_variant',
    'rpc:red_bekraeft_media_upload',
  ]);
});

// En upload uden svar må ikke låse forhåndsvisningen for altid.
describe('upload uden svar', () => {
  beforeEach(() => { jest.useFakeTimers(); });
  afterEach(() => { jest.useRealTimers(); });
  const haenger = () => new Promise<void>(() => undefined);
  const billede = { localUri: 'file:///large.jpg', storagePath: 'large.jpg', mimeType: 'image/jpeg' };
  const variant = { tier: 'thumb', uri: 'file:///thumb.jpg', storagePath: 'thumb.jpg', mimeType: 'image/jpeg', byteSize: 5, bredde: 300, hoejde: 200 };
  const ny = { art: 'uploadMedia', subjektType: 'person', subjektId: '42', payload: { afbildetPersonId: '42', slags: 'foto', titel: 'Portræt', ...billede } } as const;

  it.each([
    ['ny upload', ny, haenger],
    ['en størrelse', { ...ny, payload: { ...ny.payload, varianter: [variant] } }, (uri: string) => (uri === variant.uri ? haenger() : Promise.resolve())],
    ['erstat fil', { art: 'erstatMediaFil', subjektType: 'media', subjektId: '91', mediaId: '91',
      payload: { ...billede, sha256: 'a'.repeat(64), byteSize: 5, bredde: 1, hoejde: 1, varianter: [] } }, haenger],
    ['erstat en størrelse', { art: 'erstatMediaFil', subjektType: 'media', subjektId: '91', mediaId: '91',
      payload: { ...billede, sha256: 'a'.repeat(64), byteSize: 5, bredde: 1, hoejde: 1, varianter: [variant] } },
    (uri: string) => (uri === variant.uri ? haenger() : Promise.resolve())],
  ])('%s opgives efter 180 sekunder som uafklaret', async (_navn, aendring, performUpload) => {
    const udfald = jest.fn();
    const kald = submitChange(aendring as never, { dryRun: false }, { performUpload }).then(udfald, (e: Error) => udfald(erUafklaret(e.message)));
    await jest.advanceTimersByTimeAsync(179_999);
    expect(udfald).not.toHaveBeenCalled();
    await jest.advanceTimersByTimeAsync(1);
    await kald;
    expect(udfald.mock.calls).toEqual([[true]]);
  });
});
