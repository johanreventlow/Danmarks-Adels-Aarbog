// @vitest-environment jsdom
import { within, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';

const mocks = vi.hoisted(() => ({
  fetchSources: vi.fn(),
  fetchMatchPersoner: vi.fn(),
  fetchIkkeSammeSomPar: vi.fn(),
  fetchSammeSomPar: vi.fn(),
  fetchMatchAudit: vi.fn(),
  fetchFamilyGraph: vi.fn(),
  fetchKandidatDetalje: vi.fn(),
  submitChange: vi.fn(),
}));

vi.mock('../../data/redaktionRead', () => ({
  fetchSources: mocks.fetchSources,
  fetchMatchPersoner: mocks.fetchMatchPersoner,
  fetchIkkeSammeSomPar: mocks.fetchIkkeSammeSomPar,
  fetchSammeSomPar: mocks.fetchSammeSomPar,
  fetchMatchAudit: mocks.fetchMatchAudit,
  fetchFamilyGraph: mocks.fetchFamilyGraph,
  fetchKandidatDetalje: mocks.fetchKandidatDetalje,
}));

vi.mock('../../data/redaktionWrite', () => ({
  submitChange: mocks.submitChange,
  // Dry-run-svar vises via describeCall; fejl oversættes via oversaetFejl. Uden dem kaster
  // komponenten en ufanget fejl efter testen, og vitest afslutter med exit 1.
  describeCall: () => 'red_samme_som(…)',
  planCall: () => ({ fn: 'red_samme_som', args: {} }),
  oversaetFejl: (s: string) => s,
}));

import { GemtUdenSvarFejl, UafklaretFejl } from '../../data/handling';
import { SammenlignUdgaver } from '../SammenlignUdgaver';

// »✓ Bekræft« uden sammenligning og »Publicér« spørger i den fælles dialog (#552), kun for redaktionen.
const bekraeftUdenSammenligning = async () =>
  fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Bekræft som samme person' }));

const person = (id: string, sourceId: number, navn = 'detlev', foedt = '1660', doed = '1730') => ({
  id, navn, fuldtNavn: `${navn[0].toUpperCase()}${navn.slice(1)} Reventlow`, koen: 'mand',
  foedsel: { date_min: `${foedt}-01-01`, date_max: `${foedt}-12-31` },
  doed: { date_min: `${doed}-01-01`, date_max: `${doed}-12-31` },
  foedtTekst: `* ${foedt}`, doedTekst: `† ${doed}`, titel: null,
  bogReferencer: [], sourceIds: [sourceId], staged: sourceId === 3, udenforMatchning: false,
});

const tomDetalje = {
  evidence: { felter: {}, koen: 'mand' },
  narrativer: [],
  familie: { somPartner: [], somBarn: [] },
  relationer: [],
};

describe('SammenlignUdgaver: person med alle forslag afvist', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.fetchSources.mockResolvedValue([
      { id: 3, titel: 'Danmarks Adels Aarbog', udgave: '1939', slags: 'bog', aar: 1939 },
      { id: 7, titel: 'Danmarks Adels Aarbog', udgave: '2018-20', slags: 'bog', aar: 2018 },
    ]);
    mocks.fetchMatchPersoner.mockResolvedValue([person('1', 3), person('2', 7)]);
    mocks.fetchIkkeSammeSomPar.mockResolvedValue([{ relationId: '9', aId: '1', bId: '2' }]);
    mocks.fetchSammeSomPar.mockResolvedValue([]);
    mocks.fetchMatchAudit.mockResolvedValue([]);
    mocks.fetchFamilyGraph.mockResolvedValue({ unions: [], parentChild: [] });
  });

  test('står under Nye — ikke som "X = (ukendt)" under Bekræftede', async () => {
    render(<SammenlignUdgaver role="redaktor" />);
    // Udgaven med højest årstal vælges som standard; vælg 1939 som ny udgave.
    fireEvent.change(await screen.findByRole('combobox'), { target: { value: '3' } });

    expect(await screen.findByRole('button', { name: 'Bekræftede (0)' })).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Nye (1)' }));
    expect(screen.getByRole('heading', { name: '1 markeret som ny person' })).toBeTruthy();
    expect(screen.getByText(/Detlev Reventlow/)).toBeTruthy();
    expect(screen.queryByText(/\(ukendt\)/)).toBeNull();
  });
});

describe('SammenlignUdgaver: svage forslag', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.fetchSources.mockResolvedValue([
      { id: 3, titel: 'Danmarks Adels Aarbog', udgave: '1939', slags: 'bog', aar: 1939 },
      { id: 7, titel: 'Danmarks Adels Aarbog', udgave: '2018-20', slags: 'bog', aar: 2018 },
    ]);
    // Navn ligner, men begge årstal modsiger → under tærsklen (svagt forslag).
    mocks.fetchMatchPersoner.mockResolvedValue([person('1', 3), person('2', 7, 'detmar', '1663', '1790')]);
    mocks.fetchIkkeSammeSomPar.mockResolvedValue([]);
    mocks.fetchSammeSomPar.mockResolvedValue([]);
    mocks.fetchMatchAudit.mockResolvedValue([]);
    mocks.fetchFamilyGraph.mockResolvedValue({ unions: [], parentChild: [] });
    mocks.fetchKandidatDetalje.mockResolvedValue(tomDetalje);
  });

  test('»Sammenlign« på et svagt forslag åbner sammenligningen (regression: åbnede intet)', async () => {
    render(<SammenlignUdgaver role="redaktor" />);
    fireEvent.change(await screen.findByRole('combobox'), { target: { value: '3' } });
    await screen.findByText(/1 uden kandidat over tærsklen/);

    fireEvent.click(screen.getByRole('button', { name: 'Sammenlign' }));
    await waitFor(() => expect(mocks.fetchKandidatDetalje).toHaveBeenCalledTimes(2));
    expect(await screen.findByRole('button', { name: 'Luk sammenligning' })).toBeTruthy();
    expect(await screen.findByRole('columnheader', { name: /1939/ })).toBeTruthy();
  });
});

describe('SammenlignUdgaver: svage forslag hos en åben person (A2)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.fetchSources.mockResolvedValue([
      { id: 3, titel: 'Danmarks Adels Aarbog', udgave: '1939', slags: 'bog', aar: 1939 },
      { id: 7, titel: 'Danmarks Adels Aarbog', udgave: '2018-20', slags: 'bog', aar: 2018 },
    ]);
    mocks.fetchMatchPersoner.mockResolvedValue([
      person('1', 3), person('2', 7), person('3', 7, 'detmar', '1663', '1790'),
    ]);
    mocks.fetchIkkeSammeSomPar.mockResolvedValue([]);
    mocks.fetchSammeSomPar.mockResolvedValue([]);
    mocks.fetchMatchAudit.mockResolvedValue([]);
    mocks.fetchFamilyGraph.mockResolvedValue({ unions: [], parentChild: [] });
    mocks.fetchKandidatDetalje.mockResolvedValue(tomDetalje);
  });

  test('kan folde svage forslag ud under et åbent arbejdsemne', async () => {
    render(<SammenlignUdgaver role="redaktor" />);
    fireEvent.change(await screen.findByRole('combobox'), { target: { value: '3' } });
    expect(await screen.findByRole('heading', { name: 'Til gennemgang (1)' })).toBeTruthy();
    expect(screen.queryByText(/Detmar Reventlow/)).toBeNull();

    fireEvent.click(screen.getByRole('button', { name: 'Vis 1 svagt forslag' }));
    expect(screen.getByText(/Detmar Reventlow/)).toBeTruthy();
    expect(screen.getAllByRole('button', { name: 'Sammenlign' })).toHaveLength(2);
  });
});

describe('SammenlignUdgaver: Find modpart (A1)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.fetchSources.mockResolvedValue([
      { id: 3, titel: 'Danmarks Adels Aarbog', udgave: '1939', slags: 'bog', aar: 1939 },
      { id: 7, titel: 'Danmarks Adels Aarbog', udgave: '2018-20', slags: 'bog', aar: 2018 },
    ]);
    // Andet forbogstav → matcheren stiller dem aldrig op; kun søgningen kan finde modparten.
    mocks.fetchMatchPersoner.mockResolvedValue([
      person('1', 3, 'ditlev'), person('2', 7, 'christian'), person('3', 7, 'conrad', '1700', '1760'),
      person('4', 3, 'christian', '1900', '1950'), // 1939-navnebror uden kandidat (årsvinduet)
    ]);
    mocks.fetchIkkeSammeSomPar.mockResolvedValue([]);
    mocks.fetchSammeSomPar.mockResolvedValue([]);
    mocks.fetchMatchAudit.mockResolvedValue([]);
    mocks.fetchFamilyGraph.mockResolvedValue({ unions: [], parentChild: [] });
    mocks.submitChange.mockResolvedValue({ dryRun: true, call: { fn: 'red_samme_som', args: {} }, direkte: true });
  });

  test('finder en person matcheren ikke foreslog og kan bekræfte den', async () => {
    render(<SammenlignUdgaver role="redaktion" />);
    fireEvent.change(await screen.findByRole('combobox'), { target: { value: '3' } });
    await screen.findByText(/uden kandidat over tærsklen/);

    // Personen 'ditlev' (id 1) er den første i listen over formodet nye.
    fireEvent.click(screen.getAllByRole('button', { name: 'Find modpart' })[0]);
    fireEvent.change(screen.getByRole('searchbox', { name: 'Søg modpart' }), { target: { value: 'christian' } });

    // Kun 2018-20-personen findes — ikke 1939's egen Christian (id 4) og ikke Conrad.
    expect(screen.getAllByText(/Christian Reventlow \(\* 1660/)).toHaveLength(1);
    expect(screen.getAllByText(/Christian Reventlow \(\* 1900/)).toHaveLength(1); // kun i A-listen
    expect(screen.queryByText(/Conrad Reventlow/)).toBeNull();

    fireEvent.click(screen.getByRole('button', { name: '✓ Bekræft' }));
    await bekraeftUdenSammenligning();
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({
      art: 'sammeSom', payload: { aliasId: '1', objektId: '2' },
    });
    // Kvittering på almindeligt dansk; RPC-navn og JSON ligger foldet sammen under »Teknisk« (#552).
    const kvittering = screen.getByRole('status');
    expect(await within(kvittering).findByText('Øvetilstand: ville koble to personer som samme person. Intet er gemt.')).toBeTruthy();
    const teknisk = within(kvittering).getByText('Teknisk').closest('details') as HTMLDetailsElement;
    expect(teknisk.open).toBe(false);
    expect(teknisk.textContent).toContain('red_samme_som');
  });

  test('viser besked når intet matcher', async () => {
    render(<SammenlignUdgaver role="redaktor" />);
    fireEvent.change(await screen.findByRole('combobox'), { target: { value: '3' } });
    await screen.findByText(/uden kandidat over tærsklen/);
    fireEvent.click(screen.getAllByRole('button', { name: 'Find modpart' })[0]);
    fireEvent.change(screen.getByRole('searchbox', { name: 'Søg modpart' }), { target: { value: 'zacharias' } });
    expect(screen.getByText('Ingen personer matcher søgningen.')).toBeTruthy();
  });
});

describe('SammenlignUdgaver: bekræftelse uden for matcherens forslag (LIVE)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.fetchSources.mockResolvedValue([
      { id: 3, titel: 'Danmarks Adels Aarbog', udgave: '1939', slags: 'bog', aar: 1939 },
      { id: 7, titel: 'Danmarks Adels Aarbog', udgave: '2018-20', slags: 'bog', aar: 2018 },
    ]);
    mocks.fetchMatchPersoner.mockResolvedValue([person('1', 3, 'ditlev'), person('2', 7, 'christian')]);
    mocks.fetchIkkeSammeSomPar.mockResolvedValue([]);
    mocks.fetchSammeSomPar.mockResolvedValue([]);
    mocks.fetchMatchAudit.mockResolvedValue([]);
    mocks.fetchFamilyGraph.mockResolvedValue({ unions: [], parentChild: [] });
    mocks.submitChange.mockResolvedValue({
      dryRun: false, call: { fn: 'red_samme_som', args: {} }, direkte: true, result: 123,
    });
  });

  test('et søgeresultat bekræftet LIVE afklarer personen og står under Bekræftede', async () => {
    render(<SammenlignUdgaver role="redaktion" dryRun={false} />);
    fireEvent.change(await screen.findByRole('combobox'), { target: { value: '3' } });
    await screen.findByText(/1 uden kandidat over tærsklen/);

    fireEvent.click(screen.getByRole('button', { name: 'Find modpart' }));
    fireEvent.change(screen.getByRole('searchbox', { name: 'Søg modpart' }), { target: { value: 'christian' } });
    fireEvent.click(screen.getByRole('button', { name: '✓ Bekræft' }));
    await bekraeftUdenSammenligning();

    fireEvent.click(await screen.findByRole('button', { name: 'Bekræftede (1)' }));
    expect(screen.getByText(/Ditlev Reventlow .* = Christian Reventlow/)).toBeTruthy();
    await waitFor(() => expect(screen.getByRole('status').textContent).toContain('Personerne er koblet som samme person'));
  });

  test('vender databasen selv retningen, vises den, der blev gemt', async () => {
    mocks.submitChange.mockResolvedValue({ dryRun: false, call: { fn: 'red_samme_som', args: {} }, direkte: true, result: 5 });
    render(<SammenlignUdgaver role="redaktion" dryRun={false} />);
    fireEvent.change(await screen.findByRole('combobox'), { target: { value: '3' } });
    await screen.findByText(/1 uden kandidat over tærsklen/);
    fireEvent.click(screen.getByRole('button', { name: 'Find modpart' }));
    fireEvent.change(screen.getByRole('searchbox', { name: 'Søg modpart' }), { target: { value: 'christian' } });
    mocks.fetchSammeSomPar.mockResolvedValue([{ relationId: '5', aId: '2', bId: '1' }]); // sendt som 1 → 2
    fireEvent.click(screen.getByRole('button', { name: '✓ Bekræft' }));
    await bekraeftUdenSammenligning();
    await waitFor(() => expect(mocks.fetchMatchAudit).toHaveBeenLastCalledWith([{ relationId: '5', aId: '2', bId: '1' }], []));
  });

  // #552 I7 + I4: en gammel kvittering ryddes, før skrivningen sendes, og svaret gives videre som kvittering.
  test('onBegynd kaldes før submitChange, og onSvar får svaret efter en LIVE-skrivning', async () => {
    const orden: string[] = [];
    const onBegynd = vi.fn(() => { orden.push('begynd'); });
    const onSvar = vi.fn(() => { orden.push('svar'); });
    mocks.submitChange.mockImplementation(async () => { orden.push('submit'); return { dryRun: false, call: { fn: 'red_samme_som', args: {} }, direkte: true, result: 5 }; });
    render(<SammenlignUdgaver role="redaktion" dryRun={false} onBegynd={onBegynd} onSvar={onSvar} />);
    fireEvent.change(await screen.findByRole('combobox'), { target: { value: '3' } });
    await screen.findByText(/1 uden kandidat over tærsklen/);
    fireEvent.click(screen.getByRole('button', { name: 'Find modpart' }));
    fireEvent.change(screen.getByRole('searchbox', { name: 'Søg modpart' }), { target: { value: 'christian' } });
    fireEvent.click(screen.getByRole('button', { name: '✓ Bekræft' }));
    await bekraeftUdenSammenligning();
    await waitFor(() => expect(onSvar).toHaveBeenCalledTimes(1));
    expect(orden.slice(0, 3)).toEqual(['begynd', 'submit', 'svar']);
    expect(onSvar.mock.calls[0]).toMatchObject([{ art: 'sammeSom' }, { dryRun: false, direkte: true }, { sted: undefined }]);
  });

  // #552 I1: valget af personer til publicering ryddes kun, når publiceringen er lykkedes.
  describe.each([
    ['LIVE, lykkes', { dryRun: false }, false, 'Publicér valgte (0)'],
    ['øvetilstand', { dryRun: true }, false, 'Publicér valgte (1)'],
    ['LIVE, fejler', { dryRun: false }, true, 'Publicér valgte (1)'],
  ] as const)('publicér valgte — %s', (_navn, svar, fejler, forventet) => {
    test(`knappen viser bagefter »${forventet}«`, async () => {
        render(<SammenlignUdgaver role="redaktion" dryRun={false} />);
      fireEvent.change(await screen.findByRole('combobox'), { target: { value: '3' } });
      await screen.findByText(/1 uden kandidat over tærsklen/);
      fireEvent.click(screen.getByRole('button', { name: 'Find modpart' }));
      fireEvent.change(screen.getByRole('searchbox', { name: 'Søg modpart' }), { target: { value: 'christian' } });
      fireEvent.click(screen.getByRole('button', { name: '✓ Bekræft' }));
      await bekraeftUdenSammenligning();
    await bekraeftUdenSammenligning();
      fireEvent.click(await screen.findByRole('button', { name: 'Bekræftede (1)' }));
      fireEvent.click(screen.getByRole('checkbox'));
      expect(screen.getByRole('button', { name: 'Publicér valgte (1)' })).toBeTruthy();
      mocks.submitChange.mockClear();
      // Efter en genindlæsning findes bekræftelsen i basen.
      mocks.fetchSammeSomPar.mockResolvedValue([{ relationId: '123', aId: '1', bId: '2' }]);
      if (fejler) mocks.submitChange.mockRejectedValueOnce(new Error('LEVENDE_UAENDRET'));
      else mocks.submitChange.mockResolvedValueOnce({ ...svar, call: { fn: 'red_publicer', args: {} }, direkte: true, result: null });
      fireEvent.click(screen.getByRole('button', { name: 'Publicér valgte (1)' }));
      fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Publicér 1 person' }));
      await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
      expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'publicerPersoner' });
      await waitFor(() => expect(screen.queryByText('Gemmer…')).toBeNull());
      expect(await screen.findByRole('button', { name: forventet })).toBeTruthy();
      });
  });
});

describe('SammenlignUdgaver: født efter den ældre udgave er eksklusiv for den nyere (regel 2026-11-16)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.fetchSources.mockResolvedValue([
      { id: 3, titel: 'Danmarks Adels Aarbog', udgave: '1939', slags: 'bog', aar: 1939 },
      { id: 7, titel: 'Danmarks Adels Aarbog', udgave: '2018-20', slags: 'bog', aar: 2018 },
    ]);
    mocks.fetchMatchPersoner.mockResolvedValue([
      person('1', 3, 'ditlev'), person('2', 7, 'christian'),
      person('5', 7, 'christian', '1950', '2010'), // født efter 1939 → kan ikke stå i 1939
    ]);
    mocks.fetchIkkeSammeSomPar.mockResolvedValue([]);
    mocks.fetchSammeSomPar.mockResolvedValue([]);
    mocks.fetchMatchAudit.mockResolvedValue([]);
    mocks.fetchFamilyGraph.mockResolvedValue({ unions: [], parentChild: [] });
  });

  test('står ikke i arbejdslisten for den nyere udgave', async () => {
    render(<SammenlignUdgaver role="redaktor" />);
    fireEvent.change(await screen.findByRole('combobox'), { target: { value: '7' } });
    await screen.findByText(/Christian Reventlow \(\* 1660/);
    expect(screen.queryByText(/Christian Reventlow \(\* 1950/)).toBeNull();
  });

  test('foreslås ikke af »Find modpart« for en 1939-person', async () => {
    render(<SammenlignUdgaver role="redaktor" />);
    fireEvent.change(await screen.findByRole('combobox'), { target: { value: '3' } });
    await screen.findByText(/uden kandidat over tærsklen/);
    fireEvent.click(screen.getAllByRole('button', { name: 'Find modpart' })[0]);
    fireEvent.change(screen.getByRole('searchbox', { name: 'Søg modpart' }), { target: { value: 'christian' } });
    expect(screen.getAllByText(/Christian Reventlow \(\* 1660/)).toHaveLength(1);
    expect(screen.queryByText(/Christian Reventlow \(\* 1950/)).toBeNull();
  });
});

describe('SammenlignUdgaver: indgiftet ægtefælle født efter den ældre udgave', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.fetchSources.mockResolvedValue([
      { id: 3, titel: 'Danmarks Adels Aarbog', udgave: '1939', slags: 'bog', aar: 1939 },
      { id: 7, titel: 'Danmarks Adels Aarbog', udgave: '2018-20', slags: 'bog', aar: 2018 },
    ]);
    mocks.fetchMatchPersoner.mockResolvedValue([
      person('1', 3, 'ditlev'), person('2', 7, 'christian', '1935', '2000'),
      // Ægtefælle uden bog-nr. (arver 2018-20 fra partneren), selv født 1942.
      { ...person('6', 7, 'sophie', '1942', '2015'), koen: 'kvinde', sourceIds: [] },
    ]);
    mocks.fetchIkkeSammeSomPar.mockResolvedValue([]);
    mocks.fetchSammeSomPar.mockResolvedValue([]);
    mocks.fetchMatchAudit.mockResolvedValue([]);
    mocks.fetchFamilyGraph.mockResolvedValue({
      unions: [{ id: 'f1', p1: '2', p2: '6', p2_name: null, year: null }], parentChild: [],
    });
  });

  test('står ikke i arbejdslisten, selv om partneren er født før 1940', async () => {
    render(<SammenlignUdgaver role="redaktor" />);
    fireEvent.change(await screen.findByRole('combobox'), { target: { value: '7' } });
    await screen.findByText(/Christian Reventlow \(\* 1935/);
    expect(screen.queryByText(/Sophie Reventlow/)).toBeNull();
  });
});

describe('SammenlignUdgaver: svaret på en afgørelse går tabt (#552)', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.fetchSources.mockResolvedValue([
      { id: 3, titel: 'Opdigtet bog', udgave: '1939', slags: 'bog', aar: 1939 }, { id: 7, titel: 'Opdigtet bog', udgave: '2018-20', slags: 'bog', aar: 2018 },
    ]);
    mocks.fetchMatchPersoner.mockResolvedValue([person('1', 3), person('2', 7)]);
    mocks.fetchIkkeSammeSomPar.mockResolvedValue([]);
    mocks.fetchSammeSomPar.mockResolvedValue([]);
    mocks.fetchMatchAudit.mockResolvedValue([]);
    mocks.fetchFamilyGraph.mockResolvedValue({ unions: [], parentChild: [] });
  });
  const afgoer = async () => {
    render(<SammenlignUdgaver role="redaktion" />);
    fireEvent.change(await screen.findByRole('combobox'), { target: { value: '3' } });
    fireEvent.click(await screen.findByRole('button', { name: '✓ Bekræft' }));
    await bekraeftUdenSammenligning();
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
  };

  test('gemt: afgørelsen vises som gemt, og listerne hentes igen', async () => {
    mocks.submitChange.mockRejectedValue(new GemtUdenSvarFejl('Ændringen er gemt, men svaret gik tabt.'));
    const foer = () => mocks.fetchSammeSomPar.mock.calls.length;
    const antal = foer();
    await afgoer();
    await waitFor(() => expect(foer()).toBeGreaterThan(antal + 1));
    expect(await screen.findByText(/Svaret gik tabt undervejs, men ændringen er gemt/)).toBeTruthy();
    expect(screen.queryByText(/Fejl:/)).toBeNull();
  });

  test('uafklaret: titlen siger, at vi ikke ved det', async () => {
    mocks.submitChange.mockRejectedValue(new UafklaretFejl('Vi fik intet svar.'));
    await afgoer();
    expect((await screen.findByRole('alert')).textContent).toMatch(/^\s*Vi ved ikke, om ændringen er gemt: Vi fik intet svar\./);
  });
});

describe('SammenlignUdgaver: slægter med linjer i kun én udgave', () => {
  const bog = (sourceId: number, linje: string, grenNavn: string) => ({ sourceId, linje, nr: 1, slaegtledLokal: null, slaegtledGennem: null, kuld: null, grenNavn });
  const ask = (id: string, navn: string) => ({ ...person(id, 7, navn), bogReferencer: [bog(7, 'S9', 'Ask')], udenforMatchning: true, slaegtUdenModpart: true });

  test('siden siger, hvor mange der er holdt ude; den, der er gift ind i en slægt med begge udgaver, er med', async () => {
    vi.clearAllMocks();
    mocks.fetchSources.mockResolvedValue([
      { id: 3, titel: 'Danmarks Adels Aarbog', udgave: '1939', slags: 'bog', aar: 1939 },
      { id: 7, titel: 'Danmarks Adels Aarbog', udgave: '2018-20', slags: 'bog', aar: 2018 },
    ]);
    mocks.fetchMatchPersoner.mockResolvedValue([
      { ...person('1', 7, 'anton'), bogReferencer: [bog(7, 'I', 'Nordre Linje')] }, ask('2', 'berta'), ask('3', 'clara'),
    ]);
    mocks.fetchIkkeSammeSomPar.mockResolvedValue([]);
    mocks.fetchSammeSomPar.mockResolvedValue([]);
    mocks.fetchMatchAudit.mockResolvedValue([]);
    mocks.fetchFamilyGraph.mockResolvedValue({ unions: [{ id: 'f1', p1: '1', p2: '2', p2_name: null, year: null }], parentChild: [] });
    render(<SammenlignUdgaver role="redaktor" />);
    expect(await screen.findByText(/^1 person er holdt ude, .*: Ask \(1\)\./)).toBeTruthy();
    expect(screen.getByText(/af 2 afklaret/)).toBeTruthy(); // Anton og Berta
  });
});
