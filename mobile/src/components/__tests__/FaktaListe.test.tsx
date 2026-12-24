// #537 variant B (paritet med web's PersonFakta): en ingifts navne-linje med udskilte fornavne vises som
// »Fornavne« + egen »Fødenavn«-række; uden fornavne »Navn«; født i slægten »Fornavne« og ingen Fødenavn-række.
// Opdigtede navne og udgaver.
import { fireEvent, render } from '@testing-library/react-native';
import { VURDERING_FORKLARING } from '@daa/core';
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
  // uden gruppe bærer oplysningens tekst selv kilderne til skærmlæseren
  expect(v.getByLabelText(`Redaktionens oplysning: 1747. ${KIRKEBOG.tekst}. ${VURDERET.tekst}`)).toBeTruthy();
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

test('uden_felter_uaendret: kun navn, værdi og »Kun i …«', () => {
  const v = render(<FaktaListe visning={{ linjer: [linje('død', '1741')], kunI: [{ udgave: D39, faktatype: 'dåb', vaerdier: ['1701'] }] }} />);
  expect(v.UNSAFE_queryAllByProps({ accessible: true })).toHaveLength(0);
  expect(tekster(v)).not.toContain('Redaktionens');
});
