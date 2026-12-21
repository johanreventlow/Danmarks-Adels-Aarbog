// #775: arket til »Skift sted« — søg i stedregistret, vælg, valgfri navneform. Alle navne er opdigtede.
import { act, fireEvent, render, waitFor } from '@testing-library/react-native';

const mocks = { soegSteder: jest.fn(), hentFaktaDetalje: jest.fn() };
jest.mock('../../../lib/supabase', () => ({ supabase: null }));
jest.mock('../../../data/redaktionRead', () => ({
  ...jest.requireActual('../../../data/redaktionRead'),
  soegSteder: (...a: unknown[]) => mocks.soegSteder(...a),
  hentFaktaDetalje: (...a: unknown[]) => mocks.hentFaktaDetalje(...a),
}));
import { SkiftStedSheet } from '../SkiftStedSheet';

beforeEach(() => {
  mocks.soegSteder.mockReset();
  mocks.hentFaktaDetalje.mockReset();
  mocks.hentFaktaDetalje.mockResolvedValue(null);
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
    const view = render(<SkiftStedSheet factId={90311} stedId={101} stedNavn="Opdigtby Kirke" label="Født" onClose={jest.fn()} onGem={jest.fn()} />);
    expect(view.getByPlaceholderText('Navneform (valgfri)').props.value).toBe('Opdigtby Kirke');
    await skriv(view, 'fiktiv');
    expect(mocks.soegSteder).toHaveBeenCalledWith('fiktiv', '101');
    expect(view.getByText('Fiktivgaard Kapel · kirke · #202')).toBeTruthy();
  });

  it('Gem er slået fra, til et sted er valgt; derefter sendes (id, navneform)', async () => {
    const onGem = jest.fn();
    const view = render(<SkiftStedSheet factId={90311} stedId={101} stedNavn="Opdigtby Kirke" label="Født" onClose={jest.fn()} onGem={onGem} />);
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
    const view = render(<SkiftStedSheet factId={90311} stedId={null} stedNavn={null} label="Død" onClose={jest.fn()} onGem={onGem} />);
    expect(view.getByPlaceholderText('Navneform (valgfri)').props.value).toBe('');
    await skriv(view, 'fiktiv');
    expect(mocks.soegSteder).toHaveBeenCalledWith('fiktiv', null);
    fireEvent.press(view.getByText('Fiktivgaard Mølle · gaard · #203'));
    fireEvent.press(view.getByText('Skift sted'));
    expect(onGem).toHaveBeenCalledWith('203', null);
  });

  it('nuværende sted er en relativ henvisning: navneformen starter tom og sendes som null', async () => {
    const onGem = jest.fn();
    const view = render(<SkiftStedSheet factId={90311} stedId={104} stedNavn="Fiktivgaard s.st." label="Begravelse" onClose={jest.fn()} onGem={onGem} />);
    expect(view.getByPlaceholderText('Navneform (valgfri)').props.value).toBe('');
    await skriv(view, 'fiktiv');
    fireEvent.press(view.getByText('Fiktivgaard Kapel · kirke · #202'));
    fireEvent.press(view.getByText('Skift sted'));
    expect(onGem).toHaveBeenCalledWith('202', null);
  });

  it('viser privatlivshinten ved navneformen', () => {
    const view = render(<SkiftStedSheet factId={90311} stedId={null} stedNavn={null} label="Død" onClose={jest.fn()} onGem={jest.fn()} />);
    expect(view.getByText(/skriv aldrig noget om en person her/)).toBeTruthy();
  });

  it('to steder med samme navn og type kan skelnes (forælder og #id), og det valgte sendes med sit id', async () => {
    mocks.soegSteder.mockResolvedValue([
      { id: '301', navn: 'Slotskirken', type: 'kirke', foraelder: 'Opdigtby' },
      { id: '302', navn: 'Slotskirken', type: 'kirke', foraelder: 'Fiktivstrup' },
    ]);
    const onGem = jest.fn();
    const view = render(<SkiftStedSheet factId={90311} stedId={null} stedNavn={null} label="Død" onClose={jest.fn()} onGem={onGem} />);
    await skriv(view, 'slots');
    expect(view.getByText('Slotskirken · kirke · Opdigtby · #301')).toBeTruthy();
    fireEvent.press(view.getByText('Slotskirken · kirke · Fiktivstrup · #302'));
    expect(view.getByText('Valgt: Slotskirken · kirke · Fiktivstrup · #302')).toBeTruthy();
    fireEvent.press(view.getByText('Skift sted'));
    expect(onGem).toHaveBeenCalledWith('302', null);
  });

  describe('eksisterende præcisering (#775)', () => {
    const DET = 'i slotskapellet';
    beforeEach(() => mocks.hentFaktaDetalje.mockResolvedValue(DET));

    it('viser beskeden i stedet for vælgeren; ingen gem, onGem kaldes aldrig', async () => {
      const onGem = jest.fn();
      const view = render(<SkiftStedSheet factId={90311} stedId={101} stedNavn="Opdigtby Kirke" label="Født" onClose={jest.fn()} onGem={onGem} />);
      expect(await view.findByText('Denne oplysning har præciseringen ›i slotskapellet‹. Skift sted i Steder-redaktionen på web, så præciseringen følger med.')).toBeTruthy();
      expect(view.queryByPlaceholderText('Søg på stednavn')).toBeNull();
      expect(view.queryByPlaceholderText('Præcisering (valgfri)')).toBeNull();
      expect(view.queryByText('Skift sted')).toBeNull();
      expect(onGem).not.toHaveBeenCalled();
      expect(mocks.soegSteder).not.toHaveBeenCalled();
    });

    it('Gem er slået fra, til præciseringen er læst; en læsefejl blokerer', async () => {
      mocks.hentFaktaDetalje.mockRejectedValue(new Error('netværk'));
      const onGem = jest.fn();
      const view = render(<SkiftStedSheet factId={90311} stedId={null} stedNavn={null} label="Død" onClose={jest.fn()} onGem={onGem} />);
      await waitFor(() => expect(view.getByText('Præciseringen kunne ikke læses.')).toBeTruthy());
      await skriv(view, 'fiktiv');
      fireEvent.press(view.getByText('Fiktivgaard Kapel · kirke · #202'));
      fireEvent.press(view.getByText('Skift sted'));
      expect(onGem).not.toHaveBeenCalled();
    });
  });

  it('forældede søgeresultater: hits ryddes straks ved ny tekst, og et sent svar på en ældre søgning ignoreres', async () => {
    let besvarFoerste!: (h: unknown) => void;
    mocks.soegSteder.mockReset();
    mocks.soegSteder
      .mockResolvedValueOnce([{ id: '202', navn: 'Fiktivgaard Kapel', type: 'kirke', foraelder: null }])
      .mockImplementationOnce(() => new Promise((r) => { besvarFoerste = r; }))
      .mockResolvedValue([]);
    const view = render(<SkiftStedSheet factId={90311} stedId={null} stedNavn={null} label="Død" onClose={jest.fn()} onGem={jest.fn()} />);
    await skriv(view, 'fiktiv');
    expect(view.getByText('Fiktivgaard Kapel · kirke · #202')).toBeTruthy();
    // Ny tekst: de gamle hits må ikke kunne vælges, mens den nye søgning venter.
    fireEvent.changeText(view.getByPlaceholderText('Søg på stednavn'), 'fiktivg');
    expect(view.queryByText('Fiktivgaard Kapel · kirke · #202')).toBeNull();
    await waitFor(() => expect(mocks.soegSteder).toHaveBeenCalledTimes(2), { timeout: 3000 });
    // Endnu en ændring, før svaret på den anden er kommet; så kommer det sene svar.
    fireEvent.changeText(view.getByPlaceholderText('Søg på stednavn'), 'xyz');
    await act(async () => { besvarFoerste([{ id: '999', navn: 'Forældet Sted', type: 'kirke', foraelder: null }]); });
    expect(view.queryByText('Forældet Sted · kirke · #999')).toBeNull();
  });

  it('søgefejl vises, og intet kan sendes', async () => {
    mocks.soegSteder.mockRejectedValue(new Error('netværk'));
    const onGem = jest.fn();
    const view = render(<SkiftStedSheet factId={90311} stedId={null} stedNavn={null} label="Død" onClose={jest.fn()} onGem={onGem} />);
    await skriv(view, 'fiktiv');
    await waitFor(() => expect(view.getByText('Stedlisten kunne ikke hentes.')).toBeTruthy());
    fireEvent.press(view.getByText('Skift sted'));
    expect(onGem).not.toHaveBeenCalled();
  });
});
