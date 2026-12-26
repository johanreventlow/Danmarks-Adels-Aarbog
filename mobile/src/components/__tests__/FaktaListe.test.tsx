// #537 variant B (paritet med web's PersonFakta): en ingifts navne-linje med udskilte fornavne vises som
// »Fornavne« + egen »Fødenavn«-række; uden fornavne »Navn«; født i slægten »Fornavne« og ingen Fødenavn-række.
// Opdigtede navne og udgaver.
import { fireEvent, render } from '@testing-library/react-native';
import { byggUdgaveFakta, VURDERING_FORKLARING } from '@daa/core';
import type { UdgaveFaktaLinje, UdgaveFaktaVisning } from '@daa/core';
import { FaktaListe } from '../FaktaListe';

const linje = (faktatype: string, vaerdi: string, ekstra: Partial<UdgaveFaktaLinje> = {}): UdgaveFaktaLinje => ({
  noegle: `${faktatype}:${vaerdi}`, faktatype, vaerdi, kilder: [], omstridt: false, andre: [], noter: [], ...ekstra,
});
const visning = (...linjer: UdgaveFaktaLinje[]): UdgaveFaktaVisning => ({ linjer, kunI: [] });

test('ingift med fødenavn: »Fornavne: Anna« og »Fødenavn: Hansen«', () => {
  const v = render(<FaktaListe visning={visning(linje('navn', 'Anna Hansen', { fornavne: 'Anna' }), linje('fødenavn', 'Hansen'))} />);
  expect(v.getByText('Fornavne')).toBeTruthy();
  expect(v.getByText('Anna')).toBeTruthy();
  expect(v.getByText('Fødenavn')).toBeTruthy();
  expect(v.getByText('Hansen')).toBeTruthy();
  expect(v.queryByText('Navn')).toBeNull();
  expect(v.queryByText('Anna Hansen')).toBeNull();
});

test('ingift uden fødenavn: »Navn: Anna Hansen« (variant A)', () => {
  const v = render(<FaktaListe visning={visning(linje('navn', 'Anna Hansen'))} />);
  expect(v.getByText('Navn')).toBeTruthy();
  expect(v.getByText('Anna Hansen')).toBeTruthy();
  expect(v.queryByText('Fornavne')).toBeNull();
});

test('født i slægten: »Fornavne« og ingen Fødenavn-række eller deling', () => {
  const v = render(<FaktaListe foedt visning={visning(linje('navn', 'Carl Hansen', { fornavne: 'Carl' }), linje('fødenavn', 'Hansen'))} />);
  expect(v.getByText('Fornavne')).toBeTruthy();
  expect(v.getByText('Carl Hansen')).toBeTruthy();
  expect(v.queryByText('Fødenavn')).toBeNull();
});

// #552: redaktionens oplysning (opdigtede værdier).
const KIRKEBOG = { tekst: 'Kilde: kirkebogen for Eksempelby', vurdering: false };
const VURDERET = { tekst: 'jf. DAA 1939, s. 9', vurdering: true };

const D39 = { sourceId: '3', label: 'DAA 1939', aar: 1939 };
const INFO = 'Hvad betyder »jf.«?';
const tekster = (v: ReturnType<typeof render>) => JSON.stringify(v.toJSON());
const raekkefoelge = (v: ReturnType<typeof render>, dele: string[]) => {
  const t = tekster(v);
  const pos = dele.map((d) => t.indexOf(d));
  expect(pos.every((p) => p >= 0)).toBe(true);
  expect(pos).toEqual([...pos].sort((a, b) => a - b));
};
const doed = (o: Partial<UdgaveFaktaLinje>) => <FaktaListe visning={visning(linje('død', '1741', o))} />;

test('under_bogens_ord: efter bogens ord, noter og »Andre udsagn«, samlet for skærmlæseren', () => {
  const v = render(doed({ redaktionens: [{ vaerdi: '1747', kilder: [KIRKEBOG] }],
    noter: [{ art: 'skriver', udgave: D39, vaerdier: ['1742'] }],
    andre: [{ assertionId: '-1', value: '1743', source: { kind: 'import', label: 'DAA 1939', recordRef: null } }] }));
  raekkefoelge(v, ['1741', 'DAA 1939 skriver: 1742', 'Andre udsagn', '1743', 'Redaktionens oplysning: 1747', KIRKEBOG.tekst]);
  let samlet = v.getByText('Redaktionens oplysning: 1747').parent;
  while (samlet && !samlet.props.accessible) samlet = samlet.parent;
  expect(samlet).toBeTruthy();
  expect(v.queryByLabelText(INFO)).toBeNull();
});

test('linjen_selv: værdien som før og derunder mærket med kilden', () => {
  const v = render(doed({ erRedaktionens: [KIRKEBOG] }));
  raekkefoelge(v, ['1741', 'Redaktionens oplysning. Kilde: kirkebogen for Eksempelby']);
  expect(tekster(v)).not.toContain('Redaktionens oplysning:');
});

test('mærke_uden_punktum: uden kilde står mærket alene', () => {
  const v = render(doed({ erRedaktionens: [] }));
  expect(v.getByText('Redaktionens oplysning')).toBeTruthy();
});

test('uden registreret kilde er der ingen kildelinje, og skærmlæseren læser oplysningen som ét element', () => {
  const v = render(doed({ redaktionens: [{ vaerdi: '1747', kilder: [] }] }));
  let gruppe = v.getByText('Redaktionens oplysning: 1747').parent;
  while (gruppe && !gruppe.props.accessible) gruppe = gruppe.parent;
  expect(gruppe).toBeTruthy();
  expect(tekster(v)).not.toContain('Kilde');
});

test('note_vises_aldrig: på linjen, under bogens ord, under »Andre udsagn« og under »Kun i …«', () => {
  const p = (id: number, person: number, fakt: number, type: string, v: string, o: object = {}) => ({ person_id: person, fact_id: fakt, faktatype: type,
    conclusion_status: 'afklaret', assertion_id: id, chosen: true, vaerdi_tekst: v, date_raw: null, date_min: null, date_max: null, date_qualifier: null,
    date_certainty: null, source_id: person === -1 ? 1 : 3, source_label: person === -1 ? 'DAA 2018-20' : 'DAA 1939', side: null, record_ref: null,
    record_label: null, citation_label: null, ...o });
  const egen = { source_id: null, source_label: null };
  const rows = [p(1, -1, 10, 'død', '1741', { chosen: false }), p(2, -1, 10, 'død', '1747', egen), p(3, -1, 11, 'dåb', '1701', egen),
    p(4, -1, 12, 'begravelse', '1742'), p(5, -1, 12, 'begravelse', '1743', { ...egen, chosen: false }),
    p(6, -2, 13, 'titel', 'greve', { chosen: false }), p(7, -2, 13, 'titel', 'lensgreve', egen)];
  const egne = ['2', '3', '5', '7'];
  const v = render(<FaktaListe visning={byggUdgaveFakta({ rows, udgaver: [D39, { sourceId: '1', label: 'DAA 2018-20', aar: 2018 }], udgaveForPersonRaekke: { '-1': '1', '-2': '3' },
    egneUdenKilde: new Set(egne), fritekstKilde: Object.fromEntries(egne.map((x) => [x, ['HEMMELIG note']])) }, '1')} />);
  for (const t of ['Redaktionens oplysning: 1747', 'Redaktionens oplysning: lensgreve']) expect(v.getByText(t)).toBeTruthy();
  expect(v.getAllByText('Redaktionens oplysning')).toHaveLength(2);
  expect(tekster(v)).not.toMatch(/HEMMELIG|Kilde/);
});

test('under_kun_i: under den række, den hører til', () => {
  const v = render(<FaktaListe visning={{ linjer: [], kunI: [
    { udgave: D39, faktatype: 'titel', vaerdier: ['greve', 'baron'], redaktionens: [{ vaerdi: 'lensgreve', ved: 'greve', kilder: [KIRKEBOG] }] },
    { udgave: D39, faktatype: 'dåb', vaerdier: ['1701'] },
  ] }} />);
  raekkefoelge(v, ['Kun i DAA 1939', 'Titel: greve; baron', 'Redaktionens oplysning til »greve«: lensgreve', KIRKEBOG.tekst, 'Døbt: 1701']);
});

test('info_kun_ved_vurdering: ⓘ kan trykkes og ligger ikke inde i en samlet gruppe', () => {
  const v = render(doed({ redaktionens: [{ vaerdi: '1747', kilder: [KIRKEBOG, VURDERET] }] }));
  expect(v.getAllByLabelText(INFO)).toHaveLength(1);
  // kilderne læses som egne linjer, så oplysningens tekst må ikke også sige dem
  expect(v.getByText('Redaktionens oplysning: 1747').props.accessibilityLabel).toBeUndefined();
  expect(v.getByText(VURDERET.tekst).props.style).toEqual(expect.arrayContaining([expect.objectContaining({ flexShrink: 1 })]));
  for (let n = v.getByLabelText(INFO).parent; n; n = n.parent) {
    if (n.props.accessibilityLabel !== INFO) expect(n.props.accessible).not.toBe(true);
  }
  fireEvent.press(v.getByLabelText(INFO));
  expect(v.getByText(VURDERING_FORKLARING)).toBeTruthy();
});

test('to_oplysninger: begge med hver sin kilde', () => {
  const v = render(doed({ redaktionens: [{ vaerdi: '1747', kilder: [KIRKEBOG] }, { vaerdi: '1748', kilder: [VURDERET] }] }));
  raekkefoelge(v, ['Redaktionens oplysning: 1747', KIRKEBOG.tekst, 'Redaktionens oplysning: 1748', VURDERET.tekst]);
});

// Træets form: typer og børn; tekst er »#«. Sammensatte værter er væk i toJSON, så en ekstra View ville stå her.
type Node = { type: string; children: (Node | string)[] | null };
const form = (n: Node | string): string =>
  typeof n === 'string' ? '#' : `${n.type}(${(n.children ?? []).map(form).join(',')})`;

test('uden_felter_uaendret: værdikolonnen og »Kun i«-blokken har samme struktur som før', () => {
  const v = render(<FaktaListe visning={{ linjer: [linje('død', '1741', {
    noter: [{ art: 'skriver', udgave: D39, vaerdier: ['1742'] }],
    andre: [{ assertionId: '-1', value: '1743', source: { kind: 'import', label: 'DAA 1939', recordRef: null } }],
  })], kunI: [{ udgave: D39, faktatype: 'dåb', vaerdier: ['1701'] }] }} />);
  const [raekke, kunI] = (v.toJSON() as unknown as { children: Node[] }).children;
  const T = 'Text(#)';
  // værdi, note og »Andre udsagn« (overskrift + ét udsagn med kilde)
  expect(form(raekke.children![1])).toBe(`View(${T},${T},View(${T},View(${T},${T})))`);
  expect(form(kunI)).toBe(`View(${T},${T})`);
});
