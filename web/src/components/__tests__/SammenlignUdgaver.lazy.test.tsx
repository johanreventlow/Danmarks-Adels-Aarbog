// @vitest-environment jsdom
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react';
import { beforeEach, describe, expect, test, vi } from 'vitest';
import type { KandidatDetalje } from '../../data/redaktionRead';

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
}));

import { SammenlignUdgaver } from '../SammenlignUdgaver';

const tomDetalje: KandidatDetalje = {
  evidence: { felter: {}, koen: 'mand' },
  narrativer: [],
  familie: { somPartner: [], somBarn: [] },
  relationer: [],
};

describe('SammenlignUdgaver lazy kandidatdetalje', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.fetchSources.mockResolvedValue([
      { id: 3, titel: 'Danmarks Adels Aarbog', udgave: '1939', slags: 'bog', aar: 1939 },
      { id: 7, titel: 'Danmarks Adels Aarbog', udgave: '2018-20', slags: 'bog', aar: 2018 },
    ]);
    mocks.fetchMatchPersoner.mockResolvedValue([
      {
        id: '1', navn: 'detlev reventlow', fuldtNavn: 'Detlev Reventlow', koen: 'mand',
        foedsel: { date_min: '1660-01-01', date_max: '1660-12-31' },
        doed: { date_min: '1730-01-01', date_max: '1730-12-31' }, foedtTekst: '* ca. 1660', doedTekst: '† 1730', titel: 'Amtmand',
        bogReferencer: [], sourceIds: [3], staged: true,
      },
      {
        id: '2', navn: 'detlev reventlow', fuldtNavn: 'Detlev Reventlow', koen: 'mand',
        foedsel: { date_min: '1660-01-01', date_max: '1660-12-31' },
        doed: { date_min: '1730-01-01', date_max: '1730-12-31' }, foedtTekst: '* 1660', doedTekst: '† efter 1730', titel: 'Amtmand',
        bogReferencer: [], sourceIds: [7], staged: false,
      },
    ]);
    mocks.fetchIkkeSammeSomPar.mockResolvedValue([]);
    mocks.fetchSammeSomPar.mockResolvedValue([]);
    mocks.fetchMatchAudit.mockResolvedValue([]);
    mocks.fetchFamilyGraph.mockResolvedValue({ unions: [], parentChild: [] });
    mocks.fetchKandidatDetalje.mockResolvedValue(tomDetalje);
  });

  test('henter først ved ekspansion og genbruger person-cache ved genåbning', async () => {
    render(<SammenlignUdgaver role="redaktor" />);

    const aabn = await screen.findByRole('button', { name: 'Sammenlign' });
    expect(mocks.fetchKandidatDetalje).not.toHaveBeenCalled();

    fireEvent.click(aabn);
    await waitFor(() => expect(mocks.fetchKandidatDetalje).toHaveBeenCalledTimes(2));
    expect(mocks.fetchKandidatDetalje.mock.calls.map(([id]) => id).sort()).toEqual(['1', '2']);
    expect(await screen.findByRole('columnheader', { name: /1939/ })).toBeTruthy();

    fireEvent.click(screen.getByRole('button', { name: 'Luk sammenligning' }));
    fireEvent.click(screen.getByRole('button', { name: 'Sammenlign' }));
    await screen.findByRole('columnheader', { name: /1939/ });
    expect(mocks.fetchKandidatDetalje).toHaveBeenCalledTimes(2);
  });

  test('sammenligningen viser den retning, der bliver gemt (R39-03)', async () => {
    render(<SammenlignUdgaver role="redaktor" />);
    fireEvent.click(await screen.findByRole('button', { name: 'Sammenlign' }));
    expect(await screen.findByRole('columnheader', { name: /1939.*foldes ind/ })).toBeTruthy();
    expect(screen.getByRole('columnheader', { name: /2018.*forbliver synlig/ })).toBeTruthy();
  });

  test('personens egen post i den ældre bog står forrest, når den nyere kun nævner personen (R39-20)', async () => {
    const [egen, omtalt] = await mocks.fetchMatchPersoner();
    mocks.fetchMatchPersoner.mockClear();
    mocks.fetchMatchPersoner.mockResolvedValue([{ ...egen, bogReferencer: [{ sourceId: 3, linje: null, nr: 1, slaegtledLokal: null, slaegtledGennem: null, kuld: null, grenNavn: null }] }, omtalt]);
    render(<SammenlignUdgaver role="redaktor" />);
    fireEvent.click(await screen.findByRole('button', { name: 'Sammenlign' }));
    expect(await screen.findByRole('columnheader', { name: /2018.*foldes ind/ })).toBeTruthy();
    expect(screen.getByRole('columnheader', { name: /1939.*forbliver synlig/ })).toBeTruthy();
  });

  test('bekræfter lokalt uden at genhente de globale datasæt', async () => {
    mocks.submitChange.mockResolvedValue({
      dryRun: false,
      call: { fn: 'red_samme_som', args: {} },
      direkte: true,
      result: 123,
    });

    render(<SammenlignUdgaver role="redaktor" dryRun={false} />);

    expect(await screen.findByRole('heading', { name: 'Til gennemgang (1)' })).toBeTruthy();
    fireEvent.click(screen.getByRole('button', { name: 'Sammenlign' }));
    fireEvent.click(await screen.findByRole('button', { name: 'Bekræft samme person' }));

    await waitFor(() => {
      expect(screen.getByRole('heading', { name: 'Til gennemgang (0)' })).toBeTruthy();
      expect(screen.queryByRole('button', { name: 'Sammenlign' })).toBeNull();
    });
    expect(mocks.fetchMatchPersoner).toHaveBeenCalledTimes(1);
    expect(mocks.fetchSources).toHaveBeenCalledTimes(1);
    expect(mocks.fetchFamilyGraph).toHaveBeenCalledTimes(1);
  });

  test('bekræfter direkte fra kandidatrækken uden at indlæse sammenligningen', async () => {
    mocks.submitChange.mockResolvedValue({
      dryRun: false,
      call: { fn: 'red_samme_som', args: {} },
      direkte: true,
      result: 123,
    });

    render(<SammenlignUdgaver role="redaktion" dryRun={false} />);

    fireEvent.click(await screen.findByRole('button', { name: '✓ Bekræft' }));

    // Dialogen (ikke window.confirm) spørger, med begge personer, før noget sendes.
    const dialog = await screen.findByRole('dialog');
    expect(within(dialog).getByRole('heading', { name: 'Bekræft uden at se sammenligningen?' })).toBeTruthy();
    // Bogens forbehold (#476) følger hver sin person.
    expect(dialog.textContent).toContain('Person: Detlev Reventlow · Amtmand (* 1660 † efter 1730)');
    expect(dialog.textContent).toContain('Samme person som: Detlev Reventlow · Amtmand (* ca. 1660 † 1730)');
    expect(mocks.submitChange).not.toHaveBeenCalled();
    fireEvent.click(within(dialog).getByRole('button', { name: 'Bekræft som samme person' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledWith({
      // 2018-20 er valgt, men den ældre udgaves person (1939, id 1) foldes ind, så 2018-20-
      // profilen forbliver synlig (projektejerens regel 15/11-2026).
      art: 'sammeSom', subjektType: 'person', subjektId: '1',
      payload: { aliasId: '1', objektId: '2' },
    }, { dryRun: false, role: 'redaktion' }));
    await screen.findByRole('heading', { name: 'Til gennemgang (0)' });
    expect(mocks.fetchKandidatDetalje).not.toHaveBeenCalled();
  });

  test('sender ikke bekræftelse fra kandidatrækken, når dialogen annulleres', async () => {
    render(<SammenlignUdgaver role="redaktion" dryRun={false} />);

    fireEvent.click(await screen.findByRole('button', { name: '✓ Bekræft' }));
    fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Annullér' }));

    expect(screen.queryByRole('dialog')).toBeNull();
    expect(mocks.submitChange).not.toHaveBeenCalled();
    expect(mocks.fetchKandidatDetalje).not.toHaveBeenCalled();
  });

  test('deler person-cache mellem arbejdslisten og audit-oversigten', async () => {
    mocks.fetchMatchAudit.mockResolvedValue([{
      relationId: '91', aId: '1', bId: '2', beslutning: 'samme_som',
      actorNavn: 'Johan', actorRolle: 'redaktion', createdAt: '2026-07-20T15:00:00Z',
      operation: 'red_samme_som',
    }]);

    render(<SammenlignUdgaver role="redaktor" />);

    fireEvent.click(await screen.findByRole('button', { name: 'Sammenlign' }));
    await waitFor(() => expect(mocks.fetchKandidatDetalje).toHaveBeenCalledTimes(2));
    fireEvent.click(screen.getByRole('button', { name: 'Luk sammenligning' }));

    fireEvent.click(screen.getByRole('button', { name: /Historik/ }));
    fireEvent.click(screen.getByRole('button', { name: 'Se sammenligning' }));
    await screen.findByRole('button', { name: 'Luk sammenligning' });
    expect(mocks.fetchKandidatDetalje).toHaveBeenCalledTimes(2);
  });

  test('sender Fortryd gennem den eksisterende fjernSammeSom-change', async () => {
    const sammeSom = [{ relationId: '91', aId: '1', bId: '2' }];
    mocks.fetchSammeSomPar.mockResolvedValue(sammeSom);
    mocks.fetchMatchAudit.mockResolvedValue([{
      relationId: '91', aId: '1', bId: '2', beslutning: 'samme_som',
      actorNavn: 'Johan', actorRolle: 'redaktion', createdAt: '2026-07-20T15:00:00Z',
      operation: 'red_samme_som',
    }]);
    mocks.submitChange.mockResolvedValue({});

    render(<SammenlignUdgaver role="redaktion" dryRun={false} />);
    fireEvent.click(await screen.findByRole('button', { name: /Historik/ }));
    fireEvent.click(await screen.findByRole('button', { name: 'Fortryd' }));
    fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Fjern linket' }));

    expect(mocks.fetchMatchAudit).toHaveBeenCalledWith(sammeSom, []);
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledWith({
      art: 'fjernSammeSom', subjektType: 'person', subjektId: '1', relationId: '91',
    }, { dryRun: false, role: 'redaktion' }));
  });

  test('respekterer dryRun=true fra redaktions-fladens globale kontakt (regression: var hardkodet til false)', async () => {
    const sammeSom = [{ relationId: '91', aId: '1', bId: '2' }];
    mocks.fetchSammeSomPar.mockResolvedValue(sammeSom);
    mocks.fetchMatchAudit.mockResolvedValue([{
      relationId: '91', aId: '1', bId: '2', beslutning: 'samme_som',
      actorNavn: 'Johan', actorRolle: 'redaktion', createdAt: '2026-07-20T15:00:00Z',
      operation: 'red_samme_som',
    }]);
    mocks.submitChange.mockResolvedValue({});

    // dryRun ikke angivet → komponentens egen sikre default true. Redaktionen sender altid sin tilstand med (#552).
    render(<SammenlignUdgaver role="redaktion" />);
    fireEvent.click(await screen.findByRole('button', { name: /Historik/ }));
    fireEvent.click(await screen.findByRole('button', { name: 'Fortryd' }));
    fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Fjern linket' }));

    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledWith(
      expect.anything(),
      { dryRun: true, role: 'redaktion' },
    ));
  });

  test('filtrerer arbejdslisten på person- og kandidatnavne uden at ændre totalen', async () => {
    mocks.fetchMatchPersoner.mockResolvedValue([
      {
        id: '1', navn: 'detlev reventlow', fuldtNavn: 'Detlev Reventlow', koen: 'mand',
        foedsel: { date_min: '1660-01-01', date_max: '1660-12-31' },
        doed: { date_min: '1730-01-01', date_max: '1730-12-31' }, foedtTekst: '* 1660', doedTekst: '† 1730', titel: 'Amtmand',
        bogReferencer: [], sourceIds: [3], staged: false,
      },
      {
        id: '2', navn: 'detlev reventlow', fuldtNavn: 'Detlev Reventlow', koen: 'mand',
        foedsel: { date_min: '1660-01-01', date_max: '1660-12-31' },
        doed: { date_min: '1730-01-01', date_max: '1730-12-31' }, foedtTekst: '* 1660', doedTekst: '† 1730', titel: 'Amtmand',
        bogReferencer: [], sourceIds: [7], staged: true,
      },
      {
        id: '3', navn: 'christian holck', fuldtNavn: 'Christian Holck', koen: 'mand',
        foedsel: { date_min: '1750-01-01', date_max: '1750-12-31' },
        doed: { date_min: '1810-01-01', date_max: '1810-12-31' }, foedtTekst: '* 1750', doedTekst: '† 1810', titel: 'Kammerherre',
        bogReferencer: [], sourceIds: [3], staged: false,
      },
      {
        id: '4', navn: 'christian holck', fuldtNavn: 'Christian Holck', koen: 'mand',
        foedsel: { date_min: '1750-01-01', date_max: '1750-12-31' },
        doed: { date_min: '1810-01-01', date_max: '1810-12-31' }, foedtTekst: '* 1750', doedTekst: '† 1810', titel: 'Kammerherre',
        bogReferencer: [], sourceIds: [7], staged: true,
      },
    ]);

    render(<SammenlignUdgaver role="redaktor" />);

    expect(await screen.findByRole('heading', { name: 'Til gennemgang (2)' })).toBeTruthy();
    expect(screen.getAllByText(/Detlev Reventlow/).length).toBeGreaterThan(0);
    expect(screen.getAllByText(/Christian Holck/).length).toBeGreaterThan(0);

    fireEvent.change(screen.getByLabelText('Søg på navn'), { target: { value: 'christian' } });

    expect(screen.getByRole('heading', { name: 'Til gennemgang (2)' })).toBeTruthy();
    expect(screen.queryByText(/Detlev Reventlow/)).toBeNull();
    expect(screen.getAllByText(/Christian Holck/).length).toBeGreaterThan(0);
  });

  test('viser kun indholdet for den aktive fane og kan skifte mellem alle fire', async () => {
    render(<SammenlignUdgaver role="redaktor" />);

    expect(await screen.findByRole('heading', { name: 'Til gennemgang (1)' })).toBeTruthy();
    expect(screen.queryByRole('heading', { name: 'Trufne beslutninger (0)' })).toBeNull();

    fireEvent.click(screen.getByRole('button', { name: 'Bekræftede (0)' }));
    expect(screen.getByText('Ingen bekræftede matches endnu.')).toBeTruthy();
    expect(screen.queryByRole('heading', { name: 'Til gennemgang (1)' })).toBeNull();

    fireEvent.click(screen.getByRole('button', { name: 'Karantæne (0)' }));
    expect(screen.getByText('Ingen karantænerede links.')).toBeTruthy();
    expect(screen.queryByText('Ingen bekræftede matches endnu.')).toBeNull();

    fireEvent.click(screen.getByRole('button', { name: 'Historik (0)' }));
    expect(screen.getByRole('heading', { name: 'Trufne beslutninger (0)' })).toBeTruthy();
    expect(screen.queryByText('Ingen karantænerede links.')).toBeNull();

    fireEvent.click(screen.getByRole('button', { name: 'Arbejdsliste (1)' }));
    expect(screen.getByRole('heading', { name: 'Til gennemgang (1)' })).toBeTruthy();
    expect(screen.queryByRole('heading', { name: 'Trufne beslutninger (0)' })).toBeNull();
  });

  test('publicerer hele den valgte udgave efter bekræftelse', async () => {
    mocks.fetchMatchPersoner.mockResolvedValue([
      {
        id: '1', navn: 'detlev reventlow', fuldtNavn: 'Detlev Reventlow', koen: 'mand',
        foedsel: { date_min: '1660-01-01', date_max: '1660-12-31' },
        doed: { date_min: '1730-01-01', date_max: '1730-12-31' }, foedtTekst: '* 1660', doedTekst: '† 1730', titel: 'Amtmand',
        bogReferencer: [], sourceIds: [3], staged: false,
      },
      {
        id: '2', navn: 'detlev reventlow', fuldtNavn: 'Detlev Reventlow', koen: 'mand',
        foedsel: { date_min: '1660-01-01', date_max: '1660-12-31' },
        doed: { date_min: '1730-01-01', date_max: '1730-12-31' }, foedtTekst: '* 1660', doedTekst: '† 1730', titel: 'Amtmand',
        bogReferencer: [], sourceIds: [7], staged: true,
      },
    ]);
    mocks.fetchSammeSomPar.mockResolvedValue([{ relationId: '91', aId: '2', bId: '1' }]);
    mocks.submitChange.mockResolvedValue({});

    render(<SammenlignUdgaver role="redaktion" dryRun={false} />);

    fireEvent.click(await screen.findByRole('button', { name: 'Bekræftede (1)' }));
    fireEvent.click(screen.getByRole('button', { name: 'Publicér hele udgaven' }));

    const dialog = await screen.findByRole('dialog');
    expect(within(dialog).getByRole('heading', { name: 'Publicér mindst 1 person?' })).toBeTruthy();
    expect(dialog.textContent).toContain('2018-20');
    expect(mocks.submitChange).not.toHaveBeenCalled();
    fireEvent.click(within(dialog).getByRole('button', { name: 'Publicér mindst 1 person' }));
    await waitFor(() => expect(mocks.submitChange).toHaveBeenCalledWith({
      art: 'publicerUdgave', subjektType: 'source', subjektId: '7',
    }, { dryRun: false, role: 'redaktion' }));
  });

  test('publicerer ikke hele udgaven, når dialogen annulleres', async () => {
    mocks.fetchMatchPersoner.mockResolvedValue([
      {
        id: '1', navn: 'detlev reventlow', fuldtNavn: 'Detlev Reventlow', koen: 'mand',
        foedsel: { date_min: '1660-01-01', date_max: '1660-12-31' },
        doed: { date_min: '1730-01-01', date_max: '1730-12-31' }, foedtTekst: '* 1660', doedTekst: '† 1730', titel: 'Amtmand',
        bogReferencer: [], sourceIds: [3], staged: false,
      },
      {
        id: '2', navn: 'detlev reventlow', fuldtNavn: 'Detlev Reventlow', koen: 'mand',
        foedsel: { date_min: '1660-01-01', date_max: '1660-12-31' },
        doed: { date_min: '1730-01-01', date_max: '1730-12-31' }, foedtTekst: '* 1660', doedTekst: '† 1730', titel: 'Amtmand',
        bogReferencer: [], sourceIds: [7], staged: true,
      },
    ]);
    mocks.fetchSammeSomPar.mockResolvedValue([{ relationId: '91', aId: '2', bId: '1' }]);

    render(<SammenlignUdgaver role="redaktion" dryRun={false} />);

    fireEvent.click(await screen.findByRole('button', { name: 'Bekræftede (1)' }));
    fireEvent.click(screen.getByRole('button', { name: 'Publicér hele udgaven' }));

    fireEvent.click(within(await screen.findByRole('dialog')).getByRole('button', { name: 'Annullér' }));
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(mocks.submitChange).not.toHaveBeenCalled();
  });
});
