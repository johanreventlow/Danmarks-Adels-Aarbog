// @vitest-environment jsdom
// Kort spor 4: boksen ved klik på et samlet sted — personer og godser som knapper, navne som ren tekst.
import { cleanup, fireEvent, render, screen } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import type { KortStedSamlet } from '@daa/core';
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
    antal: punkter.length, omtrentlig: 'ingen', punkter, ...o,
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

  it('en vielse viser begge synlige partnere', () => {
    const s = sted([punkt({ kind: 'vielse', unionId: 'f1', partnere: ['p1', 'p3'] })], { lag: ['vielse'] });
    render(<KortStedBoks sted={s} personNavn={personNavn} onLuk={() => {}} />);
    expect(screen.getByRole('button', { name: /Anna Test/ })).toBeTruthy();
    expect(screen.getByRole('button', { name: /Carl Test/ })).toBeTruthy();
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

  it('×-knappen og Escape lukker', () => {
    const onLuk = vi.fn();
    render(<KortStedBoks sted={sted([punkt({ personId: 'p1' })])} personNavn={personNavn} onLuk={onLuk} />);
    fireEvent.click(screen.getByRole('button', { name: 'Luk' }));
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(onLuk).toHaveBeenCalledTimes(2);
  });

  it('er en dialog med stedets navn', () => {
    render(<KortStedBoks sted={sted([punkt({ personId: 'p1' })])} personNavn={personNavn} onLuk={() => {}} />);
    expect(screen.getByRole('dialog', { name: 'Købstad' })).toBeTruthy();
  });
});
