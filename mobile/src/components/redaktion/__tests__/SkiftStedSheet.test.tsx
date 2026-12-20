// #775: arket til »Skift sted« — søg i stedregistret, vælg, valgfri navneform. Alle navne er opdigtede.
import { act, fireEvent, render, waitFor } from '@testing-library/react-native';

const mocks = { soegSteder: jest.fn() };
jest.mock('../../../lib/supabase', () => ({ supabase: null }));
jest.mock('../../../data/redaktionRead', () => ({
  ...jest.requireActual('../../../data/redaktionRead'),
  soegSteder: (...a: unknown[]) => mocks.soegSteder(...a),
}));
import { SkiftStedSheet } from '../SkiftStedSheet';

beforeEach(() => {
  mocks.soegSteder.mockReset();
  mocks.soegSteder.mockResolvedValue([
    { id: '202', navn: 'Fiktivgaard Kapel', type: 'kirke' },
    { id: '203', navn: 'Fiktivgaard Mølle', type: 'gaard' },
  ]);
});

const skriv = async (view: ReturnType<typeof render>, tekst: string) => {
  fireEvent.changeText(view.getByPlaceholderText('Søg på stednavn'), tekst);
  await waitFor(() => expect(mocks.soegSteder).toHaveBeenCalled(), { timeout: 3000 }); // debounce
  await act(async () => { await Promise.resolve(); }); // svaret er behandlet
};

describe('SkiftStedSheet (#775)', () => {
  it('søger i registret (udelader nuværende sted) og forudfylder navneformen med det nuværende stednavn', async () => {
    const view = render(<SkiftStedSheet stedId={101} stedNavn="Opdigtby Kirke" label="Født" onClose={jest.fn()} onGem={jest.fn()} />);
    expect(view.getByPlaceholderText('Navneform (valgfri)').props.value).toBe('Opdigtby Kirke');
    await skriv(view, 'fiktiv');
    expect(mocks.soegSteder).toHaveBeenCalledWith('fiktiv', '101');
    expect(view.getByText('Fiktivgaard Kapel')).toBeTruthy();
  });

  it('Gem er slået fra, til et sted er valgt; derefter sendes (id, navneform)', async () => {
    const onGem = jest.fn();
    const view = render(<SkiftStedSheet stedId={101} stedNavn="Opdigtby Kirke" label="Født" onClose={jest.fn()} onGem={onGem} />);
    fireEvent.press(view.getByText('Skift sted'));
    expect(onGem).not.toHaveBeenCalled();
    await skriv(view, 'fiktiv');
    fireEvent.press(view.getByText('Fiktivgaard Kapel'));
    fireEvent.changeText(view.getByPlaceholderText('Navneform (valgfri)'), 'Kapellet');
    fireEvent.press(view.getByText('Skift sted'));
    expect(onGem).toHaveBeenCalledWith('202', 'Kapellet');
  });

  it('faktum uden sted: navneformen er tom, og tom navneform sendes som null', async () => {
    const onGem = jest.fn();
    const view = render(<SkiftStedSheet stedId={null} stedNavn={null} label="Død" onClose={jest.fn()} onGem={onGem} />);
    expect(view.getByPlaceholderText('Navneform (valgfri)').props.value).toBe('');
    await skriv(view, 'fiktiv');
    expect(mocks.soegSteder).toHaveBeenCalledWith('fiktiv', null);
    fireEvent.press(view.getByText('Fiktivgaard Mølle'));
    fireEvent.press(view.getByText('Skift sted'));
    expect(onGem).toHaveBeenCalledWith('203', null);
  });

  it('søgefejl vises, og intet kan sendes', async () => {
    mocks.soegSteder.mockRejectedValue(new Error('netværk'));
    const onGem = jest.fn();
    const view = render(<SkiftStedSheet stedId={null} stedNavn={null} label="Død" onClose={jest.fn()} onGem={onGem} />);
    await skriv(view, 'fiktiv');
    await waitFor(() => expect(view.getByText('Stedlisten kunne ikke hentes.')).toBeTruthy());
    fireEvent.press(view.getByText('Skift sted'));
    expect(onGem).not.toHaveBeenCalled();
  });
});
