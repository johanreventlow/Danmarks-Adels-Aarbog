// @vitest-environment jsdom
// Steder: »Brugt af«. hentStedBrug er mocket; ingen netværk.
import { useState } from 'react';
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { StedBrug as StedBrugData, StedBrugFaktum } from '../../../data/kortredaktoer';
import { StedBrug } from '../StedBrug';

const mocks = vi.hoisted(() => ({ hent: vi.fn() }));

vi.mock('../../../data/kortredaktoer', async (orig) => ({
  ...(await orig<typeof import('../../../data/kortredaktoer')>()),
  hentStedBrug: mocks.hent,
}));
vi.mock('../../../supabase', () => ({ supabase: { rpc: vi.fn(), auth: { onAuthStateChange: vi.fn() } } }));

const fakt = (id: string, over: Partial<StedBrugFaktum> = {}): StedBrugFaktum => ({
  fact_id: id, faktatype: 'død', subjekt_type: 'person', subjekt_id: `p${id}`, navn: `Person ${id}`, levende: false,
  partnere: null, konklusion_status: null,
  dato_raw: '1850', date_min: '1850-01-01', date_max: '1850-12-31', kilder: [], narrativ: null, ...over,
});
const brug = (over: Partial<StedBrugData> = {}): StedBrugData => ({
  sted: { id: '1', navn: 'ved Testby', type: 'by', parent_id: null, parent_navn: null },
  fakta: [], godser: [], boern: [], antal: { fakta: 0, godser: 0, boern: 0 }, afkortet: false, ...over,
});

beforeEach(() => { mocks.hent.mockReset(); });
afterEach(() => cleanup());

describe('StedBrug', () => {
  it('viser fakta med personlink, faktatype, dato, levende-markering og kilde', async () => {
    mocks.hent.mockResolvedValue(brug({
      fakta: [
        fakt('10', { navn: 'Anna Testesen', kilder: [{ assertion_id: '5', citation_id: '50', valgt: true, kilde: 'Testbogen 1950', side: '34', citat: null }] }),
        fakt('11', { navn: 'Bo Testesen', levende: true, faktatype: 'fødsel', dato_raw: null, date_min: '1900-05-01' }),
      ],
      antal: { fakta: 2, godser: 0, boern: 0 },
    }));
    render(<StedBrug stedId="1" />);
    const link = await screen.findByRole('link', { name: 'Anna Testesen' });
    expect(link.getAttribute('href')).toBe('/redaktion/person/p10');
    expect(screen.getByText('· Testbogen 1950, s. 34')).toBeTruthy();
    expect(screen.getByText('fødsel')).toBeTruthy();
    expect(screen.getByText('1900')).toBeTruthy(); // uden dato_raw: året fra date_min
    expect(screen.getAllByText('levende')).toHaveLength(1);
    expect(screen.getByText('Brugt af')).toBeTruthy();
    expect(screen.queryByText(/bruges ikke af nogen/)).toBeNull();
  });

  it('viser en vielse som parret med links, levende-mærke og tilbagetrukket-mærke', async () => {
    mocks.hent.mockResolvedValue(brug({
      fakta: [fakt('20', {
        subjekt_type: 'family', subjekt_id: '7', navn: null, levende: true, faktatype: 'vielse', konklusion_status: 'tilbagetrukket',
        partnere: [{ person_id: '3', navn: 'Carl Testesen', levende: false }, { person_id: '4', navn: 'Dora Testesen', levende: true }],
      })],
      antal: { fakta: 1, godser: 0, boern: 0 },
    }));
    render(<StedBrug stedId="1" />);
    expect((await screen.findByRole('link', { name: 'Carl Testesen' })).getAttribute('href')).toBe('/redaktion/person/3');
    expect(screen.getByRole('link', { name: 'Dora Testesen' }).getAttribute('href')).toBe('/redaktion/person/4');
    expect(screen.getByText('levende')).toBeTruthy();
    expect(screen.getByText('tilbagetrukket')).toBeTruthy();
    expect(screen.queryByText(/family 7/)).toBeNull();
  });

  it('har mellemrum mellem parrets sidste navn og faktatypen i den tekst, der kan kopieres', async () => {
    mocks.hent.mockResolvedValue(brug({
      fakta: [fakt('21', {
        subjekt_type: 'family', subjekt_id: '8', navn: null, faktatype: 'vielse', dato_raw: '22. maj 1761',
        partnere: [{ person_id: '3', navn: 'Carl Testesen', levende: false }, { person_id: '4', navn: 'Dora Testesen', levende: false }],
      })],
      antal: { fakta: 1, godser: 0, boern: 0 },
    }));
    render(<StedBrug stedId="1" />);
    const li = (await screen.findByRole('link', { name: 'Dora Testesen' })).closest('li');
    expect(li?.textContent).toContain('Carl Testesen og Dora Testesen vielse');
  });

  it('»Vis tekst« viser citatet med kerneordet fremhævet og biografiuddraget under »Fra biografien«', async () => {
    mocks.hent.mockResolvedValue(brug({
      fakta: [
        fakt('10', { kilder: [{ assertion_id: '5', citation_id: '50', valgt: true, kilde: 'Testbogen', side: '3', citat: 'døde ved Testby i 1850' }] }),
        fakt('11', { navn: 'Bo', narrativ: { kilde: 'Testbogen', side: '8', uddrag: '…født paa gaarden ved TESTBY, hvor familien boede…' } }),
      ],
      antal: { fakta: 2, godser: 0, boern: 0 },
    }));
    render(<StedBrug stedId="1" />);
    await screen.findByRole('link', { name: 'Person 10' });
    const knapper = screen.getAllByRole('button', { name: 'Vis tekst' });
    expect(knapper).toHaveLength(2);
    expect(screen.queryByText('Fra biografien')).toBeNull();

    await userEvent.click(knapper[0]);
    const mark = document.querySelector('mark');
    expect(mark?.textContent).toBe('Testby');
    expect(mark?.parentElement?.textContent).toContain('døde ved Testby i 1850');
    expect(screen.getAllByRole('button', { name: 'Skjul tekst' })).toHaveLength(1);

    await userEvent.click(screen.getByRole('button', { name: 'Vis tekst' }));
    expect(screen.getByText('Fra biografien')).toBeTruthy();
    expect([...document.querySelectorAll('mark')].map((m) => m.textContent)).toEqual(['Testby', 'TESTBY']);

    await userEvent.click(screen.getAllByRole('button', { name: 'Skjul tekst' })[1]);
    expect(screen.queryByText('Fra biografien')).toBeNull();
  });

  it('har ingen »Vis tekst«, når hverken citat eller uddrag findes', async () => {
    mocks.hent.mockResolvedValue(brug({
      fakta: [fakt('10', { kilder: [{ assertion_id: '5', citation_id: '50', valgt: false, kilde: 'Testbogen', side: null, citat: '  ' }] })],
      antal: { fakta: 1, godser: 0, boern: 0 },
    }));
    render(<StedBrug stedId="1" />);
    await screen.findByRole('link', { name: 'Person 10' });
    expect(screen.queryByRole('button', { name: 'Vis tekst' })).toBeNull();
  });

  it('viser godser med ejere og børnesteder', async () => {
    mocks.hent.mockResolvedValue(brug({
      godser: [
        { id: '7', navn: 'Testgods A', som: 'godssted', ejere: [{ person_id: 'p1', navn: 'Anna Testesen', periode_raw: '1840-1850' }] },
        { id: '8', navn: 'Testgods B', som: 'sted', ejere: [] },
      ],
      boern: [{ id: '2', navn: 'Testbyhavn', type: 'bygning' }],
      antal: { fakta: 0, godser: 2, boern: 1 },
    }));
    render(<StedBrug stedId="1" />);
    expect(await screen.findByText('Testgods A')).toBeTruthy();
    expect(screen.getByText('Testgods B')).toBeTruthy();
    expect(screen.getByRole('link', { name: 'Anna Testesen' }).getAttribute('href')).toBe('/redaktion/person/p1');
    expect(screen.getByText(/\(1840-1850\)/)).toBeTruthy();
    expect(screen.getByText('Testbyhavn (bygning)')).toBeTruthy();
    expect(screen.queryByText(/bruges ikke af nogen/)).toBeNull();
  });

  it('siger det, når stedet ikke bruges', async () => {
    mocks.hent.mockResolvedValue(brug());
    render(<StedBrug stedId="1" />);
    expect(await screen.findByText('Stedet bruges ikke af nogen fakta eller godser.')).toBeTruthy();
  });

  it('siger det, når fakta er afkortet', async () => {
    mocks.hent.mockResolvedValue(brug({ fakta: [fakt('10'), fakt('11')], antal: { fakta: 612, godser: 0, boern: 0 }, afkortet: true }));
    render(<StedBrug stedId="1" />);
    expect(await screen.findByText('Viser de første 2 af 612 fakta')).toBeTruthy();
  });

  it('viser en fejl læsbart', async () => {
    mocks.hent.mockRejectedValue(new Error('Kunne ikke hente stedets brug: Kun redaktion'));
    render(<StedBrug stedId="1" />);
    expect((await screen.findByRole('alert')).textContent).toContain('Kun redaktion');
  });

  it('henter igen, når stedet skifter, og kasserer et forsinket svar for det gamle sted', async () => {
    let frigivGammel!: (v: StedBrugData) => void;
    mocks.hent.mockImplementation((id: string) => id === '1'
      ? new Promise<StedBrugData>((r) => { frigivGammel = r; })
      : Promise.resolve(brug({ fakta: [fakt('20', { navn: 'Ny person' })], antal: { fakta: 1, godser: 0, boern: 0 } })));
    const { rerender } = render(<StedBrug stedId="1" />);
    expect(screen.getByText('Henter…')).toBeTruthy();
    rerender(<StedBrug stedId="2" />);
    expect(await screen.findByRole('link', { name: 'Ny person' })).toBeTruthy();
    frigivGammel(brug({ fakta: [fakt('10', { navn: 'Gammel person' })], antal: { fakta: 1, godser: 0, boern: 0 } }));
    await waitFor(() => expect(mocks.hent).toHaveBeenCalledTimes(2));
    expect(screen.queryByRole('link', { name: 'Gammel person' })).toBeNull();
    expect(screen.getByRole('link', { name: 'Ny person' })).toBeTruthy();
  });
});

it('genindlæser for samme sted, når revisionen stiger', async () => {
  mocks.hent.mockResolvedValue(brug());
  const { rerender } = render(<StedBrug stedId="1" />);
  await screen.findByText(/bruges ikke af nogen/);
  mocks.hent.mockResolvedValue(brug({ fakta: [fakt('10')], antal: { fakta: 1, godser: 0, boern: 0 } }));
  rerender(<StedBrug stedId="1" revision={1} />);
  expect(await screen.findByText('Fakta (1)')).toBeTruthy();
  expect(mocks.hent.mock.calls).toEqual([['1'], ['1']]);
});

function StedBrugMedValg({ stedId = '1', revision = 0, markeret }: { stedId?: string; revision?: number; markeret?: string }) {
  const [valgte, setValgte] = useState(new Set<string>());
  return <StedBrug stedId={stedId} revision={revision} markeret={markeret} valgte={valgte} onValgte={setValgte} />;
}

it('vælger de første 200 viste fakta og afviser manuel afkrydsning af nr. 201', async () => {
  mocks.hent.mockResolvedValue(brug({
    fakta: Array.from({ length: 250 }, (_, i) => fakt(String(i + 1))),
    antal: { fakta: 250, godser: 0, boern: 0 },
  }));
  render(<StedBrugMedValg />);
  fireEvent.click(await screen.findByRole('button', { name: 'Vælg alle viste (højst 200)' }));
  const rækker = screen.getAllByRole<HTMLInputElement>('checkbox');
  expect(rækker.map((r) => r.checked)).toEqual(Array.from({ length: 250 }, (_, i) => i < 200));
  const loft = screen.getByRole('status').textContent;
  expect(loft).toMatch(/højst 200/i);
  fireEvent.click(rækker[200]);
  expect(rækker[200].checked).toBe(false);
  expect(screen.getByRole('status').textContent).toBe(loft);
  fireEvent.click(rækker[0]);
  fireEvent.click(rækker[200]);
  expect(rækker[200].checked).toBe(true);
});

it('forklarer ved afkortning at kun de viste fakta kan vælges og fremhæver faktummet med fejl', async () => {
  mocks.hent.mockResolvedValue(brug({
    fakta: [fakt('11'), fakt('12')], godser: [{ id: '7', navn: 'Testgods', som: 'sted', ejere: [] }],
    boern: [{ id: '2', navn: 'Testbyhavn', type: 'bygning' }],
    antal: { fakta: 501, godser: 1, boern: 1 }, afkortet: true,
  }));
  const { rerender } = render(<StedBrugMedValg markeret="11" />);
  expect(await screen.findByText(/kun de viste kan vælges/i)).toBeTruthy();
  expect(screen.getByText('Testgods')).toBeTruthy();
  expect(screen.getByText(/Testbyhavn/)).toBeTruthy();
  expect(screen.getAllByRole('checkbox')).toHaveLength(2);
  const markeretRaekke = screen.getByText('Låst af import').closest('li')!;
  expect(within(markeretRaekke).getByRole('link', { name: 'Person 11' })).toBeTruthy();
  expect(within(markeretRaekke).getByRole('checkbox')).toBeTruthy();
  rerender(<StedBrug stedId="1" />);
  await screen.findByRole('link', { name: 'Person 11' });
  expect(screen.queryByRole('checkbox')).toBeNull();
});

it('beholder de styrede afkrydsninger ved ny revision på samme sted og nulstiller dem ved skift af sted', async () => {
  mocks.hent.mockResolvedValue(brug({ fakta: [fakt('11')], antal: { fakta: 1, godser: 0, boern: 0 } }));
  const { rerender } = render(<StedBrugMedValg />);
  await userEvent.click(await screen.findByRole('checkbox'));
  rerender(<StedBrugMedValg revision={1} />);
  expect((await screen.findByRole<HTMLInputElement>('checkbox')).checked).toBe(true);
  expect(mocks.hent.mock.calls).toEqual([['1'], ['1']]);
  rerender(<StedBrugMedValg stedId="2" revision={1} />);
  await waitFor(() => expect(screen.getByRole<HTMLInputElement>('checkbox').checked).toBe(false));
});
