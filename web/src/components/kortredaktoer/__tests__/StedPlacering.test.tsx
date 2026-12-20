// @vitest-environment jsdom
// Redaktion → Steder (#602). Kortet og historikpanelet er stubbet; listen og skrivningen er mocket.
import { act, cleanup, render, screen, waitFor } from '@testing-library/react';
import type { ComponentProps } from 'react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import type { KortGods, KortListe, KortSted } from '../../../data/kortredaktoer';
import type { HistPost } from '../../../data/historik';
import type { FortrydUdfald } from '../../HistorikPanel';
import { Kvittering } from '../Kvittering';
import { StedPlacering } from '../StedPlacering';

const mocks = vi.hoisted(() => ({
  liste: vi.fn(), submit: vi.fn(), soeg: vi.fn(), brug: vi.fn(), register: vi.fn(), typer: vi.fn(),
}));

vi.mock('../../../data/stedsoeg', async (orig) => ({
  ...(await orig<typeof import('../../../data/stedsoeg')>()),
  soegSted: mocks.soeg,
}));

vi.mock('../../../data/kortredaktoer', async (orig) => ({
  ...(await orig<typeof import('../../../data/kortredaktoer')>()),
  hentKortredaktoerListe: mocks.liste,
  hentStedBrug: mocks.brug,
  hentStedRegister: mocks.register,
  hentStedTyper: mocks.typer,
}));
vi.mock('../../../data/redaktionWrite', async (orig) => ({
  ...(await orig<typeof import('../../../data/redaktionWrite')>()),
  submitChange: mocks.submit,
}));
vi.mock('../../HistorikPanel', () => ({
  HistorikPanel: (p: {
    personId: string; subjektType: string; godsIds?: string[]; dryRun?: boolean;
    onFortryd?: (post: HistPost, force: boolean) => Promise<FortrydUdfald>;
  }) => (
    <>
      <div data-testid="historik" data-dry-run={p.dryRun}>{`${p.subjektType}:${p.personId}:${(p.godsIds ?? []).join(',')}`}</div>
      <button type="button" onClick={() => void p.onFortryd?.(POST, false)}>Fortryd fra Historik</button>
    </>
  ),
}));
vi.mock('../PlaceringsKort', () => ({ PlaceringsKort: ({ fokus }: { fokus?: { lat: number; lon: number } }) => <div data-testid="kort">{fokus ? `${fokus.lat}, ${fokus.lon}` : null}</div> }));
vi.mock('../../../supabase', () => ({ supabase: { rpc: vi.fn(), auth: { onAuthStateChange: vi.fn() } } }));

const sted = (id: string, navn: string, over: Partial<KortSted> = {}): KortSted => ({
  id, navn, type: 'by', parent_id: null, lat: null, lon: null, koord_kilde: null, koord_sikkerhed: null,
  wikidata_qid: null, fakta: 0, godser: 0, godssted_for: [], laast_7b: false, ...over,
});
const gods = (id: string, navn: string, over: Partial<KortGods> = {}): KortGods => ({
  id, navn, slags: 'gård', sted_id: null, ejerforhold: 1, laast_7b: false, ...over,
});
const LISTE: KortListe = {
  steder: [
    sted('1', 'Testsogn', { type: 'sogn', lat: 55, lon: 10, fakta: 2 }),
    sted('2', 'Testby', { parent_id: '1', fakta: 1 }),
    sted('3', 'Teststed', { fakta: 5 }),
    sted('4', 'Delt sted', { fakta: 3, godser: 1, wikidata_qid: 'Q123' }),
    sted('5', 'Låst sted', { laast_7b: true }),
  ],
  godser: [gods('9', 'Testgård')],
};

const visFejl = (m: string) => Object.assign(new Error(m), { code: '55000' });
const POST: HistPost = { id: '42', hvem: 'Testredaktør', hvornaar: '', resume: 'Rettede Testby', reverteret: false, erFortryd: false };
const GEMT = { dryRun: false, call: { fn: 'x', args: {} }, direkte: true, result: null };
const monter = (dryRun = false, spaerre?: ComponentProps<typeof StedPlacering>['spaerre']) => {
  const fortryd = vi.fn<() => Promise<FortrydUdfald>>().mockResolvedValue('ok');
  return { ...render(<StedPlacering role="redaktion" dryRun={dryRun} fortryd={fortryd} spaerre={spaerre} />), fortryd };
};

beforeEach(() => {
  mocks.soeg.mockReset().mockResolvedValue([{ navn: 'Testfund', type: 'gård', omraade: 'Testsogn', lat: 55.5, lon: 11.25 }]);
  mocks.liste.mockReset().mockResolvedValue(LISTE);
  mocks.register.mockReset().mockResolvedValue(LISTE.steder);
  mocks.typer.mockReset().mockResolvedValue([{ code: 'by', label: 'By' }]);
  mocks.brug.mockReset().mockResolvedValue({
    sted: { id: '0', navn: null, type: null, parent_id: null, parent_navn: null },
    fakta: [], godser: [], boern: [], antal: { fakta: 0, godser: 0, boern: 0 }, afkortet: false,
  });
  mocks.submit.mockReset().mockResolvedValue(GEMT);
});
afterEach(() => cleanup());

describe('StedPlacering', () => {
  it('standardfilteret viser kun rækker, der mangler på kortet; Lånt punkt viser »vises ved Testsogn«', async () => {
    monter();
    expect(await screen.findByText('Teststed')).toBeTruthy();
    expect(screen.queryByText('Testsogn')).toBeNull();
    expect(screen.queryByText(/vises ved Testsogn/)).toBeNull();
    await userEvent.click(screen.getByRole('button', { name: 'Lånt punkt' }));
    expect(await screen.findByText(/vises ved Testsogn/)).toBeTruthy();
    expect(screen.queryByText('Teststed')).toBeNull();
  });

  it('indsat »55,1 10,2« + Gem sender placerSted med præcis placering', async () => {
    monter();
    await userEvent.click(await screen.findByText('Teststed'));
    await userEvent.type(screen.getByLabelText(/Koordinat/), '55,1 10,2');
    await userEvent.click(screen.getByRole('button', { name: 'Gem' }));
    await waitFor(() => expect(mocks.submit).toHaveBeenCalledTimes(1));
    expect(mocks.submit.mock.calls[0][0]).toMatchObject({ art: 'placerSted', placeId: '3', lat: 55.1, lon: 10.2, sikkerhed: 'sikker' });
    expect(mocks.submit.mock.calls[0][1]).toEqual({ dryRun: false, role: 'redaktion' });
  });

  // #552 I7: en gammel kvittering hos ejeren ryddes, før den første skrivning sendes.
  it('melder til ejeren, at en skrivning begynder, før kaldet sendes', async () => {
    const rækkefølge: string[] = [];
    const onBegynd = vi.fn(() => { rækkefølge.push('begynd'); });
    mocks.submit.mockImplementation(async () => { rækkefølge.push('submit'); return GEMT; });
    render(<StedPlacering role="redaktion" dryRun={false} fortryd={vi.fn()} onBegynd={onBegynd} />);
    await userEvent.click(await screen.findByText('Teststed'));
    await userEvent.type(screen.getByLabelText(/Koordinat/), '55,1 10,2');
    await userEvent.click(screen.getByRole('button', { name: 'Gem' }));
    await waitFor(() => expect(mocks.submit).toHaveBeenCalledTimes(1));
    expect(rækkefølge).toEqual(['begynd', 'submit']);
  });

  it('et gods sendes som placerGods, og den valgte række bliver det returnerede sted', async () => {
    mocks.submit.mockResolvedValue({ dryRun: false, call: { fn: 'red_placer_gods', args: {} }, direkte: true, result: 77 });
    mocks.liste.mockResolvedValueOnce(LISTE).mockResolvedValue({ ...LISTE, steder: [...LISTE.steder, sted('77', 'Testgård', { type: 'gods', lat: 55.1, lon: 10.2, godssted_for: ['9'] })], godser: [] });
    monter();
    await userEvent.click(await screen.findByText('Testgård'));
    await userEvent.type(screen.getByLabelText(/Koordinat/), '55.1, 10.2');
    await userEvent.click(screen.getByRole('button', { name: 'Gem' }));
    await waitFor(() => expect(mocks.submit).toHaveBeenCalledTimes(1));
    expect(mocks.submit.mock.calls[0][0]).toMatchObject({ art: 'placerGods', estateId: '9', lat: 55.1, lon: 10.2, sikkerhed: 'sikker' });
    await waitFor(() => expect(screen.getByTestId('historik').textContent).toBe('place:77:9'));
  });

  it('et sogn viser ikke historik for de uplacerede godser i sognet; godssted_for gør det kun for det eget godssted', async () => {
    mocks.liste.mockResolvedValue({
      steder: [sted('1', 'Testsogn', { type: 'sogn', lat: 55, lon: 10 }), sted('77', 'Testgård', { type: 'gods', parent_id: '1', lat: 55.1, lon: 10.2, godssted_for: ['9'] })],
      godser: [gods('8', 'Testgods i sognet', { sted_id: '1' })],
    });
    monter();
    await userEvent.click(await screen.findByRole('button', { name: 'Alle' }));
    await userEvent.click(await screen.findByText('Testsogn'));
    expect(screen.getByTestId('historik').textContent).toBe('place:1:');
    await userEvent.click(screen.getAllByText('Testgård')[0]);
    expect(screen.getByTestId('historik').textContent).toBe('place:77:9');
  });

  it('Enter og mellemrum på en listerække vælger rækken og rydder fejl og besked', async () => {
    mocks.submit.mockRejectedValue(visFejl('KORTRED_UGYLDIG: bredde ugyldig'));
    monter();
    await userEvent.click(await screen.findByText('Teststed'));
    await userEvent.type(screen.getByLabelText(/Koordinat/), '55.1, 10.2');
    await userEvent.click(screen.getByRole('button', { name: 'Gem' }));
    expect(await screen.findByText(/Bredde ugyldig/)).toBeTruthy();
    const rk = screen.getAllByRole('button').filter((b) => b.textContent?.startsWith('Testby') || b.textContent?.startsWith('Teststed'));
    expect(rk.length).toBeGreaterThan(0);
    // Mellemrum på rækken Teststed rydder fejlen.
    const teststed = rk.find((b) => b.textContent?.startsWith('Teststed'))!;
    teststed.focus();
    await userEvent.keyboard(' ');
    expect(screen.queryByText(/Bredde ugyldig/)).toBeNull();
    // Enter vælger en anden række (Alle-filteret) og rydder en ny fejl.
    await userEvent.click(screen.getByRole('button', { name: 'Gem' }));
    expect(await screen.findByText(/Bredde ugyldig/)).toBeTruthy();
    teststed.focus();
    await userEvent.keyboard('{Enter}');
    expect(screen.queryByText(/Bredde ugyldig/)).toBeNull();
  });

  it('kun sikkerhed skiftet sender præcis rækkens DB-koordinater uden afrunding', async () => {
    mocks.liste.mockResolvedValue({ ...LISTE, steder: [...LISTE.steder, sted('6', 'Præcist sted', { lat: 55.12345678, lon: 10.87654321, koord_kilde: 'wikidata', koord_sikkerhed: 'sikker' })] });
    monter();
    await userEvent.click(await screen.findByRole('button', { name: 'Alle' }));
    await userEvent.click(await screen.findByText('Præcist sted'));
    await userEvent.click(screen.getByRole('radio', { name: /omtrentlig/ }));
    await userEvent.click(screen.getByRole('button', { name: 'Gem' }));
    await waitFor(() => expect(mocks.submit).toHaveBeenCalledTimes(1));
    expect(mocks.submit.mock.calls[0][0]).toMatchObject({ art: 'placerSted', placeId: '6', lat: 55.12345678, lon: 10.87654321, sikkerhed: 'omtrentlig' });
  });

  it('efter Fjern punkt og genindlæsning er koordinatfeltet tomt og Gem spærret', async () => {
    const medPunkt = sted('6', 'Fjernbart sted', { lat: 55.5, lon: 10.5, koord_kilde: 'redaktoer', koord_sikkerhed: 'sikker' });
    mocks.liste.mockResolvedValueOnce({ ...LISTE, steder: [...LISTE.steder, medPunkt] })
      .mockResolvedValue({ ...LISTE, steder: [...LISTE.steder, { ...medPunkt, lat: null, lon: null, koord_sikkerhed: null }] });
    monter();
    await userEvent.click(await screen.findByRole('button', { name: 'Alle' }));
    await userEvent.click(await screen.findByText('Fjernbart sted'));
    expect((screen.getByLabelText(/Koordinat/) as HTMLInputElement).value).toBe('55.500000, 10.500000');
    await userEvent.click(screen.getByRole('button', { name: 'Fjern punkt' }));
    await userEvent.click(screen.getByRole('button', { name: 'Fjern punktet' }));
    await waitFor(() => expect(mocks.submit).toHaveBeenCalledTimes(1));
    await waitFor(() => expect((screen.getByLabelText(/Koordinat/) as HTMLInputElement).value).toBe(''));
    expect(screen.getByRole('button', { name: 'Gem' }).hasAttribute('disabled')).toBe(true);
    expect(screen.queryByRole('button', { name: 'Fjern punkt' })).toBeNull();
  });

  it('radioen er forudfyldt omtrentlig, når punktet er omtrentligt; »Fjern punkt« kun ved eget punkt', async () => {
    mocks.liste.mockResolvedValue({ ...LISTE, steder: [...LISTE.steder, sted('6', 'Omtrentligt sted', { lat: 55.5, lon: 10.5, koord_kilde: 'redaktoer', koord_sikkerhed: 'omtrentlig' })] });
    monter();
    await userEvent.click(await screen.findByRole('button', { name: 'Alle' }));
    await userEvent.click(await screen.findByText('Omtrentligt sted'));
    expect((screen.getByRole('radio', { name: /omtrentlig/ }) as HTMLInputElement).checked).toBe(true);
    expect(screen.getByRole('button', { name: 'Fjern punkt' })).toBeTruthy();
    // Lånt punkt (Testby låner Testsogns) og sted uden punkt: ingen »Fjern punkt«.
    await userEvent.click(screen.getByText('Testby'));
    expect(screen.queryByRole('button', { name: 'Fjern punkt' })).toBeNull();
    await userEvent.click(screen.getByText('Teststed'));
    expect(screen.queryByRole('button', { name: 'Fjern punkt' })).toBeNull();
  });

  it('dobbeltklik på Gem sender kun ét kald', async () => {
    let frigiv: (v: unknown) => void = () => {};
    mocks.submit.mockReturnValue(new Promise((r) => { frigiv = r; }));
    monter();
    await userEvent.click(await screen.findByText('Teststed'));
    await userEvent.type(screen.getByLabelText(/Koordinat/), '55.1, 10.2');
    await userEvent.dblClick(screen.getByRole('button', { name: 'Gem' }));
    expect(mocks.submit).toHaveBeenCalledTimes(1);
    frigiv({ dryRun: false, call: { fn: 'x', args: {} }, direkte: true, result: null });
    await waitFor(() => expect(screen.getByRole('button', { name: 'Gem' }).hasAttribute('disabled')).toBe(false));
  });

  it('et delt sted viser advarslen før gem, og Wikidata-ID kan fjernes', async () => {
    monter();
    await userEvent.click(await screen.findByRole('button', { name: 'Alle' }));
    await userEvent.click(await screen.findByText('Delt sted'));
    expect(screen.getByText('Punktet tilhører stedet Delt sted, som også bruges af 3 fakta og 1 godser')).toBeTruthy();
    const link = screen.getByRole('link', { name: 'Q123' });
    expect(link.getAttribute('href')).toBe('https://www.wikidata.org/wiki/Q123');
    expect(link.getAttribute('target')).toBe('_blank');
    expect(screen.getByText(/ID'et bevares/)).toBeTruthy();
    expect(screen.queryByLabelText("Wikidata-ID'et er forkert — fjern det")).toBeNull();
    expect(screen.getByRole('button', { name: 'Fjern Wikidata-ID' })).toBeTruthy();
    await userEvent.type(screen.getByLabelText(/Koordinat/), '55.1, 10.2');
    await userEvent.click(screen.getByRole('button', { name: 'Gem' }));
    await waitFor(() => expect(mocks.submit.mock.calls[0][0]).not.toMatchObject({ fjernQid: true }));
  });

  it('en serverfejl vises uden kode, og listen hentes igen', async () => {
    mocks.submit.mockRejectedValue(visFejl('KORTRED_STED_UKENDT: sted 3 findes ikke'));
    monter();
    await userEvent.click(await screen.findByText('Teststed'));
    await userEvent.type(screen.getByLabelText(/Koordinat/), '55.1, 10.2');
    await userEvent.click(screen.getByRole('button', { name: 'Gem' }));
    expect(await screen.findByText(/Sted 3 findes ikke/)).toBeTruthy();
    expect(screen.queryByText(/KORTRED_STED_UKENDT/)).toBeNull();
    expect(mocks.liste).toHaveBeenCalledTimes(2);
  });

  it('en mislykket kortplacering går gennem den fælles genindlæsning af liste, register, Brugt af og afkrydsninger', async () => {
    mocks.brug.mockResolvedValue({
      sted: { id: '3', navn: 'Teststed', type: 'by', parent_id: null, parent_navn: null },
      fakta: [{
        fact_id: '11', faktatype: 'Testdåb', subjekt_type: 'person', subjekt_id: '21', navn: 'Anna Testesen', levende: false,
        partnere: null, konklusion_status: null, dato_raw: null, date_min: null, date_max: null, kilder: [], narrativ: null,
      }],
      godser: [], boern: [], antal: { fakta: 1, godser: 0, boern: 0 }, afkortet: false,
    });
    mocks.submit.mockRejectedValue(visFejl('KORTRED_STED_UKENDT: sted 3 findes ikke'));
    monter();
    await userEvent.click(await screen.findByText('Teststed'));
    const afkrydsning = await screen.findByRole<HTMLInputElement>('checkbox', { name: /Vælg Testdåb/ });
    await userEvent.click(afkrydsning);
    expect(afkrydsning.checked).toBe(true);
    const listeKald = mocks.liste.mock.calls.length;
    const registerKald = mocks.register.mock.calls.length;
    const brugKald = mocks.brug.mock.calls.length;
    await userEvent.type(screen.getByLabelText(/Koordinat/), '55.1, 10.2');
    await userEvent.click(screen.getByRole('button', { name: 'Gem' }));
    expect(await screen.findByText(/Sted 3 findes ikke/)).toBeTruthy();
    await waitFor(() => expect(mocks.brug.mock.calls.length).toBeGreaterThan(brugKald));
    expect(mocks.liste.mock.calls.length).toBe(listeKald + 1);
    expect(mocks.register.mock.calls.length).toBe(registerKald + 1);
    expect((await screen.findByRole<HTMLInputElement>('checkbox', { name: /Vælg Testdåb/ })).checked).toBe(false);
    expect(screen.queryByRole('button', { name: 'Flyt valgte til…' })).toBeNull();
  });

  it('slettes stedet under gem, vises fejlen læsbart selv om rækken forsvinder ved genindlæsning', async () => {
    mocks.submit.mockRejectedValue(visFejl('KORTRED_STED_UKENDT: sted 3 findes ikke'));
    mocks.liste.mockResolvedValueOnce(LISTE).mockResolvedValue({ ...LISTE, steder: LISTE.steder.filter((s) => s.id !== '3') });
    monter();
    await userEvent.click(await screen.findByText('Teststed'));
    await userEvent.type(screen.getByLabelText(/Koordinat/), '55.1, 10.2');
    await userEvent.click(screen.getByRole('button', { name: 'Gem' }));
    expect(await screen.findByText(/Sted 3 findes ikke/)).toBeTruthy();
    expect(screen.queryByText(/KORTRED_STED_UKENDT/)).toBeNull();
  });

  it('en række låst af 7b har ingen Gem-knap', async () => {
    monter();
    await userEvent.click(await screen.findByRole('button', { name: 'Alle' }));
    await userEvent.click(await screen.findByText('Låst sted'));
    expect(screen.getByText('Låst: ny import kan stadig fortrydes')).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Gem' })).toBeNull();
  });

  it('et punkt uden for Nordeuropa spørger, om bredde og længde er byttet om', async () => {
    monter();
    await userEvent.click(await screen.findByText('Teststed'));
    await userEvent.type(screen.getByLabelText(/Koordinat/), '10.2, 55.1');
    expect(screen.getByText('Byttet om på bredde og længde?')).toBeTruthy();
  });

  it('Fjern punkt sender lat/lon null; børn der låner punktet advares om', async () => {
    monter();
    await userEvent.click(await screen.findByRole('button', { name: 'Alle' }));
    await userEvent.click(await screen.findByText('Testsogn'));
    expect(screen.getByText('1 steder vises ved dette punkt')).toBeTruthy();
    await userEvent.click(screen.getByRole('button', { name: 'Fjern punkt' }));
    await userEvent.click(screen.getByRole('button', { name: 'Fjern punktet' }));
    await waitFor(() => expect(mocks.submit).toHaveBeenCalledTimes(1));
    expect(mocks.submit.mock.calls[0][0]).toMatchObject({ art: 'placerSted', placeId: '1', lat: null, lon: null });
  });

  it('i dry-run skrives intet; kaldet vises', async () => {
    mocks.submit.mockResolvedValue({ dryRun: true, call: { fn: 'red_placer_sted', args: { p_place_id: 3 } }, direkte: true });
    monter(true);
    await userEvent.click(await screen.findByText('Teststed'));
    await userEvent.type(screen.getByLabelText(/Koordinat/), '55.1, 10.2');
    await userEvent.click(screen.getByRole('button', { name: 'Gem' }));
    expect((await screen.findAllByText(/^Øvetilstand: ville .*Intet er gemt\.$/)).length).toBeGreaterThan(0);
    // RPC-navn og JSON kun foldet sammen under »Teknisk« (#552).
    const teknisk = screen.getByText(/red_placer_sted/).closest('details') as HTMLDetailsElement;
    expect(teknisk.open).toBe(false);
    expect(mocks.liste).toHaveBeenCalledTimes(1);
  });
});

describe('StedPlacering · mistænkelige navne', () => {
  const MISK: KortListe = {
    steder: [
      sted('1', 'Testby', { fakta: 3 }),
      sted('2', 'i Tstby.', { fakta: 2 }),
      sted('3', 'Testby s.st.', { fakta: 1 }),
    ],
    godser: [],
  };

  it('viser årsagerne som lille tekst i rækken, kun for de mistænkelige', async () => {
    mocks.liste.mockResolvedValue(MISK);
    monter();
    expect(await screen.findByText('mistænkeligt: præposition forrest, lille forbogstav, forkortelse')).toBeTruthy();
    expect(screen.getByText('mistænkeligt: relativ henvisning')).toBeTruthy();
    expect(screen.getAllByText(/^mistænkeligt:/)).toHaveLength(2);
  });

  it('»Kun mistænkelige navne« skjuler de rene navne og kan slås fra igen', async () => {
    mocks.liste.mockResolvedValue(MISK);
    monter();
    expect(await screen.findByText('Testby')).toBeTruthy();
    const boks = screen.getByRole('checkbox', { name: 'Kun mistænkelige navne' });
    await userEvent.click(boks);
    expect(screen.queryByText('Testby')).toBeNull();
    expect(screen.getByText('i Tstby.')).toBeTruthy();
    expect(screen.getByText('Testby s.st.')).toBeTruthy();
    await userEvent.click(boks);
    expect(screen.getByText('Testby')).toBeTruthy();
  });

  it('henter stedets brug, når et sted vælges, men ikke for et gods', async () => {
    monter();
    await userEvent.click(await screen.findByText('Testgård'));
    expect(mocks.brug).not.toHaveBeenCalled();
    await userEvent.click(screen.getByText('Teststed'));
    await waitFor(() => expect(mocks.brug).toHaveBeenCalledWith('3'));
  });
});

it('viser historikken i et lukket panel', async () => {
  monter();
  await userEvent.click(await screen.findByText('Teststed'));
  const overskrift = screen.getByText('Historik');
  expect(overskrift.tagName).toBe('SUMMARY');
  expect(overskrift.closest('details')?.open).toBe(false);
});

it('skift af række nulstiller fund og fokus og bruger den nye rækkes navn', async () => {
  monter();
  await userEvent.click(await screen.findByText('Teststed'));
  const felt = () => screen.getByRole<HTMLInputElement>('textbox', { name: 'Søg sted på kortet' });
  expect(felt().value).toBe('Teststed');
  await userEvent.click(screen.getByRole('button', { name: 'Søg' }));
  await userEvent.click(await screen.findByRole('button', { name: 'Testfund · gård · Testsogn' }));
  expect((await screen.findByTestId('kort')).textContent).toBe('55.5, 11.25');
  expect(screen.getByRole<HTMLInputElement>('textbox', { name: /Koordinat/ }).value).toBe('');
  await userEvent.click(screen.getByRole('button', { name: /^Testgård/ }));
  expect(felt().value).toBe('Testgård');
  expect(screen.getByTestId('kort').textContent).toBe('');
  expect(screen.queryByText(/Testfund/)).toBeNull();
});

describe('StedPlacering · fælles spærre', () => {
  async function aabnSted() {
    await userEvent.click(await screen.findByText('Teststed'));
    await userEvent.click(screen.getByText('Historik'));
    await userEvent.type(screen.getByLabelText(/Koordinat/), '55.1, 10.2');
  }

  it('afviser Gem, mens Historik fortryder, og genindlæser samme steds brug, liste og register bagefter', async () => {
    const { fortryd } = monter();
    let frigiv!: (udfald: FortrydUdfald) => void;
    fortryd.mockReturnValue(new Promise((resolve) => { frigiv = resolve; }));
    await aabnSted();
    await userEvent.click(screen.getByRole('button', { name: 'Fortryd fra Historik' }));
    expect(fortryd).toHaveBeenCalledWith(POST, false);
    await userEvent.click(screen.getByRole('button', { name: 'Gem' }));
    expect(mocks.submit).not.toHaveBeenCalled();

    await act(async () => { frigiv('ok'); });
    expect(mocks.brug.mock.calls).toEqual([['3'], ['3']]);
    expect(mocks.liste).toHaveBeenCalledTimes(2);
    expect(mocks.register).toHaveBeenCalledTimes(2);
    await userEvent.click(screen.getByRole('button', { name: 'Gem' }));
    expect(mocks.submit).toHaveBeenCalledTimes(1);
  });

  it('spærrer den nye rude ved faneskift og genindlæser den efter Fortryd', async () => {
    const spaerre = { current: null as Promise<void> | null };
    const foerste = monter(false, spaerre);
    let frigiv!: (udfald: FortrydUdfald) => void;
    foerste.fortryd.mockReturnValue(new Promise((resolve) => { frigiv = resolve; }));
    await aabnSted();
    await userEvent.click(screen.getByRole('button', { name: 'Fortryd fra Historik' }));
    expect(foerste.fortryd).toHaveBeenCalledWith(POST, false);
    foerste.unmount();

    monter(false, spaerre);
    await userEvent.click(await screen.findByText('Teststed'));
    const handling = (name: string) => screen.getByRole<HTMLButtonElement>('button', { name });
    expect(handling('+ Nyt sted').disabled).toBe(true);
    expect(handling('Ret navn…').disabled).toBe(true);
    let frigivRegister!: (steder: KortSted[]) => void;
    mocks.liste.mockClear().mockResolvedValue({ ...LISTE, steder: [...LISTE.steder, sted('6', 'Testby Nord')] });
    mocks.register.mockClear().mockResolvedValueOnce(LISTE.steder)
      .mockImplementationOnce(() => new Promise((resolve) => { frigivRegister = resolve; }));
    mocks.brug.mockClear();

    await act(async () => { frigiv('ok'); });
    expect(await screen.findByText('Testby Nord')).toBeTruthy();
    expect(handling('Ret navn…').disabled).toBe(true);
    await act(async () => { frigivRegister(LISTE.steder); });
    expect(handling('+ Nyt sted').disabled).toBe(false);
    expect(handling('Ret navn…').disabled).toBe(false);
    expect(mocks.liste).toHaveBeenCalled();
    expect(mocks.register).toHaveBeenCalled();
    expect(mocks.brug).toHaveBeenCalledExactlyOnceWith('3');
  });

  it('rydder det gamle register efter en læsefejl og henter det igen ved Prøv igen', async () => {
    monter();
    await aabnSted();
    const retNavn = screen.getByRole<HTMLButtonElement>('button', { name: 'Ret navn…' });
    expect(retNavn.disabled).toBe(false);
    await userEvent.click(retNavn);
    expect(screen.getByRole('dialog')).toBeTruthy();
    mocks.register.mockRejectedValueOnce(new Error('Testlæsning fejlede'));

    await userEvent.click(screen.getByRole('button', { name: 'Fortryd fra Historik' }));
    expect(await screen.findByText(/Stedregistret kunne ikke hentes\./)).toBeTruthy();
    expect(retNavn.disabled).toBe(true);
    expect(screen.queryByRole('dialog')).toBeNull();

    await userEvent.click(screen.getByRole('button', { name: 'Prøv igen' }));
    await waitFor(() => expect(retNavn.disabled).toBe(false));
    expect(screen.queryByText(/Stedregistret kunne ikke hentes\./)).toBeNull();
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(mocks.register).toHaveBeenCalledTimes(3);
  });

  it('afviser Fortryd fra Historik, mens Gem venter', async () => {
    const { fortryd } = monter();
    let frigiv!: (svar: typeof GEMT) => void;
    mocks.submit.mockReturnValue(new Promise((resolve) => { frigiv = resolve; }));
    await aabnSted();
    await userEvent.click(screen.getByRole('button', { name: 'Gem' }));
    expect(mocks.submit).toHaveBeenCalledTimes(1);
    await userEvent.click(screen.getByRole('button', { name: 'Fortryd fra Historik' }));
    expect(fortryd).not.toHaveBeenCalled();
    await act(async () => { frigiv(GEMT); });
  });

  it('fortryd i dry-run genindlæser hverken liste, register eller samme steds brug', async () => {
    const { fortryd } = monter(true);
    await aabnSted();
    expect(screen.getByTestId('historik').getAttribute('data-dry-run')).toBe('true');
    await userEvent.click(screen.getByRole('button', { name: 'Fortryd fra Historik' }));
    expect(fortryd).toHaveBeenCalledWith(POST, false);
    expect(mocks.liste).toHaveBeenCalledTimes(1);
    expect(mocks.register).toHaveBeenCalledTimes(1);
    expect(mocks.brug.mock.calls).toEqual([['3']]);
  });
});

describe('StedPlacering · navnehandlinger', () => {
  it('viser »+ Nyt sted« før filtrene', async () => {
    monter();
    await screen.findByText('Teststed');
    const ny = screen.getByRole('button', { name: '+ Nyt sted' });
    const filter = screen.getByRole('button', { name: 'Alle' });
    expect(ny.compareDocumentPosition(filter) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
  });

  it.each([
    ['Testby', {}, null],
    ['Låst sted', { laast_7b: true }, 'Låst: ny import kan stadig fortrydes'],
    ['Testhenvisning', { type: 'relativ_henvisning' }, 'Afklares med ›Flyt valgte til…‹'],
  ] as const)('viser handlinger for %s med stedets spærringer', async (navn, over, grund) => {
    mocks.liste.mockResolvedValue({ steder: [sted('1', navn, over)], godser: [] });
    monter();
    await userEvent.click(await screen.findByText(navn));
    for (const handling of ['Ret navn…', 'Læg sammen…']) {
      const knap = screen.getByRole<HTMLButtonElement>('button', { name: handling });
      expect(knap.disabled).toBe(grund !== null);
      expect(knap.getAttribute('title')).toBe(grund);
    }
  });

  it.each([
    ['uden punkt', {}, { lat: null, lon: null, sikkerhed: null }],
    ['med lånt punkt', { parent_id: '1' }, { lat: null, lon: null, sikkerhed: null }],
    ['med eget punkt', { lat: 55.12345678, lon: 10.87654321, koord_sikkerhed: 'omtrentlig' },
      { lat: 55.12345678, lon: 10.87654321, sikkerhed: 'omtrentlig' }],
  ] as const)('fjerner Wikidata-ID %s og sender kun gemte koordinater', async (_navn, over, punkt) => {
    mocks.liste.mockResolvedValue({ ...LISTE, steder: [...LISTE.steder, sted('6', 'Testrup Kirke', { wikidata_qid: 'Q123', ...over })] });
    monter();
    await userEvent.click(screen.getByRole('button', { name: 'Alle' }));
    await userEvent.click(await screen.findByText('Testrup Kirke'));
    const felt = screen.getByLabelText(/Koordinat/);
    await userEvent.clear(felt);
    await userEvent.type(felt, '56.1, 11.2');
    await userEvent.click(screen.getByRole('button', { name: 'Fjern Wikidata-ID' }));
    expect(mocks.submit).toHaveBeenCalledWith({
      art: 'placerSted', subjektType: 'place', subjektId: '6', placeId: '6', ...punkt, fjernQid: true,
    }, { dryRun: false, role: 'redaktion' });
  });
});

describe('StedPlacering · slet ubrugt sted (#746)', () => {
  const UBRUGT = sted('6', 'Ubrugt sted');
  const visUbrugt = async (over: Partial<KortSted> = {}, flere: KortSted[] = []) => {
    mocks.liste.mockResolvedValue({ steder: [{ ...UBRUGT, ...over }, ...flere], godser: [] });
    const r = monter();
    await userEvent.click(screen.getByRole('button', { name: 'Alle' }));
    await userEvent.click(await screen.findByText('Ubrugt sted'));
    return r;
  };

  it('vises ikke for et sted med fakta, godser, godssted-brug eller understeder', async () => {
    monter();
    await userEvent.click(await screen.findByText('Teststed'));
    expect(screen.queryByRole('button', { name: 'Slet sted…' })).toBeNull();
    cleanup();
    await visUbrugt({ godssted_for: ['9'] });
    expect(screen.queryByRole('button', { name: 'Slet sted…' })).toBeNull();
    cleanup();
    await visUbrugt({}, [sted('7', 'Understed', { parent_id: '6' })]);
    expect(screen.queryByRole('button', { name: 'Slet sted…' })).toBeNull();
  });

  it('er spærret for et 7b-låst sted', async () => {
    await visUbrugt({ laast_7b: true });
    const knap = screen.getByRole<HTMLButtonElement>('button', { name: 'Slet sted…' });
    expect(knap.disabled).toBe(true);
    expect(knap.getAttribute('title')).toBe('Låst: ny import kan stadig fortrydes');
  });

  it('spørger, siger at navnet ikke gemmes, sender sletSted og viser kvitteringen', async () => {
    mocks.submit.mockResolvedValue({ ...GEMT, result: { id: 6, navneformer: 2 } });
    await visUbrugt({}, [sted('8', 'Andet sted')]);
    await userEvent.click(screen.getByRole('button', { name: 'Slet sted…' }));
    const dialog = await screen.findByRole('dialog', { name: 'Slet Ubrugt sted?' });
    expect(dialog.textContent).toContain('Navnet gemmes ikke som skrivemåde');
    expect(dialog.textContent).toContain('›Læg sammen…‹');
    expect(mocks.submit).not.toHaveBeenCalled();
    await userEvent.click(screen.getByRole('button', { name: 'Slet sted' }));
    await waitFor(() => expect(mocks.submit).toHaveBeenCalledTimes(1));
    expect(mocks.submit).toHaveBeenCalledWith(
      { art: 'sletSted', subjektType: 'place', subjektId: '6', placeId: '6' }, { dryRun: false, role: 'redaktion' });
    expect(await screen.findByText('Stedet er slettet med 2 navneformer.')).toBeTruthy();
    // Kvitteringen er sletningens eneste fortrydvej, så den står, når et andet sted vælges.
    await userEvent.click(screen.getByText('Andet sted'));
    expect(screen.getByText('Stedet er slettet med 2 navneformer.')).toBeTruthy();
  });

  it('henviser ikke til ›Læg sammen…‹ for et relativt sted', async () => {
    await visUbrugt({ type: 'relativ_henvisning' });
    await userEvent.click(screen.getByRole('button', { name: 'Slet sted…' }));
    const dialog = await screen.findByRole('dialog', { name: 'Slet Ubrugt sted?' });
    expect(dialog.textContent).toContain('Navnet gemmes ikke som skrivemåde');
    expect(dialog.textContent).not.toContain('›Læg sammen…‹');
  });

  it('melder i øvetilstand, at intet er slettet', async () => {
    mocks.submit.mockResolvedValue({ dryRun: true, call: { fn: 'red_slet_sted', args: { p_id: 6 } }, direkte: true, result: null });
    mocks.liste.mockResolvedValue({ steder: [UBRUGT], godser: [] });
    monter(true);
    await userEvent.click(screen.getByRole('button', { name: 'Alle' }));
    await userEvent.click(await screen.findByText('Ubrugt sted'));
    await userEvent.click(screen.getByRole('button', { name: 'Slet sted…' }));
    await userEvent.click(await screen.findByRole('button', { name: 'Slet sted' }));
    expect(await screen.findByText('Øvetilstand: ville slette et ubrugt sted. Intet er gemt.')).toBeTruthy();
    expect(screen.queryByText('Stedet er slettet.')).toBeNull();
  });

  it('viser, hvad der stadig bruger stedet, når serveren afviser', async () => {
    mocks.submit.mockRejectedValue(Object.assign(new Error('PLACE_HAR_HENVISNINGER: sted 6 bruges stadig (note.target=1)'),
      { code: '55000', details: 'note.target=1' }));
    await visUbrugt();
    await userEvent.click(screen.getByRole('button', { name: 'Slet sted…' }));
    await userEvent.click(await screen.findByRole('button', { name: 'Slet sted' }));
    expect(await screen.findByText('Stedet bruges stadig og kan ikke slettes: 1 note. '
      + 'Flyt eller fjern det, der bruger stedet, først.')).toBeTruthy();
  });
});

describe('Kvittering', () => {
  const data = { maalId: '3', maalNavn: 'Testby', visMaal: true, linjer: ['Præciseringen er vist.'] };

  it('tvinger kun fortryd efter et eksplicit klik, og Annullér sender intet', async () => {
    const onFortryd = vi.fn().mockResolvedValueOnce('konflikt').mockResolvedValueOnce('konflikt').mockResolvedValue('ok');
    const onVisMaal = vi.fn();
    render(<Kvittering {...data} fortrydPost={POST} onFortryd={onFortryd} onVisMaal={onVisMaal} />);
    expect(screen.getByText('Ændring i ›Testby‹')).toBeTruthy();
    expect(screen.getByText(data.linjer[0])).toBeTruthy();
    await userEvent.click(screen.getByRole('button', { name: 'Vis ›Testby‹' }));
    expect(onVisMaal).toHaveBeenCalledWith('3');
    await userEvent.click(screen.getByRole('button', { name: 'Fortryd' }));
    await userEvent.click(await screen.findByRole('button', { name: 'Annullér' }));
    expect(onFortryd.mock.calls).toEqual([[POST, false]]);
    await userEvent.click(screen.getByRole('button', { name: 'Fortryd' }));
    await userEvent.click(await screen.findByRole('button', { name: 'Fortryd alligevel' }));
    expect(onFortryd.mock.calls).toEqual([[POST, false], [POST, false], [POST, true]]);
  });

  it('slår Annullér fra under fælles travlhed', async () => {
    const onFortryd = vi.fn().mockResolvedValue('konflikt');
    const { rerender } = render(<Kvittering {...data} fortrydPost={POST} onFortryd={onFortryd} onVisMaal={vi.fn()} />);
    await userEvent.click(screen.getByRole('button', { name: 'Fortryd' }));
    const annullér = await screen.findByRole<HTMLButtonElement>('button', { name: 'Annullér' });
    expect(annullér.disabled).toBe(false);
    rerender(<Kvittering {...data} fortrydPost={POST} travl onFortryd={onFortryd} onVisMaal={vi.fn()} />);
    expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Annullér' }).disabled).toBe(true);
    expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Fortryd alligevel' }).disabled).toBe(true);
  });

  it('henviser til målets Historik uden en entydig post', () => {
    render(<Kvittering {...data} visMaal={false} fortrydPost={null} onFortryd={vi.fn()} onVisMaal={vi.fn()} />);
    expect(screen.getByText('Ændring i ›Testby‹')).toBeTruthy();
    expect(screen.getByText('Fortryd i ›Testby‹s Historik')).toBeTruthy();
    expect(screen.queryByRole('button')).toBeNull();
  });
});
