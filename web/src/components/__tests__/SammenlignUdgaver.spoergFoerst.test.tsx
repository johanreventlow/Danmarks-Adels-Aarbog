// @vitest-environment jsdom
// Opgave 5 (#552): Sammenlign udgaver spørger i den fælles dialog, før noget publiceres, afvises i bulk eller fortrydes,
// og kvitteringen for en publicering siger, hvor mange der faktisk blev publiceret. Opdigtede navne og negative id'er.
import { act, cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';

const mocks = vi.hoisted(() => ({
  fetchSources: vi.fn(), fetchMatchPersoner: vi.fn(), fetchIkkeSammeSomPar: vi.fn(), fetchSammeSomPar: vi.fn(),
  fetchMatchAudit: vi.fn(), fetchFamilyGraph: vi.fn(), fetchKandidatDetalje: vi.fn(), submitChange: vi.fn(),
}));
vi.mock('../../data/redaktionRead', () => ({
  fetchSources: mocks.fetchSources, fetchMatchPersoner: mocks.fetchMatchPersoner, fetchIkkeSammeSomPar: mocks.fetchIkkeSammeSomPar,
  fetchSammeSomPar: mocks.fetchSammeSomPar, fetchMatchAudit: mocks.fetchMatchAudit, fetchFamilyGraph: mocks.fetchFamilyGraph,
  fetchKandidatDetalje: mocks.fetchKandidatDetalje,
}));
vi.mock('../../data/redaktionWrite', () => ({
  submitChange: mocks.submitChange, describeCall: () => 'red_x(…)', oversaetFejl: (s: string) => s,
}));

import { SammenlignUdgaver } from '../SammenlignUdgaver';

const person = (id: string, sourceId: number, navn: string, staged: boolean, foedt = '1660', doed = '1730') => ({
  id, navn: navn.toLowerCase(), fuldtNavn: `${navn} Eksempel`, koen: 'mand',
  foedsel: { date_min: `${foedt}-01-01`, date_max: `${foedt}-12-31` },
  doed: { date_min: `${doed}-01-01`, date_max: `${doed}-12-31` }, titel: null,
  bogReferencer: [], sourceIds: [sourceId], staged, udenforMatchning: false,
});
const livesvar = (result: unknown = null) => ({ dryRun: false, call: { fn: 'red_x', args: {} }, direkte: true, result });
const dialog = () => screen.findByRole('dialog');
const klik = (navn: string | RegExp) => fireEvent.click(screen.getByRole('button', { name: navn }));

// To bekræftede par: 1939-personerne 1 og 3 er foldet ind i 2018-20-personerne 2 og 4, som endnu er skjulte (staged).
function bekraeftedePar() {
  mocks.fetchMatchPersoner.mockResolvedValue([
    person('-1', 3, 'Alfa', false), person('-2', 7, 'Alfa', true),
    person('-3', 3, 'Beta', false, '1700', '1770'), person('-4', 7, 'Beta', true, '1700', '1770'),
  ]);
  mocks.fetchSammeSomPar.mockResolvedValue([{ relationId: '-91', aId: '-2', bId: '-1' }, { relationId: '-92', aId: '-4', bId: '-3' }]);
}

afterEach(() => { vi.restoreAllMocks(); });
beforeEach(() => {
  vi.clearAllMocks();
  mocks.fetchSources.mockResolvedValue([
    { id: 3, titel: 'Danmarks Adels Aarbog', udgave: '1939', slags: 'bog', aar: 1939 },
    { id: 7, titel: 'Danmarks Adels Aarbog', udgave: '2018-20', slags: 'bog', aar: 2018 },
  ]);
  mocks.fetchMatchPersoner.mockResolvedValue([person('-1', 3, 'Alfa', false), person('-2', 7, 'Alfa', true)]);
  mocks.fetchIkkeSammeSomPar.mockResolvedValue([]);
  mocks.fetchSammeSomPar.mockResolvedValue([]);
  mocks.fetchMatchAudit.mockResolvedValue([]);
  mocks.fetchFamilyGraph.mockResolvedValue({ unions: [], parentChild: [] });
  mocks.fetchKandidatDetalje.mockResolvedValue({ evidence: { felter: {}, koen: 'mand' }, narrativer: [], familie: { somPartner: [], somBarn: [] }, relationer: [] });
  mocks.submitChange.mockResolvedValue(livesvar());
});

describe('Publicér valgte', () => {
  const vaelgBegge = async () => {
    render(<SammenlignUdgaver role="redaktion" dryRun={false} />);
    fireEvent.click(await screen.findByRole('button', { name: 'Bekræftede (2)' }));
    for (const boks of screen.getAllByRole('checkbox')) fireEvent.click(boks);
    expect(screen.getByRole('button', { name: 'Publicér valgte (2)' })).toBeTruthy();
  };

  test('spørger med antal, forbehold og fortrydelse; Annullér sender intet', async () => {
    bekraeftedePar();
    await vaelgBegge();
    klik('Publicér valgte (2)');
    const d = await dialog();
    expect(within(d).getByRole('heading', { name: 'Publicér 2 personer?' })).toBeTruthy();
    expect(d.textContent).toContain('Familiemedlemmer, der ikke er publiceret, følger med. Personer, der er skjult af privatlivsregler, forbliver skjult.');
    expect(d.textContent).toContain('Kan fortrydes i kvitteringen og i historikken på personernes sider.');
    expect(document.activeElement).toBe(within(d).getByRole('button', { name: 'Annullér' }));
    expect(mocks.submitChange).not.toHaveBeenCalled();
    fireEvent.click(within(d).getByRole('button', { name: 'Annullér' }));
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(mocks.submitChange).not.toHaveBeenCalled();
    expect(screen.getByRole('button', { name: 'Publicér valgte (2)' })).toBeTruthy(); // valget er bevaret
  });

  test('ental: »Publicér 1 person?«', async () => {
    bekraeftedePar();
    render(<SammenlignUdgaver role="redaktion" dryRun={false} />);
    fireEvent.click(await screen.findByRole('button', { name: 'Bekræftede (2)' }));
    fireEvent.click(screen.getAllByRole('checkbox')[0]);
    klik('Publicér valgte (1)');
    expect(within(await dialog()).getByRole('heading', { name: 'Publicér 1 person?' })).toBeTruthy();
  });

  test('antallet og id\'erne er fastlåst, når dialogen åbnes', async () => {
    bekraeftedePar();
    await vaelgBegge();
    klik('Publicér valgte (2)');
    const d = await dialog();
    // Valget ændres bag dialogen (den er modal, men intet må afhænge af det): der sendes stadig præcis de to.
    fireEvent.click(screen.getAllByRole('checkbox')[0]);
    expect(within(d).getByRole('heading', { name: 'Publicér 2 personer?' })).toBeTruthy();
    fireEvent.click(within(d).getByRole('button', { name: 'Publicér 2 personer' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    const [change, opts] = mocks.submitChange.mock.calls[0];
    expect(change).toMatchObject({ art: 'publicerPersoner', subjektType: 'person' });
    expect([...change.payload.personIds].sort()).toEqual(['-2', '-4']);
    expect(opts).toMatchObject({ dryRun: false, role: 'redaktion' });
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(mocks.submitChange).toHaveBeenCalledTimes(1);
  });

  test('kvitteringen bruger personer_afstaget, ikke antal valgte', async () => {
    bekraeftedePar();
    mocks.submitChange.mockResolvedValue(livesvar({ valgte_person_ids: [-2, -4], personer_afstaget: 3 }));
    await vaelgBegge();
    klik('Publicér valgte (2)');
    fireEvent.click(within(await dialog()).getByRole('button', { name: 'Publicér 2 personer' }));
    await waitFor(() => expect(screen.getByRole('status').textContent).toContain('3 personer publiceret'));
    expect(screen.getByRole('status').textContent).not.toContain('2 personer publiceret');
  });

  test('kvitteringen bøjer ental, og mangler tallet, står en neutral tekst uden tal', async () => {
    bekraeftedePar();
    mocks.submitChange.mockResolvedValue(livesvar({ personer_afstaget: 1 }));
    await vaelgBegge();
    klik('Publicér valgte (2)');
    fireEvent.click(within(await dialog()).getByRole('button', { name: 'Publicér 2 personer' }));
    await waitFor(() => expect(screen.getByRole('status').textContent).toContain('1 person publiceret'));
    expect(screen.getByRole('status').textContent).not.toContain('1 personer');
  });

  test('uden personer_afstaget i svaret: neutral kvittering uden tal', async () => {
    bekraeftedePar();
    mocks.submitChange.mockResolvedValue(livesvar(null));
    await vaelgBegge();
    klik('Publicér valgte (2)');
    fireEvent.click(within(await dialog()).getByRole('button', { name: 'Publicér 2 personer' }));
    await waitFor(() => expect(screen.getByRole('status').textContent).toContain('Personer publiceret'));
    expect(screen.getByRole('status').textContent).not.toMatch(/\d/);
  });

  test('en fejlet publicering viser fejlen, lukker dialogen og bevarer valget', async () => {
    bekraeftedePar();
    mocks.submitChange.mockRejectedValue(new Error('LEVENDE_UAENDRET'));
    await vaelgBegge();
    klik('Publicér valgte (2)');
    fireEvent.click(within(await dialog()).getByRole('button', { name: 'Publicér 2 personer' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(screen.getByRole('alert').textContent).toContain('LEVENDE_UAENDRET');
    expect(screen.getByRole('button', { name: 'Publicér valgte (2)' })).toBeTruthy();
  });
});

describe('Publicér hele udgaven', () => {
  test('spørger med antal skjulte personer og udgavens navn; Annullér sender intet; bekræft sender ét kald', async () => {
    bekraeftedePar();
    mocks.submitChange.mockResolvedValue(livesvar({ publiceret_source: 7, personer_afstaget: 5 }));
    render(<SammenlignUdgaver role="redaktion" dryRun={false} />);
    fireEvent.click(await screen.findByRole('button', { name: 'Bekræftede (2)' }));
    klik('Publicér hele udgaven');
    const d = await dialog();
    expect(within(d).getByRole('heading', { name: 'Publicér mindst 2 personer?' })).toBeTruthy();
    expect(d.textContent).toContain('2018-20');
    expect(d.textContent).toContain('Familiemedlemmer, der ikke er publiceret, følger med. Personer, der er skjult af privatlivsregler, forbliver skjult.');
    expect(d.textContent).toContain('ikke er bekræftet eller afvist'); // hele udgaven tager også de uafklarede med
    expect(d.textContent).toContain('Kan fortrydes i kvitteringen og under Historik.');
    fireEvent.click(within(d).getByRole('button', { name: 'Annullér' }));
    expect(mocks.submitChange).not.toHaveBeenCalled();
    klik('Publicér hele udgaven');
    fireEvent.click(within(await dialog()).getByRole('button', { name: 'Publicér mindst 2 personer' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][0]).toEqual({ art: 'publicerUdgave', subjektType: 'source', subjektId: '7' });
    await waitFor(() => expect(screen.getByRole('status').textContent).toContain('5 personer publiceret'));
  });

  test('et skift af udgave lukker en åben dialog, og intet er sendt', async () => {
    bekraeftedePar();
    render(<SammenlignUdgaver role="redaktion" dryRun={false} />);
    fireEvent.click(await screen.findByRole('button', { name: 'Bekræftede (2)' }));
    klik('Publicér hele udgaven');
    await dialog();
    fireEvent.change(screen.getByRole('combobox'), { target: { value: '3' } });
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(mocks.submitChange).not.toHaveBeenCalled();
  });

  // M4: et valg i én udgave må ikke følge med over i en anden, hvor det ikke kan ses.
  test('et skift af udgave rydder valgene til »Publicér valgte«', async () => {
    bekraeftedePar();
    render(<SammenlignUdgaver role="redaktion" dryRun={false} />);
    fireEvent.click(await screen.findByRole('button', { name: 'Bekræftede (2)' }));
    fireEvent.click(screen.getAllByRole('checkbox')[0]);
    expect(screen.getByRole('button', { name: 'Publicér valgte (1)' })).toBeTruthy();
    fireEvent.change(screen.getByRole('combobox'), { target: { value: '3' } });
    fireEvent.change(screen.getByRole('combobox'), { target: { value: '7' } });
    fireEvent.click(await screen.findByRole('button', { name: 'Bekræftede (2)' }));
    expect(screen.getByRole('button', { name: 'Publicér valgte (0)' })).toBeTruthy();
    expect(mocks.submitChange).not.toHaveBeenCalled();
  });
});

describe('Afvis alle kandidater', () => {
  // Alfa (1939) har to kandidater i 2018-20.
  const kandidater = (antal: 1 | 2 | 3) => {
    mocks.fetchMatchPersoner.mockResolvedValue([
      person('-1', 3, 'Alfa', false),
      person('-2', 7, 'Alfa', true),
      ...(antal >= 2 ? [person('-3', 7, 'Alfa', true)] : []),
      ...(antal === 3 ? [person('-4', 7, 'Alfa', true)] : []),
    ]);
  };

  test('flere kandidater: dialogen spørger, Annullér sender intet, bekræft afviser alle', async () => {
    kandidater(2);
    render(<SammenlignUdgaver role="redaktion" dryRun={false} />);
    fireEvent.change(await screen.findByRole('combobox'), { target: { value: '3' } });
    fireEvent.click(await screen.findByRole('button', { name: 'Markér som ny person' }));
    const d = await dialog();
    expect(within(d).getByRole('heading', { name: 'Afvis alle 2 kandidater?' })).toBeTruthy();
    expect(d.textContent).toContain('Alfa Eksempel');
    expect(d.textContent).toContain('Kan fortrydes under Historik.');
    expect(mocks.submitChange).not.toHaveBeenCalled();
    fireEvent.click(within(d).getByRole('button', { name: 'Annullér' }));
    expect(mocks.submitChange).not.toHaveBeenCalled();
    fireEvent.click(screen.getByRole('button', { name: 'Markér som ny person' }));
    fireEvent.click(within(await dialog()).getByRole('button', { name: 'Afvis kandidaterne' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(2));
    expect(mocks.submitChange.mock.calls.map(([c]) => c.art)).toEqual(['ikkeSammeSom', 'ikkeSammeSom']);
  });

  test('flere kandidater: kaldene deler nøgle, og kvitteringen er samlet; næste handling får en ny', async () => {
    kandidater(2);
    const onSvar = vi.fn();
    render(<SammenlignUdgaver role="redaktion" dryRun={false} onSvar={onSvar} />);
    fireEvent.change(await screen.findByRole('combobox'), { target: { value: '3' } });
    fireEvent.click(await screen.findByRole('button', { name: 'Markér som ny person' }));
    fireEvent.click(within(await dialog()).getByRole('button', { name: 'Afvis kandidaterne' }));
    await waitFor(() => expect(onSvar).toHaveBeenCalledTimes(2));
    const noegler = mocks.submitChange.mock.calls.map(([, o]) => o.noegle);
    expect(noegler[0]).toMatch(/^[0-9a-f-]{36}$/);
    expect(noegler[1]).toBe(noegler[0]);
    expect(onSvar.mock.calls.map((c) => c[2])).toEqual([{ samlet: true }, { samlet: true }]);
  });

  test('posten fra handlingens start følger med svaret', async () => {
    kandidater(2);
    const onSvar = vi.fn();
    const sted = { entity: 'source', id: '7' };
    render(<SammenlignUdgaver role="redaktion" dryRun={false} onSvar={onSvar} onBegynd={() => sted} />);
    fireEvent.change(await screen.findByRole('combobox'), { target: { value: '3' } });
    fireEvent.click(await screen.findByRole('button', { name: 'Markér som ny person' }));
    fireEvent.click(within(await dialog()).getByRole('button', { name: 'Afvis kandidaterne' }));
    await waitFor(() => expect(onSvar).toHaveBeenCalledTimes(2));
    expect(onSvar.mock.calls.map((c) => c[2])).toEqual([{ sted, samlet: true }, { sted, samlet: true }]);
  });

  // M1: en fejl midtvejs stopper rækken; fejlen står tilbage, og kvitteringen lover ikke, at alle er afvist.
  test('stopper ved første fejl, og fejlen bliver stående uden en kvittering om fuld succes', async () => {
    kandidater(2);
    mocks.submitChange.mockRejectedValueOnce(new Error('LEVENDE_UAENDRET')).mockResolvedValue(livesvar());
    render(<SammenlignUdgaver role="redaktion" dryRun={false} />);
    fireEvent.change(await screen.findByRole('combobox'), { target: { value: '3' } });
    fireEvent.click(await screen.findByRole('button', { name: 'Markér som ny person' }));
    fireEvent.click(within(await dialog()).getByRole('button', { name: 'Afvis kandidaterne' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    await waitFor(() => expect(screen.getByRole('alert').textContent).toContain('LEVENDE_UAENDRET'));
    expect(mocks.submitChange).toHaveBeenCalledTimes(1);
    expect(document.querySelector('[data-kvittering]')?.textContent).toBe('');
  });

  test('fejler kandidat 2 af 3, siger beskeden, hvor mange der nåede at blive afvist', async () => {
    kandidater(3);
    mocks.submitChange.mockResolvedValueOnce(livesvar()).mockRejectedValueOnce(new Error('LEVENDE_UAENDRET'));
    render(<SammenlignUdgaver role="redaktion" dryRun={false} />);
    fireEvent.change(await screen.findByRole('combobox'), { target: { value: '3' } });
    fireEvent.click(await screen.findByRole('button', { name: 'Markér som ny person' }));
    fireEvent.click(within(await dialog()).getByRole('button', { name: 'Afvis kandidaterne' }));
    await waitFor(() => expect(screen.getByRole('alert').textContent).toContain('1 af 3 kandidater blev afvist'));
    expect(screen.getByRole('alert').textContent).toContain('LEVENDE_UAENDRET');
    expect(mocks.submitChange).toHaveBeenCalledTimes(2);
  });

  test('i øvetilstand afprøves alle kandidater (intet gemmes, så intet er en fejl)', async () => {
    kandidater(2);
    mocks.submitChange.mockResolvedValue({ dryRun: true, call: { fn: 'red_x', args: {} }, direkte: true });
    render(<SammenlignUdgaver role="redaktion" dryRun={true} />);
    fireEvent.change(await screen.findByRole('combobox'), { target: { value: '3' } });
    fireEvent.click(await screen.findByRole('button', { name: 'Markér som ny person' }));
    fireEvent.click(within(await dialog()).getByRole('button', { name: 'Afvis kandidaterne' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(2));
  });

  // M6: et medlems handling kaster alligevel — fejlen vises i stedet for en uhåndteret rejection.
  test('et medlems afvisning, der kaster, viser fejlen', async () => {
    kandidater(2);
    vi.spyOn(window, 'confirm').mockReturnValue(true);
    mocks.submitChange.mockRejectedValue(new Error('LEVENDE_UAENDRET'));
    render(<SammenlignUdgaver role="medlem" dryRun={false} />);
    fireEvent.change(await screen.findByRole('combobox'), { target: { value: '3' } });
    fireEvent.click(await screen.findByRole('button', { name: 'Markér som ny person' }));
    await waitFor(() => expect(screen.getByRole('alert').textContent).toContain('LEVENDE_UAENDRET'));
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  test('én kandidat springer dialogen over, som i dag', async () => {
    kandidater(1);
    render(<SammenlignUdgaver role="redaktion" dryRun={false} />);
    fireEvent.change(await screen.findByRole('combobox'), { target: { value: '3' } });
    fireEvent.click(await screen.findByRole('button', { name: 'Markér som ny person' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(screen.queryByRole('dialog')).toBeNull();
  });
});

describe('Fortryd samme person', () => {
  const opsaet = () => {
    mocks.fetchMatchPersoner.mockResolvedValue([person('-1', 3, 'Alfa', false), person('-2', 7, 'Gamma', true)]);
    mocks.fetchSammeSomPar.mockResolvedValue([{ relationId: '-91', aId: '-1', bId: '-2' }]);
    mocks.fetchMatchAudit.mockResolvedValue([{
      relationId: '-91', aId: '-1', bId: '-2', beslutning: 'samme_som', actorNavn: 'Eksempel Redaktør', actorRolle: 'redaktion',
      createdAt: '2026-07-20T15:00:00Z', operation: 'red_samme_som',
    }]);
  };

  test('spørger med begge navne, og siger, at det normalt kan fortrydes', async () => {
    opsaet();
    render(<SammenlignUdgaver role="redaktion" dryRun={false} />);
    fireEvent.click(await screen.findByRole('button', { name: /Historik/ }));
    fireEvent.click(await screen.findByRole('button', { name: 'Fortryd' }));
    const d = await dialog();
    expect(within(d).getByRole('heading', { name: 'Er det ikke samme person?' })).toBeTruthy();
    expect(d.textContent).toContain('Alfa Eksempel');
    expect(d.textContent).toContain('Gamma Eksempel');
    expect(d.textContent).toContain('Kan normalt fortrydes i historikken på personens side.');
    expect(mocks.submitChange).not.toHaveBeenCalled();
    fireEvent.click(within(d).getByRole('button', { name: 'Annullér' }));
    expect(mocks.submitChange).not.toHaveBeenCalled();
    fireEvent.click(screen.getByRole('button', { name: 'Fortryd' }));
    fireEvent.click(within(await dialog()).getByRole('button', { name: 'Fjern linket' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][0]).toEqual({ art: 'fjernSammeSom', subjektType: 'person', subjektId: '-1', relationId: '-91' });
  });
});

describe('Bekræft uden at se sammenligningen', () => {
  test('spørger med begge navne i stedet for window.confirm', async () => {
    const confirm = vi.spyOn(window, 'confirm');
    mocks.fetchMatchPersoner.mockResolvedValue([person('-1', 3, 'Alfa', false), person('-2', 7, 'Alfi', true)]);
    render(<SammenlignUdgaver role="redaktion" dryRun={false} />);
    fireEvent.click(await screen.findByRole('button', { name: '✓ Bekræft' }));
    const d = await dialog();
    expect(within(d).getByRole('heading', { name: 'Bekræft uden at se sammenligningen?' })).toBeTruthy();
    expect(d.textContent).toContain('Alfa Eksempel');
    expect(d.textContent).toContain('Alfi Eksempel');
    expect(mocks.submitChange).not.toHaveBeenCalled();
    fireEvent.click(within(d).getByRole('button', { name: 'Bekræft som samme person' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(1));
    expect(mocks.submitChange.mock.calls[0][0]).toMatchObject({ art: 'sammeSom', payload: { aliasId: '-1', objektId: '-2' } });
    expect(confirm).not.toHaveBeenCalled();
  });
});

// Redaktionens dialog lover noget om fortrydelse; et medlem sender forslag og beholder browserens enkle spørgsmål.
describe('et medlem spørges stadig, men uden løfte om fortrydelse', () => {
  const trin: [string, () => Promise<void>, RegExp, number][] = [
    ['Afvis alle kandidater', async () => {
      mocks.fetchMatchPersoner.mockResolvedValue([person('-1', 3, 'Alfa', false), person('-2', 7, 'Alfa', true), person('-3', 7, 'Alfa', true)]);
      render(<SammenlignUdgaver role="medlem" dryRun={false} />);
      fireEvent.change(await screen.findByRole('combobox'), { target: { value: '3' } });
      fireEvent.click(await screen.findByRole('button', { name: 'Markér som ny person' }));
    }, /Afvis alle 2 kandidater\?/, 2],
    ['Publicér hele udgaven', async () => {
      bekraeftedePar();
      render(<SammenlignUdgaver role="medlem" dryRun={false} />);
      fireEvent.click(await screen.findByRole('button', { name: 'Bekræftede (2)' }));
      klik('Publicér hele udgaven');
    }, /Publicér HELE udgaven "2018-20" \(2 skjulte personer/, 1],
    ['Bekræft uden sammenligning', async () => {
      render(<SammenlignUdgaver role="medlem" dryRun={false} />);
      fireEvent.click((await screen.findAllByRole('button', { name: '✓ Bekræft' }))[0]);
    }, /Bekræft .*Alfa Eksempel.* som samme person uden at se sammenligningen\?/, 1],
  ];
  test.each(trin)('%s: nej sender intet, ja sender', async (_navn, goer, spoergsmaal, kald) => {
    const confirm = vi.spyOn(window, 'confirm').mockReturnValue(false);
    await goer();
    expect(confirm).toHaveBeenCalledTimes(1);
    expect(confirm.mock.calls[0][0]).toMatch(spoergsmaal);
    expect(confirm.mock.calls[0][0]).not.toMatch(/fortryd/i);
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(mocks.submitChange).not.toHaveBeenCalled();
    cleanup();
    confirm.mockReturnValue(true);
    await goer();
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledTimes(kald));
    expect(mocks.submitChange.mock.calls[0][1]).toMatchObject({ role: 'medlem' });
    expect(screen.queryByRole('dialog')).toBeNull();
  });
});

describe('redaktionen spørges aldrig med window.confirm', () => {
  test('hele fladen spørger gennem dialogen', async () => {
    const confirm = vi.spyOn(window, 'confirm').mockReturnValue(true);
    bekraeftedePar();
    render(<SammenlignUdgaver role="redaktion" dryRun={false} />);
    fireEvent.click(await screen.findByRole('button', { name: 'Bekræftede (2)' }));
    klik('Publicér hele udgaven');
    await act(async () => { await dialog(); });
    expect(confirm).not.toHaveBeenCalled();
  });
});
