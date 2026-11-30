import { describe, expect, it } from 'vitest';
import { fornavneFoerFoedenavn, sammeSlaegtsnavn, slutterPaaSlaegtsnavn, udenSlaegtsnavnTilSidst } from '../slaegtsnavn';

describe('slutterPaaSlaegtsnavn / udenSlaegtsnavnTilSidst (#401)', () => {
  it('helt ord til sidst, uden hensyn til store bogstaver og bindestregs-tegn', () => {
    expect(slutterPaaSlaegtsnavn('Beke Ahlefeldt‑Laurvig', 'ahlefeldt-laurvig')).toBe(true);
    expect(slutterPaaSlaegtsnavn('Anna Hansensdatter', 'Hansen')).toBe(false);
    expect(slutterPaaSlaegtsnavn('Hansen', 'Hansen')).toBe(false);
    expect(slutterPaaSlaegtsnavn('Anna Hansen', '  ')).toBe(false);
  });
  it('fjerner slægtsnavnet, men aldrig hele navnet', () => {
    expect(udenSlaegtsnavnTilSidst('Anna Hansen', 'Hansen')).toBe('Anna');
    expect(udenSlaegtsnavnTilSidst('Hansen', 'Hansen')).toBe('Hansen');
    expect(udenSlaegtsnavnTilSidst('Anna Christensen', 'Hansen')).toBe('Anna Christensen');
  });
});

// #537: en ingifts navn vises som »Fornavne« + »Fødenavn« (opdigtede navne).
describe('fornavneFoerFoedenavn / sammeSlaegtsnavn (#537)', () => {
  it('deler navnet, når det ender på fødenavnet som helt ord', () => {
    expect(fornavneFoerFoedenavn('Anna Hansen', 'Hansen')).toBe('Anna');
    expect(fornavneFoerFoedenavn('Anna Marie Berg‑Holm', 'berg-holm')).toBe('Anna Marie');
    expect(fornavneFoerFoedenavn('Anna de la Holm', 'de la Holm')).toBe('Anna');
    expect(fornavneFoerFoedenavn('Anna Von Hansen', 'Hansen')).toBe('Anna Von'); // kun lille begyndelsesbogstav spærrer
  });
  it('deler ikke, når resten ender på et partikelord', () => {
    expect(fornavneFoerFoedenavn('Anna Sophie von Holm', 'Holm')).toBeNull();
    expect(fornavneFoerFoedenavn('Anna af Berg', 'Berg')).toBeNull();
  });
  it('deler ikke uden helt ord til sidst, eller når intet står tilbage', () => {
    expect(fornavneFoerFoedenavn('Anna Hansen', 'Jensen')).toBeNull();
    expect(fornavneFoerFoedenavn('Anna Hansensdatter', 'Hansen')).toBeNull();
    expect(fornavneFoerFoedenavn('Hansen', 'Hansen')).toBeNull();
    expect(fornavneFoerFoedenavn('Anna Hansen', '  ')).toBeNull();
  });
  it('sammeSlaegtsnavn: bindestregsvarianter, versaler og mellemrum i kanten er ens; tomt er aldrig ens', () => {
    expect(sammeSlaegtsnavn('Berg‑Holm', ' berg-holm ')).toBe(true);
    expect(sammeSlaegtsnavn('Berg', 'Holm')).toBe(false);
    expect(sammeSlaegtsnavn('', '')).toBe(false);
  });
});
