// @vitest-environment jsdom
import { fireEvent, render, screen, within } from '@testing-library/react';
import { useRef, useState, type ReactNode } from 'react';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import { Sidehoved, type HovedpunktAktiv } from '../Sidehoved';
import { SLAEGTER } from '../../data/nav';

vi.mock('../../router', () => ({ navigate: vi.fn() }));
import { navigate } from '../../router';
const smal = vi.hoisted(() => ({ v: false }));
vi.mock('../../useSmalSkaerm', () => ({ useSmalSkaerm: () => smal.v }));

type OpsatProps = { aktiv?: HovedpunktAktiv; visRedaktion?: boolean; onVaelg?: (s: string) => void; sti?: string;
  onGaaTil?: (p: string) => void; aabenVaelger?: boolean; slaegtHref?: (s: string) => string; onMinSide?: () => void; spion?: (a: boolean, retur?: boolean, aabner?: HTMLElement | null) => void; ekstra?: ReactNode; slaegter?: typeof SLAEGTER };
function Opsat({ aktiv = null, visRedaktion = false, onVaelg = vi.fn(), sti = '/', onGaaTil = vi.fn(), aabenVaelger = false, slaegtHref, onMinSide = vi.fn(), spion, ekstra, slaegter = SLAEGTER }: OpsatProps) {
  const [aaben, setAaben] = useState(aabenVaelger);
  const knap = useRef<HTMLButtonElement>(null);
  return (
    <>
      <Sidehoved aktiv={aktiv} menuAaben={aaben} menuKnap={knap} sti={sti} ekstra={ekstra}
        setMenuAaben={(a, retur, aabner) => { spion?.(a, retur, aabner); setAaben(a); if (!a && retur) knap.current?.focus(); }}
        slaegter={slaegter} senestSlaegt={null} aktivSlaegt={null} onVaelgSlaegt={onVaelg}
        slaegtHref={slaegtHref} onGaaTil={onGaaTil} onMinSide={onMinSide} onForside={vi.fn()}
        loggetInd={false} onLogin={vi.fn()} onLogout={vi.fn()} visRedaktion={visRedaktion} />
      <p>Udenfor</p>
    </>
  );
}

describe('Sidehoved', () => {
  it('har Slægter, Stamtræ og Kort i samme rækkefølge som appen', () => {
    render(<Opsat />);
    const nav = screen.getByRole('navigation', { name: 'Hovedmenu' });
    expect(within(nav).getAllByRole('link').map((l) => [l.textContent, l.getAttribute('href')])).toEqual([['Slægter', '/slaegter'], ['Stamtræ', '/stamtrae'], ['Kort', '/kort']]);
  });

  it('slægtsvælgeren sætter et dødskors ved en uddød slægt, og kun dér', () => {
    render(<Opsat aabenVaelger slaegter={[...SLAEGTER, { slug: 'walstorp', navn: 'Walstorp' }]} />);
    expect(screen.getByRole('link', { name: 'Walstorp uddød slægt' })).toBeTruthy();
    expect(screen.getByRole('link', { name: 'Reventlow' })).toBeTruthy();
  });

  it('»Min side« er et link for alle (også ikke-loggede) og markeres aktivt', () => {
    const onMinSide = vi.fn();
    const { unmount } = render(<Opsat onMinSide={onMinSide} />);
    const link = screen.getByRole('link', { name: 'Min side' });
    expect(link.getAttribute('href')).toBe('/min-side');
    expect(link.getAttribute('aria-current')).toBeNull();
    fireEvent.click(link);
    expect(onMinSide).toHaveBeenCalled();
    unmount();
    render(<Opsat aktiv="minSide" />);
    expect(screen.getByRole('link', { name: 'Min side' }).getAttribute('aria-current')).toBe('page');
  });

  it('smal skærm: »Min side« står i mobilmenuen og lukker den ved klik', () => {
    smal.v = true;
    try {
      const onMinSide = vi.fn();
      render(<Opsat onMinSide={onMinSide} />);
      expect(screen.queryByRole('link', { name: 'Min side' })).toBeNull();
      fireEvent.click(screen.getByRole('button', { name: 'Menu' }));
      const link = screen.getByRole('link', { name: 'Min side' });
      expect(link.getAttribute('href')).toBe('/min-side');
      fireEvent.click(link);
      expect(onMinSide).toHaveBeenCalled();
      expect(screen.queryByRole('link', { name: 'Min side' })).toBeNull();
    } finally { smal.v = false; }
  });

  it('»Redaktion ↗« kun for redaktionen', () => {
    const { unmount } = render(<Opsat />);
    expect(screen.queryByRole('link', { name: /Redaktion/ })).toBeNull();
    unmount();
    render(<Opsat visRedaktion />);
    expect(screen.getByRole('link', { name: /Redaktion/ }).getAttribute('href')).toBe('/redaktion');
  });

  it('aria-current på det aktive punkt', () => {
    render(<Opsat aktiv="stamtrae" />);
    expect(screen.getByRole('link', { name: 'Stamtræ' }).getAttribute('aria-current')).toBe('page');
    expect(screen.getByRole('link', { name: 'Slægter' }).getAttribute('aria-current')).toBeNull();
  });

  it('Esc og klik udenfor lukker slægtsvælgeren; fokus begynder i søgefeltet', () => {
    const spion = vi.fn();
    render(<Opsat aabenVaelger spion={spion} />);
    expect(document.activeElement).toBe(screen.getByLabelText('Find slægt'));
    fireEvent.mouseDown(screen.getByText('Udenfor'));
    expect(spion.mock.lastCall?.slice(0, 2)).toEqual([false, false]);
    expect(screen.queryByLabelText('Find slægt')).toBeNull();
  });

  it('Esc beder om fokus tilbage til den, der åbnede', () => {
    const spion = vi.fn();
    render(<Opsat aabenVaelger spion={spion} />);
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(spion.mock.lastCall?.slice(0, 2)).toEqual([false, true]);
  });

  it('en slægt i vælgeren bærer adressen på den side, man står på', () => {
    const onVaelg = vi.fn();
    render(<Opsat aabenVaelger onVaelg={onVaelg} slaegtHref={(s) => `/slaegt/${s}/vaaben`} />);
    const link = screen.getByRole('link', { name: 'Reventlow' });
    expect(link.getAttribute('href')).toBe('/slaegt/reventlow/vaaben');
    fireEvent.click(link);
    expect(onVaelg).toHaveBeenCalledWith('reventlow');
  });

  it('Find slægt filtrerer og siger det med ord, når intet passer', () => {
    render(<Opsat aabenVaelger />);
    fireEvent.change(screen.getByLabelText('Find slægt'), { target: { value: 'Moltke' } });
    expect(screen.queryByRole('link', { name: 'Reventlow' })).toBeNull();
    expect(screen.getByText(/Ingen slægt her hedder »Moltke«/)).toBeTruthy();
  });

  it('søgefeltet fører til /soeg?q=', () => {
    render(<Opsat />);
    fireEvent.change(screen.getByLabelText('Søg i Aarbogen'), { target: { value: 'Conrad' } });
    fireEvent.submit(screen.getByRole('search'));
    expect(navigate).toHaveBeenCalledWith('/soeg?q=Conrad');
  });
});

describe('Sidehoved på smal skærm (fase 9)', () => {
  beforeEach(() => { smal.v = true; vi.mocked(navigate).mockClear(); });
  afterEach(() => { smal.v = false; });
  const menu = () => screen.getByRole('button', { name: 'Menu' });
  const KRYDS = 'M5 5l10 10M15 5 5 15'; const STREGER = 'M3 6h14M3 10h14M3 14h14';
  const ikon = () => menu().querySelector('path')?.getAttribute('d');

  it('én række: forsiden, »Din plads« og menuknappen — hovedmenu og søgefelt først, når menuen åbnes', () => {
    render(<Opsat ekstra={<span>LC</span>} />);
    expect(screen.getByRole('link', { name: /Danmarks Adels Aarbog/ }).getAttribute('href')).toBe('/');
    expect(screen.getByText('LC')).toBeTruthy();
    expect(menu().getAttribute('aria-expanded')).toBe('false');
    expect(menu().getAttribute('aria-controls')).toBe('mobilmenu');
    expect(screen.queryByRole('navigation', { name: 'Hovedmenu' })).toBeNull();
    expect(screen.queryByLabelText('Søg i Aarbogen')).toBeNull();
    fireEvent.click(menu());
    expect(menu().getAttribute('aria-expanded')).toBe('true');
    const nav = screen.getByRole('navigation', { name: 'Hovedmenu' });
    expect(within(nav).getByRole('link', { name: 'Slægter' }).getAttribute('href')).toBe('/slaegter');
    expect(screen.getByLabelText('Søg i Aarbogen')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Log ind' })).toBeTruthy();
  });

  it('Esc lukker og giver fokus tilbage til menuknappen; klik udenfor lukker', () => {
    render(<Opsat />);
    fireEvent.click(menu());
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(menu().getAttribute('aria-expanded')).toBe('false');
    expect(document.activeElement).toBe(menu());
    fireEvent.click(menu());
    fireEvent.mouseDown(screen.getByText('Udenfor'));
    expect(screen.queryByRole('navigation', { name: 'Hovedmenu' })).toBeNull();
  });

  it('et menupunkt og en søgning lukker menuen', () => {
    const onGaaTil = vi.fn();
    render(<Opsat onGaaTil={onGaaTil} />);
    for (const [navn, id] of [['Slægter', 'slaegter'], ['Stamtræ', 'stamtrae'], ['Kort', 'kort']]) {
      fireEvent.click(menu()); fireEvent.click(screen.getByRole('link', { name: navn }));
      expect(onGaaTil).toHaveBeenLastCalledWith(id);
      expect(screen.queryByRole('navigation', { name: 'Hovedmenu' })).toBeNull();
    }
    fireEvent.click(menu());
    fireEvent.change(screen.getByLabelText('Søg i Aarbogen'), { target: { value: 'Conrad' } });
    fireEvent.submit(screen.getByRole('search'));
    expect(navigate).toHaveBeenCalledWith('/soeg?q=Conrad');
    expect(screen.queryByRole('navigation', { name: 'Hovedmenu' })).toBeNull();
  });

  it('er slægtsvælgeren åben, lukker menuknappen den og åbner ikke menuen', () => {
    render(<Opsat aabenVaelger />);
    expect(menu().getAttribute('aria-controls')).toBe('slaegter-menu');
    expect(ikon()).toBe(KRYDS); // knappen lukker vælgeren, så den viser et kryds (#356)
    fireEvent.click(menu());
    expect(screen.queryByLabelText('Find slægt')).toBeNull();
    expect(screen.queryByRole('navigation', { name: 'Hovedmenu' })).toBeNull();
    expect(menu().getAttribute('aria-expanded')).toBe('false');
    expect(ikon()).toBe(STREGER);
  });

  it('åbning af menuen lukker en åben slægtsvælger (fx fra »Skift slægt«)', () => {
    const spion = vi.fn();
    function MedAabenVaelger() {
      const [aaben, setAaben] = useState(true);
      const knap = useRef<HTMLButtonElement>(null);
      return <Sidehoved aktiv={null} menuAaben={aaben} menuKnap={knap} sti="/"
        setMenuAaben={(a, r, o) => { spion(a, r, o); setAaben(a); }}
        slaegter={SLAEGTER} senestSlaegt={null} aktivSlaegt={null} onVaelgSlaegt={vi.fn()}
        onGaaTil={vi.fn()} onMinSide={vi.fn()} onForside={vi.fn()}
        loggetInd={false} onLogin={vi.fn()} onLogout={vi.fn()} visRedaktion={false} />;
    }
    render(<MedAabenVaelger />);
    fireEvent.click(menu()); // lukker vælgeren (knappen styrer den åbne vælger)
    expect(spion.mock.lastCall?.[0]).toBe(false);
    fireEvent.click(menu()); // nu åbner menuen
    expect(screen.getByRole('navigation', { name: 'Hovedmenu' })).toBeTruthy();
  });

  it('ny side (sti) lukker menuen; skift til bred skærm viser den brede navigation', () => {
    const { rerender } = render(<Opsat sti="/" />);
    fireEvent.click(menu());
    rerender(<Opsat sti="/person/1" />);
    expect(screen.queryByRole('navigation', { name: 'Hovedmenu' })).toBeNull();
    fireEvent.click(menu());
    smal.v = false;
    rerender(<Opsat sti="/person/1" />);
    expect(screen.queryByRole('button', { name: 'Menu' })).toBeNull();
    expect(screen.getByRole('navigation', { name: 'Hovedmenu' })).toBeTruthy();
    smal.v = true;
    rerender(<Opsat sti="/person/1" />);
    expect(menu().getAttribute('aria-expanded')).toBe('false');
  });

  it('Log ind lukker menuen, så login-dialogen ikke står oven på et åbent panel', () => {
    render(<Opsat />);
    fireEvent.click(menu());
    fireEvent.click(screen.getByRole('button', { name: 'Log ind' }));
    expect(screen.queryByRole('navigation', { name: 'Hovedmenu' })).toBeNull();
    expect(menu().getAttribute('aria-expanded')).toBe('false');
  });

  it('menuens knapper og links er mindst 44 px høje', () => {
    render(<Opsat visRedaktion />);
    fireEvent.click(menu());
    for (const el of [screen.getByRole('button', { name: 'Log ind' }), screen.getByRole('link', { name: /Redaktion/ })]) {
      expect(parseFloat(el.style.minHeight)).toBeGreaterThanOrEqual(44);
    }
  });

  it('»Redaktion ↗« i menuen kun for redaktionen', () => {
    render(<Opsat visRedaktion />);
    fireEvent.click(menu());
    expect(screen.getByRole('link', { name: /Redaktion/ }).getAttribute('href')).toBe('/redaktion');
  });
});
