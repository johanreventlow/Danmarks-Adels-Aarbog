import { describe, expect, it } from 'vitest';
import type { GeoPoint } from '../../data/types';
import { kortPopupTekst } from '../kortPopupTekst';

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
    expect(kortPopupTekst(punkt({ kind: 'estate', personId: null, estateId: 'e1', navn: 'Lundgård', stedType: 'gods' })))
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
