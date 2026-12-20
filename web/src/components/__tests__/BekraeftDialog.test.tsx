// @vitest-environment jsdom
// Fælles bekræftelsesdialog til redaktionen (#552, opgave 1).
import { act, cleanup, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { afterEach, describe, expect, it, vi } from 'vitest';
import { useBekraeft, type BekraeftValg } from '../BekraeftDialog';

afterEach(cleanup);

function udskudt<T = unknown>() {
  let resolve!: (v: T) => void;
  let reject!: (e: unknown) => void;
  const loefte = new Promise<T>((res, rej) => { resolve = res; reject = rej; });
  return { loefte, resolve, reject };
}

function Vaert({ noegle = 'a', valg, onOverlayKlik }: {
  noegle?: string; valg: Partial<BekraeftValg> & Pick<BekraeftValg, 'udfoer'>; onOverlayKlik?: () => void;
}) {
  const { spoerg, dialog } = useBekraeft(noegle);
  return (
    <div onClick={onOverlayKlik}>
      <button type="button" onClick={() => spoerg({
        titel: 'Slet oplysning', tekst: 'Oplysningen fjernes.', knap: 'Slet oplysning',
        fortrydelse: 'Kan endnu ikke fortrydes herfra.', ...valg,
      })}>Åbn</button>
      {dialog}
    </div>
  );
}

function aabn() {
  const knap = screen.getByRole('button', { name: 'Åbn' });
  knap.focus();
  fireEvent.click(knap);
  return knap;
}

describe('useBekraeft', () => {
  it('fokus starter på Annullér, og Escape udfører intet', () => {
    const udfoer = vi.fn().mockResolvedValue(undefined);
    render(<Vaert valg={{ udfoer }} />);
    const aabneknap = aabn();
    expect(document.activeElement).toBe(screen.getByRole('button', { name: 'Annullér' }));
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(udfoer).toHaveBeenCalledTimes(0);
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(document.activeElement).toBe(aabneknap);
  });

  it('dobbeltklik udfører én gang', async () => {
    const d = udskudt();
    const udfoer = vi.fn(() => d.loefte);
    render(<Vaert valg={{ udfoer }} />);
    aabn();
    const knap = screen.getByRole('button', { name: 'Slet oplysning' }) as HTMLButtonElement;
    fireEvent.click(knap);
    fireEvent.click(knap);
    expect(udfoer).toHaveBeenCalledTimes(1);
    expect(knap.disabled).toBe(true);
    await act(async () => { d.resolve(undefined); await d.loefte; });
  });

  it('dialogen lukker, når udfoer er færdig – også med undefined', async () => {
    const udfoer = vi.fn().mockResolvedValue(undefined);
    render(<Vaert valg={{ udfoer }} />);
    aabn();
    fireEvent.click(screen.getByRole('button', { name: 'Slet oplysning' }));
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
  });

  it('dialogen bliver åben og kan prøves igen, når udfoer kaster', async () => {
    const udfoer = vi.fn().mockRejectedValueOnce(new Error('Netværket svigtede')).mockResolvedValueOnce(undefined);
    render(<Vaert valg={{ udfoer }} />);
    aabn();
    fireEvent.click(screen.getByRole('button', { name: 'Slet oplysning' }));
    const alarm = await screen.findByRole('alert');
    expect(alarm.textContent).toContain('Netværket svigtede');
    expect(screen.getByRole('dialog')).toBeTruthy();
    const knap = screen.getByRole('button', { name: 'Slet oplysning' }) as HTMLButtonElement;
    expect(knap.disabled).toBe(false);
    fireEvent.click(knap);
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
    expect(udfoer).toHaveBeenCalledTimes(2);
  });

  it('skifter nøglen, lukkes dialogen uden at udføre', () => {
    const udfoer = vi.fn().mockResolvedValue(undefined);
    const { rerender } = render(<Vaert noegle="a" valg={{ udfoer }} />);
    aabn();
    expect(screen.getByRole('dialog')).toBeTruthy();
    rerender(<Vaert noegle="b" valg={{ udfoer }} />);
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(udfoer).toHaveBeenCalledTimes(0);
  });

  it('Escape, klik udenfor og Annullér lukker ikke, mens udfoer kører', async () => {
    const d = udskudt();
    const udfoer = vi.fn(() => d.loefte);
    render(<Vaert valg={{ udfoer }} />);
    aabn();
    fireEvent.click(screen.getByRole('button', { name: 'Slet oplysning' }));
    fireEvent.keyDown(document, { key: 'Escape' });
    expect(screen.getByRole('dialog')).toBeTruthy();
    const dialog = screen.getByRole('dialog');
    fireEvent.click(dialog.parentElement as HTMLElement);
    expect(screen.getByRole('dialog')).toBeTruthy();
    const annuller = screen.getByRole('button', { name: 'Annullér' }) as HTMLButtonElement;
    expect(annuller.disabled).toBe(true);
    fireEvent.click(annuller);
    expect(screen.getByRole('dialog')).toBeTruthy();
    await act(async () => { d.resolve(undefined); await d.loefte; });
    await waitFor(() => expect(screen.queryByRole('dialog')).toBeNull());
  });

  it('et sent svar efter nøgleskift rører ikke en ny dialog', async () => {
    const gammel = udskudt();
    const udfoerGammel = vi.fn(() => gammel.loefte);
    const udfoerNy = vi.fn().mockResolvedValue(undefined);
    const { rerender } = render(<Vaert noegle="a" valg={{ udfoer: udfoerGammel }} />);
    aabn();
    fireEvent.click(screen.getByRole('button', { name: 'Slet oplysning' }));
    rerender(<Vaert noegle="b" valg={{ udfoer: udfoerNy, titel: 'Ny dialog' }} />);
    expect(screen.queryByRole('dialog')).toBeNull();
    aabn();
    expect(screen.getByRole('dialog')).toBeTruthy();
    await act(async () => { gammel.reject(new Error('sent svar')); await gammel.loefte.catch(() => undefined); });
    expect(screen.getByRole('dialog')).toBeTruthy();
    expect(screen.queryByRole('alert')).toBeNull();
    const knap = screen.getByRole('button', { name: 'Slet oplysning' }) as HTMLButtonElement;
    expect(knap.disabled).toBe(false);
  });

  it('teksten om fortrydelse vises', () => {
    render(<Vaert valg={{ udfoer: vi.fn().mockResolvedValue(undefined) }} />);
    aabn();
    expect(screen.getByText('Kan endnu ikke fortrydes herfra.')).toBeTruthy();
    expect(screen.getByText('Oplysningen fjernes.')).toBeTruthy();
  });

  it('klik i dialogen rammer ikke et omgivende overlays onClick', () => {
    const onOverlayKlik = vi.fn();
    render(<Vaert valg={{ udfoer: vi.fn().mockResolvedValue(undefined) }} onOverlayKlik={onOverlayKlik} />);
    aabn();
    onOverlayKlik.mockClear();
    fireEvent.click(screen.getByRole('button', { name: 'Annullér' }));
    expect(onOverlayKlik).not.toHaveBeenCalled();
  });
});
