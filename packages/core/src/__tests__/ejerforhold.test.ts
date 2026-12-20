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
  it('null ved intet match', () => {
    expect(godsFejlTekst('noget andet')).toBeNull();
  });
});
