import { describe, expect, it } from 'vitest';
import { samlKortSteder, type KortStedSamlet } from '@daa/core';
import type { GeoPoint } from '../../data/types';
import { kortPopupTekst, kortStedPopupTekst } from '../kortPopupTekst';

// Opdigtede steder (repoet er offentligt; ingen virkelige personer eller datoer).
const punkt = (p: Partial<GeoPoint>): GeoPoint => ({
  placeId: 'p1', navn: 'Sted', lat: 55.5, lon: 10.5, kind: 'fødsel', personId: 'per1',
  estateId: null, unionId: null, year: null, stedType: null, omtrentlig: false, laantFra: null,
  aar: [], aarUfuldstaendig: false, ...p,
});

describe('kortPopupTekst (kort spor 2)', () => {
  it('lånt punkt: stedets type og långiveren', () => {
    expect(kortPopupTekst(punkt({ navn: 'Huset', stedType: 'bygning', omtrentlig: true, laantFra: 'Bydel' })))
      .toBe('Huset (bygning) · placeret ved Bydel');
  });

  it('viser begivenhedens detalje før stedtype og koordinatlån', () => {
    expect(kortPopupTekst(punkt({
      kind: 'dåb', navn: 'Testrup Kirke', detalje: 'koret', stedType: 'bygning', laantFra: 'Testrup Sogn',
    }))).toBe('Testrup Kirke (koret) (bygning) · placeret ved Testrup Sogn');
  });

  it('by med egen, sikker koordinat: kun navn og type', () => {
    expect(kortPopupTekst(punkt({ navn: 'Købstad', stedType: 'by' }))).toBe('Købstad (by)');
  });

  it('sogn og bydel får typen i parentes', () => {
    expect(kortPopupTekst(punkt({ navn: 'Øster', stedType: 'sogn' }))).toBe('Øster (sogn)');
    expect(kortPopupTekst(punkt({ navn: 'Nordkvarter', stedType: 'bydel' }))).toBe('Nordkvarter (bydel)');
  });

  it('omtrentlig egen koordinat uden lån', () => {
    expect(kortPopupTekst(punkt({ navn: 'Købstad', stedType: 'by', omtrentlig: true })))
      .toBe('Købstad (by) · omtrentlig placering');
  });

  it('gods placeret via sognet: godsets navn uden sognets type, og sognet som långiver', () => {
    expect(kortPopupTekst(punkt({
      kind: 'estate', personId: null, estateId: 'e1', navn: 'Lundgård', stedType: 'sogn', omtrentlig: true, laantFra: 'Øster',
    }))).toBe('Lundgård · placeret ved Øster');
  });

  it('gods på eget godssted: ingen »(gods)«', () => {
    expect(kortPopupTekst(punkt({ kind: 'estate', personId: null, estateId: 'e1', navn: 'Lundgård', detalje: 'koret', stedType: 'gods' })))
      .toBe('Lundgård');
  });

  it('typer uden for listen og manglende type giver kun navnet', () => {
    expect(kortPopupTekst(punkt({ navn: 'Kapellet', stedType: 'kirke' }))).toBe('Kapellet');
    expect(kortPopupTekst(punkt({ navn: 'Et sted', stedType: 'andet' }))).toBe('Et sted');
    expect(kortPopupTekst(punkt({ navn: 'Et sted', stedType: null }))).toBe('Et sted');
  });

  it('lånt fra et sted med samme navn: siger blot omtrentlig placering', () => {
    expect(kortPopupTekst(punkt({ kind: 'estate', personId: null, estateId: 'e1', navn: 'Lundgård', stedType: 'sogn', omtrentlig: true, laantFra: 'Lundgård' })))
      .toBe('Lundgård · omtrentlig placering');
  });

  it('ældre punkt uden de nye felter: kun navnet', () => {
    const gammel = { placeId: 'p1', navn: 'Sted', lat: 1, lon: 1, kind: 'død', personId: 'x', estateId: null, unionId: null, year: null, aar: [], aarUfuldstaendig: false } as unknown as GeoPoint;
    expect(kortPopupTekst(gammel)).toBe('Sted');
  });

  it('viser datousikkerhed i den valgte periode', () => {
    const periode = { fra: 1700, til: 1750 };
    const cirka = { fra: 1710, til: 1720, omtrentlig: true, relationId: null };
    const sikker = { ...cirka, fra: 1740, til: 1750, omtrentlig: false };
    expect(kortPopupTekst(punkt({}), periode)).toBe('Sted · uden årstal');
    expect(kortPopupTekst(punkt({ aar: [cirka] }), periode)).toBe('Sted · periode omtrentlig');
    expect(kortPopupTekst(punkt({ aar: [cirka, { ...sikker, fra: 1800, til: 1810 }] }), periode)).toBe('Sted · periode omtrentlig');
    expect(kortPopupTekst(punkt({ aar: [cirka, sikker] }), periode)).toBe('Sted');
    expect(kortPopupTekst(punkt({ aar: [cirka] }))).toBe('Sted');
  });
});

const vesterby = (personId: string, omtrentlig = false): GeoPoint =>
  punkt({ placeId: 'p' + personId, navn: 'Vesterby', lat: 55, lon: 12, personId, stedType: 'by', omtrentlig });
const sted = (punkter: GeoPoint[], antal: number, omtrentlig: KortStedSamlet['omtrentlig'] = 'ingen'): KortStedSamlet => ({
  noegle: '55.00000,12.00000', lat: 55, lon: 12, navn: 'Vesterby', ogsaa: [], lag: ['foedsel'], antal, antalPr: { personer: antal, vielser: 0, godser: 0 }, omtrentlig, punkter, originaler: punkter,
});

describe('kortStedPopupTekst', () => {
  it('ét punkt giver samme tekst som kortPopupTekst', () => {
    const p = vesterby('1');
    expect(kortStedPopupTekst(sted([p], 1), null, false)).toBe(kortPopupTekst(p));
    expect(kortStedPopupTekst(sted([p], 1))).toBe(`${kortPopupTekst(p)} · 1 person`);
  });

  it('flere personer: navn og antal', () => {
    expect(kortStedPopupTekst(sted([vesterby('1'), vesterby('2'), vesterby('3')], 3))).toBe('Vesterby · 3 personer');
  });

  it('et enkelt antal på flere punkter bruger ental', () => {
    expect(kortStedPopupTekst(sted([vesterby('1'), { ...vesterby('1'), kind: 'død' }], 1))).toBe('Vesterby · 1 person');
  });

  it('blandet: personer · vielser · godser, kun de ikke-tomme, ental/flertal', () => {
    const blandet = { ...sted([vesterby('1'), vesterby('2')], 6), antal: 6, antalPr: { personer: 3, vielser: 1, godser: 2 } };
    expect(kortStedPopupTekst(blandet)).toBe('Vesterby · 3 personer · 1 vielse · 2 godser');
    const enkelt = { ...sted([vesterby('1'), vesterby('2')], 3), antalPr: { personer: 1, vielser: 2, godser: 1 } };
    expect(kortStedPopupTekst(enkelt)).toBe('Vesterby · 1 person · 2 vielser · 1 gods');
  });

  it('vielse + død for én partner: »1 person · 1 vielse« (vielsen er én række, ikke to personer)', () => {
    const v = { ...vesterby('1'), kind: 'vielse' as const, personId: null, partnere: ['1', '2'], unionId: 'u1' };
    const s = samlKortSteder([v, { ...vesterby('3'), kind: 'død' as const }]).steder[0];
    expect(kortStedPopupTekst(s)).toBe('Vesterby · 1 person · 1 vielse');
  });

  it('et sted med én vielse (ét flettet punkt) viser »1 vielse« efter stedets tekst', () => {
    const v = { ...vesterby('1'), kind: 'vielse' as const, personId: null, partnere: ['1', '2'], unionId: 'u1' };
    const s = samlKortSteder([v, { ...v, placeId: 'x2', unionId: 'u2' }]).steder[0];
    expect(s.punkter).toHaveLength(1);
    expect(kortStedPopupTekst(s)).toBe(`${kortPopupTekst(s.punkter[0])} · 1 vielse`);
    expect(kortStedPopupTekst(s, null, false)).toBe(kortPopupTekst(s.punkter[0]));
  });

  it('usikkert sted får »omtrentlig placering«', () => {
    expect(kortStedPopupTekst(sted([vesterby('1', true), vesterby('2')], 2, 'nogle'))).toBe('Vesterby · 2 personer · omtrentlig placering');
  });

  it('uden antal (medAntal=false): kun navn, og evt. omtrentlig placering', () => {
    const flere = [vesterby('1'), vesterby('2')];
    expect(kortStedPopupTekst(sted(flere, 2), null, false)).toBe('Vesterby');
    expect(kortStedPopupTekst(sted([vesterby('1', true), vesterby('2')], 2, 'nogle'), null, false)).toBe('Vesterby · omtrentlig placering');
  });
});

it.each([
  [[], 'uden årstal'],
  [[{ fra: 1710, til: 1720, omtrentlig: true, relationId: null }], 'periode omtrentlig'],
] as const)('bevarer type, lån og periode for flere udgaver ved ét punkt (%j, %s)', (aar, etiket) => {
  const kirke = punkt({
    kind: 'dåb', navn: 'Testrup Kirke', stedType: 'bygning', laantFra: 'Testrup Sogn', aar: [...aar],
  });
  const samlet = { ...sted([kirke], 1, 'alle'), navn: kirke.navn, begivenheder: [kirke, { ...kirke, detalje: 'koret' }] };
  expect(kortStedPopupTekst(samlet, { fra: 1700, til: 1750 }))
    .toBe(`Testrup Kirke (koret) (bygning) · placeret ved Testrup Sogn · ${etiket} · 1 person`);
});

it('bevarer typen ved det viste hovedsted, når samme person har en detalje ved et andet sted', () => {
  const sogn = punkt({ navn: 'Testrup Sogn', stedType: 'sogn' });
  const kirke = { ...sogn, placeId: 'kirke', navn: 'Testrup Kirke', stedType: 'bygning', detalje: 'koret' };
  const samlet = { ...sted([sogn], 1), navn: sogn.navn, begivenheder: [sogn, kirke] };
  expect(kortStedPopupTekst(samlet)).toBe('Testrup Sogn (sogn) · Testrup Kirke (koret) · 1 person');
});

it('gråt sted med flere punkter beholder »uden årstal« i den valgte periode', () => {
    const periode = { fra: 1700, til: 1750 };
    const graa = sted([vesterby('1'), vesterby('2')], 2);
    expect(kortStedPopupTekst(graa, periode)).toBe('Vesterby · 2 personer · uden årstal');
    expect(kortStedPopupTekst(graa, periode, false)).toBe('Vesterby · uden årstal');
    expect(kortStedPopupTekst(graa, null)).toBe('Vesterby · 2 personer');
});

it('sted med flere punkter nævner »periode omtrentlig«, når et punkt kun er i perioden via omtrentlige år', () => {
    const periode = { fra: 1700, til: 1750 };
    const cirka = [{ fra: 1710, til: 1720, omtrentlig: true, relationId: null }];
    const sikkert = [{ fra: 1710, til: 1720, omtrentlig: false, relationId: null }];
    const s = sted([{ ...vesterby('1'), aar: cirka }, { ...vesterby('2'), aar: sikkert }], 2);
    expect(kortStedPopupTekst(s, periode)).toBe('Vesterby · 2 personer · periode omtrentlig');
    expect(kortStedPopupTekst(sted([{ ...vesterby('1'), aar: sikkert }, { ...vesterby('2'), aar: sikkert }], 2), periode))
      .toBe('Vesterby · 2 personer');
});
