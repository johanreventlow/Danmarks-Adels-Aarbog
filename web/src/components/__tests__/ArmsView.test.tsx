// @vitest-environment jsdom
import { vaabenOversigt } from '@daa/core';
import { fireEvent, render, screen, within } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';
import { ArmsView } from '../ArmsView';
import type { MediaItem } from '../../data/media';

const billede = (id: string, titel: string, maerke?: boolean): MediaItem => ({
  id, slags: 'våben', titel, kunstner: '', datering: '', url: `https://img.invalid/${id}.jpg`, thumbUrl: `https://img.invalid/${id}-t.jpg`, maerke,
  altTekst: null, kreditlinje: null, kildeUrl: null, kildeInstitution: null,
  beskrivelse: null, teknik: null, fysiskeMaal: null, dateringFakt: null,
});

const linjensFarve = billede('11', 'Nordlinjens skjold');
const oevrigFarve = billede('21', 'Sølvskjold');
const slaegtensFarve = billede('31', 'Slægtens farveskjold');
const maerke = billede('32', 'Slægtens mærke', true);
const oevrigtMaerke = billede('22', 'Øvrigt mærke', true);
const bogvaaben = billede('41', 'Bogskjold');

function oversigt(medSlaegtskobling = true) {
  return vaabenOversigt({
    vaaben: [
      { id: '1', blasonering: 'Nordlinjens blasonering', note: '' },
      { id: '2', blasonering: '', note: 'Sølvvariant' },
      { id: '3', blasonering: 'Slægtens blasonering', note: '' },
    ],
    koblinger: [
      { ejerType: 'lineage', ejerId: '4', vaabenId: '1' },
      ...(medSlaegtskobling ? [{ ejerType: 'slaegt', ejerId: '9', vaabenId: '3' } as const] : []),
    ],
    medierPrVaaben: { '1': [linjensFarve], '2': [oevrigtMaerke, oevrigFarve], '3': [maerke, slaegtensFarve] },
    linjer: [{ id: '4', navn: 'Nordlinjen' }],
    slaegtId: '9',
    brugbar: (m) => !!m.url,
  });
}

describe('ArmsView', () => {
  it('viser slægtens farve først, linjens navn og våben derefter, og til sidst øvrige våben og bogens galleri', () => {
    render(<ArmsView oversigt={oversigt()} galleri={[linjensFarve, { ...maerke, maerke: undefined }, bogvaaben]} />);
    expect(screen.getAllByRole('img').map((img) => img.getAttribute('src'))).toEqual([
      slaegtensFarve.thumbUrl, linjensFarve.thumbUrl, oevrigFarve.thumbUrl, bogvaaben.thumbUrl,
    ]);
    const linjer = screen.getByRole('region', { name: 'Linjernes våben' });
    expect(within(linjer).getByText('Nordlinjen')).toBeTruthy();
    expect(within(linjer).getByRole('img').getAttribute('src')).toBe(linjensFarve.thumbUrl);
    const oevrige = screen.getByRole('region', { name: 'Øvrige gengivelser' });
    expect(within(oevrige).getByText('Sølvvariant')).toBeTruthy();
    expect(screen.getByText('Bogskjold')).toBeTruthy();
  });

  it('viser pladsholderen øverst, når slægten ingen kobling har', () => {
    render(<ArmsView oversigt={oversigt(false)} />);
    const hoved = screen.getByText('våbenskjold').parentElement!.parentElement!;
    expect(within(hoved).queryByRole('img')).toBeNull();
    expect(within(hoved).getByText('Blasonering ikke registreret.')).toBeTruthy();
    expect(within(hoved).queryByText('Nordlinjens blasonering')).toBeNull();
  });

  it('viser intet boggalleri, når det er tomt eller endnu ikke hentet', () => {
    const { rerender } = render(<ArmsView oversigt={oversigt()} galleri={[]} />);
    expect(screen.queryByText('Våben i Danmarks Adels Aarbog 2018-20')).toBeNull();
    rerender(<ArmsView oversigt={oversigt()} galleri={null} />);
    expect(screen.queryByText('Våben i Danmarks Adels Aarbog 2018-20')).toBeNull();
  });
});

it('en fejlet hentning bliver ikke til »Blasonering ikke registreret« (#820, R38-12)', () => {
  const igen = vi.fn();
  render(<ArmsView oversigt={oversigt(false)} fejl onProevIgen={igen} />);
  expect(screen.queryByText('Blasonering ikke registreret.')).toBeNull();
  expect(screen.getByRole('heading', { level: 1, name: 'Slægtens våben' })).toBeTruthy();
  fireEvent.click(screen.getByRole('button', { name: 'Prøv igen' }));
  expect(igen).toHaveBeenCalledTimes(1);
});
