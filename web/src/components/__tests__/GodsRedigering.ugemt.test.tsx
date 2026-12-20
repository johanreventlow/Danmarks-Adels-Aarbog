// @vitest-environment jsdom
// Opgave 7B (#552): godsets formularer og våbnets »Erstatter …« melder ugemte ændringer. Opdigtede data, negative id'er.
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';
import { GodsRedigering } from '../GodsRedigering';
import { UgemtDialog } from '../UgemtDialog';
import { VaabenEjere } from '../VaabenEjere';
import { ugemteFormularer, ugemteLinjer, useUgemt } from '../../data/ugemt';

vi.mock('../../data/redaktionRead', async (importOriginal) => ({
  ...(await importOriginal<typeof import('../../data/redaktionRead')>()), fetchGodsEjerforhold: vi.fn(async () => []),
}));

type Gods = { id: string; navn: string; slags: string | null };
const A: Gods = { id: '-1', navn: 'Eksempelgård', slags: 'gård' };
const godser = [
  { id: '-1', label: 'Eksempelgård', sub: 'gård', badge: '⌂', slags: 'gård' },
  { id: '-2', label: 'Eksempelgaard', sub: 'gård', badge: '⌂', slags: 'gård' },
  { id: '-9', label: 'Grevskabet Eksempel', sub: 'grevskab', badge: '⌂', slags: 'grevskab' },
];
const sources = [{ id: 3, titel: 'Opdigtet bog', udgave: 'Eksempeludgave', slags: 'bog', aar: 1900 }];
const personer = [{ id: '-70', navn: 'Anna Eksempel', aar: '1750-1810' }, { id: '-71', navn: 'Bo Eksempel', aar: '1760-1820' }];
const run = vi.fn();
const onAendret = vi.fn();
const onSammenlagt = vi.fn();
// Et billede under upload på samme side: et ugemt felt uden for godsets egne formularer.
function Andet({ kasseret }: { kasseret: () => void }) {
  useUgemt({ noegle: 'upload:1', navn: 'Billede', tekst: 'Opdigtet titel', aendret: true, nulstil: kasseret });
  return null;
}
const side = (gods: Gods = A, opslag: 'estate' | 'majorat' = 'estate', ekstra: React.ReactNode = null, forvalgt?: string) => (
  <><GodsRedigering forvalgtPersonId={forvalgt} gods={gods} side={opslag} godser={godser} sources={sources} personer={personer} run={run} onAendret={onAendret} onSammenlagt={onSammenlagt} />{ekstra}<UgemtDialog /></>);

const noegler = () => ugemteFormularer().map((f) => f.noegle);
const gemKnap = () => screen.getByRole<HTMLButtonElement>('button', { name: 'Gem navn og art' });
const felt = (id: string) => document.getElementById(id) as HTMLInputElement;
const skriv = (id: string, v: string) => fireEvent.change(felt(id), { target: { value: v } });
const klik = (navn: string | RegExp) => fireEvent.click(screen.getByRole('button', { name: navn }));
function udsat<T>() {
  let loes!: (v: T) => void;
  const loefte = new Promise<T>((a) => { loes = a; });
  return { loefte, loes };
}
beforeEach(() => { vi.clearAllMocks(); run.mockReset().mockResolvedValue({ dryRun: false }); });
afterEach(() => { cleanup(); expect(ugemteFormularer()).toEqual([]); });

const udfyldHoererUnder = () => { skriv('hu-modpart--1', '-9'); skriv('hu-kilde--1', '3'); skriv('hu-citat--1', 'opdigtet ordlyd'); };
const udfyldEjer = () => { skriv('te-person--1', 'anna'); klik(/^Anna Eksempel/); skriv('te-kilde--1', '3'); skriv('te-citat--1', 'opdigtet ordlyd'); };

// #749: redaktøren kom fra en persons side, så »Tilføj ejer« åbner med personen valgt.
describe('tilføj ejer med forvalgt person', () => {
  const aabn = () => render(side(A, 'estate', null, '-70'));
  const valgt = () => screen.queryByText(/Valgt:/)?.textContent ?? '';

  test('forvalget er udgangspunktet, ikke en ændring; et ryddet forvalg er heller ikke noget at miste', () => {
    aabn();
    expect(valgt()).toContain('Anna Eksempel');
    expect(noegler()).toEqual([]);
    skriv('te-person--1', 'An');
    expect(valgt()).toBe('');
    expect(noegler()).toEqual([]);
    klik(/^Anna Eksempel/);
    expect(noegler()).toEqual([]);
    skriv('te-person--1', 'bo');
    klik(/^Bo Eksempel/);
    expect(noegler()).toEqual(['gods:-1:ejer']);
  });

  test('skrevet tekst nævnes sammen med den forvalgte person', () => {
    aabn();
    skriv('te-citat--1', 'opdigtet ordlyd');
    expect(ugemteLinjer('gods:-1:ejer')).toEqual(['Gods: ny ejer: Anna Eksempel · opdigtet ordlyd']);
  });

  test('øvelse og fejl beholder person og tekst; et gemt ejerforhold tømmer formularen og vender ikke tilbage til forvalget', async () => {
    aabn();
    skriv('te-kilde--1', '3'); skriv('te-citat--1', 'opdigtet ordlyd');
    for (const res of [{ dryRun: true }, undefined]) {
      run.mockResolvedValueOnce(res);
      await act(async () => { klik('Tilføj ejer'); });
      expect(valgt()).toContain('Anna Eksempel');
      expect(felt('te-citat--1').value).toBe('opdigtet ordlyd');
      expect(noegler()).toEqual(['gods:-1:ejer']);
    }
    await act(async () => { klik('Tilføj ejer'); });
    expect(valgt()).toBe('');
    expect(felt('te-person--1').value).toBe('');
    expect(felt('te-citat--1').value).toBe('');
    expect(noegler()).toEqual([]);
  });
});

test('hører under: kilden bliver stående efter et gem, og at rydde den er ikke en ugemt ændring', async () => {
  render(side());
  udfyldHoererUnder();
  await act(async () => { klik('Sæt under majorat'); });
  expect(felt('hu-kilde--1').value).toBe('3');
  skriv('hu-kilde--1', '');
  expect(noegler()).toEqual([]);
  skriv('hu-citat--1', 'ny ordlyd');
  expect(noegler()).toEqual(['gods:-1:hoerer-under']);
});

describe.each([
  { form: 'navn og art', noegle: 'gods:-1:navn', navn: 'Gods: navn og art', id: 'gods-navn--1', udfyld: () => skriv('gods-navn--1', 'Nyt eksempel'), gem: 'Gem navn og art', bagefter: 'Nyt eksempel' },
  { form: 'hører under', noegle: 'gods:-1:hoerer-under', navn: 'Gods: hører under', id: 'hu-citat--1', udfyld: udfyldHoererUnder, gem: 'Sæt under majorat', bagefter: '' },
  { form: 'tilføj ejer', noegle: 'gods:-1:ejer', navn: 'Gods: ny ejer', id: 'te-citat--1', udfyld: udfyldEjer, gem: 'Tilføj ejer', bagefter: '' },
])('$form', ({ noegle, navn, id, udfyld, gem, bagefter }) => {
  test('åbn → ingen; skriv → navnet; tilbage → ingen; øvelse og fejl → stadig; låst under gem; gemt → ingen', async () => {
    render(side());
    expect(noegler()).toEqual([]);
    const foer = felt(id).value;
    skriv(id, 'x');
    expect(ugemteFormularer()).toEqual([{ noegle, navn }]);
    skriv(id, foer);
    expect(noegler()).toEqual([]);
    udfyld();
    for (const res of [{ dryRun: true }, undefined]) {
      run.mockResolvedValueOnce(res);
      await act(async () => { klik(gem); });
      expect(noegler()).toEqual([noegle]);
      expect(felt(id).matches(':disabled')).toBe(false);
    }
    const svar = udsat<{ dryRun: boolean }>();
    run.mockReturnValueOnce(svar.loefte);
    klik(gem);
    expect(felt(id).matches(':disabled')).toBe(true);
    expect(noegler()).toEqual([noegle]);
    const kald = run.mock.calls.length;
    klik(gem);
    expect(run).toHaveBeenCalledTimes(kald);
    await act(async () => { svar.loes({ dryRun: false }); });
    expect(noegler()).toEqual([]);
    expect(felt(id).value).toBe(bagefter);
    expect(onAendret).toHaveBeenCalledTimes(1);
  });

  test('et sent svar rører ikke det næste gods', async () => {
    const { rerender } = render(side());
    udfyld();
    const svar = udsat<{ dryRun: boolean }>();
    run.mockReturnValueOnce(svar.loefte);
    klik(gem);
    rerender(side({ id: '-2', navn: 'Eksempelgaard', slags: 'gård' }));
    expect(noegler()).toEqual([]);
    skriv('gods-navn--2', 'Påbegyndt');
    await act(async () => { svar.loes({ dryRun: false }); });
    expect(felt('gods-navn--2').value).toBe('Påbegyndt');
    expect(noegler()).toEqual(['gods:-2:navn']);
  });
});

describe('navn og art følger data', () => {
  test('det gemte navn bliver stående, indtil listen er hentet igen; Gem er spærret', async () => {
    const { rerender } = render(side());
    skriv('gods-navn--1', 'Nyt eksempel');
    await act(async () => { klik('Gem navn og art'); });
    rerender(side()); // stadig de gamle data
    expect(felt('gods-navn--1').value).toBe('Nyt eksempel');
    expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Gem navn og art' }).disabled).toBe(true);
    expect(onAendret).toHaveBeenCalledWith({ navn: 'Nyt eksempel', slags: 'gård' });
  });
  test('en urørt formular overtager et nyt navn; en ændret beholder teksten', () => {
    const { rerender } = render(side());
    rerender(side({ ...A, navn: 'Rettet andetsteds' }));
    expect(felt('gods-navn--1').value).toBe('Rettet andetsteds');
    expect(noegler()).toEqual([]);
    skriv('gods-navn--1', 'Min tekst');
    rerender(side({ ...A, navn: 'Rettet igen' }));
    expect(felt('gods-navn--1').value).toBe('Min tekst');
    expect(noegler()).toEqual(['gods:-1:navn']);
    expect(screen.getByText(/Ændret imens/).textContent).toContain('Rettet igen');
    expect(gemKnap().disabled).toBe(true);
  });
  test('et gemt navn, der fortrydes, gemmes ikke igen sammen med en ny art', async () => {
    const { rerender } = render(side());
    skriv('gods-navn--1', 'Nyt eksempel');
    await act(async () => { klik('Gem navn og art'); });
    rerender(side({ ...A, navn: 'Nyt eksempel' }));
    skriv('gods-art--1', 'byejendom');
    rerender(side()); // navnet er fortrudt i Historik
    expect(felt('gods-navn--1').value).toBe('Eksempelgård');
    expect(felt('gods-art--1').value).toBe('byejendom');
    expect(screen.queryByText(/Ændret imens/)).toBeNull();
    await act(async () => { klik('Gem navn og art'); });
    expect(run.mock.lastCall![0]).toMatchObject({ payload: { navn: 'Eksempelgård', slags: 'byejendom' } });
  });
  test('navn eller art ændret begge steder: Gem er spærret, til der er valgt ved feltet', () => {
    const { rerender } = render(side());
    skriv('gods-navn--1', 'Min tekst');
    skriv('gods-art--1', 'byejendom');
    rerender(side({ ...A, navn: 'Rettet andetsteds', slags: 'ikke_gods' }));
    expect(screen.getAllByText(/Ændret imens/).map((e) => e.textContent)).toEqual([expect.stringContaining('Rettet andetsteds'), expect.stringContaining('Ikke et gods')]);
    const valg = (navn: string, nr: number) => fireEvent.click(screen.getAllByRole('button', { name: navn })[nr]);
    valg('Behold min', 0);
    expect(gemKnap().disabled).toBe(true);
    valg('Brug den nye', 0);
    expect(felt('gods-navn--1').value).toBe('Min tekst');
    expect(felt('gods-art--1').value).toBe('ikke_gods');
    expect(gemKnap().disabled).toBe(false);
    rerender(side({ ...A, navn: 'Rettet igen', slags: 'ikke_gods' }));
    expect(gemKnap().disabled).toBe(true);
    rerender(side({ ...A, navn: 'Min tekst', slags: 'ikke_gods' })); // nu er de enige
    expect(screen.queryByText(/Ændret imens/)).toBeNull();
    expect(noegler()).toEqual([]);
  });
  test('kun mellemrum om navnet er ikke en ændring', () => {
    render(side());
    skriv('gods-navn--1', ' Eksempelgård ');
    expect(noegler()).toEqual([]);
  });
});

test('søgetekst alene er ikke ugemt: hverken personen eller godset er valgt', () => {
  render(side());
  skriv('te-person--1', 'anna');
  skriv('sl-soeg--1', 'eks');
  expect(noegler()).toEqual([]);
});

test('skifter arten, så formularen ikke længere passer, bliver ugemt tekst stående, men kan ikke gemmes', () => {
  const { rerender } = render(side());
  udfyldHoererUnder();
  skriv('te-citat--1', 'om ejeren');
  rerender(side({ ...A, slags: 'ikke_gods' }));
  expect(felt('hu-citat--1').value).toBe('opdigtet ordlyd');
  expect(felt('te-citat--1').value).toBe('om ejeren');
  expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Sæt under majorat' }).disabled).toBe(true);
  expect(screen.getAllByText(/Godsets art er ændret/)).toHaveLength(2);
  skriv('te-citat--1', '');
  expect(felt('te-citat--1')).toBeNull();
});

describe('læg sammen', () => {
  const vaelg = () => { skriv('sl-soeg--1', 'eksempelga'); klik(/^Eksempelgaard/); };

  test('et valgt mål er ugemt; »Fortryd valget« kasserer det uden spørgsmål', () => {
    render(side());
    vaelg();
    expect(ugemteFormularer()).toEqual([{ noegle: 'sammenlaeg-gods:-1', navn: 'Læg godser sammen' }]);
    klik('Fortryd valget');
    expect(noegler()).toEqual([]);
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  test('advarslen nævner al anden ugemt tekst; den går først tabt, når sammenlægningen er gemt', async () => {
    const kasseret = vi.fn();
    const { rerender } = render(side(A, 'estate', <Andet kasseret={kasseret} />));
    skriv('gods-navn--1', 'Påbegyndt navn');
    vaelg();
    expect(screen.getByRole('alert').textContent).toContain('Påbegyndt navn');
    expect(screen.getByRole('alert').textContent).toContain('Opdigtet titel');
    run.mockResolvedValueOnce({ dryRun: true });
    await act(async () => { klik('Læg sammen'); });
    expect(felt('gods-navn--1').value).toBe('Påbegyndt navn');
    expect(kasseret).not.toHaveBeenCalled();
    const svar = udsat<{ dryRun: boolean }>();
    run.mockReturnValueOnce(svar.loefte);
    klik('Læg sammen');
    expect(felt('gods-navn--1').matches(':disabled')).toBe(true); // intet kan skrives imens
    expect(felt('te-citat--1').matches(':disabled')).toBe(true);
    await act(async () => { svar.loes({ dryRun: false }); });
    expect(kasseret).toHaveBeenCalledTimes(1);
    expect(onAendret).toHaveBeenCalledTimes(1);
    expect(onSammenlagt).toHaveBeenCalledExactlyOnceWith('-2');
    rerender(side());
    expect(noegler()).toEqual([]);
  });

  test('tekst skrevet efter valget vises først, før der sendes', async () => {
    render(side());
    vaelg();
    skriv('gods-navn--1', 'Skrevet bagefter');
    await act(async () => { klik('Læg sammen'); });
    expect(run).not.toHaveBeenCalled();
    expect(screen.getByRole('alert').textContent).toContain('Skrevet bagefter');
    await act(async () => { klik('Læg sammen'); });
    expect(run).toHaveBeenCalledTimes(1);
  });

  test('er redaktøren gået videre, åbnes det beholdte gods ikke, og den nye sides tekst står', async () => {
    const { rerender } = render(side());
    vaelg();
    const svar = udsat<{ dryRun: boolean }>();
    run.mockReturnValueOnce(svar.loefte);
    klik('Læg sammen');
    rerender(side({ id: '-9', navn: 'Grevskabet Eksempel', slags: 'grevskab' }));
    skriv('gods-navn--9', 'Påbegyndt');
    await act(async () => { svar.loes({ dryRun: false }); });
    expect(onAendret).toHaveBeenCalledTimes(1); // listerne hentes stadig igen
    expect(onSammenlagt).not.toHaveBeenCalled();
    expect(felt('gods-navn--9').value).toBe('Påbegyndt');
  });
});

describe('våbnets »Erstatter …«', () => {
  const data = {
    slaegter: [{ id: '-2', navn: 'Eksempelslægten' }], linjer: [{ id: '-4', navn: 'Nordre gren', kode: null, slaegtId: '-2' }, { id: '-5', navn: 'Søndre gren', kode: null, slaegtId: '-2' }],
    koblinger: [{ ejerType: 'lineage' as const, ejerId: '-4', vaabenId: '-8' }],
  };
  const boks = (navn: string) => fireEvent.click(screen.getByRole('checkbox', { name: navn }));
  const venter = () => screen.queryByText('Erstatter Nordre grens nuværende våben');
  const onSaet = vi.fn();
  const vis = () => render(<><VaabenEjere vaabenId="-9" data={data} onSaet={onSaet} /><UgemtDialog /></>);
  beforeEach(() => { onSaet.mockReset().mockResolvedValue(true); });

  test('en åben bekræftelse er ugemt; øvelse og fejl lader den stå; gemt og Annullér lukker den', async () => {
    vis();
    expect(noegler()).toEqual([]);
    boks('Nordre gren');
    expect(ugemteFormularer()).toEqual([{ noegle: 'vaaben:-9', navn: 'Våben for Nordre gren' }]);
    klik('Annullér');
    expect(noegler()).toEqual([]);
    boks('Nordre gren');
    onSaet.mockResolvedValueOnce(false);
    await act(async () => { klik('Bekræft'); });
    expect(venter()).toBeTruthy();
    expect(noegler()).toEqual(['vaaben:-9']);
    const svar = udsat<boolean>();
    onSaet.mockReturnValueOnce(svar.loefte);
    klik('Bekræft');
    expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Bekræft' }).disabled).toBe(true);
    expect(screen.getByRole<HTMLButtonElement>('button', { name: 'Annullér' }).disabled).toBe(true);
    await act(async () => { svar.loes(true); });
    expect(venter()).toBeNull();
    expect(noegler()).toEqual([]);
  });

  test('et nyt klik på samme ejer ignoreres: ingen spørgsmål, og bekræftelsen bliver stående (M5)', () => {
    vis();
    boks('Nordre gren');
    boks('Nordre gren');
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(venter()).toBeTruthy();
    expect(onSaet).not.toHaveBeenCalled();
  });

  test('et klik på en anden ejer spørger, før den åbne bekræftelse kasseres, og sender intet imens', async () => {
    vis();
    boks('Nordre gren');
    boks('Søndre gren');
    const d = await screen.findByRole('dialog', { name: 'Du har ugemte ændringer' });
    expect(onSaet).not.toHaveBeenCalled();
    fireEvent.click(within(d).getByRole('button', { name: 'Bliv' }));
    expect(venter()).toBeTruthy();
    boks('Søndre gren');
    await act(async () => { klik('Forlad uden at gemme'); });
    expect(venter()).toBeNull();
    await waitFor(() => expect(onSaet).toHaveBeenCalledExactlyOnceWith('lineage', '-5', '-9'));
  });
});
