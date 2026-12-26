// @vitest-environment jsdom
// B11 (spec 2026-10-29 §4.4) + 6e-1 (spec 2026-11-12 §5.2-5.3): fakta-sektionen i persondetaljen med kildetekster
// (uden arbejdsgangsmærker, decisions 2026-11-12) og noter om den anden udgave.
import { fireEvent, render, screen } from '@testing-library/react';
import { byggUdgaveFakta, type Udgave, type UdgaveFaktaLinje, type UdgaveFaktaVisning } from '@daa/core';
import { describe, expect, it } from 'vitest';
import { PersonFakta, VURDERING_INFO_NAVN } from '../PersonFakta';

const D39: Udgave = { sourceId: '3', label: 'DAA 1939', aar: 1939 };

const linje = (o: Partial<UdgaveFaktaLinje>): UdgaveFaktaLinje => ({
  noegle: o.faktatype ?? 'x', faktatype: 'navn', vaerdi: '', kilder: [], omstridt: false, andre: [], noter: [], ...o,
});

const visning: UdgaveFaktaVisning = {
  linjer: [
    linje({ noegle: '1', faktatype: 'navn', vaerdi: 'Anna',
      kilder: [{ kind: 'bundet', label: 'DAA 2018-20, s. 45 · I-32', recordRef: 'r1' }] }),
    linje({ noegle: '2', faktatype: 'fødsel', vaerdi: '1701',
      kilder: [{ kind: 'import', label: 'DAA 1939, s. 123', recordRef: null }] }),
    linje({ noegle: '3', faktatype: 'begravelse', vaerdi: '—',
      kilder: [{ kind: 'ingen', label: 'Kilde ikke registreret', recordRef: null }] }),
    linje({ noegle: '4', faktatype: 'død', vaerdi: '', omstridt: true,
      andre: [
        { assertionId: '41', value: '1760', source: { kind: 'import', label: 'DAA 2018-20', recordRef: null } },
        { assertionId: '42', value: '1761', source: { kind: 'import', label: 'DAA 1939, s. 9', recordRef: null } },
      ] }),
  ],
  kunI: [],
};
const tom: UdgaveFaktaVisning = { linjer: [], kunI: [] };

describe('PersonFakta', () => {
  // #687: stedet står dæmpet efter værdien; uden sted er linjen som før
  it('viser stedet efter værdien med » · « som skilletegn', () => {
    const { container } = render(<PersonFakta error={false} visning={{ linjer: [
      linje({ noegle: '1', faktatype: 'begravelse', vaerdi: '29. juni 1700', sted: 'Testrup Kirke (koret)' }),
      linje({ noegle: '2', faktatype: 'fødsel', vaerdi: '1701' }),
    ], kunI: [] }} />);
    expect(screen.getByTestId('fakta-sted').textContent).toBe(' · Testrup Kirke (koret)');
    expect(container.textContent).toContain('29. juni 1700 · Testrup Kirke (koret)');
    expect(screen.getAllByTestId('fakta-sted')).toHaveLength(1);
  });
  // #731: uenighed om stedet vises som note under linjen; »✓ også« vises ikke
  it('viser stednoten under linjen og »Kun i …« med sted', () => {
    const { container } = render(<PersonFakta error={false} visning={{ linjer: [
      linje({ noegle: '1', faktatype: 'begravelse', vaerdi: '29. juni 1700', sted: 'Testrup Kirke',
        noter: [{ art: 'sted', udgave: D39, steder: ['Prøveholm Slot'], sammeDato: true }, { art: 'enig', udgave: { sourceId: '4', label: 'DAA 2012', aar: 2012 } }] }),
    ], kunI: [{ udgave: D39, faktatype: 'død', vaerdier: ['12. juli 1700', '1701'], steder: ['Prøveholm Slot', null] }] }} />);
    expect(container.textContent).toContain('DAA 1939 har samme dato, men angiver stedet: Prøveholm Slot');
    expect(container.textContent).not.toContain('✓ også');
    expect(container.textContent).toContain('Død: 12. juli 1700 · Prøveholm Slot; 1701');
  });
  // Projektejeren 30/11: en ingifts navn rummer også pigenavnet, så rækken hedder kun »Fornavne« for født i slægten.
  it('navne-rækken hedder »Fornavne« for født i slægten, ellers »Navn«', () => {
    const v: UdgaveFaktaVisning = { linjer: [linje({ noegle: '1', faktatype: 'navn', vaerdi: 'Anna Hansen' })], kunI: [] };
    const { rerender } = render(<PersonFakta visning={v} error={false} />);
    expect(screen.getByText('Navn')).toBeTruthy();
    expect(screen.queryByText('Fornavne')).toBeNull();
    rerender(<PersonFakta visning={v} error={false} foedtISlaegten />);
    expect(screen.getByText('Fornavne')).toBeTruthy();
  });
  // #537: ingift, hvis visning også viser fødenavnet — navnet står delt i to rækker (opdigtet navn).
  it('ingift med fødenavn: »Fornavne: Anna« og »Fødenavn: Hansen«', () => {
    render(<PersonFakta visning={{ linjer: [
      linje({ noegle: '1', faktatype: 'navn', vaerdi: 'Anna Hansen', fornavne: 'Anna' }),
      linje({ noegle: '2', faktatype: 'fødenavn', vaerdi: 'Hansen' }),
    ], kunI: [] }} error={false} />);
    expect(screen.getByText('Fornavne')).toBeTruthy();
    expect(screen.getByText('Anna')).toBeTruthy();
    expect(screen.getByText('Fødenavn')).toBeTruthy();
    expect(screen.getByText('Hansen')).toBeTruthy();
    expect(screen.queryByText('Anna Hansen')).toBeNull();
    expect(screen.queryByText('Navn')).toBeNull();
  });
  it('delt navn: en anden udgave, der kun skriver fornavnene, står »(uden fødenavn)«', () => {
    render(<PersonFakta visning={{ linjer: [
      linje({ noegle: '1', faktatype: 'navn', vaerdi: 'Anna Hansen', fornavne: 'Anna',
        noter: [{ art: 'skriver', udgave: D39, vaerdier: ['Anna'] }] }),
    ], kunI: [] }} error={false} />);
    expect(screen.getByText('DAA 1939 skriver: Anna (uden fødenavn)')).toBeTruthy();
  });
  it('delte fornavne fra det rensede navn: bogens tekst står ved siden af (#521)', () => {
    const D18: Udgave = { sourceId: '1', label: 'DAA 2018-20', aar: 2018 };
    render(<PersonFakta visning={{ linjer: [
      linje({ noegle: '1', faktatype: 'navn', vaerdi: 'Anna komtesse Hansen', fornavne: 'Anna',
        bogensNavn: { udgave: D18, vaerdi: 'Anna komtesse Hansen' } }),
    ], kunI: [] }} error={false} />);
    expect(screen.getByText('Fornavne')).toBeTruthy();
    expect(screen.getByText('Anna')).toBeTruthy();
    expect(screen.getByText('DAA 2018-20 skriver: Anna komtesse Hansen')).toBeTruthy();
  });
  it('født i slægten: ingen deling og ingen Fødenavn-række (projektejeren 30/11, variant A)', () => {
    const D18: Udgave = { sourceId: '1', label: 'DAA 2018-20', aar: 2018 };
    render(<PersonFakta foedtISlaegten visning={{ linjer: [
      linje({ noegle: '1', faktatype: 'navn', vaerdi: 'Anna komtesse Holm', fornavne: 'Anna',
        bogensNavn: { udgave: D18, vaerdi: 'Anna komtesse Holm' } }),
      linje({ noegle: '2', faktatype: 'fødenavn', vaerdi: 'Holm' }),
    ], kunI: [] }} error={false} />);
    expect(screen.getByText('Fornavne')).toBeTruthy();
    expect(screen.getByText('Anna komtesse Holm')).toBeTruthy();
    expect(screen.queryByText('Fødenavn')).toBeNull();
    expect(screen.queryByText('DAA 2018-20 skriver: Anna komtesse Holm')).toBeNull();
  });
  // #543 (projektejeren 2/12): født i slægten med renset navn — det valgte navn vises, bogens tekst under; »Navn«, når
  // navnet rummer slægtsnavnet, ellers »Fornavne« (opdigtede navne).
  it('født i slægten med renset navn med slægtsnavn: »Navn« + bogens tekst under (#543)', () => {
    const D18: Udgave = { sourceId: '1', label: 'DAA 2018-20', aar: 2018 };
    render(<PersonFakta foedtISlaegten visning={{ linjer: [
      linje({ noegle: '1', faktatype: 'navn', vaerdi: 'Anna Comtesse Holm',
        valgtNavn: { vaerdi: 'Anna Holm', udgave: D18, medSlaegtsnavn: true } }),
    ], kunI: [] }} error={false} />);
    expect(screen.getByText('Navn')).toBeTruthy();
    expect(screen.queryByText('Fornavne')).toBeNull();
    expect(screen.getByText('Anna Holm')).toBeTruthy();
    expect(screen.getByText('DAA 2018-20 skriver: Anna Comtesse Holm')).toBeTruthy();
  });
  it('født i slægten med renset navn uden slægtsnavn: »Fornavne« + bogens tekst under (#543)', () => {
    const D18: Udgave = { sourceId: '1', label: 'DAA 2018-20', aar: 2018 };
    render(<PersonFakta foedtISlaegten visning={{ linjer: [
      linje({ noegle: '1', faktatype: 'navn', vaerdi: 'Anna de Holm',
        valgtNavn: { vaerdi: 'Anna', udgave: D18, medSlaegtsnavn: false } }),
    ], kunI: [] }} error={false} />);
    expect(screen.getByText('Fornavne')).toBeTruthy();
    expect(screen.getByText('Anna')).toBeTruthy();
    expect(screen.getByText('DAA 2018-20 skriver: Anna de Holm')).toBeTruthy();
  });
  // 2026-11-19: kilden står ikke under hvert faktum; »Kilde i Aarbogen« nederst på personsiden er nok.
  it('viser overskrift og værdier uden kildelinje pr. faktum og uden arbejdsgangsmærker', () => {
    const { container } = render(<PersonFakta visning={visning} error={false} />);
    expect(screen.getByText('Fakta')).toBeTruthy();
    expect(screen.getByText('Anna')).toBeTruthy();
    expect(screen.queryByText('DAA 2018-20, s. 45 · I-32')).toBeNull();
    expect(screen.queryByText('DAA 1939, s. 123')).toBeNull();
    expect(screen.queryByText('Kilde ikke registreret')).toBeNull();
    expect(container.textContent).not.toContain('bundet til bogens post');
    expect(container.textContent).not.toContain('oprindelige import');
  });

  it('en sammenlagt linje viser værdien én gang uden kilder', () => {
    render(<PersonFakta visning={{ linjer: [linje({ faktatype: 'titel', vaerdi: 'Greve', kilder: [
      { kind: 'bundet', label: 'DAA 2018-20, s. 137 · III-58', recordRef: 'a' },
      { kind: 'bundet', label: 'DAA 2018-20, s. 201-202 · V-1', recordRef: 'b' },
    ] })], kunI: [] }} error={false} />);
    expect(screen.getAllByText('Greve')).toHaveLength(1);
    expect(screen.queryByText('DAA 2018-20, s. 137 · III-58')).toBeNull();
  });

  it('omstridt viser mærket og Andre udsagn med hver sin kilde', () => {
    render(<PersonFakta visning={visning} error={false} />);
    expect(screen.getByText('omstridt')).toBeTruthy();
    expect(screen.getByText('Andre udsagn')).toBeTruthy();
    expect(screen.getByText('1761')).toBeTruthy();
    expect(screen.getByText('DAA 1939, s. 9')).toBeTruthy();
  });

  // 2026-11-19: enighed vises ikke; kun når den anden bog siger noget andet.
  it('viser ikke ✓ også i DAA 1939 under en enig linje', () => {
    render(<PersonFakta visning={{ linjer: [linje({ faktatype: 'fødsel', vaerdi: '21. april 1644',
      noter: [{ art: 'enig', udgave: D39 }] })], kunI: [] }} error={false} />);
    expect(screen.getByText('21. april 1644')).toBeTruthy();
    expect(screen.queryByText(/også i/)).toBeNull();
  });

  it('viser DAA 1939 skriver: a; b', () => {
    render(<PersonFakta visning={{ linjer: [linje({ faktatype: 'død', vaerdi: '1708',
      noter: [{ art: 'skriver', udgave: D39, vaerdier: ['a', 'b'] }] })], kunI: [] }} error={false} />);
    expect(screen.getByText('DAA 1939 skriver: a; b')).toBeTruthy();
  });

  it('viser Kun i DAA 1939 sidst', () => {
    const { container } = render(<PersonFakta visning={{
      linjer: [linje({ faktatype: 'navn', vaerdi: 'Conrad' })],
      kunI: [{ udgave: D39, faktatype: 'begravelse', vaerdier: ['Herlufsholm', 'Sorø'] }],
    }} error={false} />);
    const overskrift = screen.getByText('Kun i DAA 1939');
    expect(screen.getByText('Begravet: Herlufsholm; Sorø')).toBeTruthy();
    expect(screen.getByText('Conrad').compareDocumentPosition(overskrift) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy();
    expect(container.textContent?.endsWith('Begravet: Herlufsholm; Sorø')).toBe(true);
  });

  it('kun kunI uden egne linjer viser stadig sektionen', () => {
    render(<PersonFakta visning={{ linjer: [], kunI: [{ udgave: D39, faktatype: 'død', vaerdier: ['1708'] }] }} error={false} />);
    expect(screen.getByText('Fakta')).toBeTruthy();
    expect(screen.getByText('Død: 1708')).toBeTruthy();
  });

  it('fejl viser »Fakta kunne ikke hentes«', () => {
    render(<PersonFakta visning={null} error={true} />);
    expect(screen.getByText('Fakta kunne ikke hentes')).toBeTruthy();
  });

  it('tom visning uden fejl renderer intet', () => {
    expect(render(<PersonFakta visning={tom} error={false} />).container.textContent).toBe('');
    expect(render(<PersonFakta visning={null} error={false} />).container.textContent).toBe('');
  });

  // #541: ogsaaSom = dæmpede noter under linjen; daempet = hele linjen er en dæmpet note (opdigtede data).
  it('viser ogsaaSom som dæmpet note under linjen og daempet som hel dæmpet linje', () => {
    const o = { udgave: D39, frase: 'på s. 57', vaerdi: '1702', fejl: true };
    const v: UdgaveFaktaVisning = { linjer: [
      linje({ noegle: '1', faktatype: 'fødsel', vaerdi: '1749', ogsaaSom: [o] }),
      linje({ noegle: '2', faktatype: 'død', vaerdi: '1800', daempet: { udgave: D39, frase: 'som IV-1', vaerdi: '1801', fejl: false } }),
    ], kunI: [] };
    render(<PersonFakta visning={v} error={false} koen="kvinde" />);
    const note = screen.getByText('DAA 1939 nævner hende også på s. 57: 1702 (formentlig fejl i bogen)');
    expect(note.style.color).toBe(screen.getByText('DAA 1939 nævner hende også som IV-1: 1801').style.color);
    expect(note.style.color).not.toBe('');
    expect(screen.getByText('DAA 1939 nævner hende også som IV-1: 1801')).toBeTruthy();
    // den dæmpede linje har ingen værdi-celle ved siden af
    expect(screen.queryByText('1801')).toBeNull();
  });
});

// #389 (projektejeren 1/12): redaktionens vurdering vises som »jf. …« med et ⓘ, der forklarer den (opdigtede værdier).
describe('PersonFakta — »jf. …« med ⓘ (#389)', () => {
  const FORKLARING = 'Redaktionens vurdering med henvisning til bogen — bogen siger ikke dette ordret.';
  const medVurdering: UdgaveFaktaVisning = { kunI: [], linjer: [
    linje({ noegle: '9', faktatype: 'død', vaerdi: '', omstridt: true, andre: [
      { assertionId: '91', value: '1790', source: { kind: 'import', label: 'jf. DAA 1939, s. 55', recordRef: null, vurdering: true } },
      { assertionId: '92', value: '1791', source: { kind: 'import', label: 'DAA 1939, s. 56', recordRef: null } },
    ] }),
  ] };

  it('ⓘ står kun ved vurderingsrækken og har et tilgængeligt navn', () => {
    render(<PersonFakta visning={medVurdering} error={false} />);
    expect(screen.getByText('jf. DAA 1939, s. 55')).toBeTruthy();
    const knapper = screen.getAllByRole('button', { name: VURDERING_INFO_NAVN });
    expect(knapper).toHaveLength(1);
    expect(knapper[0].closest('div')?.textContent).toContain('jf. DAA 1939, s. 55');
    expect(screen.getByText('DAA 1939, s. 56').querySelector('button')).toBeNull();
    expect(screen.queryByText(FORKLARING)).toBeNull();
  });

  it('ingen ⓘ uden vurdering', () => {
    render(<PersonFakta visning={visning} error={false} />);
    expect(screen.queryByRole('button', { name: VURDERING_INFO_NAVN })).toBeNull();
  });

  it('tastaturfokus åbner ikke forklaringen', () => {
    render(<PersonFakta visning={medVurdering} error={false} />);
    const knap = screen.getByRole('button', { name: VURDERING_INFO_NAVN });
    fireEvent.focus(knap);
    expect(screen.queryByText(FORKLARING)).toBeNull();
    expect(knap.getAttribute('aria-expanded')).toBe('false');
  });

  it('Enter åbner og Enter lukker (browseren sender et klik uden pointerdown); læses op via aria-describedby', () => {
    render(<PersonFakta visning={medVurdering} error={false} />);
    const knap = screen.getByRole('button', { name: VURDERING_INFO_NAVN });
    fireEvent.focus(knap);
    fireEvent.keyDown(knap, { key: 'Enter' });
    fireEvent.click(knap);
    const tip = screen.getByRole('tooltip');
    expect(tip.textContent).toBe(FORKLARING);
    expect(knap.getAttribute('aria-expanded')).toBe('true');
    expect(knap.getAttribute('aria-controls')).toBe(tip.id);
    expect(knap.getAttribute('aria-describedby')).toBe(tip.id);
    fireEvent.keyDown(knap, { key: 'Enter' });
    fireEvent.click(knap);
    expect(screen.queryByText(FORKLARING)).toBeNull();
    expect(knap.getAttribute('aria-describedby')).toBeNull();
  });

  it('Escape lukker forklaringen, og blur lukker den', () => {
    render(<PersonFakta visning={medVurdering} error={false} />);
    const knap = screen.getByRole('button', { name: VURDERING_INFO_NAVN });
    fireEvent.click(knap);
    expect(screen.getByText(FORKLARING)).toBeTruthy();
    fireEvent.keyDown(knap, { key: 'Escape' });
    expect(screen.queryByText(FORKLARING)).toBeNull();
    fireEvent.click(knap);
    fireEvent.blur(knap);
    expect(screen.queryByText(FORKLARING)).toBeNull();
  });

  it('et tryk (touch) skifter præcis én gang', () => {
    render(<PersonFakta visning={medVurdering} error={false} />);
    const knap = screen.getByRole('button', { name: VURDERING_INFO_NAVN });
    fireEvent.pointerEnter(knap, { pointerType: 'touch' });
    fireEvent.pointerDown(knap, { pointerType: 'touch' });
    fireEvent.focus(knap);
    fireEvent.click(knap);
    expect(screen.getByText(FORKLARING)).toBeTruthy();
    fireEvent.click(knap);
    expect(screen.queryByText(FORKLARING)).toBeNull();
  });

  it('mus-hover viser forklaringen; et tryk (touch) gør ikke', () => {
    render(<PersonFakta visning={medVurdering} error={false} />);
    const knap = screen.getByRole('button', { name: VURDERING_INFO_NAVN });
    fireEvent.pointerEnter(knap, { pointerType: 'touch' });
    expect(screen.queryByText(FORKLARING)).toBeNull();
    fireEvent.pointerEnter(knap, { pointerType: 'mouse' });
    expect(screen.getByText(FORKLARING)).toBeTruthy();
    fireEvent.pointerLeave(knap, { pointerType: 'mouse' });
    expect(screen.queryByText(FORKLARING)).toBeNull();
  });
});

// #552: redaktionens oplysning (opdigtede værdier).
const KIRKEBOG = { tekst: 'Kilde: kirkebogen for Eksempelby', vurdering: false };
const VURDERET = { tekst: 'jf. DAA 1939, s. 9', vurdering: true };
describe('PersonFakta — redaktionens oplysning (#552)', () => {
  const vis = (o: Partial<UdgaveFaktaLinje>, kunI: UdgaveFaktaVisning['kunI'] = []) =>
    render(<PersonFakta error={false} visning={{ linjer: [linje({ noegle: '1', faktatype: 'død', vaerdi: '1741', ...o })], kunI }} />).container;
  const raekkefoelge = (tekst: string, dele: string[]) => {
    const pos = dele.map((d) => tekst.indexOf(d));
    expect(pos.every((p) => p >= 0)).toBe(true);
    expect(pos).toEqual([...pos].sort((a, b) => a - b));
  };
  it('under_bogens_ord: efter bogens ord, noter og »Andre udsagn«', () => {
    const c = vis({ redaktionens: [{ vaerdi: '1747', kilder: [KIRKEBOG] }],
      noter: [{ art: 'skriver', udgave: D39, vaerdier: ['1742'] }],
      andre: [{ assertionId: '-1', value: '1743', source: { kind: 'import', label: 'DAA 1939', recordRef: null } }] });
    raekkefoelge(c.textContent!, ['1741', 'DAA 1939 skriver: 1742', 'Andre udsagn', '1743', 'Redaktionens oplysning: 1747', KIRKEBOG.tekst]);
    expect(screen.getByText(KIRKEBOG.tekst).textContent).toBe(KIRKEBOG.tekst); // på egen linje
    expect(screen.queryByRole('button', { name: VURDERING_INFO_NAVN })).toBeNull();
  });
  it('linjen_selv: værdien som før og derunder mærket med kilden', () => {
    const c = vis({ erRedaktionens: [KIRKEBOG] });
    raekkefoelge(c.textContent!, ['1741', 'Redaktionens oplysning. Kilde: kirkebogen for Eksempelby']);
    expect(c.textContent).not.toContain('Redaktionens oplysning:');
  });
  it('mærke_uden_punktum: uden kilde står mærket alene på sin linje', () => {
    vis({ erRedaktionens: [] });
    expect(screen.getByText('Redaktionens oplysning').textContent).toBe('Redaktionens oplysning');
  });
  it('uden registreret kilde er der ingen kildelinje under oplysningen', () => {
    vis({ redaktionens: [{ vaerdi: '1747', kilder: [] }] });
    expect(screen.getByText('Redaktionens oplysning: 1747').parentElement!.children).toHaveLength(1);
  });
  it('note_vises_aldrig: på linjen, under bogens ord, under »Andre udsagn« og under »Kun i …«', () => {
    const p = (id: number, person: number, fakt: number, type: string, v: string, o: object = {}) => ({ person_id: person, fact_id: fakt, faktatype: type,
      conclusion_status: 'afklaret', assertion_id: id, chosen: true, vaerdi_tekst: v, date_raw: null, date_min: null, date_max: null, date_qualifier: null,
      date_certainty: null, source_id: person === -1 ? 1 : 3, source_label: person === -1 ? 'DAA 2018-20' : 'DAA 1939', side: null, record_ref: null,
      record_label: null, citation_label: null, ...o });
    const egen = { source_id: null, source_label: null };
    const rows = [p(1, -1, 10, 'død', '1741', { chosen: false }), p(2, -1, 10, 'død', '1747', egen), p(3, -1, 11, 'dåb', '1701', egen),
      p(4, -1, 12, 'begravelse', '1742'), p(5, -1, 12, 'begravelse', '1743', { ...egen, chosen: false }),
      p(6, -2, 13, 'titel', 'greve', { chosen: false }), p(7, -2, 13, 'titel', 'lensgreve', egen)];
    const egne = ['2', '3', '5', '7'];
    const v = byggUdgaveFakta({ rows, udgaver: [D39, { sourceId: '1', label: 'DAA 2018-20', aar: 2018 }], udgaveForPersonRaekke: { '-1': '1', '-2': '3' },
      egneUdenKilde: new Set(egne), fritekstKilde: Object.fromEntries(egne.map((x) => [x, ['HEMMELIG note']])) }, '1');
    const c = render(<PersonFakta error={false} visning={v} />).container;
    for (const t of ['Redaktionens oplysning: 1747', 'Redaktionens oplysning: lensgreve']) expect(screen.getByText(t)).toBeTruthy();
    expect(screen.getAllByText('Redaktionens oplysning')).toHaveLength(2); // dåbens egen linje og begravelsens andet udsagn
    expect(c.textContent).not.toMatch(/HEMMELIG|Kilde/);
  });
  it('under_kun_i: under den række, den hører til', () => {
    const c = vis({}, [
      { udgave: D39, faktatype: 'titel', vaerdier: ['greve', 'baron'], redaktionens: [{ vaerdi: 'lensgreve', ved: 'greve', kilder: [KIRKEBOG] }] },
      { udgave: D39, faktatype: 'dåb', vaerdier: ['1701'] },
    ]);
    raekkefoelge(c.textContent!, ['Kun i DAA 1939', 'Titel: greve; baron', 'Redaktionens oplysning til »greve«: lensgreve', KIRKEBOG.tekst, 'Døbt: 1701']);
  });
  it('info_kun_ved_vurdering: ⓘ ved den vurderede kilde, ikke ved kirkebogen', () => {
    vis({ redaktionens: [{ vaerdi: '1747', kilder: [KIRKEBOG, VURDERET] }] });
    const knapper = screen.getAllByRole('button', { name: VURDERING_INFO_NAVN });
    expect(knapper).toHaveLength(1);
    expect(knapper[0].parentElement!.parentElement!.textContent).toBe(`${VURDERET.tekst}ⓘ`);
  });
  it('to_oplysninger: begge med hver sin kilde', () => {
    const c = vis({ redaktionens: [{ vaerdi: '1747', kilder: [KIRKEBOG] }, { vaerdi: '1748', kilder: [VURDERET] }] });
    raekkefoelge(c.textContent!, ['Redaktionens oplysning: 1747', KIRKEBOG.tekst, 'Redaktionens oplysning: 1748', VURDERET.tekst]);
  });
  it('uden_felter_uaendret: værdi og »Kun i …« har ingen ekstra elementer', () => {
    const c = vis({}, [{ udgave: D39, faktatype: 'dåb', vaerdier: ['1701'] }]);
    expect(c.textContent).toBe('FaktaDød1741Kun i DAA 1939Døbt: 1701');
    expect(screen.getByText('1741').parentElement!.children).toHaveLength(1);
    expect(screen.getByText('Døbt: 1701').children).toHaveLength(0);
  });
});
