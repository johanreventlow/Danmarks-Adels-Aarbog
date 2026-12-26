// @vitest-environment jsdom
// #389: KildeFelt — bog, trykt side, bogens ord / min vurdering og note. Komponenten er ren (ingen supabase).
import { fireEvent, render, screen, cleanup } from '@testing-library/react';
import { afterEach, describe, expect, it, test, vi } from 'vitest';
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
  expect(screen.getByText('Siden er ikke kontrolleret i øvetilstand')).toBeTruthy();
});

test('to forekomster: hver label peger på sit eget felt, og radiogrupperne er adskilte', () => {
  render(<>
    <div data-testid="a"><KildeFelt sources={kilder} vaerdi={{ ...TOM_KILDE, sourceId: 2 }} onChange={vi.fn()} /></div>
    <div data-testid="b"><KildeFelt sources={kilder} vaerdi={{ ...TOM_KILDE, sourceId: 2 }} onChange={vi.fn()} /></div>
  </>);
  for (const id of ['a', 'b']) {
    const rod = screen.getByTestId(id);
    for (const tekst of ['Kilde', 'Trykt side', 'Note (offentlig — ingen interne bemærkninger)']) {
      const label = Array.from(rod.querySelectorAll('label')).find((l) => l.textContent === tekst)!;
      const felt = (label as HTMLLabelElement).control;
      expect(felt).not.toBeNull();
      expect(rod.contains(felt)).toBe(true);
    }
  }
  const navne = Array.from(document.querySelectorAll('input[type=radio]')).map((r) => (r as HTMLInputElement).name);
  expect(new Set(navne).size).toBe(2);
});

test('radio er checked efter bogensOrd (true og false)', () => {
  const { unmount } = render(<KildeFelt sources={kilder} vaerdi={{ ...TOM_KILDE, sourceId: 2, bogensOrd: true }} onChange={vi.fn()} />);
  expect((screen.getByLabelText('Bogen siger dette (rettet læsning)') as HTMLInputElement).checked).toBe(true);
  expect((screen.getByLabelText('Min vurdering, med henvisning til bogen') as HTMLInputElement).checked).toBe(false);
  unmount();
  render(<KildeFelt sources={kilder} vaerdi={{ ...TOM_KILDE, sourceId: 2, bogensOrd: false }} onChange={vi.fn()} />);
  expect((screen.getByLabelText('Bogen siger dette (rettet læsning)') as HTMLInputElement).checked).toBe(false);
  expect((screen.getByLabelText('Min vurdering, med henvisning til bogen') as HTMLInputElement).checked).toBe(true);
});

test('valg af »Bogen siger dette« melder bogensOrd: true', () => {
  const onChange = vis({ vaerdi: { ...TOM_KILDE, sourceId: 2 } });
  fireEvent.click(screen.getByLabelText('Bogen siger dette (rettet læsning)'));
  expect(onChange).toHaveBeenCalledWith({ ...TOM_KILDE, sourceId: 2, bogensOrd: true });
});

test('kilder uden år sorteres sidst, stabilt', () => {
  const uden = (id: number, udgave: string): SourceRow => ({ id, titel: null, udgave, slags: 'TNG', aar: null });
  vis({ sources: [uden(5, 'U1'), { id: 6, titel: null, udgave: 'Y1900', slags: 'TNG', aar: 1900 }, uden(7, 'U2')] });
  const tekster = Array.from((screen.getByLabelText('Kilde') as HTMLSelectElement).options).map((o) => o.text);
  expect(tekster.slice(1)).toEqual(['Y1900', 'U1', 'U2']);
});

test('ingen alert og ingen dry-run-tekst som standard', () => {
  vis();
  expect(screen.queryByRole('alert')).toBeNull();
  expect(screen.queryByText('Siden er ikke kontrolleret i øvetilstand')).toBeNull();
});

// #389 (review): en forudfyldt kilde, der ikke er i listen (fx fordi kildelisten ikke kunne hentes), vises som »Kilde #id«
// i stedet for at falde tavst tilbage til »Vælg bog …«; værdien bevares.
test('en forudfyldt kilde uden for listen vises som »Kilde #id« og bevares', () => {
  vis({ sources: [], vaerdi: { ...TOM_KILDE, sourceId: -38901, sideTrykt: '55' } });
  const sel = screen.getByLabelText('Kilde') as HTMLSelectElement;
  expect(sel.value).toBe('-38901');
  expect(sel.options[sel.selectedIndex].text).toBe('Kilde #-38901');
  expect((screen.getByLabelText('Trykt side') as HTMLInputElement).value).toBe('55');
});

test('en kendt kilde giver ingen ekstra »Kilde #id«', () => {
  vis({ vaerdi: { ...TOM_KILDE, sourceId: 2 } });
  const tekster = Array.from((screen.getByLabelText('Kilde') as HTMLSelectElement).options).map((o) => o.text);
  expect(tekster).toEqual(['Vælg bog …', 'DAA 2018', 'DAA 1939', 'Opdigtet slægtsside']);
});

test('kildelisten kunne ikke hentes: kort tekst ved feltet', () => {
  vis({ sources: [], kildelisteFejl: true });
  expect(screen.getByText('Kildelisten kunne ikke hentes.')).toBeTruthy();
});

test('uden fejl vises teksten om kildelisten ikke', () => {
  vis();
  expect(screen.queryByText('Kildelisten kunne ikke hentes.')).toBeNull();
});

// #552: under kildefeltet ved en persons oplysning står, hvad siden viser.
const NOTE = 'Note (vises ikke på siden — skriv intet fortroligt)';
describe('to_tekster_ved_kildefelt', () => {
  // teksten står under feltet, og skærmlæseren læser den op ved noten og ved valget af bog
  const siger = (tekst: string) => {
    const id = screen.getByText(tekst).id;
    expect(id).not.toBe('');
    for (const felt of [NOTE, 'Kilde']) expect(screen.getByLabelText(felt).getAttribute('aria-describedby')).toBe(id);
  };
  it('uden valgt kilde: læserne ser oplysningen, men ikke noten', () => {
    vis({ personkilde: { faktatype: 'død' } });
    siger('Læserne ser oplysningen. Noten vises ikke på siden.');
  });
  it('med en registreret kilde ser læserne den', () => {
    vis({ personkilde: { faktatype: 'død' }, vaerdi: { ...TOM_KILDE, sourceId: 1 } });
    siger('Læserne ser kilden, når oplysningen står som redaktionens');
  });
  it.each([[false, 'Læserne ser kilden, når oplysningen står som redaktionens'], [true, 'Noten vises ikke på siden.'], [null, 'Noten vises ikke på siden.']])(
    'en udgave vises kun som kilde ved min vurdering: bogens ord = %s', (bogensOrd, tekst) => {
      vis({ personkilde: { faktatype: 'død' }, vaerdi: { ...TOM_KILDE, sourceId: 2, bogensOrd } });
      siger(tekst);
    });
  it('navne og skjulte personer: kun, at noten ikke vises', () => {
    vis({ personkilde: { faktatype: 'fødenavn' } });
    siger('Noten vises ikke på siden.');
    cleanup();
    vis({ personkilde: { faktatype: 'død', skjult: true } });
    siger('Noten vises ikke på siden.');
  });
  it('andre kildefelter (familiens fakta) er uændrede', () => {
    vis({ vaerdi: { ...TOM_KILDE, sourceId: 2 } });
    expect(screen.queryByText(/^Læserne ser/)).toBeNull();
    expect(screen.getByLabelText('Note (offentlig — ingen interne bemærkninger)')).toBeTruthy();
  });
});
