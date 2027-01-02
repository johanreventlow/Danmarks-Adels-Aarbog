import { buildModel, type GeoPoint } from '@daa/core';
import { fireEvent, render, screen } from '@testing-library/react-native';
import type { StedIndhold } from '../../data/kort';
import { useStore } from '../../store/useStore';
import { StedFortaelling } from '../kort/StedFortaelling';

jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false }));
jest.mock('../SlaegtsMaerke', () => ({ SlaegtsMaerke: () => null }));

const person = (id: string, name: string, koen: 'mand' | 'kvinde') => ({ id, name, koen, born: 1700, died: 1750, years: '', title: '', bio: '', privat: false });
const model = {
  ...buildModel({
    persons: [person('1', 'Ada Prøve', 'kvinde'), person('2', 'Bo Prøve', 'mand'), person('3', 'Ida Birk', 'kvinde')],
    unions: [{ id: 'f1', p1: '2', p2: null, year: null }, { id: 'f2', p1: '3', p2: null, year: null }],
    parentChild: [{ parent: '2', child: '1', union: 'f1' }, { parent: '3', child: '2', union: 'f2', konfidens: 'formodet' }],
  } as unknown as Parameters<typeof buildModel>[0]),
  lineage: { byPerson: { '2': ['slaegt:1:lineage:11'], '3': ['slaegt:2:lineage:21'] }, list: [], navn: {} },
};
const punkt: GeoPoint = {
  placeId: 'x', navn: 'Prøveby', lat: 55, lon: 10, kind: 'fødsel', personId: '3', estateId: null, unionId: null, year: null, stedType: 'by',
  omtrentlig: false, laantFra: null, aar: [{ fra: 1650, til: 1650, omtrentlig: false, relationId: null }], aarUfuldstaendig: false,
};
const ejer = (personId: string, periode: string) => ({ personId, navn: 'x', years: '', linje: null, periode, aar: null, periodeRaw: periode, etiket: null });
const indhold = (ejere: ReturnType<typeof ejer>[] = []): StedIndhold => ({
  overskrift: 'Prøveby', ogsaa: [], slags: 'sted', antalPersoner: 1, begivenheder: [], vielser: [], omtrentlig: 'ingen',
  punkter: [punkt, { ...punkt, personId: '2', aar: [] }], grupper: ejere.length ? [{ art: 'gods', estateId: 'g', navn: 'Prøvegård', omtrentligTekst: null, ejere: { raekker: ejere }, ejerTekst: '' }] : [],
});
const slaegter = [{ id: '1', slug: 'ask', navn: 'Ask' }, { id: '2', slug: 'birk', navn: 'Birk' }];
const vis = (o: Partial<React.ComponentProps<typeof StedFortaelling>> = {}) => render(
  <StedFortaelling indhold={indhold()} personId={null} slaegter={[]} onPerson={jest.fn()} {...o} />);

beforeEach(() => useStore.setState({ model, slaegter, meId: '1', meRolle: 'mig', aux: null }));

it('siger læserens forbindelse, usikkerheden og vejen led for led', () => {
  vis();
  expect(screen.getByText('Din forbindelse til Prøveby')).toBeOnTheScreen();
  expect(screen.getByText('Din far, Bo Prøve, blev født her.')).toBeOnTheScreen();
  expect(screen.getByText('Din bedstemor, Ida Birk, blev født her i 1650.')).toBeOnTheScreen();
  expect(screen.getAllByText('Vejen dertil går gennem et usikkert slægtskab.')).toHaveLength(1);
  fireEvent.press(screen.getByText('Vis slægtskabet'));
  expect(screen.getByText('3. Ida Birk · formodet')).toBeOnTheScreen();
});

it('er udgangspunktet en forfar eller en anden person, står navnet og ikke »din«', () => {
  useStore.setState({ meRolle: 'forfar' });
  vis();
  expect(screen.getByText('Ada Prøves forbindelse til Prøveby')).toBeOnTheScreen();
  expect(screen.queryByText(/^Din/)).toBeNull();
});

it('uden valgt person og uden forbindelse står der intet', () => {
  useStore.setState({ meId: null });
  vis();
  expect(screen.queryByText(/forbindelse/)).toBeNull();
});

it('siger, hvad mødet består i, når to valgte slægter har noget her', () => {
  vis({ slaegter: ['ask', 'birk'] });
  expect(screen.getByText('Begge har fødsler her')).toBeOnTheScreen();
});

it('viser godsets ejere gennem tiden med huller', () => {
  vis({ indhold: indhold([ejer('2', '1700-1710'), ejer('3', '1740-1750'), ejer('3', '')]) });
  for (const t of ['1700–1710 · Ask', '1710–1740 · Ingen ejer oplyst', '1740–1750 · Birk', 'Én ejer står uden årstal.']) expect(screen.getByText(t)).toBeOnTheScreen();
});
