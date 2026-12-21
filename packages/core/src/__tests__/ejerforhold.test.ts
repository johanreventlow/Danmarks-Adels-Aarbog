import { describe, it, expect } from 'vitest';
import { EJERFORHOLD_ROLLER, ejerforholdKanGemmes, godsFejlTekst } from '../ejerforhold';

describe('EJERFORHOLD_ROLLER', () => {
  it('har de fem roller i rækkefølge med etiketter', () => {
    expect(EJERFORHOLD_ROLLER.map((r) => r.kode)).toEqual(['ejer', 'medejer', 'panthaver', 'forpagter', 'lejer']);
    expect(EJERFORHOLD_ROLLER.map((r) => r.label)).toEqual(['Ejer', 'Medejer', 'Panthaver', 'Forpagter', 'Lejer']);
  });
});

describe('ejerforholdKanGemmes', () => {
  const ok = { personId: '1', rolle: 'ejer', sourceId: 7, citat: 'ejet af N.N.' };
  it('sand ved komplet', () => {
    expect(ejerforholdKanGemmes(ok)).toBe(true);
    expect(ejerforholdKanGemmes({ ...ok, sourceId: '7' })).toBe(true);
  });
  it('falsk ved manglende felter', () => {
    expect(ejerforholdKanGemmes({ ...ok, citat: '' })).toBe(false);
    expect(ejerforholdKanGemmes({ ...ok, citat: '   ' })).toBe(false);
    expect(ejerforholdKanGemmes({ ...ok, personId: null })).toBe(false);
    expect(ejerforholdKanGemmes({ ...ok, sourceId: null })).toBe(false);
    expect(ejerforholdKanGemmes({ ...ok, sourceId: '' })).toBe(false);
    expect(ejerforholdKanGemmes({ ...ok, rolle: '' })).toBe(false);
  });
});

describe('godsFejlTekst', () => {
  it('fjerner koden og formaterer', () => {
    expect(godsFejlTekst('EJERFORHOLD_CITAT_TOMT: bogens ordlyd mangler')).toBe('Bogens ordlyd mangler.');
    expect(godsFejlTekst('KILDE_FINDES_IKKE: kilden findes ikke (x)')).toBe('Kilden findes ikke (x)');
  });
  it('bogens udsagn og ændret-imens (etape 1, #552)', () => {
    expect(godsFejlTekst('RELATION_BOGENS_UDSAGN: Bogens udsagn slettes ikke. Er det læst forkert, rettes det.'))
      .toBe('Bogens udsagn slettes ikke. Er det læst forkert, rettes det.');
    expect(godsFejlTekst('STED_AENDRET_IMENS: stedet er ændret af en anden, siden du åbnede det'))
      .toBe('Stedet er ændret af en anden, siden du åbnede det.');
    expect(godsFejlTekst('GODS_AENDRET_IMENS: godset er ændret af en anden, siden du åbnede det'))
      .toBe('Godset er ændret af en anden, siden du åbnede det.');
  });
  it('programmeringsfejl i klienten oversættes ikke', () => {
    expect(godsFejlTekst('STED_FORVENTNING_MODSTRIDENDE: x')).toBeNull();
    expect(godsFejlTekst('GODS_FORVENTNING_MODSTRIDENDE: x')).toBeNull();
  });
  it('null ved intet match', () => {
    expect(godsFejlTekst('noget andet')).toBeNull();
  });
});
