// @vitest-environment jsdom
// Review 37 W8: modale overlays flytter fokus ind, holder Tab inde og giver fokus tilbage ved lukning.
import { fireEvent, render, screen } from '@testing-library/react';
import { useRef, useState } from 'react';
import { describe, expect, it, vi } from 'vitest';
import { useModalFokus } from '../useModalFokus';

function Dialog({ onEscape }: { onEscape?: () => void }) {
  const ref = useRef<HTMLDivElement>(null);
  useModalFokus(ref, { onEscape });
  return (
    <div ref={ref} role="dialog" aria-label="Test">
      <button type="button">Første</button>
      <button type="button">Sidste</button>
    </div>
  );
}

function Vaert({ onEscape }: { onEscape?: () => void }) {
  const [aaben, setAaben] = useState(false);
  return (
    <>
      <button type="button" onClick={() => setAaben(true)}>Åbn</button>
      <button type="button" onClick={() => setAaben(false)}>Luk udefra</button>
      {aaben && <Dialog onEscape={onEscape ?? (() => setAaben(false))} />}
    </>
  );
}

describe('useModalFokus (review 37 W8)', () => {
  it('flytter fokus til første knap ved åbning og tilbage til åbneren ved lukning', () => {
    render(<Vaert />);
    const aabn = screen.getByRole('button', { name: 'Åbn' });
    aabn.focus();
    fireEvent.click(aabn);
    expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Første' }));
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(document.activeElement).toBe(aabn);
  });

  it('Tab fra sidste går til første, Shift+Tab fra første går til sidste', () => {
    render(<Vaert />);
    fireEvent.click(screen.getByRole('button', { name: 'Åbn' }));
    const foerste = screen.getByRole('button', { name: 'Første' });
    const sidste = screen.getByRole('button', { name: 'Sidste' });
    sidste.focus();
    fireEvent.keyDown(document, { key: 'Tab' });
    expect(document.activeElement).toBe(foerste);
    fireEvent.keyDown(document, { key: 'Tab', shiftKey: true });
    expect(document.activeElement).toBe(sidste);
  });

  it('Shift+Tab fra dialogens egen flade går til sidste og ikke ud bag dialogen', () => {
    render(<Vaert />);
    fireEvent.click(screen.getByRole('button', { name: 'Åbn' }));
    const dialog = screen.getByRole('dialog');
    dialog.tabIndex = -1;
    dialog.focus();
    expect(document.activeElement).toBe(dialog);
    fireEvent.keyDown(document, { key: 'Tab', shiftKey: true });
    expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Sidste' }));
  });

  it('uden onEscape gør Esc intet (kalderen har sin egen håndtering)', () => {
    const ref = { current: null as HTMLDivElement | null };
    function UdenEsc() {
      useModalFokus(ref);
      return <div ref={(el) => { ref.current = el; }}><button type="button">x</button></div>;
    }
    const spy = vi.fn();
    document.addEventListener('keydown', spy);
    render(<UdenEsc />);
    const ev = new KeyboardEvent('keydown', { key: 'Escape', cancelable: true });
    document.dispatchEvent(ev);
    expect(ev.defaultPrevented).toBe(false);
    document.removeEventListener('keydown', spy);
  });

  it('to lag: Escape lukker kun det øverste, og fokus vender tilbage til laget under', () => {
    const nede = vi.fn();
    const oppe = vi.fn();
    function Lag({ navn, onEscape }: { navn: string; onEscape: () => void }) {
      const ref = useRef<HTMLDivElement>(null);
      useModalFokus(ref, { onEscape });
      return <div ref={ref} role="dialog" aria-label={navn}><button type="button">{navn}-knap</button></div>;
    }
    function To() {
      const [oevre, setOevre] = useState(false);
      return (
        <>
          <Lag navn="nede" onEscape={nede} />
          {oevre ? <Lag navn="oppe" onEscape={() => { oppe(); setOevre(false); }} /> : null}
          <button type="button" onClick={() => setOevre(true)}>Åbn øverste</button>
        </>
      );
    }
    render(<To />);
    const nedeKnap = screen.getByRole('button', { name: 'nede-knap' });
    nedeKnap.focus();
    fireEvent.click(screen.getByRole('button', { name: 'Åbn øverste' }));
    expect(document.activeElement).toBe(screen.getByRole('button', { name: 'oppe-knap' }));
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(oppe).toHaveBeenCalledTimes(1);
    expect(nede).toHaveBeenCalledTimes(0);
    expect(document.activeElement).toBe(nedeKnap);
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(nede).toHaveBeenCalledTimes(1);
  });

  it('to lag: Tab når alle knapper i det øverste og forlader det ikke', () => {
    function Lag({ navn }: { navn: string }) {
      const ref = useRef<HTMLDivElement>(null);
      useModalFokus(ref);
      return (
        <div ref={ref} role="dialog" aria-label={navn}>
          <button type="button">{navn}-1</button><button type="button">{navn}-2</button>
        </div>
      );
    }
    render(<><Lag navn="nede" /><Lag navn="oppe" /></>);
    const o1 = screen.getByRole('button', { name: 'oppe-1' });
    const o2 = screen.getByRole('button', { name: 'oppe-2' });
    expect(document.activeElement).toBe(o1);
    const nedeFokus = vi.fn();
    for (const k of screen.getAllByRole('button', { name: /^nede-/ })) k.addEventListener('focus', nedeFokus);
    o2.focus();
    fireEvent.keyDown(document, { key: 'Tab' });
    expect(document.activeElement).toBe(o1);
    fireEvent.keyDown(document, { key: 'Tab', shiftKey: true });
    expect(document.activeElement).toBe(o2);
    expect(nedeFokus).not.toHaveBeenCalled();
  });
});
