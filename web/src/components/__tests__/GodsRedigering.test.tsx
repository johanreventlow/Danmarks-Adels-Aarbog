// @vitest-environment jsdom
// #555 / #554 trin 2: godsredigeringen sender de rigtige ændringer gennem `run`, kræver kilde og bogens ordlyd for
// »hører under«, beder om bekræftelse før en sammenlægning og genindlæser kun efter en LIVE-ændring.
// Eksempeldata er opdigtede.
import { act, fireEvent, render, screen, within } from '@testing-library/react';
import { useState } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { GodsRedigering } from '../GodsRedigering';
import { UgemtDialog } from '../UgemtDialog';
import type { EntityRecord, GodsEjerforhold, SourceRow } from '../../data/redaktionRead';
import { ugemteFormularer } from '../../data/ugemt';

vi.mock('../../supabase', () => ({ supabase: { rpc: vi.fn(), from: vi.fn(), auth: { onAuthStateChange: vi.fn() } } }));
const hentEjere = vi.hoisted(() => vi.fn());
vi.mock('../../data/redaktionRead', async (io) => ({
  ...(await io<typeof import('../../data/redaktionRead')>()),
  fetchGodsEjerforhold: hentEjere,
}));

const godser: EntityRecord[] = [
  { id: '1', label: 'Prøvegård', sub: 'gård', badge: '⌂', slags: 'gård' },
  { id: '2', label: 'Prøvegaard', sub: 'gård', badge: '⌂', slags: 'gård' },
  { id: '3', label: 'Andengård', sub: 'gård', badge: '⌂', slags: 'gård' },
  { id: '9', label: 'Grevskabet Prøvested', sub: 'grevskab', badge: '⚜', slags: 'grevskab' },
  { id: '10', label: 'Ikke-et-gods', sub: 'ikke_gods', badge: '⌂', slags: 'ikke_gods' },
  { id: '4', label: 'Prøvepalæ', sub: 'byejendom', badge: '⌂', slags: 'byejendom' },
  { id: '5', label: 'Ukendt art', sub: '', badge: '⌂', slags: null },
];
const sources: SourceRow[] = [{ id: 3, titel: 'Prøveårbogen', udgave: 'Prøveudgave 1900', slags: 'DAA-udgave', aar: 1900 }];

const run = vi.fn();
const onAendret = vi.fn();
const onSammenlagt = vi.fn();
const personer = [
  { id: '70', navn: 'Anna Prøvesen', aar: '1750-1810' },
  { id: '71', navn: 'Annelise Testesen', aar: '' },
  { id: '72', navn: 'Bo Eksempel', aar: '1760-1820' },
];
const setup = (gods: { id: string; navn: string | null; slags: string | null } = { id: '1', navn: 'Prøvegård', slags: 'gård' }, side: 'estate' | 'majorat' = 'estate') =>
  render(<GodsRedigering gods={gods} side={side} godser={godser} sources={sources} personer={personer} run={run} onAendret={onAendret} onSammenlagt={onSammenlagt} />);

beforeEach(() => { vi.clearAllMocks(); run.mockResolvedValue({ dryRun: false }); hentEjere.mockResolvedValue([]); });

describe('Ejerliste og forvalg (#749)', () => {
  const ejer = (o: Partial<GodsEjerforhold>): GodsEjerforhold =>
    ({ relationId: '1', personId: '70', rolle: 'forpagter', periode: '1780-1800', udgave: 'Prøveudgave 1900', kanRettes: false, spaerretFordi: null, ...o });

  it('forvalgtPersonId giver valgt person ved mount', () => {
    render(<GodsRedigering gods={{ id: '1', navn: 'Prøvegård', slags: 'gård' }} side="estate" godser={godser} sources={sources}
      personer={personer} forvalgtPersonId="72" run={run} onAendret={onAendret} onSammenlagt={onSammenlagt} />);
    expect(screen.getByText(/Valgt:/).textContent).toMatch(/Bo Eksempel.*#72/);
  });

  it('ejerlisten viser #id, navn, år, rolle, periode og udgave, og »—« uden udgave', async () => {
    hentEjere.mockResolvedValue([ejer({}), ejer({ relationId: '2', personId: '72', rolle: 'ejer', periode: null, udgave: null })]);
    setup();
    const links = await screen.findAllByRole('link');
    expect(hentEjere).toHaveBeenCalledWith('1');
    expect(links[0].getAttribute('href')).toBe('/redaktion/person/70');
    const liste = links[0].closest('[data-ejerliste]') as HTMLElement;
    expect(liste.textContent).toMatch(/#70/);
    expect(liste.textContent).toMatch(/Anna Prøvesen/);
    expect(liste.textContent).toMatch(/1750-1810/);
    expect(liste.textContent).toMatch(/Forpagter/);
    expect(liste.textContent).toMatch(/1780-1800/);
    expect(liste.textContent).toMatch(/Prøveudgave 1900/);
    expect(liste.textContent).toMatch(/Udgave: —/);
  });

  it('ikke_gods viser stadig ejerne, men ingen »Tilføj ejer«', async () => {
    hentEjere.mockResolvedValue([ejer({})]);
    setup({ id: '10', navn: 'Ikke-et-gods', slags: 'ikke_gods' });
    const links = await screen.findAllByRole('link');
    expect(links[0].closest('[data-ejerliste]')?.textContent).toMatch(/Anna Prøvesen/);
    expect(screen.queryByRole('button', { name: 'Tilføj ejer' })).toBeNull();
    expect(screen.queryByText('Find person')).toBeNull();
  });

  it('en fejlet hentning viser en fejl, ikke en tom liste', async () => {
    hentEjere.mockRejectedValue(new Error('nede'));
    setup();
    expect(await screen.findByText('Kunne ikke hente ejerne')).toBeTruthy();
    expect(screen.queryByText('Ingen ejere registreret.')).toBeNull();
  });

  it('ny revision genhenter listen', async () => {
    const { rerender } = render(<GodsRedigering gods={{ id: '1', navn: 'Prøvegård', slags: 'gård' }} side="estate" godser={godser}
      sources={sources} personer={personer} revision={0} run={run} onAendret={onAendret} onSammenlagt={onSammenlagt} />);
    await vi.waitFor(() => expect(hentEjere).toHaveBeenCalledTimes(1));
    rerender(<GodsRedigering gods={{ id: '1', navn: 'Prøvegård', slags: 'gård' }} side="estate" godser={godser}
      sources={sources} personer={personer} revision={1} run={run} onAendret={onAendret} onSammenlagt={onSammenlagt} />);
    await vi.waitFor(() => expect(hentEjere).toHaveBeenCalledTimes(2));
  });

  it('onEjerTilfoejet kaldes kun efter en LIVE »Tilføj ejer«, ikke efter dry-run', async () => {
    const tilfoejet = vi.fn();
    const mount = () => render(<GodsRedigering gods={{ id: '1', navn: 'Prøvegård', slags: 'gård' }} side="estate" godser={godser}
      sources={sources} personer={personer} forvalgtPersonId="70" run={run} onAendret={onAendret} onSammenlagt={onSammenlagt}
      onEjerTilfoejet={tilfoejet} />);
    const udfyld = () => {
      fireEvent.change(screen.getByRole('combobox', { name: 'Kilde for ejerforholdet' }), { target: { value: '3' } });
      fireEvent.change(screen.getByRole('textbox', { name: 'Bogens ordlyd for ejerforholdet' }), { target: { value: 'ejer' } });
      fireEvent.click(screen.getByRole('button', { name: 'Tilføj ejer' }));
    };
    run.mockResolvedValue({ dryRun: true });
    const { unmount } = mount();
    udfyld();
    await vi.waitFor(() => expect(run).toHaveBeenCalledTimes(1));
    expect(tilfoejet).not.toHaveBeenCalled();
    unmount();
    run.mockResolvedValue({ dryRun: false });
    mount();
    udfyld();
    await vi.waitFor(() => expect(tilfoejet).toHaveBeenCalledTimes(1));
  });

  it('felterne har entydige tilgængelige navne', () => {
    setup();
    expect(screen.getByRole('textbox', { name: 'Bogens ordlyd for ejerforholdet' })).toBeTruthy();
    expect(screen.getByRole('textbox', { name: 'Bogens ordlyd for hører under' })).toBeTruthy();
    expect(screen.getByRole('combobox', { name: 'Kilde for ejerforholdet' })).toBeTruthy();
    expect(screen.getByRole('combobox', { name: 'Kilde for hører under' })).toBeTruthy();
    expect(screen.getByRole('textbox', { name: 'Periode (som bogen skriver den) for ejerforholdet' })).toBeTruthy();
    expect(screen.getByRole('textbox', { name: 'Periode (som bogen skriver den) for hører under' })).toBeTruthy();
  });
});

describe('Navn og art', () => {
  it('art-vælgeren har »Byejendom«', () => {
    setup();
    const art = screen.getByLabelText('Art') as HTMLSelectElement;
    expect([...art.options].map((o) => o.value)).toEqual(['', 'gård', 'byejendom', 'grevskab', 'baroni', 'stamhus', 'ikke_gods']);
    expect([...art.options].find((o) => o.value === 'byejendom')?.textContent).toBe('Byejendom');
  });

  it('gem er slået fra, indtil noget er ændret, og sender saetEstate', async () => {
    setup();
    const gem = screen.getByRole('button', { name: 'Gem navn og art' }) as HTMLButtonElement;
    expect(gem.disabled).toBe(true);
    fireEvent.change(screen.getByLabelText('Navn'), { target: { value: 'Prøvegaard' } });
    fireEvent.change(screen.getByLabelText('Art'), { target: { value: 'stamhus' } });
    fireEvent.click(gem);
    await vi.waitFor(() => expect(onAendret).toHaveBeenCalled());
    expect(run.mock.calls[0][0]).toMatchObject({ art: 'saetEstate', subjektId: '1', payload: { navn: 'Prøvegaard', slags: 'stamhus' } });
  });

  // #552: databasen afviser et gem, der bygger på forældede data (GODS_AENDRET_IMENS).
  const sendt = (n: number) => (run.mock.calls[n][0] as { payload: { forventet: unknown } }).payload.forventet;
  const gemKnap = () => screen.getByRole('button', { name: 'Gem navn og art' });
  const skrivNavn = (v: string) => fireEvent.change(screen.getByLabelText('Navn'), { target: { value: v } });
  const skrivArt = (v: string) => fireEvent.change(screen.getByLabelText('Art'), { target: { value: v } });
  const faerdig = (n: number) => vi.waitFor(() => expect(onAendret).toHaveBeenCalledTimes(n));

  it('sender det, formularen så, og efter et gem de nu gemte værdier, også før listen er hentet', async () => {
    setup();
    skrivNavn('  Prøvegaard ');
    fireEvent.click(gemKnap());
    await faerdig(1);
    expect(sendt(0)).toEqual({ navn: 'Prøvegård', slags: 'gård' });
    skrivArt('');
    await vi.waitFor(() => expect((gemKnap() as HTMLButtonElement).disabled).toBe(false));
    fireEvent.click(gemKnap());
    await faerdig(2);
    expect(sendt(1)).toEqual({ navn: 'Prøvegaard', slags: 'gård' });
    skrivArt('byejendom');
    await vi.waitFor(() => expect((gemKnap() as HTMLButtonElement).disabled).toBe(false));
    fireEvent.click(gemKnap());
    await faerdig(3);
    expect(sendt(2)).toEqual({ navn: 'Prøvegaard', slags: null });
  });

  it.each([null, ''])('et gods uden navn (%j): feltet er tomt, pladsholderen sendes aldrig, og arten kræver et navn', async (navn) => {
    setup({ id: '5', navn, slags: null });
    expect((screen.getByLabelText('Navn') as HTMLInputElement).value).toBe('');
    expect(screen.getByText(/Godset har intet navn. Databasen kræver et navn/)).toBeTruthy();
    skrivArt('gård');
    expect((gemKnap() as HTMLButtonElement).disabled).toBe(true);
    fireEvent.click(gemKnap());
    expect(run).not.toHaveBeenCalled();
  });

  it('et tomt navn i databasen kan sammenlignes: vagten er slået til', async () => {
    setup({ id: '5', navn: '', slags: null });
    skrivNavn('Eksempelgård');
    fireEvent.click(gemKnap());
    await faerdig(1);
    expect(sendt(0)).toEqual({ navn: '', slags: null });
  });

  it('er navnet NULL i databasen, sendes ingen forventning: den kan ikke sammenlignes', async () => {
    setup({ id: '5', navn: null, slags: null });
    skrivNavn('Eksempelgård');
    fireEvent.click(gemKnap());
    await faerdig(1);
    expect(sendt(0)).toBeUndefined();
  });

  it('konflikt: det indtastede består, fejlen står i formularen, og »Hent igen« viser begge værdier', async () => {
    const tekst = 'Godset er ændret af en anden, siden du åbnede det.';
    run.mockImplementationOnce(async (_c, _t, o?: { onKonflikt?: (t: string) => boolean }) => { o?.onKonflikt?.(tekst); return undefined; });
    const el = (navn: string) => <GodsRedigering gods={{ id: '1', navn, slags: 'gård' }} side="estate" godser={godser} sources={sources}
      personer={personer} run={run} onAendret={onAendret} onSammenlagt={onSammenlagt} />;
    const { rerender } = render(el('Prøvegård'));
    skrivNavn('Mit navn');
    fireEvent.click(gemKnap());
    expect(await screen.findByText(tekst)).toBeTruthy();
    expect((screen.getByLabelText('Navn') as HTMLInputElement).value).toBe('Mit navn');
    fireEvent.click(screen.getByRole('button', { name: 'Hent igen' }));
    expect(onAendret).toHaveBeenCalledWith();
    expect(screen.queryByText(tekst)).toBeNull();
    rerender(el('Andet navn'));
    expect(screen.getByText(/Ændret imens: nu »Andet navn«/)).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Behold min' }));
    fireEvent.click(gemKnap());
    await vi.waitFor(() => expect(run).toHaveBeenCalledTimes(2));
    expect(sendt(1)).toEqual({ navn: 'Andet navn', slags: 'gård' });
  });

  it('genindlæser ikke efter en dry-run', async () => {
    run.mockResolvedValue({ dryRun: true });
    setup();
    fireEvent.change(screen.getByLabelText('Navn'), { target: { value: 'Nyt navn' } });
    fireEvent.click(screen.getByRole('button', { name: 'Gem navn og art' }));
    await vi.waitFor(() => expect(run).toHaveBeenCalled());
    expect(onAendret).not.toHaveBeenCalled();
  });
});

describe('Hører under', () => {
  it('på et gods vælges kun majorater; kilde og ordlyd er påkrævet', async () => {
    setup();
    const valg = screen.getByLabelText('Majorat') as HTMLSelectElement;
    expect([...valg.options].map((o) => o.textContent)).toEqual(['Vælg …', 'Grevskabet Prøvested']);
    const knap = screen.getByRole('button', { name: 'Sæt under majorat' }) as HTMLButtonElement;
    fireEvent.change(valg, { target: { value: '9' } });
    fireEvent.change(screen.getByLabelText('Periode (som bogen skriver den)', { selector: '#hu-periode-1' }), { target: { value: '1700-1800' } });
    expect(knap.disabled).toBe(true);
    fireEvent.change(screen.getByLabelText('Kilde', { selector: '#hu-kilde-1' }), { target: { value: '3' } });
    expect(knap.disabled).toBe(true);
    fireEvent.change(screen.getByLabelText('Bogens ordlyd', { selector: '#hu-citat-1' }), { target: { value: 'under grevskabet' } });
    fireEvent.click(knap);
    await vi.waitFor(() => expect(onAendret).toHaveBeenCalled());
    expect(run.mock.calls[0][0]).toMatchObject({ art: 'hoererUnder', subjektId: '1',
      payload: { gaardId: '1', majoratId: '9', periodeRaw: '1700-1800', sourceId: 3, citat: 'under grevskabet' } });
  });

  it('på et majorat vælges kun gårde og byejendomme (ikke majorater, »ikke et gods« eller ukendt art)', () => {
    setup({ id: '9', navn: 'Grevskabet Prøvested', slags: 'grevskab' }, 'majorat');
    const valg = screen.getByLabelText('Gård eller byejendom') as HTMLSelectElement;
    expect([...valg.options].map((o) => o.textContent)).toEqual(['Vælg …', 'Prøvegård', 'Prøvegaard', 'Andengård', 'Prøvepalæ']);
    expect(screen.getByRole('button', { name: 'Tilføj gård eller byejendom' })).toBeTruthy();
  });

  it('en byejendoms side kan sættes under et majorat', () => {
    setup({ id: '4', navn: 'Prøvepalæ', slags: 'byejendom' }, 'estate');
    expect(screen.getByText('Sæt under et majorat')).toBeTruthy();
    const valg = screen.getByLabelText('Majorat') as HTMLSelectElement;
    expect([...valg.options].map((o) => o.textContent)).toEqual(['Vælg …', 'Grevskabet Prøvested']);
  });

  it('vises ikke for et gods med ukendt art (databasen afviser det)', () => {
    setup({ id: '5', navn: 'Ukendt art', slags: null }, 'estate');
    expect(screen.queryByText('Sæt under et majorat')).toBeNull();
  });

  it('vises ikke for et majorat set som gods', () => {
    setup({ id: '9', navn: 'Grevskabet Prøvested', slags: 'grevskab' }, 'estate');
    expect(screen.queryByText('Sæt under et majorat')).toBeNull();
  });
});

describe('Tilføj ejer', () => {
  const knapNavn = 'Tilføj ejer';
  const find = (soeg: string) => fireEvent.change(screen.getByLabelText('Find person'), { target: { value: soeg } });

  it('kræver person, rolle, kilde og bogens ordlyd, og sender tilfoejEjerforhold', async () => {
    setup();
    const knap = screen.getByRole('button', { name: knapNavn }) as HTMLButtonElement;
    expect((screen.getByLabelText('Rolle') as HTMLSelectElement).value).toBe('ejer');
    expect([...(screen.getByLabelText('Rolle') as HTMLSelectElement).options].map((o) => o.value))
      .toEqual(['ejer', 'medejer', 'panthaver', 'forpagter', 'lejer']);
    expect(knap.disabled).toBe(true);
    find('anna');
    fireEvent.click(screen.getByRole('button', { name: /^Anna Prøvesen/ }));
    expect(knap.disabled).toBe(true);
    fireEvent.change(screen.getByLabelText('Rolle'), { target: { value: 'medejer' } });
    fireEvent.change(screen.getByLabelText('Periode (som bogen skriver den)', { selector: '#te-periode-1' }), { target: { value: '1780-1800' } });
    fireEvent.change(screen.getByLabelText('Kilde', { selector: '#te-kilde-1' }), { target: { value: '3' } });
    expect(knap.disabled).toBe(true);
    fireEvent.change(screen.getByLabelText('Trykt side'), { target: { value: '55' } });
    fireEvent.change(screen.getByLabelText('Bogens ordlyd', { selector: '#te-citat-1' }), { target: { value: 'medejer af gården' } });
    expect(knap.disabled).toBe(false);
    fireEvent.click(knap);
    await vi.waitFor(() => expect(onAendret).toHaveBeenCalled());
    expect(run.mock.calls[0][0]).toMatchObject({ art: 'tilfoejEjerforhold', subjektType: 'estate', subjektId: '1',
      payload: { personId: '70', rolle: 'medejer', periodeRaw: '1780-1800', sourceId: 3, sideTrykt: '55', citat: 'medejer af gården' } });
    // Formularen ryddes efter en LIVE-ændring.
    expect((screen.getByLabelText('Find person') as HTMLInputElement).value).toBe('');
    expect((screen.getByLabelText('Bogens ordlyd', { selector: '#te-citat-1' }) as HTMLInputElement).value).toBe('');
    expect((screen.getByLabelText('Rolle') as HTMLSelectElement).value).toBe('ejer');
  });

  it('personsøgningen kræver to bogstaver, viser navn og år og højst 12 forslag', () => {
    setup();
    find('a');
    expect(screen.queryByRole('button', { name: /^Anna/ })).toBeNull();
    find('an');
    expect(screen.getByRole('button', { name: /^Anna Prøvesen.*1750-1810/ })).toBeTruthy();
    expect(screen.getByRole('button', { name: /^Annelise Testesen/ })).toBeTruthy();
    expect(screen.queryByRole('button', { name: /^Bo Eksempel/ })).toBeNull();
  });

  it('viser #id og mærke for nulevende og private personer i forslag og i »Valgt«', () => {
    const med = [
      { id: '201', navn: 'Dorte Eksempelsen', aar: '1980-', levende: true, privat: false },
      { id: '202', navn: 'Dorte Eksempelsen', aar: '1900-1960', levende: false, privat: true },
      { id: '203', navn: 'Dorte Eksempelsen', aar: '1850-1910', levende: false, privat: false },
    ];
    render(<GodsRedigering gods={{ id: '1', navn: 'Prøvegård', slags: 'gård' }} side="estate" godser={godser} sources={sources}
      personer={med} run={run} onAendret={onAendret} onSammenlagt={onSammenlagt} />);
    fireEvent.change(screen.getByLabelText('Find person'), { target: { value: 'dorte' } });
    expect(screen.getByRole('button', { name: /#201.*nulevende/ })).toBeTruthy();
    expect(screen.getByRole('button', { name: /#202.*privat/ })).toBeTruthy();
    const ren = screen.getByRole('button', { name: /#203/ });
    expect(ren.textContent).not.toMatch(/nulevende|privat/);
    fireEvent.click(screen.getByRole('button', { name: /#201/ }));
    expect(screen.getByText(/Valgt:/).textContent).toMatch(/#201.*nulevende/);
  });

  it('begrænser forslagene til 12', () => {
    const mange = Array.from({ length: 20 }, (_, i) => ({ id: String(100 + i), navn: `Zacharias Nr${i}`, aar: '' }));
    render(<GodsRedigering gods={{ id: '1', navn: 'Prøvegård', slags: 'gård' }} side="estate" godser={godser} sources={sources}
      personer={mange} run={run} onAendret={onAendret} onSammenlagt={onSammenlagt} />);
    fireEvent.change(screen.getByLabelText('Find person'), { target: { value: 'zach' } });
    expect(screen.getAllByRole('button', { name: /^Zacharias/ })).toHaveLength(12);
  });

  it('vises også på majoratsiden og for en byejendom, men ikke for ikke_gods', () => {
    const { unmount } = setup({ id: '9', navn: 'Grevskabet Prøvested', slags: 'grevskab' }, 'majorat');
    expect(screen.getByRole('button', { name: knapNavn })).toBeTruthy();
    unmount();
    const b = setup({ id: '4', navn: 'Prøvepalæ', slags: 'byejendom' }, 'estate');
    expect(screen.getByRole('button', { name: knapNavn })).toBeTruthy();
    b.unmount();
    setup({ id: '10', navn: 'Ikke-et-gods', slags: 'ikke_gods' }, 'estate');
    expect(screen.queryByRole('button', { name: knapNavn })).toBeNull();
  });

  it('rydder ikke formularen efter en dry-run', async () => {
    run.mockResolvedValue({ dryRun: true });
    setup();
    find('anna');
    fireEvent.click(screen.getByRole('button', { name: /^Anna Prøvesen/ }));
    fireEvent.change(screen.getByLabelText('Kilde', { selector: '#te-kilde-1' }), { target: { value: '3' } });
    fireEvent.change(screen.getByLabelText('Bogens ordlyd', { selector: '#te-citat-1' }), { target: { value: 'ejer' } });
    fireEvent.click(screen.getByRole('button', { name: knapNavn }));
    await vi.waitFor(() => expect(run).toHaveBeenCalled());
    expect(onAendret).not.toHaveBeenCalled();
    expect((screen.getByLabelText('Bogens ordlyd', { selector: '#te-citat-1' }) as HTMLInputElement).value).toBe('ejer');
  });
});

describe('Læg sammen', () => {
  it('kræver bekræftelse, siger hvad der sker, og går til det beholdte gods efter LIVE', async () => {
    setup();
    fireEvent.change(screen.getByLabelText('Find det gods, »Prøvegård« skal lægges ind i'), { target: { value: 'prøveg' } });
    // Godset selv står ikke blandt kandidaterne.
    expect(screen.queryByRole('button', { name: /^Prøvegård/ })).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: /^Prøvegaard/ }));
    expect(run).not.toHaveBeenCalled();
    expect(screen.getByRole('alert').textContent).toMatch(/»Prøvegård« lægges ind i »Prøvegaard«.*forsvinder fra listen.*kan fortrydes/);
    fireEvent.click(screen.getByRole('button', { name: 'Læg sammen' }));
    await vi.waitFor(() => expect(onSammenlagt).toHaveBeenCalledWith('2'));
    expect(run.mock.calls[0][0]).toMatchObject({ art: 'sammenlaegEstate', subjektId: '1', payload: { tilId: '2' } });
  });

  it('»Fortryd valget« sender intet', () => {
    setup();
    fireEvent.change(screen.getByLabelText('Find det gods, »Prøvegård« skal lægges ind i'), { target: { value: 'ande' } });
    fireEvent.click(screen.getByRole('button', { name: /^Andengård/ }));
    fireEvent.click(screen.getByRole('button', { name: 'Fortryd valget' }));
    expect(screen.queryByRole('alert')).toBeNull();
    expect(run).not.toHaveBeenCalled();
  });
});

describe('Ret en ejer fra godsets side (2e, #552)', () => {
  const ejer = (o: Partial<GodsEjerforhold> = {}): GodsEjerforhold => ({ relationId: '900402', personId: '70', rolle: 'ejer', periode: '1780-1800',
    udgave: 'Prøveudgave 1900', kanRettes: true, spaerretFordi: null, ...o });
  // Som i appen: en ændring får revisionen til at skifte, og listen hentes igen.
  function Side({ slags = 'gård', folk = personer }: { slags?: string; folk?: typeof personer }) {
    const [revision, setRevision] = useState(0);
    return <GodsRedigering gods={{ id: '1', navn: 'Prøvegård', slags }} side="estate" godser={godser} sources={sources} personer={folk}
      revision={revision} run={run} onAendret={() => { onAendret(); setRevision((v) => v + 1); }} onSammenlagt={onSammenlagt} />;
  }
  afterEach(() => { delete (Element.prototype as { scrollIntoView?: unknown }).scrollIntoView; });
  const form = () => screen.getByRole('group', { name: 'Ret ejerforholdet for Anna Prøvesen' });
  const periode = () => within(form()).getByLabelText('Periode, som bogen skriver den (valgfri)') as HTMLInputElement;
  const gemKnap = () => within(form()).getByRole('button', { name: 'Gem' });
  const klikGem = () => act(async () => { fireEvent.click(gemKnap()); });
  const aabn = async () => {
    fireEvent.click(await screen.findByRole('button', { name: 'Ret Anna Prøvesen' }));
    return form();
  };

  it('ret_sender_relation: ét retEjerforhold med relationen, rollen og perioden', async () => {
    hentEjere.mockResolvedValue([ejer()]);
    render(<Side />);
    await aabn();
    expect((within(form()).getByLabelText('Rolle') as HTMLSelectElement).value).toBe('ejer');
    expect(periode().value).toBe('1780-1800');
    expect(gemKnap().getAttribute('aria-disabled')).toBe('true');
    fireEvent.change(within(form()).getByLabelText('Rolle'), { target: { value: 'medejer' } });
    fireEvent.change(periode(), { target: { value: '1781-1800' } });
    await klikGem();
    expect(run).toHaveBeenCalledTimes(1);
    expect(run.mock.calls[0][0]).toEqual({ art: 'retEjerforhold', subjektType: 'person', subjektId: '70', relationId: '900402',
      payload: { rolle: 'medejer', periodeRaw: '1781-1800' } });
    expect(run.mock.calls[0][1]).toBe('Ret ejerforhold');
  });

  it('kun_laesefejl_staar_der', async () => {
    hentEjere.mockResolvedValue([ejer()]);
    render(<Side />);
    await aabn();
    expect(within(form()).getByText('Her kan kun læsefejl rettes.')).toBeTruthy();
    expect(within(form()).getByText('Retter vores afskrift, så den svarer til den trykte bog. Kilden er den samme.')).toBeTruthy();
  });

  it.each([
    ['uden_kilde_forklares', 'Ejerforholdet har ingen kilde. Fjern det, og tilføj det igen med kilde.'],
    ['to_kilder_forklares', 'Ejerforholdet har flere kilder og kan ikke rettes her.'],
    ['uafklaret_forklares', 'Ejerforholdet er ikke afklaret og kan ikke rettes her.'],
    ['ikke_gods_forklares', 'Rettes ikke, fordi det er markeret som ikke et gods.'],
  ])('%s: grunden står ved rækken, og der er ingen »Ret«', async (_navn, grund) => {
    hentEjere.mockResolvedValue([ejer({ kanRettes: false, spaerretFordi: grund })]);
    render(<Side />);
    expect(await screen.findByText(grund)).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Ret Anna Prøvesen' })).toBeNull();
  });

  it.each([
    ['rollen', { rolle: 'lejer' }],
    ['perioden', { periode: '1790' }],
    ['muligheden for at rette', { kanRettes: false, spaerretFordi: 'Ejerforholdet har flere kilder og kan ikke rettes her.' }],
  ])('forhold_aendret_imens (%s): intet sendes, listen hentes igen, og det skrevne står', async (_hvad, andet) => {
    hentEjere.mockResolvedValueOnce([ejer()]).mockResolvedValue([ejer(andet)]);
    render(<Side />);
    await aabn();
    fireEvent.change(periode(), { target: { value: '1781-1800' } });
    await klikGem();
    expect(run).not.toHaveBeenCalled();
    expect(onAendret).toHaveBeenCalledTimes(1);
    expect(form().textContent).toContain('Ejerforholdet er ændret imens. Siden er hentet igen, så se på den, før du retter.');
    // Kan forholdet stadig rettes, står det skrevne i feltet, og et urørt felt følger med; ellers står det som tekst.
    if ('kanRettes' in andet) expect(form().textContent).toContain('Det, du skrev: ejer, 1781-1800');
    else {
      expect(periode().value).toBe('1781-1800');
      expect((within(form()).getByLabelText('Rolle') as HTMLSelectElement).value).toBe('rolle' in andet ? 'lejer' : 'ejer');
    }
  });

  it('gentjekket fejler: intet sendes, og det skrevne står', async () => {
    hentEjere.mockResolvedValueOnce([ejer()]).mockRejectedValue(new Error('nede'));
    render(<Side />);
    await aabn();
    fireEvent.change(periode(), { target: { value: '1781-1800' } });
    await klikGem();
    expect(run).not.toHaveBeenCalled();
    expect(form().textContent).toContain('så intet er sendt.');
    expect(periode().value).toBe('1781-1800');
  });

  it('fejler genhentningen af listen, forsvinder det skrevne ikke', async () => {
    hentEjere.mockResolvedValueOnce([ejer()]).mockResolvedValueOnce([ejer({ rolle: 'lejer' })]).mockRejectedValue(new Error('nede'));
    render(<Side />);
    await aabn();
    fireEvent.change(periode(), { target: { value: '1781-1800' } });
    await klikGem();
    expect(await screen.findByText('Kunne ikke hente ejerne')).toBeTruthy();
    expect(form().textContent).toContain('Det, du skrev:');
    expect(form().textContent).toContain('1781-1800');
  });

  it('liste_genhentes: efter et gemt kald lukker formularen, og listen viser det nye', async () => {
    hentEjere.mockResolvedValueOnce([ejer()]).mockResolvedValueOnce([ejer()]).mockResolvedValue([ejer({ periode: '1781-1800' })]);
    render(<Side />);
    await aabn();
    fireEvent.change(periode(), { target: { value: '1781-1800' } });
    await klikGem();
    expect(onAendret).toHaveBeenCalledTimes(1);
    expect(screen.queryByRole('group', { name: 'Ret ejerforholdet for Anna Prøvesen' })).toBeNull();
    expect(await screen.findByText(/Ejer · 1781-1800/)).toBeTruthy();
    expect(ugemteFormularer()).toEqual([]);
  });

  it('øvetilstand: formularen bliver stående, og intet hentes igen', async () => {
    run.mockResolvedValue({ dryRun: true });
    hentEjere.mockResolvedValue([ejer()]);
    render(<Side />);
    await aabn();
    fireEvent.change(periode(), { target: { value: '1781-1800' } });
    await klikGem();
    expect(periode().value).toBe('1781-1800');
    expect(onAendret).not.toHaveBeenCalled();
  });

  it('ugemt_advarsel: ændringen meldes ugemt, og »Annullér« spørger, før den kasseres', async () => {
    hentEjere.mockResolvedValue([ejer()]);
    render(<><Side /><UgemtDialog /></>);
    await aabn();
    fireEvent.change(periode(), { target: { value: '1781-1800' } });
    expect(ugemteFormularer()).toEqual([{ noegle: 'gods:1:ejerforhold:900402', navn: 'Ejerforholdet for Anna Prøvesen' }]);
    fireEvent.click(within(form()).getByRole('button', { name: 'Annullér' }));
    expect(screen.getByRole('dialog')).toBeTruthy();
    expect(form()).toBeTruthy();
  });

  const to = () => [ejer(), ejer({ relationId: '900403', personId: '71', periode: '1800-1810' })];
  const andenKnap = () => screen.getAllByRole('button', { name: /^Ret / }).find((b) => b.textContent === 'Ret')!;

  it('fokus går ind i formularen, som rulles frem, og tilbage til »Ret« ved lukning', async () => {
    const rul = vi.fn();
    Element.prototype.scrollIntoView = rul;
    hentEjere.mockResolvedValue([ejer()]);
    render(<Side />);
    await aabn();
    expect(document.activeElement).toBe(within(form()).getByLabelText('Rolle'));
    expect(rul).toHaveBeenCalledWith({ block: 'nearest' });
    fireEvent.click(within(form()).getByRole('button', { name: 'Annullér' }));
    expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Ret Anna Prøvesen' }));
  });

  it('er rækken væk efter gem, går fokus til listens overskrift', async () => {
    hentEjere.mockResolvedValueOnce([ejer()]).mockResolvedValueOnce([ejer()]).mockResolvedValue([]);
    render(<Side />);
    await aabn();
    fireEvent.change(periode(), { target: { value: '1781-1800' } });
    await klikGem();
    await screen.findByText('Ingen ejere registreret.');
    expect(document.activeElement).toBe(screen.getByText('Ejere'));
  });

  it('»Prøv igen« efter »ændret imens«: mens listen hentes, står der ikke, at siden er hentet igen', async () => {
    let loes!: (r: GodsEjerforhold[]) => void;
    hentEjere.mockResolvedValueOnce([ejer()]).mockResolvedValueOnce([ejer({ rolle: 'lejer' })]).mockRejectedValueOnce(new Error('nede'))
      .mockReturnValue(new Promise<GodsEjerforhold[]>((r) => { loes = r; }));
    render(<Side />);
    await aabn();
    fireEvent.change(periode(), { target: { value: '1781-1800' } });
    await klikGem();
    fireEvent.click(await screen.findByRole('button', { name: 'Prøv igen' }));
    expect(screen.getByText('Henter ejere…')).toBeTruthy();
    expect(form().textContent).toContain('Ejerforholdet er ændret imens. Siden hentes igen…');
    expect(form().textContent).not.toContain('Siden er hentet igen');
    await act(async () => { loes([ejer({ rolle: 'lejer' })]); });
    expect(form().textContent).toContain('Siden er hentet igen');
  });

  it.each([['Bliv', 'Anna Prøvesen', '1781-1800'], ['Forlad uden at gemme', 'Annelise Testesen', '1800-1810']])(
    'skift til en anden ejer med ugemt tekst: »%s«', async (svar, navn, vaerdi) => {
      hentEjere.mockResolvedValue(to());
      render(<><Side /><UgemtDialog /></>);
      await screen.findByRole('button', { name: 'Ret Anna Prøvesen' });
      await aabn();
      fireEvent.change(periode(), { target: { value: '1781-1800' } });
      fireEvent.click(andenKnap());
      await act(async () => { fireEvent.click(within(screen.getByRole('dialog')).getByRole('button', { name: svar })); });
      const gruppe = screen.getByRole('group', { name: `Ret ejerforholdet for ${navn}` });
      expect((within(gruppe).getByLabelText('Periode, som bogen skriver den (valgfri)') as HTMLInputElement).value).toBe(vaerdi);
      expect(ugemteFormularer()).toHaveLength(svar === 'Bliv' ? 1 : 0);
      expect(run).not.toHaveBeenCalled();
    });

  it('står samme person flere gange, nævner knap og overskrift rolle og periode', async () => {
    hentEjere.mockResolvedValue([ejer(), ejer({ relationId: '900403', rolle: 'lejer', periode: '1800-1810' })]);
    render(<Side />);
    fireEvent.click(await screen.findByRole('button', { name: 'Ret Anna Prøvesen, Lejer, 1800-1810' }));
    expect(screen.getByRole('button', { name: 'Ret Anna Prøvesen, Ejer, 1780-1800' })).toBeTruthy();
    const gruppe = screen.getByRole('group', { name: 'Ret ejerforholdet for Anna Prøvesen, Lejer, 1800-1810' });
    expect(within(gruppe).getByText('Ret: Anna Prøvesen, Lejer, 1800-1810')).toBeTruthy();
  });

  const medRevision = (revision: number) => <GodsRedigering gods={{ id: '1', navn: 'Prøvegård', slags: 'gård' }} side="estate" godser={godser} sources={sources}
    personer={personer} revision={revision} run={run} onAendret={onAendret} onSammenlagt={onSammenlagt} />;
  const taben = () => act(async () => { (document.activeElement as HTMLElement).blur(); });

  it.each([['Annullér', 0], ['Gem', 1]] as const)('efter »%s« flytter en senere genhentning ikke fokus', async (knap, gemt) => {
    hentEjere.mockImplementation(async () => [ejer()]);
    const { rerender } = render(medRevision(0));
    await aabn();
    if (gemt) {
      fireEvent.change(periode(), { target: { value: '1781-1800' } });
      await klikGem();
      await act(async () => { rerender(medRevision(1)); }); // det gemtes egen genhentning
    } else fireEvent.click(within(form()).getByRole('button', { name: knap }));
    expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Ret Anna Prøvesen' }));
    await taben();
    const foer = hentEjere.mock.calls.length;
    await act(async () => { rerender(medRevision(2)); });
    expect(hentEjere.mock.calls.length).toBe(foer + 1);
    expect(document.activeElement).toBe(document.body);
  });

  const navne = () => screen.getAllByRole('button', { name: /^Ret / }).map((b) => b.getAttribute('aria-label'));

  it('skelner rolle og periode ikke, nævnes udgaven og derefter et nummer', async () => {
    hentEjere.mockResolvedValue([ejer(), ejer({ relationId: '900403', udgave: 'Prøveudgave 1939' }), ejer({ relationId: '900404', udgave: 'Prøveudgave 1939' })]);
    render(<Side />);
    await screen.findAllByRole('button', { name: /^Ret / });
    const faelles = 'Ret Anna Prøvesen, Ejer, 1780-1800';
    expect(navne()).toEqual([`${faelles} (Prøveudgave 1900)`, `${faelles} (Prøveudgave 1939), nr. 1`, `${faelles} (Prøveudgave 1939), nr. 2`]);
  });

  it('to personer med samme navn skelnes med levetiden', async () => {
    hentEjere.mockResolvedValue([ejer(), ejer({ relationId: '900403', personId: '71' })]);
    render(<Side folk={[{ id: '70', navn: 'Anna Prøvesen', aar: '1750-1810' }, { id: '71', navn: 'Anna Prøvesen', aar: '1780-1840' }]} />);
    await screen.findAllByRole('button', { name: /^Ret / });
    expect(navne()).toEqual(['Ret Anna Prøvesen (1750-1810)', 'Ret Anna Prøvesen (1780-1840)']);
  });

  it('to personer med samme navn og uden levetid skelnes også', async () => {
    hentEjere.mockResolvedValue([ejer(), ejer({ relationId: '900403', personId: '71' })]);
    render(<Side folk={[{ id: '70', navn: 'Anna Prøvesen', aar: '' }, { id: '71', navn: 'Anna Prøvesen', aar: '' }]} />);
    await screen.findAllByRole('button', { name: /^Ret / });
    expect(new Set(navne()).size).toBe(2);
  });
});
