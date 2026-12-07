// @vitest-environment jsdom
import { render, screen } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { SlaegtsMaerke } from '../SlaegtsMaerke';

const brugSlaegtsVaaben = vi.hoisted(() => vi.fn());
vi.mock('../../data/useSlaegtsVaaben', () => ({ useSlaegtsVaaben: brugSlaegtsVaaben }));

const slaegt = { slug: 'skovstjerne', navn: 'Skovstjerne' };
const vis = () => render(<SlaegtsMaerke slaegt={slaegt} size={32} monogram={<span>S</span>} />);

beforeEach(() => brugSlaegtsVaaben.mockReset());

describe('SlaegtsMaerke', () => {
  it('viser det koblede mærkes URL', () => {
    brugSlaegtsVaaben.mockReturnValue({ slaegt: { maerke: { url: 'https://img.invalid/maerke.png' } } });
    vis();
    expect(brugSlaegtsVaaben).toHaveBeenCalledWith(slaegt.slug);
    expect(screen.getByRole('presentation', { hidden: true }).getAttribute('src')).toBe('https://img.invalid/maerke.png');
    expect(screen.queryByText('S')).toBeNull();
  });

  it('bruger mærkets lille billedudgave, når den findes', () => {
    brugSlaegtsVaaben.mockReturnValue({ slaegt: { maerke: {
      url: 'https://img.invalid/maerke.png', thumbUrl: 'https://img.invalid/maerke-thumb.png' } } });
    vis();
    expect(screen.getByRole('presentation', { hidden: true }).getAttribute('src')).toBe('https://img.invalid/maerke-thumb.png');
  });

  it('tegner mærket gennem sit eget årbogsfilter uden korn, og to mærker deler ikke filter-id', () => {
    brugSlaegtsVaaben.mockReturnValue({ slaegt: { maerke: { url: 'https://img.invalid/vaaben.png' } } });
    const { container } = render(<>
      <SlaegtsMaerke slaegt={slaegt} size={32} monogram={<span>S</span>} />
      <SlaegtsMaerke slaegt={slaegt} size={56} monogram={<span>S</span>} />
    </>);
    const billeder = [...container.querySelectorAll('img')];
    const ider = billeder.map((img) => /^url\((["']?)#([\w-]+)\1\)$/.exec(img.style.filter)?.[2]);
    expect(ider.every(Boolean)).toBe(true);
    expect(new Set(ider).size).toBe(2);
    for (const id of ider) expect(container.querySelector(`filter[id="${id}"]`)).not.toBeNull();
    expect(container.querySelector('feTurbulence, feturbulence')).toBeNull();
  });

  it.each([null, { slaegt: null }])('viser monogrammet, når der ikke er et koblet mærke (%j)', (resultat) => {
    brugSlaegtsVaaben.mockReturnValue(resultat);
    vis();
    expect(screen.getByText('S')).toBeTruthy();
  });
});
