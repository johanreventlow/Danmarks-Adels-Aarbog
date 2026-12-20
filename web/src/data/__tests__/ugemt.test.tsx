// @vitest-environment jsdom
// Registret over ugemte formularer (#552, opgave 6) og dialogen, der spørger. Opdigtede navne, negative id'er.
import { act, cleanup, fireEvent, render, screen } from '@testing-library/react';
import { StrictMode, useState } from 'react';
import { afterEach, describe, expect, test, vi } from 'vitest';
import { forladSikkert, meldGemt, ugemteFormularer, ugemtVagt, useUgemt } from '../ugemt';
import { UgemtDialog } from '../../components/UgemtDialog';

// En formular med ét felt: ændret, når værdien afviger fra den, den åbnede med.
function Formular({ noegle, navn, start = 'a', onNulstil }: { noegle: string; navn: string; start?: string; onNulstil?: () => void }) {
  const [v, setV] = useState(start);
  useUgemt({ noegle, navn, aendret: v !== start, nulstil: () => { onNulstil?.(); setV(start); } });
  return <input aria-label={navn} value={v} onChange={(e) => setV(e.target.value)} />;
}
const skriv = (navn: string, v: string) => fireEvent.change(screen.getByLabelText(navn), { target: { value: v } });
const vaerdi = (navn: string) => (screen.getByLabelText(navn) as HTMLInputElement).value;
const klik = (navn: string) => fireEvent.click(screen.getByRole('button', { name: navn }));
const noegler = () => ugemteFormularer().map((f) => f.noegle);
const lukFane = () => {
  const e = new Event('beforeunload', { cancelable: true });
  window.dispatchEvent(e);
  return e.defaultPrevented;
};

afterEach(() => {
  cleanup();
  expect(ugemteFormularer()).toEqual([]);
  expect(lukFane()).toBe(false);
});

describe('register', () => {
  test('en urørt formular er ikke ugemt; skriv melder den, og tilbage til start afmelder', () => {
    render(<Formular noegle="oplysning:-31" navn="Født" />);
    expect(noegler()).toEqual([]);
    skriv('Født', 'b');
    expect(ugemteFormularer()).toEqual([{ noegle: 'oplysning:-31', navn: 'Født' }]);
    skriv('Født', 'a');
    expect(noegler()).toEqual([]);
  });

  test('to formularer, præfiks på hele led, og unmount afmelder', () => {
    const { rerender } = render(<><Formular noegle="oplysning:-3" navn="Født" /><Formular noegle="oplysning:-31" navn="Død" /></>);
    skriv('Født', 'b');
    skriv('Død', 'b');
    expect(noegler()).toEqual(['oplysning:-3', 'oplysning:-31']);
    expect(ugemteFormularer('oplysning')).toHaveLength(2);
    expect(ugemteFormularer('oplysning:')).toHaveLength(2);
    expect(ugemteFormularer('oplysning:-3').map((f) => f.navn)).toEqual(['Født']); // ikke -31
    expect(ugemteFormularer('historie')).toEqual([]);
    rerender(<><Formular noegle="oplysning:-3" navn="Født" /></>);
    expect(noegler()).toEqual(['oplysning:-3']);
  });

  test('StrictMode melder kun én gang', () => {
    render(<StrictMode><Formular noegle="oplysning:-31" navn="Født" /></StrictMode>);
    skriv('Født', 'b');
    expect(noegler()).toEqual(['oplysning:-31']);
  });

  test('beforeunload forhindres kun, når noget er ugemt, og lytteren findes kun imens', () => {
    const til = vi.spyOn(window, 'addEventListener');
    const fra = vi.spyOn(window, 'removeEventListener');
    const antal = (s: { mock: { calls: unknown[][] } }) => s.mock.calls.filter(([t]) => t === 'beforeunload').length;
    render(<><Formular noegle="a:-1" navn="A" /><Formular noegle="b:-1" navn="B" /></>);
    expect(lukFane()).toBe(false);
    expect(antal(til)).toBe(0);
    skriv('A', 'x');
    skriv('B', 'x');
    expect(antal(til)).toBe(1);
    expect(lukFane()).toBe(true);
    skriv('A', 'a');
    expect(lukFane()).toBe(true);
    skriv('B', 'a');
    expect(antal(fra)).toBe(1);
    expect(lukFane()).toBe(false);
    til.mockRestore();
    fra.mockRestore();
  });
});

describe('forladSikkert', () => {
  test('intet ugemt: fortsaet kører straks', () => {
    render(<><Formular noegle="a:-1" navn="A" /><UgemtDialog /></>);
    const fortsaet = vi.fn();
    forladSikkert(fortsaet);
    expect(fortsaet).toHaveBeenCalledTimes(1);
    expect(ugemtVagt(fortsaet)).toBe(false);
  });

  test('ingen dialog monteret: fortsaet kører straks, og vagten holder ikke', () => {
    render(<Formular noegle="a:-1" navn="A" />);
    skriv('A', 'x');
    const fortsaet = vi.fn();
    forladSikkert(fortsaet);
    expect(fortsaet).toHaveBeenCalledTimes(1);
    expect(ugemtVagt(vi.fn())).toBe(false);
  });

  test('ugemt uden for præfikset: fortsaet kører straks', () => {
    render(<><Formular noegle="a:-1" navn="A" /><UgemtDialog /></>);
    skriv('A', 'x');
    const fortsaet = vi.fn();
    act(() => forladSikkert(fortsaet, 'b'));
    expect(fortsaet).toHaveBeenCalledTimes(1);
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  test('»Bliv« bevarer teksten og forkaster målet; fokus starter på »Bliv«, og Escape er det samme', () => {
    render(<><Formular noegle="a:-1" navn="Opdigtet felt" /><UgemtDialog /></>);
    skriv('Opdigtet felt', 'x');
    const fortsaet = vi.fn();
    act(() => forladSikkert(fortsaet));
    const d = screen.getByRole('dialog', { name: 'Du har ugemte ændringer' });
    expect(d.textContent).toContain('Opdigtet felt');
    expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Bliv' }));
    klik('Bliv');
    expect(screen.queryByRole('dialog')).toBeNull();
    act(() => forladSikkert(fortsaet));
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(fortsaet).not.toHaveBeenCalled();
    expect(vaerdi('Opdigtet felt')).toBe('x');
    expect(noegler()).toEqual(['a:-1']);
  });

  test('»Forlad« nulstiller kun de berørte, kører fortsaet én gang, og næste forsøg spørger ikke igen', () => {
    const nulA = vi.fn();
    const nulB = vi.fn();
    render(<><Formular noegle="a:-1" navn="A" onNulstil={nulA} /><Formular noegle="b:-1" navn="B" onNulstil={nulB} /><UgemtDialog /></>);
    skriv('A', 'x');
    skriv('B', 'x');
    // Afmeldt allerede i fortsaet, så en navigation derfra ikke spørger igen.
    const fortsaet = vi.fn(() => expect(ugemteFormularer('a')).toEqual([]));
    act(() => forladSikkert(fortsaet, 'a'));
    const knap = screen.getByRole('button', { name: 'Forlad uden at gemme' });
    act(() => { knap.click(); knap.click(); }); // to klik i samme tick
    expect(fortsaet).toHaveBeenCalledTimes(1);
    expect(nulA).toHaveBeenCalledTimes(1);
    expect(nulB).not.toHaveBeenCalled();
    expect(vaerdi('A')).toBe('a');
    expect(vaerdi('B')).toBe('x');
    act(() => forladSikkert(fortsaet, 'a'));
    expect(fortsaet).toHaveBeenCalledTimes(2);
    // Skrives der igen, meldes formularen igen.
    skriv('A', 'y');
    expect(noegler().sort()).toEqual(['a:-1', 'b:-1']);
  });

  test('et nyt forsøg, mens dialogen er åben: én dialog, og det seneste mål vinder', () => {
    render(<><Formular noegle="a:-1" navn="A" /><UgemtDialog /></>);
    skriv('A', 'x');
    const foerste = vi.fn();
    const anden = vi.fn();
    act(() => forladSikkert(foerste));
    act(() => { expect(ugemtVagt(anden)).toBe(true); });
    expect(screen.getAllByRole('dialog')).toHaveLength(1);
    klik('Forlad uden at gemme');
    expect(foerste).not.toHaveBeenCalled();
    expect(anden).toHaveBeenCalledTimes(1);
  });

  test('meldGemt: er det eneste ugemte gemt, lukkes dialogen, og fortsaet kører én gang uden nulstil', () => {
    const nul = vi.fn();
    render(<><Formular noegle="a:-1" navn="A" onNulstil={nul} /><UgemtDialog /></>);
    skriv('A', 'x');
    const fortsaet = vi.fn(() => expect(ugemteFormularer()).toEqual([]));
    act(() => forladSikkert(fortsaet));
    const forlad = screen.getByRole('button', { name: 'Forlad uden at gemme' });
    act(() => { meldGemt('a:-1'); meldGemt('a:-1'); forlad.click(); });
    expect(fortsaet).toHaveBeenCalledTimes(1);
    expect(nul).not.toHaveBeenCalled();
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  test('meldGemt: to ugemte, én gemt → dialogen bliver med det ene navn', () => {
    render(<><Formular noegle="a:-1" navn="Felt A" /><Formular noegle="b:-1" navn="Felt B" /><UgemtDialog /></>);
    skriv('Felt A', 'x');
    skriv('Felt B', 'x');
    const fortsaet = vi.fn();
    act(() => forladSikkert(fortsaet));
    act(() => meldGemt('a:-1'));
    expect(screen.getAllByRole('listitem').map((l) => l.textContent)).toEqual(['Felt B']);
    expect(fortsaet).not.toHaveBeenCalled();
    act(() => meldGemt('b:-1'));
    expect(fortsaet).toHaveBeenCalledTimes(1);
  });

  test('meldGemt: en anden nøgle, uden spørgsmål eller efter »Bliv« navigerer ikke', () => {
    const { rerender } = render(<><Formular noegle="a:-1" navn="A" /><UgemtDialog /></>);
    skriv('A', 'x');
    const fortsaet = vi.fn();
    act(() => forladSikkert(fortsaet));
    act(() => meldGemt('b:-1'));
    expect(screen.getByRole('dialog')).toBeTruthy();
    // Registret tømmes af en anden grund (fx genindlæsning): et gem, der ikke var en del af spørgsmålet, svarer ikke på det.
    rerender(<><span /><UgemtDialog /></>);
    act(() => meldGemt('b:-1'));
    expect(screen.getByRole('dialog')).toBeTruthy();
    klik('Bliv');
    act(() => meldGemt('a:-1'));
    expect(fortsaet).not.toHaveBeenCalled();
  });

  test('afmonteres dialogen, mens den spørger, kasseres målet og dukker ikke op igen', () => {
    const { unmount } = render(<><Formular noegle="a:-1" navn="A" /><UgemtDialog /></>);
    skriv('A', 'x');
    const fortsaet = vi.fn();
    act(() => forladSikkert(fortsaet));
    unmount();
    render(<UgemtDialog />);
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(fortsaet).not.toHaveBeenCalled();
  });
});
