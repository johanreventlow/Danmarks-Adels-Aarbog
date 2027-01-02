// @vitest-environment jsdom
// Personsiden /person/<id> (webredesign fase 3): samme data som panelets udgavetest (Conrad Reventlow), vist som
// egen side. Mangler siges med ord; henter, tom og fejl er tre tilstande; usikkert slægtskab vises med ordet.
import { act, fireEvent, render, screen, within } from '@testing-library/react';
import { EMPTY_GEO, buildModel, type AppPerson, type BioSourceVersionV2, type PublicPersonFactRow, type Udgave, type UdgaveFaktaInput } from '@daa/core';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import type { PersonDetailData } from '../../data/public';
import type { Model } from '../../data/types';
import type { MediaItem } from '../../data/media';

vi.mock('../../router', () => ({ navigate: vi.fn() }));
const smal = vi.hoisted(() => ({ v: false }));
vi.mock('../../useSmalSkaerm', () => ({ useSmalSkaerm: () => smal.v }));
// Vielsesdatoerne hentes fra basen; testen styrer svaret pr. family-id.
const vielser = vi.hoisted(() => ({
  svar: {} as Record<string, string>, kald: [] as string[][],
  steder: {} as Record<string, unknown>, stederFejl: false, stederKald: [] as string[][],
  kilder: {} as Record<string, unknown>,
}));
vi.mock('../../data/vielser', () => ({
  hentVielsesDatoer: async (ids: string[]) => { vielser.kald.push(ids); return vielser.svar; },
  // #737: tolerant som den rigtige — en fejl giver {} (datoen står alene)
  hentVielsesSteder: async (ids: string[], vedFejl?: () => void) => { vielser.stederKald.push(ids); if (vielser.stederFejl) { vedFejl?.(); return {}; } return vielser.steder; },
  hentParKilder: async () => vielser.kilder,
}));
vi.mock('../lazyMaps', () => ({
  ExpandableMiniMap: ({ points, fokusPersonId, personNavn, onVaelgPerson }: {
    points: unknown[]; fokusPersonId?: string; personNavn?: (id: string) => string | null; onVaelgPerson?: (id: string) => void;
  }) => (
    <div data-testid="livsrejse" data-fokus={fokusPersonId} data-navn={personNavn?.('392') ?? ''}>
      {points.length} steder
      <button type="button" onClick={() => onVaelgPerson?.('501')}>hop</button>
    </div>
  ),
  MapFallback: () => null,
}));
const { PersonSide } = await import('../PersonSide');
const { BOERN_UDEN_AEGTESKAB } = await import('../../data/fokusTrae');

const D18: Udgave = { sourceId: '1', label: 'DAA 2018-20', aar: 2018 };
const D39: Udgave = { sourceId: '3', label: 'DAA 1939', aar: 1939 };
const RECORD_1939 = 'record-07565168-b903-4444-9189-43d62d5c6ed6';

// ---- Conrad Reventlow (255 III-58, 392 V-1, 1198 1939), som core-fixturen i editionFacts.test.ts ----
let next = 1;
const row = (o: Partial<PublicPersonFactRow>): PublicPersonFactRow => {
  const id = next++;
  return {
    person_id: 392, fact_id: id, faktatype: 'død', conclusion_status: 'afklaret', assertion_id: id, chosen: true,
    vaerdi_tekst: null, date_raw: null, date_min: null, date_max: null, date_qualifier: null, date_certainty: null,
    source_id: 1, source_label: 'DAA 2018-20', side: null, record_ref: null, record_label: null, citation_label: null, ...o,
  };
};
const bundet39 = { source_id: 3, source_label: 'DAA 1939', record_ref: 'rec-1939', record_label: RECORD_1939, citation_label: 'DAA 1939, s. 541' };
const ROWS_18: PublicPersonFactRow[] = [
  row({ fact_id: 3920, faktatype: 'navn', assertion_id: 39200, chosen: true, vaerdi_tekst: 'Conrad', source_id: null, source_label: null }),
  row({ fact_id: 3920, faktatype: 'navn', assertion_id: 39201, chosen: false, vaerdi_tekst: 'Conrad de Reventlow', side: '201' }),
  row({ person_id: 255, faktatype: 'titel', vaerdi_tekst: 'greve', record_ref: 'rec-iii58', record_label: 'III-58', citation_label: 'DAA 2018-20, s. 137' }),
  row({ faktatype: 'titel', vaerdi_tekst: 'Greve', record_ref: 'rec-v1', record_label: 'V-1', citation_label: 'DAA 2018-20, s. 201-202' }),
  row({ faktatype: 'fødsel', date_raw: '21. april 1644', date_min: '1644-04-21' }),
];
const ROWS_39: PublicPersonFactRow[] = [
  row({ person_id: 1198, faktatype: 'navn', vaerdi_tekst: 'Conrad Reventlow', ...bundet39 }),
  row({ person_id: 1198, faktatype: 'titel', vaerdi_tekst: 'Greve', ...bundet39 }),
  row({ person_id: 1198, faktatype: 'fødsel', date_raw: '21 April 1644', ...bundet39 }),
  row({ person_id: 1198, faktatype: 'begravelse', vaerdi_tekst: 'Herlufsholm', ...bundet39 }),
];
const faktaInput = (rows: PublicPersonFactRow[]): UdgaveFaktaInput => ({
  rows, udgaver: [D39, D18], udgaveForPersonRaekke: { '255': '1', '392': '1', '1198': '3' },
  fritekstKilde: { '39200': ['Dansk Adels Aarbog – DAA 1939'] }, slukketEnighed: new Set(),
});

const bio = (sourceId: number, recordLabel: string, tekst: string, recordRef: string): BioSourceVersionV2 => ({
  personId: sourceId === 1 ? 392 : 1198, sourceId, sourceYear: sourceId === 1 ? 2018 : 1939, recordOrder: null,
  sourceRecordRef: recordRef, recordRef, sourceLabel: sourceId === 1 ? 'DAA 2018-20' : 'DAA 1939', recordLabel,
  narrativeText: tekst, citationLabel: '', provenanceKind: 'source_record',
});
const BIO_III58 = bio(1, 'III-58', 'Se V-1.', 'rec-iii58');
const BIO_V1 = bio(1, 'V-1', 'Conrad var storkansler og gehejmeråd og ejede Clausholm.', 'rec-v1');
const BIO_1939 = bio(3, RECORD_1939, 'Conrad Reventlow, Greve, f. 21 April 1644.', 'rec-1939');

const person = (id: string, name: string, born: number | null = null): AppPerson =>
  ({ id, name, born, died: null, years: '', title: '', bio: '', privat: false });
const model = {
  ...buildModel({
    persons: [person('392', 'Conrad Reventlow', 1644), person('600', 'Anna Margrethe Gabel'), person('500', 'Ulrica Reventlow', 1686), person('501', 'Christian Reventlow')],
    unions: [{ id: 'f1', p1: '392', p2: '600', p2_name: null, year: null }],
    parentChild: [{ child: '500', parent: '392', union: 'f1' }, { child: '501', parent: '392', union: 'f1' },
      { child: '500', parent: '600', union: 'f1' }, { child: '501', parent: '600', union: 'f1' }],
  }),
  lineage: { byPerson: { '392': ['legacy-source:3:II', 'ctx:V'] }, list: [], navn: { 'ctx:V': 'V. Linje' } },
  udgaver: [D18, D39],
  udgaveForPersonRaekke: { '255': '1', '392': '1', '1198': '3' },
} as unknown as Model;

const detalje = (o: Partial<PersonDetailData> = {}): PersonDetailData => ({
  bio: BIO_V1.narrativeText, offices: [], media: [], sources: [], facts: [], factsError: false,
  bioVersions: [BIO_III58, BIO_V1, BIO_1939],
  estates: [
    { id: 'e1', navn: 'Clausholm', personId: '392', period: '1712–38' },
    { id: 'e1', navn: 'Clausholm', personId: '255', period: '1755–' },
    { id: 'e2', navn: 'Frijsenborg', personId: '1198', period: '' },
    { id: 'e3', navn: 'Uden fakta-række', personId: '777', period: '' },
  ],
  faktaInput: faktaInput([...ROWS_18, ...ROWS_39]),
  ...o,
});

const props = (o: Partial<Parameters<typeof PersonSide>[0]> = {}) => ({
  model, focusId: '392', detail: detalje(), detailError: null, onRetry: vi.fn(), onVisPerson: vi.fn(),
  onFindSlaegtskab: vi.fn(), onSlaegt: vi.fn(), loggetInd: false, onLogin: vi.fn(), erBogmaerket: false, onToggleBogmaerke: vi.fn(),
  ...o,
});

describe('PersonSide', () => {
  beforeEach(() => { vielser.svar = {}; vielser.kald = []; vielser.steder = {}; vielser.stederFejl = false; vielser.stederKald = []; vielser.kilder = {}; });
  it('statuslinjen: én linje under årene med titel og adelsnavn; »I Aarbogen« og den gamle titellinje er væk', () => {
    const kV = 'slaegt:1:lineage:5:scheme:canonical';
    const m = {
      ...model,
      byId: { ...model.byId, '501': { ...model.byId['501'], title: 'Greve', koen: 'mand' } },
      lineage: { byPerson: { '392': [kV], '501': [kV] }, list: [{ linje: kV, count: 2, headId: '392', navn: 'V' }], navn: {} },
      adelsnavne: { '5': 'af Reventlow' },
    } as unknown as Model;
    const r1 = render(<PersonSide {...props({ model: m, focusId: '501' })} />);
    expect(screen.getByText('Greve af Reventlow')).toBeTruthy();
    expect(screen.queryByText('I Aarbogen')).toBeNull();
    expect(screen.queryByText('Greve')).toBeNull(); // titlen står kun i statuslinjen
    r1.unmount();
    // Uden titel: ingen statuslinje.
    render(<PersonSide {...props({ model: m })} />);
    expect(screen.queryByText('I Aarbogen')).toBeNull();
    expect(screen.queryByText(/af Reventlow$/)).toBeNull();
  });

  it('hof-/rangtitel fra titel-fakta kommer først, når detaljerne er hentet', () => {
    const m = { ...model, byId: { ...model.byId, '392': { ...model.byId['392'], koen: 'mand' } } } as unknown as Model;
    const d = detalje({ faktaInput: faktaInput([row({ faktatype: 'titel', vaerdi_tekst: 'Kammerherre' })]) });
    const { unmount } = render(<PersonSide {...props({ model: m, detail: null })} />);
    expect(screen.queryByText('Kammerherre')).toBeNull();
    unmount();
    render(<PersonSide {...props({ model: m, detail: d })} />);
    // Fakta-listen nævner også titlen; statuslinjen er den fede bordeaux-linje.
    expect(screen.getAllByText('Kammerherre').some((e) => e.tagName === 'P' && e.style.fontWeight === '600')).toBe(true);
  });

  it('hof-del: embedsrolle bidrager; frasorteret eller uafklaret titel-række gør ikke', () => {
    const m = { ...model, byId: { ...model.byId, '392': { ...model.byId['392'], koen: 'mand', title: 'Greve' } } } as unknown as Model;
    const statusP = () => screen.queryAllByText(/Kammerherre/).find((e) => e.tagName === 'P' && e.style.fontWeight === '600');
    const medRolle = detalje({ faktaInput: faktaInput([]), offices: [{ rolle: 'Kammerherre' } as unknown as PersonDetailData['offices'][number]] });
    const r1 = render(<PersonSide {...props({ model: m, detail: medRolle })} />);
    expect(statusP()?.textContent).toMatch(/^Kammerherre, /);
    r1.unmount();
    const ikkeValgt = detalje({ faktaInput: faktaInput([row({ faktatype: 'titel', vaerdi_tekst: 'Kammerherre', chosen: false })]) });
    const r2 = render(<PersonSide {...props({ model: m, detail: ikkeValgt })} />);
    expect(statusP()).toBeUndefined();
    r2.unmount();
    const uafklaret = detalje({ faktaInput: faktaInput([row({ faktatype: 'titel', vaerdi_tekst: 'Kammerherre', conclusion_status: 'foreslaaet' })]) });
    render(<PersonSide {...props({ model: m, detail: uafklaret })} />);
    expect(statusP()).toBeUndefined();
  });

  it('skilt ægteskab: vielse og skilsmisse efter ægtefællens år', async () => {
    const m = { ...model, skilsmisser: { '1': { dateMin: '1901-10-12', dateMax: '1901-10-12' } } } as unknown as Model;
    vielser.svar = { '1': '⚭ 3. maj 1890' };
    render(<PersonSide {...props({ model: m })} />);
    expect(await screen.findByText(/⚭ 3\. maj 1890, skilt 12\. okt\. 1901/)).toBeTruthy();
  });

  it('floruit vises som Nævnes; uden år ingen årslinje', () => {
    const m = { ...model, byId: { ...model.byId, '392': { ...model.byId['392'], years: 'Nævnes 1349–1391' } } } as unknown as Model;
    const aarP = (c: HTMLElement) => Array.from(c.querySelectorAll('p')).filter((p) => p.style.fontFamily.includes('monospace') && p.style.fontSize === '14px');
    const { unmount, container } = render(<PersonSide {...props({ model: m })} />);
    expect(screen.getByText('Nævnes 1349–1391')).toBeTruthy();
    expect(aarP(container)).toHaveLength(1);
    unmount();
    const tom = { ...model, byId: { ...model.byId, '392': { ...model.byId['392'], years: '' } } } as unknown as Model;
    const r2 = render(<PersonSide {...props({ model: tom })} />);
    expect(screen.queryByText(/Livsdatoer ikke angivet/)).toBeNull();
    expect(aarP(r2.container)).toHaveLength(0);
  });

  it('navn, slægt, udgavevælger og biografi fra standardudgaven', () => {
    render(<PersonSide {...props()} />);
    expect(screen.getByRole('heading', { level: 1, name: 'Conrad Reventlow' })).toBeTruthy();
    expect(screen.getAllByText(/Reventlow · V\. Linje/).length).toBeGreaterThan(0);
    const vaelger = screen.getByRole('group', { name: 'Udgave' });
    expect(within(vaelger).getAllByRole('button').map((b) => b.textContent)).toEqual(['DAA 2018-20', 'DAA 1939']); // én pr. udgave
    expect(screen.getByText(/Conrad var storkansler og gehejmeråd/)).toBeTruthy();
  });

  it('vælgeren skifter biografi og godser til den valgte udgave', () => {
    render(<PersonSide {...props()} />);
    expect(screen.getByRole('link', { name: 'Clausholm' }).getAttribute('href')).toBe('/besiddelse/e1');
    expect(screen.queryByRole('link', { name: 'Frijsenborg' })).toBeNull();
    fireEvent.click(within(screen.getByRole('group', { name: 'Udgave' })).getByRole('button', { name: /1939/ }));
    expect(screen.getByText(/Greve, f\. 21 April 1644/)).toBeTruthy();
    expect(screen.getByRole('link', { name: 'Frijsenborg' })).toBeTruthy();
    expect(screen.queryByRole('link', { name: 'Clausholm' })).toBeNull();
  });

  it('besiddelser viser perioderne ved navnet, samlet pr. gods (to udgaver, to perioder)', () => {
    render(<PersonSide {...props()} />);
    // 2018-20: 392 og 255 er foldet; samme gods, to perioder → én linje med begge.
    expect(screen.getByText('1712–38, 1755–')).toBeTruthy();
  });

  it('»Kilde i Aarbogen« viser to ens linjer (samme værk + ref) for en foldet person én gang (M-6)', () => {
    const v39 = 'Dansk Adels Aarbog – DAA 1939';
    const m = { ...model, sourcesBy: { '392': [
      { work: 'Dansk Adels Aarbog – DAA 2018-20', ref: 'V. Den grevelige linje af 1673, nr. 1', personId: '392', sourceId: '1', aar: 2018 },
      { work: v39, ref: '', personId: '1198', sourceId: '3', aar: 1939 },
      { work: v39, ref: '', personId: '1199', sourceId: '3', aar: 1939 },
    ] } } as unknown as Model;
    render(<PersonSide {...props({ model: m })} />);
    const footer = screen.getByText('Kilde i Aarbogen').closest('footer')!;
    expect(within(footer).getAllByText('§')).toHaveLength(2);
    expect(within(footer).getAllByText(v39)).toHaveLength(1);
  });

  it('familie med links til personsider; mangler siges med ord', () => {
    render(<PersonSide {...props()} />);
    expect(screen.getByRole('link', { name: 'Anna Margrethe Gabel' }).getAttribute('href')).toBe('/person/600');
    expect(screen.getByRole('link', { name: 'Ulrica Reventlow' }).getAttribute('href')).toBe('/person/500');
    expect(screen.getByText('Ikke registreret endnu.')).toBeTruthy(); // forældre
    expect(screen.queryByText('Embeder og hverv')).toBeNull(); // ingen embeder → ingen sektion (19/11)
    expect(screen.queryByText(/Ingen embeder/)).toBeNull();
    expect(screen.queryByText('Billeder og dokumenter')).toBeNull(); // tom → ingen sektion (19/11)
    expect(screen.getByText('Intet portræt registreret endnu.')).toBeTruthy();
  });

  it('tomme besiddelser og billeder: ingen sektion; med indhold vises den', () => {
    render(<PersonSide {...props({ detail: detalje({ estates: [] }) })} />);
    expect(screen.queryByText('Besiddelser')).toBeNull();
    expect(screen.queryByText(/Ingen besiddelser/)).toBeNull();
    expect(screen.queryByText('Billeder og dokumenter')).toBeNull();
  });

  it('gift med og børn: vises for gifte (børn også uden børn), ikke for ugifte uden børn', () => {
    const m2 = {
      ...model,
      ...buildModel({
        persons: [person('392', 'Conrad Reventlow', 1644), person('600', 'Anna Margrethe Gabel'), person('500', 'Ulrica Reventlow', 1686),
          person('501', 'Christian Reventlow'), person('502', 'Frederik Ahlefeldt')],
        unions: [{ id: 'f1', p1: '392', p2: '600', p2_name: null, year: null }, { id: 'f2', p1: '502', p2: '500', p2_name: null, year: null }],
        parentChild: [{ child: '500', parent: '392', union: 'f1' }, { child: '501', parent: '392', union: 'f1' },
          { child: '500', parent: '600', union: 'f1' }, { child: '501', parent: '600', union: 'f1' }],
      }),
    } as unknown as Model;
    const { unmount } = render(<PersonSide {...props({ model: m2, focusId: '501' })} />); // ugift, ingen børn (død ung)
    expect(screen.queryByText('Børn')).toBeNull();
    expect(screen.queryByText('Ingen børn registreret endnu.')).toBeNull();
    expect(screen.queryByText('Gift med')).toBeNull();
    expect(screen.queryByText(/Intet ægteskab/)).toBeNull();
    unmount();
    render(<PersonSide {...props({ model: m2, focusId: '500' })} />); // gift, ingen børn
    expect(screen.getByText('Gift med')).toBeTruthy();
    expect(screen.getByText('Børn')).toBeTruthy();
    expect(screen.getByText('Ingen børn registreret endnu.')).toBeTruthy();
  });

  // Børn pr. ægteskab i bogens rækkefølge (projektejeren 2026-11-21): Conrads 2018-20-numre V/2-7 (Gabel), V/8-17 (Hahn).
  const nrV = (n: number) => ({ sourceId: '1', linje: 'V', nr: n, nrLabel: null });
  const toAegteskaber = (medUdenAegteskab = false) => ({
    ...model,
    udgaver: [D18],
    bogNrBy: { '392': [nrV(1)], '503': [nrV(2)], '515': [nrV(3)], '570': [nrV(8)], '581': [nrV(9)] },
    ...buildModel({
      persons: [person('392', 'Conrad Reventlow', 1644), person('815', 'Anna Margrethe Gabel'), person('816', 'Sophie Amalie Hahn'),
        person('503', 'Friedrich'), person('515', 'Christian Detlef', 1671), person('570', 'Anna Margaretha', 1682),
        person('581', 'Charlotta Amalia', 1683), person('599', 'Ukendt Barn', 1700)],
      unions: [{ id: 'f265', p1: '392', p2: '815', p2_name: null, year: null }, { id: 'f266', p1: '392', p2: '816', p2_name: null, year: null }],
      parentChild: [
        { child: '515', parent: '392', union: 'f265' }, { child: '503', parent: '392', union: 'f265' },
        { child: '581', parent: '392', union: 'f266' }, { child: '570', parent: '392', union: 'f266' },
        ...(medUdenAegteskab ? [{ child: '599', parent: '392', union: null as unknown as string }] : []),
      ],
    }),
  }) as unknown as Model;
  const boerneDd = () => screen.getByText('Børn').nextElementSibling as HTMLElement;
  const linkNavne = (el: HTMLElement) => within(el).getAllByRole('link').map((l) => l.textContent ?? '');

  const medAeldreBarn = (): Model => ({
    ...model,
    bogNrBy: {
      '392': [{ ...nrV(1), stamtavle: true }],
      '500': [{ ...nrV(2), sourceId: '3', linje: 'IV' }],
      '501': [nrV(3), { ...nrV(3), sourceId: '3', linje: 'IV' }],
    },
    indexes: { ...model.indexes, konfByEdge: { '500|392': 'formodet' } },
  });

  it('børnelisten mærker kun barnet fra den ældre udgave efter konfidensordet', () => {
    render(<PersonSide {...props({ model: medAeldreBarn() })} />);
    // 2018-20 er valgt: barnet fra 1939 står som grå tekst (intet link), med mærket.
    expect(within(boerneDd()).queryByRole('link', { name: 'Ulrica Reventlow' })).toBeNull();
    const barn = within(boerneDd()).getByText('Ulrica Reventlow').closest('li')!;
    const maerke = within(barn).getByText('Kun i DAA 1939');
    expect(maerke.getAttribute('title')).toBe('Står i DAA 1939, men ikke i DAA 2018-20.');
    expect(within(barn).getByText('formodet').nextElementSibling).toBe(maerke);
    const soeskende = screen.getByRole('link', { name: 'Christian Reventlow' }).closest('li')!;
    expect(within(soeskende).queryByText(/Kun i/)).toBeNull();
    expect(within(boerneDd()).getAllByText('Kun i DAA 1939')).toHaveLength(1);
  });

  it('barnets egen side viser forklaringslinjen i headeren', () => {
    const { container } = render(<PersonSide {...props({ model: medAeldreBarn(), focusId: '500' })} />);
    const header = container.querySelector('header')!;
    expect(within(header).getByText('Nævnes kun i DAA 1939 og er ikke med i DAA 2018-20.')).toBeTruthy();
  });

  it('en person i begge udgaver har ingen forklaringslinje', () => {
    render(<PersonSide {...props({ model: medAeldreBarn(), focusId: '501' })} />);
    expect(screen.queryByText(/Nævnes kun i/)).toBeNull();
  });

  it('to ægteskaber: børn under »Med <hustru>« i bogens rækkefølge', () => {
    render(<PersonSide {...props({ model: toAegteskaber(), focusId: '392' })} />);
    const dd = boerneDd();
    const gabel = within(dd).getByText('Med Anna Margrethe Gabel').parentElement as HTMLElement;
    const hahn = within(dd).getByText('Med Sophie Amalie Hahn').parentElement as HTMLElement;
    expect(linkNavne(gabel).map((n) => n.split(' ')[0])).toEqual(['Friedrich', 'Christian']);
    expect(linkNavne(hahn).map((n) => n.split(' ')[0])).toEqual(['Anna', 'Charlotta']);
  });

  it('overskrifternes navne matcher »Gift med«', () => {
    render(<PersonSide {...props({ model: toAegteskaber(), focusId: '392' })} />);
    const gift = screen.getByText('Gift med').nextElementSibling as HTMLElement;
    const overskrifter = within(boerneDd()).getAllByText(/^Med /).map((e) => (e.textContent ?? '').replace(/^Med /, ''));
    expect(overskrifter).toHaveLength(2);
    for (const navn of overskrifter) expect(gift.textContent).toContain(navn);
  });

  it('barn uden ægteskab: »Ægteskab ikke registreret« + note, intet barn forsvinder', () => {
    render(<PersonSide {...props({ model: toAegteskaber(true), focusId: '392' })} />);
    const dd = boerneDd();
    expect(within(dd).getByText('Ægteskab ikke registreret')).toBeTruthy();
    expect(within(dd).getByText(BOERN_UDEN_AEGTESKAB)).toBeTruthy();
    expect(linkNavne(dd)).toHaveLength(5);
  });

  it('ét ægteskab: ingen »Med …«-overskrift', () => {
    const m = toAegteskaber();
    const et = { ...m, ...buildModel({ persons: [...m.persons], unions: [{ id: 'f265', p1: '392', p2: '815', p2_name: null, year: null }],
      parentChild: [{ child: '515', parent: '392', union: 'f265' }, { child: '503', parent: '392', union: 'f265' }] }) } as unknown as Model;
    render(<PersonSide {...props({ model: et, focusId: '392' })} />);
    expect(within(boerneDd()).queryByText(/^Med /)).toBeNull();
    expect(linkNavne(boerneDd()).map((n) => n.split(' ')[0])).toEqual(['Friedrich', 'Christian']);
  });

  describe('⚭ vielsesdato ved ægtefællen', () => {
    const giftDd = () => screen.getByText('Gift med').nextElementSibling as HTMLElement;
    const raekke = (navn: string) => within(giftDd()).getByRole('link', { name: navn }).closest('div') as HTMLElement;

    it('vielsesdatoen står efter hver hustrus livsdatoer', async () => {
      vielser.kald = [];
      vielser.svar = { '265': '⚭ 21. juli 1667', '266': '⚭ 1. maj 1681' };
      render(<PersonSide {...props({ model: toAegteskaber(), focusId: '392' })} />);
      expect(await within(giftDd()).findByText('⚭ 21. juli 1667')).toBeTruthy();
      expect(within(raekke('Anna Margrethe Gabel')).getByText('⚭ 21. juli 1667')).toBeTruthy();
      expect(within(raekke('Sophie Amalie Hahn')).getByText('⚭ 1. maj 1681')).toBeTruthy();
      expect(vielser.kald.at(-1)?.slice().sort()).toEqual(['265', '266']);
    });

    it('⚭ står efter ægtefællens livsdatoer, adskilt med komma; navnene holder linje', async () => {
      vielser.svar = { '265': '⚭ 21. juli 1667' };
      const m = { ...model, ...buildModel({
        persons: [person('392', 'Conrad Reventlow', 1644), { ...person('815', 'Anna Margrethe Gabel'), years: '* 1651 † 1678' }],
        unions: [{ id: 'f265', p1: '392', p2: '815', p2_name: null, year: null }], parentChild: [] }) } as unknown as Model;
      render(<PersonSide {...props({ model: m, focusId: '392' })} />);
      const linje = await within(giftDd()).findByText('* 1651 † 1678, ⚭ 21. juli 1667');
      const navn = within(giftDd()).getByRole('link', { name: 'Anna Margrethe Gabel' });
      expect(navn.compareDocumentPosition(linje) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    });

    it('par i to familier (sammenfoldet på tværs af udgaver): den mest præcise dato vinder', async () => {
      vielser.svar = { '265': '⚭ 1667', '300': '⚭ 21. juli 1667' };
      const m = { ...model, ...buildModel({ persons: [person('392', 'Conrad Reventlow', 1644), person('815', 'Anna Margrethe Gabel')],
        unions: [{ id: 'f265', p1: '392', p2: '815', p2_name: null, year: null }, { id: 'f300', p1: '392', p2: '815', p2_name: null, year: null }],
        parentChild: [] }) } as unknown as Model;
      render(<PersonSide {...props({ model: m, focusId: '392' })} />);
      expect(await within(giftDd()).findByText('⚭ 21. juli 1667')).toBeTruthy();
      expect(within(giftDd()).queryByText('⚭ 1667')).toBeNull();
    });

    // #737: vielsesstedet og noten om en anden udgaves uenige sted. Opdigtede steder; kilder = source-id'er (D39 = '3').
    describe('vielsessted', () => {
      const sted = (stedId: number, navn: string, forfaedre?: number[]) => ({ stedId, navn, detalje: null, faktatype: 'vielse', ...(forfaedre ? { forfaedre } : {}) });
      const parModel = () => ({ ...model, udgaver: [D39, D18], ...buildModel({ persons: [person('392', 'Conrad Reventlow', 1644), person('815', 'Anna Margrethe Gabel')],
        unions: [{ id: 'f265', p1: '392', p2: '815', p2_name: null, year: null }, { id: 'f300', p1: '392', p2: '815', p2_name: null, year: null }],
        parentChild: [] }) } as unknown as Model);

      it('dato og sted: stedet står ved datoen', async () => {
        vielser.svar = { '265': '⚭ 21. juli 1667' };
        vielser.steder = { '265': { sted: sted(10, 'Nordby'), kilder: ['1'] } };
        render(<PersonSide {...props({ model: parModel(), focusId: '392' })} />);
        expect(await within(giftDd()).findByText('⚭ 21. juli 1667 · Nordby')).toBeTruthy();
        expect(vielser.stederKald.at(-1)?.slice().sort()).toEqual(['265', '300']);
      });

      it('kun sted (ingen dato): stedet vises alligevel', async () => {
        vielser.steder = { '265': { sted: sted(10, 'Nordby'), kilder: ['1'] } };
        render(<PersonSide {...props({ model: parModel(), focusId: '392' })} />);
        expect(await within(giftDd()).findByText('⚭ Nordby')).toBeTruthy();
      });

      it.each([
        ['samme dato', { '265': '⚭ 21. juli 1667', '300': '⚭ 21. juli 1667' }, 'DAA 1939 har samme dato, men angiver stedet: Sydby'],
        ['anden dato', { '265': '⚭ 21. juli 1667', '300': '⚭ 1667' }, 'DAA 1939 angiver stedet: Sydby'],
      ])('uenige steder, %s: nyeste udgaves sted og en note om den ældres', async (_n, datoer, note) => {
        vielser.svar = datoer;
        vielser.steder = { '265': { sted: sted(10, 'Nordby'), kilder: ['1'] }, '300': { sted: sted(11, 'Sydby'), kilder: ['3'] } };
        render(<PersonSide {...props({ model: parModel(), focusId: '392' })} />);
        expect(await within(giftDd()).findByText(note)).toBeTruthy();
        expect(within(giftDd()).getByText('⚭ 21. juli 1667 · Nordby')).toBeTruthy();
      });

      it('uenig vielses- og skilsmissedato: nyeste udgaves vises, og den ældres står som noter', async () => {
        vielser.svar = { '265': '⚭ 1667', '300': '⚭ 1668' };
        vielser.kilder = { '265': { vielse: ['1'], skilsmisse: ['1'] }, '300': { vielse: ['3'], skilsmisse: ['3'] } };
        const aar = (a: string) => ({ dateMin: `${a}-01-01`, dateMax: `${a}-12-31` });
        const m = { ...parModel(), skilsmisser: { '265': aar('1670'), '300': aar('1672') } } as Model;
        render(<PersonSide {...props({ model: m, focusId: '392' })} />);
        expect(await within(giftDd()).findByText('DAA 1939 skriver: ⚭ 1668')).toBeTruthy();
        expect(within(giftDd()).getByText('DAA 1939 skriver: skilt 1672')).toBeTruthy();
        expect(within(giftDd()).getByText(/⚭ 1667/)).toBeTruthy();
      });

      it('over-/underordnet sted giver ingen note', async () => {
        vielser.steder = { '265': { sted: sted(10, 'Nordby', [11]), kilder: ['1'] }, '300': { sted: sted(11, 'Egnen'), kilder: ['3'] } };
        render(<PersonSide {...props({ model: parModel(), focusId: '392' })} />);
        expect(await within(giftDd()).findByText('⚭ Nordby')).toBeTruthy();
        expect(within(giftDd()).queryByText(/angiver stedet/)).toBeNull();
      });

      it('nyeste udgave uden sted: den ældres sted bruges, uden note', async () => {
        vielser.steder = { '300': { sted: sted(11, 'Sydby'), kilder: ['3'] } };
        render(<PersonSide {...props({ model: parModel(), focusId: '392' })} />);
        expect(await within(giftDd()).findByText('⚭ Sydby')).toBeTruthy();
        expect(within(giftDd()).queryByText(/angiver stedet/)).toBeNull();
      });

      it('fejl i stedopslaget: datoen står alene', async () => {
        vielser.stederFejl = true;
        vielser.svar = { '265': '⚭ 21. juli 1667' };
        render(<PersonSide {...props({ model: parModel(), focusId: '392' })} />);
        expect(await within(giftDd()).findByText('⚭ 21. juli 1667')).toBeTruthy();
      });
    });

    it('ægteskab uden vielsesfakta: ingen ⚭', async () => {
      vielser.svar = {};
      render(<PersonSide {...props({ model: toAegteskaber(), focusId: '392' })} />);
      await Promise.resolve();
      expect(within(giftDd()).queryByText(/⚭/)).toBeNull();
    });

    it('ægtefælle kun med navn (intet person-id): ingen ⚭ og intet crash', async () => {
      vielser.svar = { '7': '⚭ 1670' };
      const m = { ...model, ...buildModel({ persons: [person('392', 'Conrad Reventlow', 1644)],
        unions: [{ id: 'f7', p1: '392', p2: null, p2_name: 'Ukendt hustru', year: null }], parentChild: [] }) } as unknown as Model;
      render(<PersonSide {...props({ model: m, focusId: '392' })} />);
      expect(within(giftDd()).getByText('Ukendt hustru')).toBeTruthy();
      await Promise.resolve();
      expect(within(giftDd()).queryByText(/⚭/)).toBeNull();
    });
  });

  it('en sammenfoldet person har ingen »Optræder i Aarbogen som«-linje i toppen (kilderne står nederst)', () => {
    const m = {
      ...model,
      byId: { ...model.byId, '392': { ...model.byId['392'], mergedFrom: ['392', '255', '1198'] } },
      sourcesBy: { '392': [
        { work: 'DAA 2018-20', ref: 'V. Linje, nr. 1', kort: 'V, nr. 1', personId: '392', sourceId: '1', aar: 2018, slaegtled: 1 },
        { work: 'DAA 1939', ref: 's. 52', kort: 's. 52', personId: '1198', sourceId: '3', aar: 1939, slaegtled: null },
      ] },
    } as unknown as Model;
    render(<PersonSide {...props({ model: m })} />);
    expect(screen.queryByText(/Optræder i Aarbogen/)).toBeNull();
  });

  it('usikkert slægtskab vises med ordet', () => {
    const m = { ...model, indexes: { ...model.indexes, konfByEdge: { '500|392': 'formodet' } } } as unknown as Model;
    render(<PersonSide {...props({ model: m })} />);
    const ulrica = screen.getByRole('link', { name: 'Ulrica Reventlow' }).parentElement!;
    expect(within(ulrica).getByText('formodet')).toBeTruthy();
  });

  it('de første 7 embeder, så »Vis alle«', () => {
    const offices = Array.from({ length: 9 }, (_, i) => ({ label: `Embede ${i + 1}`, period: `${1660 + i}`, rolle: 'amtmand' }));
    render(<PersonSide {...props({ detail: detalje({ offices }) })} />);
    expect(screen.getByText('Embede 7')).toBeTruthy();
    expect(screen.queryByText('Embede 8')).toBeNull();
    fireEvent.click(screen.getByRole('button', { name: 'Vis alle 9 embeder og hverv' }));
    expect(screen.getByText('Embede 9')).toBeTruthy();
  });

  it('forældre: bogens »ukendt« siges kun, når det er registreret, både i hele slægtens model og i personens egne fakta', () => {
    const ukendt = 'Forældrene kendes ikke ifølge bogen.';
    const r1 = render(<PersonSide {...props({ model: { ...model, parentsUnknownByPerson: { '392': { grade: 'forælder ukendt', kilde: null } } } })} />);
    expect(screen.getByText(ukendt)).toBeTruthy();
    expect(screen.queryByText('Ikke registreret endnu.')).toBeNull();
    r1.unmount();
    // Personens kreds har ikke markeringen; den står i de fakta, siden henter alligevel.
    const med = (o: Partial<PublicPersonFactRow>) => detalje({ faktaInput: faktaInput([row({ faktatype: 'forældre_ukendt', vaerdi_tekst: 'forælder ukendt', ...o })]) });
    const r2 = render(<PersonSide {...props({ detail: med({}) })} />);
    expect(screen.getByText(ukendt)).toBeTruthy();
    r2.unmount();
    render(<PersonSide {...props({ detail: med({ conclusion_status: 'tilbagetrukket' }) })} />);
    expect(screen.queryByText(ukendt)).toBeNull();
    expect(screen.getByText('Ikke registreret endnu.')).toBeTruthy();
  });

  it('embeder: sektionen vises, når der er mindst ét', () => {
    render(<PersonSide {...props({ detail: detalje({ offices: [{ label: 'Amtmand', period: '1700', rolle: 'amtmand' }] }) })} />);
    expect(screen.getByText('Embeder og hverv')).toBeTruthy();
    expect(screen.getByText('Amtmand')).toBeTruthy();
  });

  it('henter: ingen »Ikke registreret« før detaljen er kommet', () => {
    render(<PersonSide {...props({ detail: null })} />);
    expect(screen.getAllByText('Henter …').length).toBeGreaterThan(0);
    expect(screen.queryByText(/Ingen embeder/)).toBeNull();
    expect(screen.queryByText('Embeder og hverv')).toBeNull(); // ingen tom boks under hentning
    expect(screen.getByText('Ikke registreret endnu.')).toBeTruthy(); // familien kommer fra modellen
  });

  // #607 pkt 3a: fakta-boksen står over biografien. Dukkede den først op med detaljen, skubbede den »Henter …« og
  // biografien ned. Alle personer har fakta (prod 3/12: 0 af 1.729 uden), så pladsen holdes fra starten.
  it('henter: fakta-boksen holder plads, til detaljen kommer', () => {
    const { rerender } = render(<PersonSide {...props({ detail: null })} />);
    const plads = screen.getByTestId('fakta-pladsholder');
    expect(plads.getAttribute('aria-hidden')).toBe('true');
    expect(within(plads).getAllByTestId('fakta-pladsholder-raekke').length).toBeGreaterThanOrEqual(2);
    rerender(<PersonSide {...props({ detail: detalje() })} />);
    expect(screen.queryByTestId('fakta-pladsholder')).toBeNull();
  });

  it('henter: udgavevælgerens plads holdes kun for personer, der står i flere udgaver (R38-21)', () => {
    const med = (ids: string[]) => ({ ...model, byId: { ...model.byId, '392': { ...model.byId['392'], mergedFrom: ids.map((personId) => ({ personId, linje: null, nr: null, nr_label: null })) } } }) as unknown as Model;
    const { rerender } = render(<PersonSide {...props({ detail: null, model: med(['392', '1198']) })} />);
    expect(screen.getByTestId('udgave-pladsholder')).toBeTruthy();
    rerender(<PersonSide {...props({ detail: null, model: med(['392', '255']) })} />); // to rækker i samme udgave
    expect(screen.queryByTestId('udgave-pladsholder')).toBeNull();
    rerender(<PersonSide {...props({ detail: null })} />);
    expect(screen.queryByTestId('udgave-pladsholder')).toBeNull();
    rerender(<PersonSide {...props({ model: med(['392', '1198']) })} />);
    expect(screen.queryByTestId('udgave-pladsholder')).toBeNull();
  });

  it('henter: overskriften »Biografi« står fast på bred skærm, men vises på telefonen først med teksten', () => {
    const { unmount } = render(<PersonSide {...props({ detail: null })} />);
    expect(screen.getByRole('heading', { name: 'Biografi' })).toBeTruthy();
    unmount();
    smal.v = true;
    try {
      const { rerender } = render(<PersonSide {...props({ detail: null })} />);
      expect(screen.queryByRole('heading', { name: 'Biografi' })).toBeNull();
      expect(screen.getAllByRole('status').some((e) => e.textContent === 'Henter …')).toBe(true);
      rerender(<PersonSide {...props()} />);
      expect(screen.getByRole('heading', { name: 'Biografi' })).toBeTruthy();
    } finally { smal.v = false; }
  });

  it('henter ikke ved fejl: ingen pladsholder, kun forklaringen', () => {
    render(<PersonSide {...props({ detail: null, detailError: 'PUBLIC_BIO_SOURCE_V2_UNAVAILABLE' })} />);
    expect(screen.queryByTestId('fakta-pladsholder')).toBeNull();
  });

  it('fejl: forklaring og »Prøv igen«, ikke tomme sektioner', () => {
    const onRetry = vi.fn();
    render(<PersonSide {...props({ detail: null, detailError: 'PUBLIC_BIO_SOURCE_V2_UNAVAILABLE', onRetry })} />);
    expect(screen.getByRole('alert').textContent).not.toContain('PUBLIC_BIO');
    fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' }));
    expect(onRetry).toHaveBeenCalled();
    expect(screen.queryByText(/Ingen embeder/)).toBeNull();
  });

  it('handlinger: Vis i stamtræet og Er vi i familie? er links; login-noten lover kun bogmærker', () => {
    const onFind = vi.fn();
    render(<PersonSide {...props({ onFindSlaegtskab: onFind })} />);
    expect(screen.getByRole('link', { name: 'Vis i stamtræet' }).getAttribute('href')).toBe('/slaegt/reventlow/stamtrae?fokus=392');
    const find = screen.getByRole('link', { name: 'Er vi i familie?' });
    expect(find.getAttribute('href')).toBe('/slaegtskab?a=392');
    fireEvent.click(find);
    expect(onFind).toHaveBeenCalled();
    expect(screen.getByText(/for at gemme Conrad Reventlow under dine bogmærker/)).toBeTruthy();
    expect(screen.queryByText(/er i familie/)).toBeNull();
  });

  it('indlogget: bogmærket står i højre spalte', () => {
    const onToggle = vi.fn();
    render(<PersonSide {...props({ loggetInd: true, onToggleBogmaerke: onToggle })} />);
    fireEvent.click(screen.getByRole('button', { name: 'Gem i bogmærker' }));
    expect(onToggle).toHaveBeenCalled();
  });

  it('Kopiér link lægger personens adresse i udklipsholderen', async () => {
    const writeText = vi.fn().mockResolvedValue(undefined);
    Object.assign(navigator, { clipboard: { writeText } });
    render(<PersonSide {...props()} />);
    fireEvent.click(screen.getByRole('button', { name: 'Kopiér link' }));
    expect(await screen.findByText('Linket er kopieret.')).toBeTruthy();
    expect(writeText).toHaveBeenCalledWith(`${window.location.origin}/person/392`);
  });

  describe('smal skærm (fase 9): handlinger ved navnet', () => {
    const foer = (a: Node, b: Node) => !!(a.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_FOLLOWING);
    const PORTRAET = { id: 'm1', slags: 'portræt', titel: 'Portræt', kunstner: 'Ukendt', datering: '1690', url: 'https://eksempel.dk/p.jpg' } as unknown as MediaItem;

    it('med portræt: én miniature før navnet', () => {
      smal.v = true;
      try {
        render(<PersonSide {...props({ detail: detalje({ media: [PORTRAET] }) })} />);
        const knapper = screen.getAllByRole('button', { name: /Vis portrættet af Conrad Reventlow større/ });
        expect(knapper).toHaveLength(1);
        expect(foer(knapper[0], screen.getByRole('heading', { level: 1 }))).toBe(true);
      } finally { smal.v = false; }
    });

    it('portrættets billedtekst og kilde står ved miniaturen (kilder vises, også når kun institutionen kendes)', () => {
      smal.v = true;
      try {
        const kunInstitution = { ...PORTRAET, titel: '', kunstner: '', datering: '', kildeInstitution: 'Frederiksborgmuseet' } as unknown as MediaItem;
        render(<PersonSide {...props({ detail: detalje({ media: [kunInstitution] }) })} />);
        expect(screen.getAllByText(/Frederiksborgmuseet/)).toHaveLength(2); // kort ved miniaturen, hel ved kilderne
        expect(screen.getByTestId('portraet-kreditering').textContent).toBe('Portræt: Frederiksborgmuseet');
      } finally { smal.v = false; }
    });

    it('den flyttede »Vis i præsensliste« er mindst 44 px høj', () => {
      smal.v = true;
      try {
        render(<PersonSide {...props({ onVisPraesens: vi.fn() })} />);
        expect(parseFloat(screen.getByRole('button', { name: 'Vis i præsensliste' }).style.minHeight)).toBeGreaterThanOrEqual(44);
      } finally { smal.v = false; }
    });

    it('billedet er på vej: miniaturens plads holdes; uden billede ingen ramme (R38-21)', () => {
      smal.v = true;
      try {
        const { rerender } = render(<PersonSide {...props({ detail: detalje({ media: null }) })} />);
        expect(screen.getByTestId('miniature-pladsholder')).toBeTruthy();
        rerender(<PersonSide {...props()} />);
        expect(screen.queryByTestId('miniature-pladsholder')).toBeNull();
      } finally { smal.v = false; }
    });

    it('familien venter på teksten, men højst 3 sekunder (R38-21)', () => {
      smal.v = true;
      vi.useFakeTimers();
      try {
        const { rerender } = render(<PersonSide {...props({ detail: null })} />);
        expect(screen.queryByText('Familie')).toBeNull();
        act(() => { vi.advanceTimersByTime(3000); });
        expect(screen.getByText('Familie')).toBeTruthy();
        rerender(<PersonSide {...props({ detail: null, focusId: '500' })} />);
        expect(screen.queryByText('Familie')).toBeNull(); // ny person: ny ventetid
        rerender(<PersonSide {...props({ detail: null, focusId: '500', detailError: 'fejl' })} />);
        expect(screen.getByText('Familie')).toBeTruthy();
      } finally { vi.useRealTimers(); smal.v = false; }
    });

    it('uden portræt: ingen tom portrætboks', () => {
      smal.v = true;
      try {
        render(<PersonSide {...props()} />);
        expect(screen.queryByRole('img', { name: 'Intet portræt' })).toBeNull();
      } finally { smal.v = false; }
    });

    it('Vis i stamtræet står før Familie; Er vi i familie? og Del findes én gang hver', () => {
      smal.v = true;
      try {
        render(<PersonSide {...props()} />);
        const stamtrae = screen.getByRole('link', { name: 'Vis i stamtræet' });
        expect(foer(stamtrae, screen.getByRole('heading', { name: 'Familie' }))).toBe(true);
        expect(screen.getAllByRole('link', { name: 'Er vi i familie?' })).toHaveLength(1);
        expect(screen.getAllByRole('button', { name: 'Del' })).toHaveLength(1);
        expect(screen.queryByRole('button', { name: /Det er (mig|dig)/ })).toBeNull();
      } finally { smal.v = false; }
    });

    it('indlogget: den primære handling først — bogmærket står efter Er vi i familie? og Del (#356)', () => {
      smal.v = true;
      try {
        render(<PersonSide {...props({ loggetInd: true, onToggleBogmaerke: vi.fn() })} />);
        const stamtrae = screen.getByRole('link', { name: 'Vis i stamtræet' });
        const del = screen.getByRole('button', { name: 'Del' });
        const bogmaerke = screen.getByRole('button', { name: 'Gem i bogmærker' });
        expect(foer(stamtrae, del)).toBe(true);
        expect(foer(del, bogmaerke)).toBe(true);
      } finally { smal.v = false; }
    });

    it('bred skærm: bogmærket står fortsat øverst i højre spalte', () => {
      render(<PersonSide {...props({ loggetInd: true, onToggleBogmaerke: vi.fn() })} />);
      expect(foer(screen.getByRole('button', { name: 'Gem i bogmærker' }), screen.getByRole('link', { name: 'Vis i stamtræet' }))).toBe(true);
    });

    it('bred skærm uændret: handlingerne i højre spalte efter Familie, portrætboksen findes', () => {
      render(<PersonSide {...props()} />);
      const stamtrae = screen.getByRole('link', { name: 'Vis i stamtræet' });
      expect(foer(screen.getByRole('heading', { name: 'Familie' }), stamtrae)).toBe(true);
      expect(screen.getByRole('img', { name: 'Intet portræt' })).toBeTruthy();
    });
  });

  it('bred skærm kopierer, også når browseren kan dele (desktop-Safari)', async () => {
    const share = vi.fn().mockResolvedValue(undefined); const writeText = vi.fn().mockResolvedValue(undefined);
    Object.defineProperty(navigator, 'share', { value: share, configurable: true, writable: true });
    Object.defineProperty(navigator, 'clipboard', { value: { writeText }, configurable: true, writable: true });
    try {
      render(<PersonSide {...props()} />);
      fireEvent.click(screen.getByRole('button', { name: 'Kopiér link' }));
      expect(await screen.findByText('Linket er kopieret.')).toBeTruthy();
      expect(share).not.toHaveBeenCalled();
    } finally { Object.defineProperty(navigator, 'share', { value: undefined, configurable: true, writable: true }); }
  });

  it('smal skærm: »Del« åbner telefonens delemenu med personens adresse; ingen status efter deling eller afbrydelse', async () => {
    smal.v = true;
    const share = vi.fn().mockResolvedValueOnce(undefined).mockRejectedValueOnce(new DOMException('x', 'AbortError'));
    Object.defineProperty(navigator, 'share', { value: share, configurable: true, writable: true });
    try {
      render(<PersonSide {...props()} />);
      expect(screen.queryByRole('button', { name: 'Kopiér link' })).toBeNull();
      const del = screen.getByRole('button', { name: 'Del' });
      fireEvent.click(del);
      await vi.waitFor(() => expect(share).toHaveBeenCalledTimes(1));
      expect(share.mock.calls[0][0].url).toBe(`${window.location.origin}/person/392`);
      fireEvent.click(del);
      await vi.waitFor(() => expect(share).toHaveBeenCalledTimes(2));
      expect(screen.getByRole('status').textContent).toBe('');
    } finally {
      smal.v = false;
      Object.defineProperty(navigator, 'share', { value: undefined, configurable: true, writable: true });
    }
  });

  it('»Det er mig«-knappen findes ikke længere på personsiden (flyttet til Min side)', () => {
    render(<PersonSide {...props({ meId: '500' })} />);
    expect(screen.queryByRole('button', { name: /Det er (mig|dig)/ })).toBeNull();
  });

  it('»Åbn i redaktionen« kun med redaktionHref, og som et rigtigt link', () => {
    const { unmount } = render(<PersonSide {...props()} />);
    expect(screen.queryByRole('link', { name: 'Åbn i redaktionen' })).toBeNull();
    unmount();
    render(<PersonSide {...props({ redaktionHref: '/redaktion/person/392' })} />);
    expect(screen.getByRole('link', { name: 'Åbn i redaktionen' }).getAttribute('href')).toBe('/redaktion/person/392');
  });

  it('»Vis i præsensliste« kun når handlingen gives (redaktionen)', () => {
    const onVisPraesens = vi.fn();
    const { unmount } = render(<PersonSide {...props()} />);
    expect(screen.queryByRole('button', { name: 'Vis i præsensliste' })).toBeNull();
    unmount();
    render(<PersonSide {...props({ onVisPraesens })} />);
    fireEvent.click(screen.getByRole('button', { name: 'Vis i præsensliste' }));
    expect(onVisPraesens).toHaveBeenCalled();
  });

  it('livsrejsen vises kun med steder og først, når geo er hentet', async () => {
    const punkt = { placeId: 'p1', navn: 'Clausholm', lat: 56.4, lon: 10.1, kind: 'fødsel', personId: '392', estateId: null, unionId: null, year: 1644, stedType: null, omtrentlig: false, laantFra: null, aar: [], aarUfuldstaendig: false };
    const medGeo = { ...model, geo: { points: [punkt], byPerson: { '392': [punkt] }, byEstate: {} } } as unknown as Model;
    const { unmount } = render(<PersonSide {...props({ model: medGeo, geoLoading: true })} />);
    expect(screen.queryByText('Livsrejse')).toBeNull();
    unmount();
    const u2 = render(<PersonSide {...props()} />);
    expect(screen.queryByText('Livsrejse')).toBeNull(); // ingen geo → ingen tom boks
    u2.unmount();
    render(<PersonSide {...props({ model: medGeo })} />);
    expect(screen.getByText('Livsrejse')).toBeTruthy();
    expect((await screen.findByTestId('livsrejse')).textContent).toContain('1 steder');
  });

  describe('livsrejsen hentes ved behov (R38-22)', () => {
    const steder = (faktatype: string) => ({ ...detalje().faktaInput!, stedForFakta: { '1': { stedId: 1, navn: 'Prøveby', detalje: null, faktatype } } }) as unknown as PersonDetailData['faktaInput'];
    const udenGeo = { ...model, geo: EMPTY_GEO } as unknown as Model;
    const tomGeo = { ...model, geo: { ...EMPTY_GEO } } as unknown as Model;

    it('personen har steder: afsnittet vises og beder om dem', () => {
      const onBehovGeo = vi.fn();
      render(<PersonSide {...props({ model: udenGeo, onBehovGeo, detail: detalje({ faktaInput: steder('fødsel') }) })} />);
      expect(screen.getByText('Livsrejse')).toBeTruthy();
      expect(onBehovGeo).toHaveBeenCalled();
    });
    it('ingen steder, eller kun fakta, kortet ikke bruger: intet afsnit, og intet hentes', () => {
      const onBehovGeo = vi.fn();
      const { rerender } = render(<PersonSide {...props({ model: udenGeo, onBehovGeo })} />);
      rerender(<PersonSide {...props({ model: udenGeo, onBehovGeo, detail: detalje({ faktaInput: steder('titel') }) })} />);
      expect(screen.queryByText('Livsrejse')).toBeNull();
      expect(onBehovGeo).not.toHaveBeenCalled();
    });
    it('stedopslaget fejlede: svaret er »måske«, og stederne hentes', () => {
      const onBehovGeo = vi.fn();
      const { rerender } = render(<PersonSide {...props({ model: udenGeo, onBehovGeo, detail: detalje({ stederUkendt: true }) })} />);
      expect(onBehovGeo).toHaveBeenCalled();
      rerender(<PersonSide {...props({ model: tomGeo, onBehovGeo, detail: detalje({ stederUkendt: true }) })} />);
      expect(screen.queryByText('Livsrejse')).toBeNull(); // hentet: der var ingen
    });
    it('vielsesstedernes opslag fejlede: også »måske«', async () => {
      vielser.stederFejl = true;
      render(<PersonSide {...props({ model: udenGeo })} />);
      expect(await screen.findByText('Livsrejse')).toBeTruthy();
    });
    it('hentet uden koordinater siges med ord; en fejl siges som fejl og kan prøves igen', () => {
      const d = detalje({ faktaInput: steder('død') });
      const onProevGeoIgen = vi.fn();
      const { rerender } = render(<PersonSide {...props({ model: tomGeo, detail: d })} />);
      expect(screen.getByText('Stederne kan ikke vises på et kort.')).toBeTruthy();
      rerender(<PersonSide {...props({ model: tomGeo, detail: d, geoFejl: true, onProevGeoIgen })} />);
      expect(screen.queryByText('Stederne kan ikke vises på et kort.')).toBeNull();
      expect(screen.getByText(/Kortet kunne ikke hentes/)).toBeTruthy();
      fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' }));
      expect(onProevGeoIgen).toHaveBeenCalled();
    });
  });

  it('billeder: på vej, fejlet og ingen er tre forskellige svar (R38-23)', () => {
    const { rerender } = render(<PersonSide {...props({ detail: detalje({ media: null }) })} />);
    expect(screen.getByText('Henter billeder …')).toBeTruthy();
    rerender(<PersonSide {...props({ detail: detalje({ mediaFejl: true }) })} />);
    expect(screen.getByText('Billederne kunne ikke hentes.')).toBeTruthy();
    expect(screen.queryByText('Intet portræt registreret endnu.')).toBeNull();
    rerender(<PersonSide {...props()} />);
    expect(screen.getByText('Intet portræt registreret endnu.')).toBeTruthy();
  });

  it('livsrejsen får fokus på personen, navneopslag fra modellen og et klik, der åbner den anden persons side', async () => {
    const punkt = { placeId: 'p1', navn: 'Clausholm', lat: 56.4, lon: 10.1, kind: 'fødsel', personId: '392', estateId: null, unionId: null, year: 1644, stedType: null, omtrentlig: false, laantFra: null, aar: [], aarUfuldstaendig: false };
    const medGeo = { ...model, geo: { points: [punkt], byPerson: { '392': [punkt] }, byEstate: {} } } as unknown as Model;
    const p = props({ model: medGeo });
    render(<PersonSide {...p} />);
    const kort = await screen.findByTestId('livsrejse');
    expect(kort.getAttribute('data-fokus')).toBe('392');
    expect(kort.getAttribute('data-navn')).toBe(medGeo.byId['392'].name);
    fireEvent.click(screen.getByRole('button', { name: 'hop' }));
    expect(p.onVisPerson).toHaveBeenCalledWith('501');
  });

  it('slægtskab over navnet: intet uden »Det er mig«, »Det er dig« på egen side, skifter uden genindlæsning', () => {
    const { rerender } = render(<PersonSide {...props()} />);
    expect(screen.queryByTestId('slaegtskab-kontekst')).toBeNull();
    rerender(<PersonSide {...props({ meId: '392' })} />);
    expect(screen.getByTestId('slaegtskab-kontekst').textContent).toBe('Det er dig');
    rerender(<PersonSide {...props({ meId: null })} />);
    expect(screen.queryByTestId('slaegtskab-kontekst')).toBeNull();
    rerender(<PersonSide {...props({ meId: '500' })} />);
    expect(screen.getByTestId('slaegtskab-kontekst').textContent).toMatch(/^Din forælder/);
  });

  // #541: fejlposten og den rigtige post (opdigtede poster; markeringer og koordinater på modellen).
  describe('henvisnings- og fejlposter', () => {
    const fejlModel = (): Model => ({
      ...model,
      byId: { ...model.byId, '700': { ...model.byId['501'], id: '700', name: 'Sophie Fejl', born: 1743, koen: 'kvinde' }, '701': { ...model.byId['501'], id: '701', name: 'Sophie Rigtig', born: 1745, koen: 'kvinde' } },
      udgaver: [D18, D39],
      canonicalIdById: { '700': '700', '701': '701' },
      koordinatForPersonRaekke: {
        '700': { sourceId: '3', nr: null, side: '57', provenance: 'placement' },
        '701': { sourceId: '3', nr: null, side: '58', provenance: 'placement' },
      },
      postMarkeringer: [{ fra: '700', til: '701', rolle: 'fejlpost_af' }],
    } as unknown as Model);

    it('fejlposten viser fejl-linjen i danger-farve med link til den rigtige post', () => {
      render(<PersonSide {...props({ model: fejlModel(), focusId: '700', detail: null })} />);
      const linje = screen.getByText(/nævner hende to gange: født 1743 \(s\. 57\) og født 1745 \(s\. 58\)/);
      expect(linje.style.color).not.toBe('');
      const link = within(linje).getByRole('link', { name: 'Sophie Rigtig' });
      expect(link.getAttribute('href')).toBe('/person/701');
    });

    it('den rigtige post viser spejllinjen med link til fejlposten', () => {
      render(<PersonSide {...props({ model: fejlModel(), focusId: '701', detail: null })} />);
      const spejl = screen.getByText(/nævner også hende på s\. 57 \(født 1743\); redaktionen vurderer, at den post er en fejl\./);
      expect(within(spejl).getByRole('link', { name: 'Sophie Fejl' }).getAttribute('href')).toBe('/person/700');
    });

    it('faktalisten viser en henvist posts afvigende værdi som dæmpet note (modellens markeringer når byggUdgaveFakta)', () => {
      const m = { ...fejlModel(), postMarkeringer: [{ fra: '255', til: '392', rolle: 'henviser_til' }],
        koordinatForPersonRaekke: { '392': { sourceId: '1', nr: null, side: '201', provenance: 'placement' }, '255': { sourceId: '1', nr: null, side: '137', provenance: 'placement' } },
      } as unknown as Model;
      const rows = [
        row({ faktatype: 'fødsel', date_raw: '1644', date_min: '1644-01-01', date_max: '1644-12-31' }),
        row({ person_id: 255, faktatype: 'fødsel', date_raw: '1650', date_min: '1650-01-01', date_max: '1650-12-31', record_ref: 'rec-iii58', record_label: 'III-58', citation_label: 'DAA 2018-20, s. 137' }),
      ];
      render(<PersonSide {...props({ model: m, detail: detalje({ faktaInput: faktaInput(rows) }) })} />);
      expect(screen.getByText(/nævner .* også på s\. 137: .*1650/)).toBeTruthy();
    });
  });
});
