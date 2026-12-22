// @vitest-environment jsdom
// Kort spor 4: boksen ved klik på et samlet sted — personer og godser som knapper, navne som ren tekst.
import { cleanup, fireEvent, render, screen, within } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { samlKortSteder, type KortStedSamlet } from '@daa/core';
import { VIELSE_NAVNE, VIELSE_TILFAELDE } from '../../../../packages/core/src/__tests__/kortVielseFixtures';
import type { GeoPoint } from '../../data/types';
import { KortStedBoks } from '../KortStedBoks';

const aar = (fra: number | null, til: number | null = fra) => [{ fra, til, omtrentlig: false, relationId: null }];
const punkt = (o: Partial<GeoPoint>): GeoPoint => ({
  placeId: 'x', navn: 'Købstad', lat: 56.1, lon: 10.1, kind: 'fødsel', personId: null, estateId: null, unionId: null,
  year: null, stedType: 'by', omtrentlig: false, laantFra: null, aar: [], aarUfuldstaendig: false, ...o,
}) as GeoPoint;

function sted(punkter: GeoPoint[], o: Partial<KortStedSamlet> = {}): KortStedSamlet {
  return {
    noegle: '56.10000,10.10000', lat: 56.1, lon: 10.1, navn: 'Købstad', ogsaa: [], lag: ['foedsel'],
    antal: punkter.length, antalPr: { personer: punkter.length, vielser: 0, godser: 0 }, omtrentlig: 'ingen', punkter, originaler: punkter, ...o,
  } as KortStedSamlet;
}

const navne: Record<string, string> = { p1: 'Anna Test', p2: 'Bent Test', p3: 'Carl Test' };
const personNavn = (id: string) => navne[id] ?? null;

afterEach(cleanup);

describe('KortStedBoks', () => {
  it('rækker: personer efter første år (uden år sidst), så godser; år som interval', () => {
    const s = sted([
      punkt({ personId: 'p2', aar: [] }),
      punkt({ personId: 'p1', aar: aar(1702) }),
      punkt({ personId: 'p1', kind: 'død', aar: aar(1760) }),
      punkt({ estateId: 'g1', kind: 'estate', navn: 'Testgaard' }),
    ]);
    render(<KortStedBoks sted={s} personNavn={personNavn} onLuk={() => {}} />);
    const knapper = screen.getAllByRole('button').filter((b) => b.textContent !== '×');
    expect(knapper.map((b) => b.textContent)).toEqual(['Anna Test1702–1760', 'Bent Test', 'Testgaard']);
  });

  it('enkelt år vises uden interval', () => {
    render(<KortStedBoks sted={sted([punkt({ personId: 'p1', aar: aar(1702) })])} personNavn={personNavn} onLuk={() => {}} />);
    expect(screen.getByRole('button', { name: /Anna Test/ }).textContent).toContain('1702');
    expect(screen.getByRole('button', { name: /Anna Test/ }).textContent).not.toContain('–');
  });

  it('klik på en person kalder onVaelgPerson; klik på et gods kalder onVaelgGods', () => {
    const onVaelgPerson = vi.fn();
    const onVaelgGods = vi.fn();
    const s = sted([punkt({ personId: 'p1' }), punkt({ estateId: 'g1', kind: 'estate', navn: 'Testgaard' })]);
    render(<KortStedBoks sted={s} personNavn={personNavn} onVaelgPerson={onVaelgPerson} onVaelgGods={onVaelgGods} onLuk={() => {}} />);
    fireEvent.click(screen.getByRole('button', { name: /Anna Test/ }));
    expect(onVaelgPerson).toHaveBeenCalledWith('p1');
    fireEvent.click(screen.getByRole('button', { name: /Testgaard/ }));
    expect(onVaelgGods).toHaveBeenCalledWith('g1');
  });

  it('en vielse viser begge synlige partnere som én række med to knapper', () => {
    const onVaelgPerson = vi.fn();
    const s = sted([punkt({ kind: 'vielse', unionId: 'f1', partnere: ['p3', 'p1'], aar: aar(1783) })], { lag: ['vielse'] });
    render(<KortStedBoks sted={s} personNavn={personNavn} onVaelgPerson={onVaelgPerson} onLuk={() => {}} />);
    const gruppe = screen.getByRole('group', { name: 'Vielse 1783: Anna Test og Carl Test' });
    const knapper = within(gruppe).getAllByRole('button');
    expect(knapper.map((b) => b.textContent)).toEqual(['Anna Test', 'Carl Test']);
    expect(gruppe.textContent).toContain('1783');
    expect(gruppe.textContent).toContain('og Carl Test');
    fireEvent.click(knapper[1]);
    expect(onVaelgPerson).toHaveBeenCalledWith('p3');
    // Ingen indlejrede knapper: kun de to inde i gruppen (plus ×).
    expect(screen.getAllByRole('button')).toHaveLength(3);
  });

  it('vielsens præcisering står under navnene', () => {
    const v = punkt({ kind: 'vielse', unionId: 'f1', partnere: ['p1', 'p3'], detalje: 'i slotskapellet', aar: aar(1783) });
    render(<KortStedBoks sted={sted([v], { lag: ['vielse'], begivenheder: [v] })} personNavn={personNavn} onLuk={() => {}} />);
    expect(screen.getByText('Købstad (i slotskapellet)')).toBeTruthy();
  });

  it('en person med fødsel og vielse står i både personrække og vielsesrække', () => {
    const s = sted([
      punkt({ personId: 'p1', aar: aar(1749) }),
      punkt({ kind: 'vielse', unionId: 'f1', partnere: ['p1', 'p3'], aar: aar(1783) }),
    ]);
    render(<KortStedBoks sted={s} personNavn={personNavn} onLuk={() => {}} />);
    expect(screen.getAllByRole('button', { name: /Anna Test/ })).toHaveLength(2);
    expect(screen.getAllByRole('group')).toHaveLength(1);
  });

  it.each(VIELSE_TILFAELDE)('delt fixture, præcis visning pr. række: $navn', (t) => {
    const samling = samlKortSteder(t.punkter, { periode: t.periode ?? null, visUdenAar: t.visUdenAar });
    const s = t.graa ? samling.graa[0] : samling.steder[0];
    const onVaelgPerson = vi.fn();
    render(<KortStedBoks sted={s} personNavn={(id) => VIELSE_NAVNE[id] ?? null} fokusPersonId={t.fokusPersonId} onVaelgPerson={onVaelgPerson} onLuk={() => {}} />);
    // Vielsesrækkerne: grupper (synlige ægtefæller) eller almindelige rækker med »Viet« (ingen synlige ægtefæller).
    const raekker = [
      ...screen.queryAllByRole('group'),
      ...screen.queryAllByText('Viet').map((e) => e.parentElement!.parentElement!),
    ];
    expect(raekker).toHaveLength(t.forventet.length);
    raekker.forEach((raekke, i) => {
      const f = t.forventet[i];
      expect(within(raekke).queryAllByRole('button').map((b) => b.textContent)).toEqual(f.links);
      const aar = raekke.textContent!.match(/\d{4}(–\d{4})?/)?.[0] ?? '';
      expect(aar).toBe(f.aarTekst);
      // Hele listen af præciseringer eksakt (blokspans uden børn, bortset fra »Viet«/»Viet med«).
      const praeciseringer = Array.from(raekke.querySelectorAll('span'))
        .filter((e) => e.style.display === 'block' && e.children.length === 0 && !/^Viet( med)?$/.test(e.textContent ?? ''))
        .map((e) => e.textContent);
      expect(praeciseringer).toEqual(f.steder);
      // Hvert link giver det rigtige person-id.
      within(raekke).queryAllByRole('button').forEach((knap, j) => {
        fireEvent.click(knap);
        expect(onVaelgPerson).toHaveBeenLastCalledWith(f.partnere[j]);
      });
    });
  });

  it('F4: en vielse uden synlige partnere viser »Viet« også uden fokus', () => {
    const s = sted([punkt({ kind: 'vielse', unionId: 'f1', partnere: [], aar: aar(1783) })], { lag: ['vielse'] });
    render(<KortStedBoks sted={s} personNavn={personNavn} onLuk={() => {}} />);
    expect(screen.getByText('Viet')).toBeTruthy();
    expect(screen.getByText('1783')).toBeTruthy();
  });

  it('privatliv: en vielse med én synlig partner er en almindelig personrække', () => {
    const s = sted([punkt({ kind: 'vielse', unionId: 'f1', partnere: ['p1'], aar: aar(1783) })]);
    render(<KortStedBoks sted={s} personNavn={personNavn} onLuk={() => {}} />);
    expect(screen.queryByRole('group')).toBeNull();
    expect(screen.getByRole('button', { name: /Anna Test/ })).toBeTruthy();
  });

  describe('fokus på en person (livsrejsen)', () => {
    it('egne begivenheder er tekstrækker, ikke klikbare navne', () => {
      const onVaelgPerson = vi.fn();
      const s = sted([
        punkt({ personId: 'p1', kind: 'fødsel', aar: aar(1749) }),
        punkt({ personId: 'p1', kind: 'død', aar: aar(1815) }),
      ]);
      render(<KortStedBoks sted={s} personNavn={personNavn} fokusPersonId="p1" onVaelgPerson={onVaelgPerson} onLuk={() => {}} />);
      expect(screen.queryByText('Anna Test')).toBeNull();
      expect(screen.getByText('Født 1749')).toBeTruthy();
      expect(screen.getByText('Død 1815')).toBeTruthy();
      expect(screen.queryByRole('button', { name: /Anna Test/ })).toBeNull();
    });

    it('en vielse vises som »Viet med <ægtefælle>« med ægtefællen som link', () => {
      const onVaelgPerson = vi.fn();
      const s = sted([punkt({ kind: 'vielse', unionId: 'f1', partnere: ['p1', 'p2'], aar: aar(1783) })], { lag: ['vielse'] });
      render(<KortStedBoks sted={s} personNavn={personNavn} fokusPersonId="p1" onVaelgPerson={onVaelgPerson} onLuk={() => {}} />);
      const gruppe = screen.getByRole('group', { name: 'Vielse 1783: gift med Bent Test' });
      expect(gruppe.textContent).toContain('Viet med');
      fireEvent.click(within(gruppe).getByRole('button', { name: 'Bent Test' }));
      expect(onVaelgPerson).toHaveBeenCalledWith('p2');
      expect(screen.queryByRole('button', { name: /Anna Test/ })).toBeNull();
    });

    it('privatliv: er ægtefællen ikke synlig, står der »Viet« og årstal uden navn, link og gruppe', () => {
      const s = sted([punkt({ kind: 'vielse', unionId: 'f1', partnere: ['p1'], aar: aar(1783) })], { lag: ['vielse'] });
      render(<KortStedBoks sted={s} personNavn={personNavn} fokusPersonId="p1" onLuk={() => {}} />);
      expect(screen.queryByRole('group')).toBeNull();
      const raekke = screen.getByText('Viet').parentElement!.parentElement!;
      expect(raekke.textContent).toContain('1783');
      expect(within(raekke).queryAllByRole('button')).toHaveLength(0);
    });

    it('F2: en fødsel med årsspænd vises som »Født 1748–1750« (hele spændet i teksten)', () => {
      const s = sted([punkt({ personId: 'p1', kind: 'fødsel', aar: aar(1748, 1750) })]);
      render(<KortStedBoks sted={s} personNavn={personNavn} fokusPersonId="p1" onLuk={() => {}} />);
      expect(screen.getByText('Født 1748–1750')).toBeTruthy();
    });

    it('fødsel og dåb på samme sted er to rækker', () => {
      const s = sted([punkt({ personId: 'p1', kind: 'fødsel', aar: aar(1700) }), punkt({ personId: 'p1', kind: 'dåb', aar: aar(1701) })]);
      render(<KortStedBoks sted={s} personNavn={personNavn} fokusPersonId="p1" onLuk={() => {}} />);
      expect(screen.getByText('Født 1700')).toBeTruthy();
      expect(screen.getByText('Døbt')).toBeTruthy();
    });
  });

  it('manglende navn giver »Ukendt person«', () => {
    render(<KortStedBoks sted={sted([punkt({ personId: 'p9' })])} personNavn={() => null} onLuk={() => {}} />);
    expect(screen.getByRole('button', { name: /Ukendt person/ })).toBeTruthy();
  });

  it('navne vises som tekst', () => {
    const s = sted([punkt({ personId: 'p1' }), punkt({ estateId: 'g1', kind: 'estate', navn: '<i>Gaard</i>' })], { navn: '<u>By</u>' });
    const { container } = render(<KortStedBoks sted={s} personNavn={() => '<b>Hans</b>'} onLuk={() => {}} />);
    expect(screen.getByText('<b>Hans</b>')).toBeTruthy();
    expect(screen.getByText('<i>Gaard</i>')).toBeTruthy();
    expect(screen.getByText('<u>By</u>')).toBeTruthy();
    expect(container.querySelector('b, i, u')).toBeNull();
  });

  it('viser »også: …« når stedet har andre navne', () => {
    render(<KortStedBoks sted={sted([punkt({ personId: 'p1' })], { ogsaa: ['Vesterby Kirke'] })} personNavn={personNavn} onLuk={() => {}} />);
    expect(screen.getByText('også: Vesterby Kirke')).toBeTruthy();
  });

  it('tomt navn giver også »Ukendt person«', () => {
    render(<KortStedBoks sted={sted([punkt({ personId: 'p9' })])} personNavn={() => ''} onLuk={() => {}} />);
    expect(screen.getByRole('button', { name: /Ukendt person/ })).toBeTruthy();
  });

  it('×-knappen og Escape i boksen lukker', () => {
    const onLuk = vi.fn();
    render(<KortStedBoks sted={sted([punkt({ personId: 'p1' })])} personNavn={personNavn} onLuk={onLuk} />);
    fireEvent.click(screen.getByRole('button', { name: 'Luk' }));
    // Escape er defaultPrevented, så en omsluttende lightbox ikke lukker med (R3).
    expect(fireEvent.keyDown(screen.getByRole('dialog'), { key: 'Escape' })).toBe(false);
    expect(onLuk).toHaveBeenCalledTimes(2);
  });

  it('Escape uden for boksen (fx i et andet overlay) lukker den ikke', () => {
    const onLuk = vi.fn();
    render(<KortStedBoks sted={sted([punkt({ personId: 'p1' })])} personNavn={personNavn} onLuk={onLuk} />);
    fireEvent.keyDown(document, { key: 'Escape' });
    fireEvent.keyDown(document.body, { key: 'Escape' });
    expect(onLuk).not.toHaveBeenCalled();
  });

  it('flytter fokus til ×-knappen ved åbning og giver det tilbage ved luk', () => {
    const udloeser = document.createElement('button');
    document.body.appendChild(udloeser);
    udloeser.focus();
    const { unmount } = render(<KortStedBoks sted={sted([punkt({ personId: 'p1' })])} personNavn={personNavn} onLuk={() => {}} />);
    expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Luk' }));
    unmount();
    expect(document.activeElement).toBe(udloeser);
    udloeser.remove();
  });

  it('falder tilbage til fokusFallback, når det tidligere fokuserede element er væk', () => {
    const udloeser = document.createElement('button');
    document.body.appendChild(udloeser);
    udloeser.focus();
    const mal = document.createElement('button');
    document.body.appendChild(mal);
    const { unmount } = render(
      <KortStedBoks sted={sted([punkt({ personId: 'p1' })])} personNavn={personNavn} onLuk={() => {}} fokusFallback={() => mal} />,
    );
    udloeser.remove();
    unmount();
    expect(document.activeElement).toBe(mal);
    mal.remove();
  });

  it('stjæler ikke fokus tilbage, hvis det er flyttet et andet sted hen', () => {
    const udloeser = document.createElement('button');
    const andet = document.createElement('input');
    document.body.append(udloeser, andet);
    udloeser.focus();
    const { unmount } = render(<KortStedBoks sted={sted([punkt({ personId: 'p1' })])} personNavn={personNavn} onLuk={() => {}} />);
    andet.focus();
    unmount();
    expect(document.activeElement).toBe(andet);
    udloeser.remove(); andet.remove();
  });

  it('er en dialog med stedets navn', () => {
    render(<KortStedBoks sted={sted([punkt({ personId: 'p1' })])} personNavn={personNavn} onLuk={() => {}} />);
    expect(screen.getByRole('dialog', { name: 'Købstad' })).toBeTruthy();
  });
});
