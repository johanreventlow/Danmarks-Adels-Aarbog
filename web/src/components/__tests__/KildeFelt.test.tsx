// @vitest-environment jsdom
// #389: KildeFelt — bog, trykt side, bogens ord / min vurdering og note. Komponenten er ren (ingen supabase).
import { fireEvent, render, screen, cleanup } from '@testing-library/react';
import { afterEach, expect, test, vi } from 'vitest';
import { KildeFelt, TOM_KILDE, kildeValgKlar, type KildeValg } from '../KildeFelt';
import type { SourceRow } from '../../data/redaktionRead';

afterEach(cleanup);

const kilder: SourceRow[] = [
  { id: 2, titel: 'Opdigtet stamtavle', udgave: 'DAA 1939', slags: 'DAA-udgave', aar: 1939 },
  { id: 1, titel: 'Opdigtet slægtsside', udgave: null, slags: 'TNG', aar: null },
  { id: 3, titel: 'Opdigtet nyere bog', udgave: 'DAA 2018', slags: 'DAA-udgave', aar: 2018 },
];

const vis = (over: Partial<Parameters<typeof KildeFelt>[0]> = {}) => {
  const onChange = vi.fn();
  render(<KildeFelt sources={kilder} vaerdi={TOM_KILDE} onChange={onChange} {...over} />);
  return onChange;
};

test('ingen bog er valgt ved start; side er deaktiveret og radioknapper skjult', () => {
  vis();
  expect((screen.getByLabelText('Kilde') as HTMLSelectElement).value).toBe('');
  expect((screen.getByLabelText('Trykt side') as HTMLInputElement).disabled).toBe(true);
  expect(screen.queryByLabelText('Bogen siger dette (rettet læsning)')).toBeNull();
});

test('bogvalget viser udgave ?? titel, nyeste først', () => {
  vis();
  const tekster = Array.from((screen.getByLabelText('Kilde') as HTMLSelectElement).options).map((o) => o.text);
  expect(tekster.slice(1)).toEqual(['DAA 2018', 'DAA 1939', 'Opdigtet slægtsside']);
});

test('radioknapper vises for DAA-udgave, uden forvalg', () => {
  vis({ vaerdi: { ...TOM_KILDE, sourceId: 2 } });
  const bog = screen.getByLabelText('Bogen siger dette (rettet læsning)') as HTMLInputElement;
  const vurd = screen.getByLabelText('Min vurdering, med henvisning til bogen') as HTMLInputElement;
  expect(bog.checked).toBe(false);
  expect(vurd.checked).toBe(false);
  expect(bog.disabled).toBe(false);
  expect((screen.getByLabelText('Trykt side') as HTMLInputElement).disabled).toBe(false);
});

test('radioknapper skjules for ikke-DAA-udgave', () => {
  vis({ vaerdi: { ...TOM_KILDE, sourceId: 1 } });
  expect(screen.queryByLabelText('Bogen siger dette (rettet læsning)')).toBeNull();
});

test('valg af radio melder bogensOrd', () => {
  const onChange = vis({ vaerdi: { ...TOM_KILDE, sourceId: 2 } });
  fireEvent.click(screen.getByLabelText('Min vurdering, med henvisning til bogen'));
  expect(onChange).toHaveBeenCalledWith({ ...TOM_KILDE, sourceId: 2, bogensOrd: false });
});

test('skift af bog nulstiller bogensOrd', () => {
  const onChange = vis({ vaerdi: { sourceId: 2, sideTrykt: '55', bogensOrd: true, note: 'nr. 5' } });
  fireEvent.change(screen.getByLabelText('Kilde'), { target: { value: '3' } });
  expect(onChange).toHaveBeenCalledWith({ sourceId: 3, sideTrykt: '55', bogensOrd: null, note: 'nr. 5' });
  fireEvent.change(screen.getByLabelText('Kilde'), { target: { value: '' } });
  expect(onChange).toHaveBeenLastCalledWith({ sourceId: null, sideTrykt: '55', bogensOrd: null, note: 'nr. 5' });
});

test('side og note meldes som rå tekst', () => {
  const onChange = vis({ vaerdi: { ...TOM_KILDE, sourceId: 1 } });
  fireEvent.change(screen.getByLabelText('Trykt side'), { target: { value: ' 55 ' } });
  expect(onChange).toHaveBeenCalledWith({ ...TOM_KILDE, sourceId: 1, sideTrykt: ' 55 ' });
  fireEvent.change(screen.getByLabelText('Note (offentlig — ingen interne bemærkninger)'), { target: { value: 'nr. 5' } });
  expect(onChange).toHaveBeenLastCalledWith({ ...TOM_KILDE, sourceId: 1, note: 'nr. 5' });
});

test('kildeValgKlar kræver valg for DAA-udgave, ikke ellers', () => {
  const v = (o: Partial<KildeValg>): KildeValg => ({ ...TOM_KILDE, ...o });
  expect(kildeValgKlar(v({ sourceId: 2 }), kilder)).toBe(false);
  expect(kildeValgKlar(v({ sourceId: 2, bogensOrd: false }), kilder)).toBe(true);
  expect(kildeValgKlar(v({ sourceId: 1 }), kilder)).toBe(true);
  expect(kildeValgKlar(TOM_KILDE, kilder)).toBe(true);
});

test('fejl vises som alert, advarsel som tekst, dryRun med sin tekst', () => {
  vis({ fejl: 'KILDE_UKENDT: ukendt', advarsel: 'Den gemte side (PDF 544) kunne ikke omregnes. Skriv den trykte side.', dryRun: true });
  expect(screen.getByRole('alert').textContent).toContain('KILDE_UKENDT: ukendt');
  expect(screen.getByText('Den gemte side (PDF 544) kunne ikke omregnes. Skriv den trykte side.')).toBeTruthy();
  expect(screen.getByText('Siden er ikke kontrolleret i prøvetilstand')).toBeTruthy();
});

test('ingen alert og ingen dry-run-tekst som standard', () => {
  vis();
  expect(screen.queryByRole('alert')).toBeNull();
  expect(screen.queryByText('Siden er ikke kontrolleret i prøvetilstand')).toBeNull();
});
