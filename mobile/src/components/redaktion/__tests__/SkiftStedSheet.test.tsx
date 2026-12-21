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
    { id: '202', navn: 'Fiktivgaard Kapel', type: 'kirke', foraelder: null },
    { id: '203', navn: 'Fiktivgaard Mølle', type: 'gaard', foraelder: null },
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
    expect(view.getByText('Fiktivgaard Kapel · kirke · #202')).toBeTruthy();
  });

  it('Gem er slået fra, til et sted er valgt; derefter sendes (id, navneform)', async () => {
    const onGem = jest.fn();
    const view = render(<SkiftStedSheet stedId={101} stedNavn="Opdigtby Kirke" label="Født" onClose={jest.fn()} onGem={onGem} />);
    fireEvent.press(view.getByText('Skift sted'));
    expect(onGem).not.toHaveBeenCalled();
    await skriv(view, 'fiktiv');
    fireEvent.press(view.getByText('Fiktivgaard Kapel · kirke · #202'));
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
    fireEvent.press(view.getByText('Fiktivgaard Mølle · gaard · #203'));
    fireEvent.press(view.getByText('Skift sted'));
    expect(onGem).toHaveBeenCalledWith('203', null);
  });

  it('nuværende sted er en relativ henvisning: navneformen starter tom og sendes som null', async () => {
    const onGem = jest.fn();
    const view = render(<SkiftStedSheet stedId={104} stedNavn="Fiktivgaard s.st." label="Begravelse" onClose={jest.fn()} onGem={onGem} />);
    expect(view.getByPlaceholderText('Navneform (valgfri)').props.value).toBe('');
    await skriv(view, 'fiktiv');
    fireEvent.press(view.getByText('Fiktivgaard Kapel · kirke · #202'));
    fireEvent.press(view.getByText('Skift sted'));
    expect(onGem).toHaveBeenCalledWith('202', null);
  });

  it('viser privatlivshinten ved navneformen', () => {
    const view = render(<SkiftStedSheet stedId={null} stedNavn={null} label="Død" onClose={jest.fn()} onGem={jest.fn()} />);
    expect(view.getByText(/skriv aldrig noget om en person her/)).toBeTruthy();
  });

  it('to steder med samme navn og type kan skelnes (forælder og #id), og det valgte sendes med sit id', async () => {
    mocks.soegSteder.mockResolvedValue([
      { id: '301', navn: 'Slotskirken', type: 'kirke', foraelder: 'Opdigtby' },
      { id: '302', navn: 'Slotskirken', type: 'kirke', foraelder: 'Fiktivstrup' },
    ]);
    const onGem = jest.fn();
    const view = render(<SkiftStedSheet stedId={null} stedNavn={null} label="Død" onClose={jest.fn()} onGem={onGem} />);
    await skriv(view, 'slots');
    expect(view.getByText('Slotskirken · kirke · Opdigtby · #301')).toBeTruthy();
    fireEvent.press(view.getByText('Slotskirken · kirke · Fiktivstrup · #302'));
    expect(view.getByText('Valgt: Slotskirken · kirke · Fiktivstrup · #302')).toBeTruthy();
    fireEvent.press(view.getByText('Skift sted'));
    expect(onGem).toHaveBeenCalledWith('302', null);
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
