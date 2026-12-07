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

  it.each([null, { slaegt: null }])('viser monogrammet, når der ikke er et koblet mærke (%j)', (resultat) => {
    brugSlaegtsVaaben.mockReturnValue(resultat);
    vis();
    expect(screen.getByText('S')).toBeTruthy();
  });
});
