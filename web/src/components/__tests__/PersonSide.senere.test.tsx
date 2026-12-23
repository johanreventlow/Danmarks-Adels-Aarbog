// @vitest-environment jsdom
// #622 trin 4, opgave 11a: biografien vises, mens embedernes og godsernes navne og kilderne er på vej. Pladsen holdes, siden siger aldrig »ingen«
// for tidligt, og en fejl i det senere står for sig. Opdigtede data.
import { fireEvent, render, screen, within } from '@testing-library/react';
import { buildModel, type AppPerson, type BioSourceVersionV2 } from '@daa/core';
import { describe, expect, it, vi } from 'vitest';
import type { SideDetalje } from '../../data/public';
import type { Model } from '../../data/types';

vi.mock('../../router', () => ({ navigate: vi.fn() }));
vi.mock('../../useSmalSkaerm', () => ({ useSmalSkaerm: () => false }));
vi.mock('../../data/vielser', () => ({ hentVielsesDatoer: async () => ({}), hentVielsesSteder: async () => ({}), hentParKilder: async () => ({}) }));
vi.mock('../lazyMaps', () => ({ ExpandableMiniMap: () => null, MapFallback: () => null }));
const { PersonSide } = await import('../PersonSide');
const { DetailPanel } = await import('../DetailPanel');

const person: AppPerson = { id: '1', name: 'Jens Prøvesen', born: null, died: null, years: '', title: '', bio: '', privat: false, koen: 'mand' } as AppPerson;
const model = { ...buildModel({ persons: [person], unions: [], parentChild: [] }), udgaver: [], udgaveForPersonRaekke: {} } as unknown as Model;
const post: BioSourceVersionV2 = { personId: 1, sourceId: 1, sourceYear: 1901, recordOrder: null, sourceRecordRef: 'p', recordRef: 'p', sourceLabel: 'Prøve 1901', recordLabel: 'I-1',
  narrativeText: 'Opdigtet levned.', citationLabel: '', provenanceKind: 'source_record' };
const FAERDIG: SideDetalje = {
  bio: post.narrativeText, bioVersions: [post], media: [], facts: [], factsError: false, faktaInput: null,
  offices: [{ label: 'Kammerjunker · Prøvehoffet', period: '1766', rolle: 'Kammerjunker' }, { label: 'Kammerherre · Prøvehoffet', period: '1774', rolle: 'Kammerherre' }],
  estates: [{ id: '3', navn: 'Prøvegård', personId: '1', period: '1755–' }, { id: '4', navn: 'Prøvelund', personId: '1', period: '' }],
  sources: [{ work: 'Prøvebog', ref: 's. 4' }],
};
const PAA_VEJ: SideDetalje = { ...FAERDIG, offices: null, estates: null, sources: null, navneSenere: new Promise(() => {}), kilderSenere: new Promise(() => {}),
  forventet: { offices: FAERDIG.offices!.map(({ period, rolle }) => ({ period, rolle })), estates: FAERDIG.estates!.map(({ id, personId, period }) => ({ id, personId, period })) } };

const side = (detail: SideDetalje | null, o: Partial<Parameters<typeof PersonSide>[0]> = {}) => (
  <PersonSide model={model} focusId="1" detail={detail} detailError={null} onRetry={vi.fn()} onVisPerson={vi.fn()} onFindSlaegtskab={vi.fn()} onSlaegt={vi.fn()}
    loggetInd={false} onLogin={vi.fn()} erBogmaerket={false} onToggleBogmaerke={vi.fn()} {...o} />
);
const afsnit = (titel: string) => screen.getByRole('heading', { name: titel }).closest('section')!;
const kilde = () => screen.getByText('Kilde i Aarbogen').closest('footer')!;

describe('PersonSide: det, der kommer efter teksten', () => {
  it('teksten står der; embeder, besiddelser og kilder siger »Henter …« og holder pladsen, række for række', () => {
    const { rerender } = render(side(PAA_VEJ));
    expect(screen.getByText('Opdigtet levned.')).toBeTruthy();
    for (const [titel, antal] of [['Embeder og hverv', 2], ['Besiddelser', 2]] as const) {
      expect(within(afsnit(titel)).getAllByRole('status').map((x) => x.textContent)).toEqual(['Henter …']);
      expect(within(afsnit(titel)).getAllByRole('listitem')).toHaveLength(antal);
    }
    expect(within(kilde()).getByRole('status').textContent).toBe('Henter …');
    expect(screen.queryByText(/Ingen |#\d/)).toBeNull();
    const foer = [...document.querySelectorAll('section h2')].map((h) => h.textContent);

    rerender(side(FAERDIG));
    expect([...document.querySelectorAll('section h2')].map((h) => h.textContent)).toEqual(foer);
    expect(within(afsnit('Embeder og hverv')).getAllByRole('listitem').map((x) => x.textContent)).toEqual(['1766Kammerjunker · Prøvehoffet', '1774Kammerherre · Prøvehoffet']);
    expect(within(afsnit('Besiddelser')).getAllByRole('link').map((x) => x.textContent)).toEqual(['Prøvegård', 'Prøvelund']);
    expect(within(kilde()).getByText('Prøvebog')).toBeTruthy();
    expect(screen.queryByText('Henter …')).toBeNull();
  });

  it('titlen under navnet er den samme, før og efter embedernes navne er landet', () => {
    const { rerender, container } = render(side(PAA_VEJ));
    const hoved = () => container.querySelector('header')!.textContent;
    const foer = hoved();
    expect(foer).toContain('Kammerherre');
    rerender(side(FAERDIG));
    expect(hoved()).toBe(foer);
  });

  it('flere end vist: pladsen er de første syv embeder og seks besiddelser og knappens række', () => {
    const mange = (n: number) => Array.from({ length: n }, (_, i) => i);
    const f = { offices: mange(9).map((i) => ({ period: String(1700 + i), rolle: `Hverv ${i}` })), estates: mange(8).map((i) => ({ id: String(i), personId: '1', period: '' })) };
    const { rerender } = render(side({ ...PAA_VEJ, forventet: f }));
    const antal = () => ['Embeder og hverv', 'Besiddelser'].map((t) => within(afsnit(t)).getAllByRole('listitem').length);
    const foer = antal();
    expect(foer).toEqual([8, 7]);
    rerender(side({ ...FAERDIG, offices: f.offices.map((o) => ({ ...o, label: o.rolle })), estates: f.estates.map((e) => ({ ...e, navn: `Gods ${e.id}` })) }));
    expect(antal()).toEqual(foer);
  });

  it('kun det, der er på vej, får et afsnit: en person uden embeder ser intet blinke', () => {
    render(side({ ...PAA_VEJ, forventet: { offices: [], estates: PAA_VEJ.forventet!.estates } }));
    expect(screen.queryByRole('heading', { name: 'Embeder og hverv' })).toBeNull();
    expect(afsnit('Besiddelser')).toBeTruthy();
  });

  it('fejl i navne og kilder: hver siger det for sig med »Prøv igen«; teksten og titlen står', () => {
    const onRetry = vi.fn();
    const { container } = render(side({ ...PAA_VEJ, navneFejl: true, navneSenere: undefined, kilderFejl: true, kilderSenere: undefined }, { onRetry }));
    expect(screen.getByText('Opdigtet levned.')).toBeTruthy();
    expect(container.querySelector('header')!.textContent).toContain('Kammerherre');
    expect(afsnit('Embeder og hverv').textContent).toContain('Embederne kunne ikke hentes.');
    expect(afsnit('Besiddelser').textContent).toContain('Besiddelserne kunne ikke hentes.');
    expect(kilde().textContent).toContain('Kilderne kunne ikke hentes.');
    expect(screen.queryByText(/Henter|Ingen /)).toBeNull();
    const knapper = screen.getAllByRole('button', { name: 'Prøv igen' });
    expect(knapper).toHaveLength(3);
    for (const k of knapper) fireEvent.click(k);
    expect(onRetry).toHaveBeenCalledTimes(3);
  });

  it('bogens nummer kendes af modellen: kilden vises straks, uanset kildeopslaget', () => {
    const m = { ...model, sourcesBy: { '1': [{ work: 'Prøve 1901', ref: 'I, nr. 1' }] } } as unknown as Model;
    render(side(PAA_VEJ, { model: m }));
    expect(kilde().textContent).toContain('Prøve 1901');
    expect(within(kilde()).queryByRole('status')).toBeNull();
  });

  it('stamtræets panel nævner først godserne, når navnene er der', () => {
    const panel = (d: SideDetalje) => <DetailPanel model={model} focusId="1" detail={d} backName={null} onBack={vi.fn()} onClose={vi.fn()} onRelate={vi.fn()} />;
    const { rerender, container } = render(panel(PAA_VEJ));
    expect(container.textContent).not.toMatch(/Ejede|besad|gods/i);
    rerender(panel(FAERDIG));
    expect(container.textContent).toContain('Prøvegård');
  });
});
