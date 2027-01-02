// @vitest-environment jsdom
import { fireEvent, render, screen, within } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { Slaegtsbjaelke } from '../Slaegtsbjaelke';

vi.mock('../../router', () => ({ navigate: vi.fn() }));
const brugSlaegtsVaaben = vi.hoisted(() => vi.fn());
vi.mock('../../data/useSlaegtsVaaben', () => ({ useSlaegtsVaaben: brugSlaegtsVaaben }));
const SLAEGT = { slug: 'skovstjerne', navn: 'Skovstjerne' };
beforeEach(() => brugSlaegtsVaaben.mockReturnValue(null));

describe('Slaegtsbjaelke', () => {
  it('slægtens sider med adresser og aria-current', () => {
    render(<Slaegtsbjaelke slaegt={SLAEGT} aktivMode="tree" visPraesens={false} onGaaTil={vi.fn()} onSkiftSlaegt={vi.fn()} />);
    const nav = screen.getByRole('navigation', { name: 'Slægten Skovstjerne' });
    const href = (navn: string) => within(nav).getByRole('link', { name: navn }).getAttribute('href');
    expect(href('Oversigt')).toBe('/slaegt/skovstjerne');
    expect(within(nav).getAllByRole('link').slice(1).map((l) => l.textContent)).toEqual(['Oversigt', 'Personer', 'Stamtræ', 'Kort', 'Besiddelser', 'Våben']); // som i appen
    expect(href('Personer')).toBe('/soeg');
    expect(href('Kort')).toBe('/slaegt/skovstjerne/besiddelser?visning=kort');
    expect(href('Stamtræ')).toBe('/slaegt/skovstjerne/stamtrae');
    expect(href('Besiddelser')).toBe('/slaegt/skovstjerne/besiddelser');
    expect(href('Våben')).toBe('/slaegt/skovstjerne/vaaben');
    expect(within(nav).getByRole('link', { name: 'Stamtræ' }).getAttribute('aria-current')).toBe('page');
    expect(within(nav).getByRole('link', { name: 'Oversigt' }).getAttribute('aria-current')).toBeNull();
    expect(within(nav).queryByText('Artikler')).toBeNull(); // findes ikke endnu
  });

  it('viser slægtens koblede mærke og falder tilbage til monogrammet', () => {
    brugSlaegtsVaaben.mockReturnValue({ slaegt: { maerke: { url: 'https://img.invalid/maerke.png' } }, linjer: [] });
    const { container, unmount } = render(<Slaegtsbjaelke slaegt={SLAEGT} aktivMode="about" visPraesens={false} onGaaTil={vi.fn()} onSkiftSlaegt={vi.fn()} />);
    const img = container.querySelector('img');
    expect(img?.getAttribute('src')).toBe('https://img.invalid/maerke.png');
    expect(img?.getAttribute('alt')).toBe(''); // dekorativt: navnet står ved siden af
    // årbogstone: billedet tegnes gennem et filter, der findes i siden
    const filterId = /#([\w-]+)/.exec(img?.style.filter ?? '')?.[1];
    expect(filterId && container.querySelector(`filter[id="${filterId}"]`)).toBeTruthy();
    unmount();
    brugSlaegtsVaaben.mockReturnValue(null);
    const uden = render(<Slaegtsbjaelke slaegt={SLAEGT} aktivMode="about" visPraesens={false} onGaaTil={vi.fn()} onSkiftSlaegt={vi.fn()} />);
    expect(uden.container.querySelector('img')).toBeNull();
    expect(screen.getByRole('link', { name: 'Skovstjerne' }).querySelector('span[aria-hidden="true"]')?.textContent).toBe('S');
  });

  it('Kort er aktiv på slægtens kort', () => {
    render(<Slaegtsbjaelke slaegt={SLAEGT} aktivMode="kort" visPraesens={false} onGaaTil={vi.fn()} onSkiftSlaegt={vi.fn()} />);
    expect(screen.getByRole('link', { name: 'Kort' }).getAttribute('aria-current')).toBe('page');
  });

  it('præsenslisten kun for redaktionen', () => {
    const { unmount } = render(<Slaegtsbjaelke slaegt={SLAEGT} aktivMode="about" visPraesens={false} onGaaTil={vi.fn()} onSkiftSlaegt={vi.fn()} />);
    expect(screen.queryByRole('link', { name: 'Præsensliste' })).toBeNull();
    unmount();
    render(<Slaegtsbjaelke slaegt={SLAEGT} aktivMode="about" visPraesens onGaaTil={vi.fn()} onSkiftSlaegt={vi.fn()} />);
    expect(screen.getByRole('link', { name: 'Præsensliste' }).getAttribute('href')).toBe('/slaegt/skovstjerne/praesens');
  });

  it('»Skift slægt« er en knap, der åbner vælgeren', () => {
    const onSkift = vi.fn();
    render(<Slaegtsbjaelke slaegt={SLAEGT} aktivMode="about" visPraesens={false} onGaaTil={vi.fn()} onSkiftSlaegt={onSkift} />);
    fireEvent.click(screen.getByRole('button', { name: 'Skift slægt' }));
    expect(onSkift).toHaveBeenCalledWith(screen.getByRole('button', { name: 'Skift slægt' }));
  });
});
