// #820 R38-34: appens fejlgrænser melder fejlen, og kun når en adresse er sat.
import { render } from '@testing-library/react-native';
import { meldFejl } from '../../lib/fejlmelding';
import { ErrorBoundary } from '../../app/_layout';
import { SektionGraense, skaermLayout } from '../Fejlgraense';

jest.mock('../../lib/fejlmelding', () => ({ meldFejl: jest.fn() }));
const Fejler = (): never => { throw new TypeError('eksempelfejl'); };
beforeEach(() => { jest.mocked(meldFejl).mockClear(); jest.spyOn(console, 'error').mockImplementation(() => undefined); });
afterEach(() => { jest.restoreAllMocks(); });

test('en skærm melder sin rute, et afsnit melder uden sit navn, og rammen melder én gang', async () => {
  await render(skaermLayout({ route: { name: 'person/[id]' }, navigation: {}, children: <Fejler /> }));
  await render(<SektionGraense navn="Familie"><Fejler /></SektionGraense>);
  const fejl = new Error('x');
  const { rerender } = await render(<ErrorBoundary error={fejl} retry={async () => {}} />);
  await rerender(<ErrorBoundary error={fejl} retry={async () => {}} />);
  expect(jest.mocked(meldFejl).mock.calls.map(([del, rute]) => [del, rute])).toEqual([['side', 'person/[id]'], ['panel', ''], ['side', '']]);
});

test('uden adresse sendes intet', () => {
  const hent = jest.spyOn(globalThis, 'fetch').mockResolvedValue(new Response(null));
  jest.requireActual<typeof import('../../lib/fejlmelding')>('../../lib/fejlmelding').meldFejl('side', '', new Error('x'));
  expect(hent).not.toHaveBeenCalled();
});
