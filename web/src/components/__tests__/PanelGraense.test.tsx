// @vitest-environment jsdom
import { act, fireEvent, render, screen } from '@testing-library/react';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { useState } from 'react';
import { navigate } from '../../router';
import { forladSikkert, useUgemt } from '../../data/ugemt';
import { useBekraeft } from '../BekraeftDialog';
import { PanelGraense } from '../PanelGraense';
import { hentSide, lavSide } from '../Side';
import { UgemtDialog } from '../UgemtDialog';

let i: { fejler: boolean };
const panel = () => { if (i.fejler) throw new Error('eksempelfejl'); return <p>panelet</p>; };
beforeEach(() => { i = { fejler: true }; vi.spyOn(console, 'error').mockImplementation(() => {}); });
afterEach(() => { vi.restoreAllMocks(); });

describe('PanelGraense (#860 R39-11)', () => {
  it('en fejl i en tegnefunktion rammer kun panelet; ugemt tekst ved siden af består, og Prøv igen viser det igen', () => {
    render(<><input aria-label="Tekst" /><PanelGraense navn="Familie" tegn={panel} /></>);
    fireEvent.change(screen.getByLabelText('Tekst'), { target: { value: 'ugemt' } });
    expect(screen.getByRole('alert').textContent).toContain('»Familie« kunne ikke vises');
    expect(screen.queryByText(/eksempelfejl/)).toBeNull();
    i.fejler = false;
    fireEvent.click(screen.getByText('Prøv igen'));
    expect(screen.getByText('panelet')).toBeTruthy();
    expect((screen.getByLabelText('Tekst') as HTMLInputElement).value).toBe('ugemt');
  });

  it('en ny nøgle viser det nye indhold; samme nøgle beholder beskeden', () => {
    const { rerender } = render(<PanelGraense navn="Familie" noegle="1" tegn={panel} />);
    i.fejler = false;
    rerender(<PanelGraense navn="Familie" noegle="1" tegn={panel} />);
    expect(screen.getByRole('alert')).toBeTruthy();
    rerender(<PanelGraense navn="Familie" noegle="2" tegn={panel} />);
    expect(screen.getByText('panelet')).toBeTruthy();
  });

  it('en fejl i det nye indhold løber ikke i ring', () => {
    i.fejler = false;
    const { rerender } = render(<PanelGraense navn="Familie" noegle="1" tegn={panel} />);
    i.fejler = true;
    rerender(<PanelGraense navn="Familie" noegle="2" tegn={panel} />);
    expect(screen.getByRole('alert')).toBeTruthy();
  });

  it('Luk lukker selve vinduet, så det kan åbnes igen', () => {
    const Vindue = () => {
      const [aaben, setAaben] = useState(false);
      return <><button onClick={() => setAaben(true)}>Åbn</button>
        <PanelGraense navn="Vinduet" noegle={aaben} onLuk={() => setAaben(false)} tegn={() => (aaben ? panel() : null)} /></>;
    };
    render(<Vindue />);
    fireEvent.click(screen.getByText('Åbn'));
    fireEvent.click(screen.getByText('Luk'));
    expect(screen.queryByRole('alert')).toBeNull();
    i.fejler = false;
    fireEvent.click(screen.getByText('Åbn'));
    expect(screen.getByText('panelet')).toBeTruthy();
  });

  it('et vindue, der selv gemmer, tilbyder ikke et nyt forsøg', () => {
    render(<PanelGraense navn="Vinduet" skriver onLuk={() => undefined} tegn={panel} />);
    expect(screen.queryByText('Prøv igen')).toBeNull();
    expect(screen.getByRole('alert').textContent).toContain('kontrollér, om ændringen er gemt');
  });

  it('et panel, der tegnes igen, beholder sin tilstand', () => {
    const Felt = () => { const [v, s] = useState(''); return <input aria-label="Felt" value={v} onChange={(e) => s(e.target.value)} />; };
    const { rerender } = render(<PanelGraense navn="Familie" tegn={() => <Felt />} />);
    fireEvent.change(screen.getByLabelText('Felt'), { target: { value: 'ugemt' } });
    rerender(<PanelGraense navn="Familie" tegn={() => <Felt />} />);
    expect((screen.getByLabelText('Felt') as HTMLInputElement).value).toBe('ugemt');
  });

  it('en side, der fejler, lader sidehovedet stå, og næste side vises', async () => {
    window.history.replaceState(null, '', '/eksempel/a');
    const hent = () => Promise.resolve({ Side: panel });
    await hentSide(hent);
    const Side = lavSide(hent, (m) => m.Side);
    render(<><header>Aarbogen</header><Side /></>);
    expect(screen.getByRole('alert').textContent).toContain('Siden kunne ikke vises');
    expect(screen.getByText('Aarbogen')).toBeTruthy();
    i.fejler = false;
    act(() => navigate('/eksempel/b'));
    expect(screen.getByText('panelet')).toBeTruthy();
  });

  it('en ny søgning på samme side begynder forfra', async () => {
    window.history.replaceState(null, '', '/eksempel?q=a');
    const hent = () => Promise.resolve({ Side: panel });
    await hentSide(hent);
    const Side = lavSide(hent, (m) => m.Side);
    render(<Side />);
    expect(screen.getByRole('alert')).toBeTruthy();
    i.fejler = false;
    act(() => navigate('/eksempel?q=b'));
    expect(screen.getByText('panelet')).toBeTruthy();
  });

  // Et panel, der kaldes direkte i rammen, tager hele redaktionen med sig, når det fejler.
  it('redaktionens ramme kalder ingen tegnefunktion uden om en grænse', () => {
    const kode = readFileSync(path.resolve(__dirname, '../../Redaktion.tsx'), 'utf8');
    const fra = kode.indexOf('// ============ RENDER ============');
    const ramme = kode.slice(fra, kode.indexOf('// ---- Personers OCR-kvalitetsark', fra));
    expect(ramme.length).toBeGreaterThan(2000);
    expect(ramme.match(/render[A-Z]\w*\(/g) ?? []).toEqual([]);
    // Alt i rammens yderste lag er lagt i en grænse; bekræftelserne og UgemtDialog har den selv.
    const yderst = ramme.match(/^ {6}[{<][^/\s][^\n]*/gm) ?? [];
    expect(yderst.filter((l) => !/^ {6}(<PanelGraense |<div |\{dryRun && \($|\{(bekraeft|aarstal|fortryd)Dialog\}$|<UgemtDialog \/>$)/.test(l))).toEqual([]);
    const afsnit = ['Forældre', 'Kerne-fakta', 'Hændelser', 'Minihistorier', 'Historien', 'Familie og relationer', 'Biografien', 'Materiale'];
    const editor = kode.slice(kode.indexOf('function renderPersonEditor('));
    expect(afsnit.filter((navn) => !editor.includes(`<PanelGraense navn="${navn}" noegle={p.id}`))).toEqual([]);
    expect((ramme.match(/tegn=\{/g) ?? []).length).toBeGreaterThanOrEqual(14);
  });

  it('et nyt spørgsmål vises, selv om det forrige fejlede', () => {
    const Side = () => {
      const { spoerg, dialog } = useBekraeft('n');
      const aabn = (titel: string) => spoerg({ titel, tekst: panelElement, knap: 'Ja', fortrydelse: '', udfoer: () => new Promise(() => undefined) });
      return <><button onClick={() => aabn('A')}>A</button><button onClick={() => aabn('B')}>B</button>{dialog}</>;
    };
    const Panel = panel;
    const panelElement = <Panel />;
    render(<Side />);
    fireEvent.click(screen.getByRole('button', { name: 'A' }));
    expect(screen.getByRole('alert').textContent).toContain('»A« kunne ikke vises');
    i.fejler = false;
    fireEvent.click(screen.getByRole('button', { name: 'B' }));
    expect(screen.getByText('panelet')).toBeTruthy();
  });

  it('fejler spørgsmålet om ugemt tekst, spørges der stadig ved næste sideskift', () => {
    let navn: unknown = {}; // kan ikke vises
    const Formular = () => { useUgemt({ noegle: 'f', navn: navn as string, aendret: true, nulstil: () => undefined }); return null; };
    const { rerender } = render(<><Formular /><UgemtDialog /></>);
    const foerste = vi.fn(); act(() => forladSikkert(foerste));
    expect(screen.getByRole('alert')).toBeTruthy();
    navn = 'Biografien';
    rerender(<><Formular /><UgemtDialog /></>);
    fireEvent.click(screen.getByText('Luk'));
    const anden = vi.fn(); act(() => forladSikkert(anden));
    expect(screen.getByText('Biografien')).toBeTruthy();
    expect(foerste).not.toHaveBeenCalled();
    expect(anden).not.toHaveBeenCalled();
  });
});
