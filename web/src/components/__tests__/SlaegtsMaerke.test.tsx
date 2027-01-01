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
    brugSlaegtsVaaben.mockReturnValue({ slaegt: { maerke: { url: 'https://img.invalid/maerke.png' } }, linjer: [] });
    vis();
    expect(brugSlaegtsVaaben).toHaveBeenCalledWith(slaegt.slug);
    expect(screen.getByRole('presentation', { hidden: true }).getAttribute('src')).toBe('https://img.invalid/maerke.png');
    expect(screen.queryByText('S')).toBeNull();
  });

  it('bruger mærkets lille billedudgave, når den findes', () => {
    brugSlaegtsVaaben.mockReturnValue({ slaegt: { maerke: {
      url: 'https://img.invalid/maerke.png', thumbUrl: 'https://img.invalid/maerke-thumb.png' } }, linjer: [] });
    vis();
    expect(screen.getByRole('presentation', { hidden: true }).getAttribute('src')).toBe('https://img.invalid/maerke-thumb.png');
  });

  it('viser mærket i egne farver uden årbogsfilter som standard', () => {
    brugSlaegtsVaaben.mockReturnValue({ slaegt: { maerke: { url: 'https://img.invalid/vaaben.png' } }, linjer: [] });
    const { container } = vis();
    expect(container.querySelector('img')?.style.filter).toBe('');
    expect(container.querySelector('filter')).toBeNull();
  });

  it('tegner med årbogstone mærket gennem sit eget filter uden korn, og to mærker deler ikke filter-id', () => {
    brugSlaegtsVaaben.mockReturnValue({ slaegt: { maerke: { url: 'https://img.invalid/vaaben.png' } }, linjer: [] });
    const { container } = render(<>
      <SlaegtsMaerke slaegt={slaegt} size={32} monogram={<span>S</span>} aarbogstone />
      <SlaegtsMaerke slaegt={slaegt} size={56} monogram={<span>S</span>} aarbogstone />
    </>);
    const billeder = [...container.querySelectorAll('img')];
    const ider = billeder.map((img) => /^url\((["']?)#([\w-]+)\1\)$/.exec(img.style.filter)?.[2]);
    expect(ider.every(Boolean)).toBe(true);
    expect(new Set(ider).size).toBe(2);
    for (const id of ider) expect(container.querySelector(`filter[id="${id}"]`)).not.toBeNull();
    expect(container.querySelector('feTurbulence, feturbulence')).toBeNull();
  });

  it('bruger sidens fælles filter uden at definere sit eget', () => {
    brugSlaegtsVaaben.mockReturnValue({ slaegt: { maerke: { url: 'https://img.invalid/vaaben.png' } }, linjer: [] });
    const { container } = render(<SlaegtsMaerke slaegt={slaegt} size={42} monogram={null} aarbogstone faellesFilterId="faelles" />);
    expect(container.querySelector('img')?.style.filter).toContain('#faelles');
    expect(container.querySelector('filter')).toBeNull();
  });

  it('viser linjens eget mærke, når personens linje har et våben', () => {
    const linjeVaaben = { vaaben: { id: '2' }, maerke: { url: 'https://img.invalid/linje.png' } };
    brugSlaegtsVaaben.mockReturnValue({
      slaegt: { vaaben: { id: '3' }, maerke: { url: 'https://img.invalid/slaegt.png' } },
      linjer: [{ linje: { id: '5', navn: 'Linje' }, vaaben: linjeVaaben }],
    });
    const { container } = render(<>
      <SlaegtsMaerke slaegt={slaegt} linjeIder={['5']} size={56} monogram={<span>S</span>} />
      <SlaegtsMaerke slaegt={slaegt} linjeIder={['4']} size={56} monogram={<span>S</span>} />
    </>);
    expect([...container.querySelectorAll('img')].map((img) => img.getAttribute('src')))
      .toEqual(['https://img.invalid/linje.png', 'https://img.invalid/slaegt.png']);
  });

  it.each([null, { slaegt: null, linjer: [] }])('viser monogrammet, når der ikke er et koblet mærke (%j)', (resultat) => {
    brugSlaegtsVaaben.mockReturnValue(resultat);
    vis();
    expect(screen.getByText('S')).toBeTruthy();
  });
});
