import { describe, it, expect } from 'vitest';
import { embedeLabel, godsLinjer, samlEmbeder, type EmbedeRaekke, type GodsRaekke } from '../embeder';

let naeste = 0;
const embede = (o: Partial<EmbedeRaekke> = {}): EmbedeRaekke => ({
  relationId: String(--naeste), personId: '-1', rolle: 'kammerherre', organisation: 'Eksempelhoffet',
  organisationId: '-10', periode: '1774', periodType: null, ...o,
});
const gods = (o: Partial<GodsRaekke> = {}): GodsRaekke => ({
  relationId: String(--naeste), personId: '-1', estateId: '-20', navn: 'Eksempelgård', rolle: 'ejer', periode: '1700', ikkeGods: false, ...o,
});
const resume = (r: EmbedeRaekke[]) => samlEmbeder(r).map((l) => `${l.label}|${l.periode}`);

describe('embedeLabel', () => {
  it('sætter rolle og organisation sammen og udelader en organisation, der blot gentager rollen', () => {
    expect(embedeLabel('kammerherre', 'Eksempelhoffet')).toBe('kammerherre · Eksempelhoffet');
    expect(embedeLabel('Kammerherre', 'kammerherre')).toBe('Kammerherre');
    expect(embedeLabel(null, 'Eksempelhoffet')).toBe('Eksempelhoffet');
    expect(embedeLabel('kammerherre', null)).toBe('kammerherre');
    expect(embedeLabel(null, undefined)).toBe('');
  });
});

describe('samlEmbeder', () => {
  it('giver én linje med begge rækker for det samme embede fra to udgaver', () => {
    const a = embede({ personId: '-1' });
    const b = embede({ personId: '-2', rolle: 'kammerherre' });
    expect(samlEmbeder([a, b])).toEqual([
      { label: 'kammerherre · Eksempelhoffet', periode: '1774', rolle: 'kammerherre', raekker: [a, b] },
    ]);
  });

  it('holder »nævnt som« adskilt fra et ellers ens embede', () => {
    expect(resume([embede(), embede({ periodType: 'floruit' })])).toEqual([
      'kammerherre · Eksempelhoffet|1774',
      'nævnt som kammerherre · Eksempelhoffet|1774',
    ]);
  });

  it('sorterer efter år, lader »s.å.« arve inden for samme post og sætter ukendt år sidst', () => {
    expect(resume([
      embede({ rolle: 'a', organisation: null, periode: '1800' }),
      embede({ rolle: 'b', organisation: null, personId: '-2', periode: 's.å.' }), // intet at arve i sin egen post
      embede({ rolle: 'c', organisation: null, periode: 's.å.' }),                 // arver 1800
      embede({ rolle: 'd', organisation: null, periode: '1766' }),
      embede({ rolle: 'e', organisation: null, personId: '-3', periode: null }),
    ])).toEqual(['d|1766', 'a|1800', 'c|s.å.', 'b|s.å.', 'e|']);
  });

  it('sorterer embeder i samme år efter dagen, når rækkerne ikke kommer i bogens orden (#883)', () => {
    expect(resume([
      embede({ rolle: 'virkelig', organisation: null, periode: '7. april 1779' }),
      embede({ rolle: 'karakteriseret', organisation: null, periode: '1779 (24. febr.)' }),
    ])).toEqual(['karakteriseret|1779 (24. febr.)', 'virkelig|7. april 1779']);
  });

  it('lader en sammenlagt række føre årstallet videre til et senere »s.å.«', () => {
    expect(resume([
      embede({ rolle: 'a', periode: '1766', personId: '-1' }),
      embede({ rolle: 'b', periode: '1774', personId: '-1' }),
      embede({ rolle: 'a', periode: '1766', personId: '-2' }),
      embede({ rolle: 'c', periode: 's.å.', personId: '-2' }),
    ]).map((x) => x.split(' ')[0])).toEqual(['a', 'c', 'b']);
  });

  it('lader den første række i linjen bestemme året', () => {
    expect(resume([
      embede({ rolle: 'a', periode: '1800', personId: '-1' }),
      embede({ rolle: 'b', periode: 's.å.', personId: '-1' }),
      embede({ rolle: 'c', periode: '1750', personId: '-2' }),
      embede({ rolle: 'b', periode: 's.å.', personId: '-2' }),
    ]).map((x) => x.split(' ')[0])).toEqual(['c', 'a', 'b']);
  });

  it('viser #id, når både rolle og organisationens navn mangler', () => {
    const tom = { rolle: null, organisation: null };
    expect(resume([embede(tom), embede({ ...tom, periodType: 'floruit', periode: '1775' })])).toEqual(['#-10|1774', '#-10|1775']);
  });

  it('regner manglende og tom periode for den samme', () => {
    expect(samlEmbeder([embede({ periode: null }), embede({ periode: '' })])).toHaveLength(1);
  });
});

describe('godsLinjer', () => {
  it('samler to perioder på samme gods i én linje med to forhold i bogens rækkefølge', () => {
    const a = gods({ periode: '(1720-†)' });
    const b = gods({ estateId: '-21', navn: 'Eksempellund' });
    const c = gods({ periode: '1700' });
    expect(godsLinjer([a, b, c])).toEqual([
      { estateId: '-20', navn: 'Eksempelgård', forhold: [{ ...a, visesForLaesere: true }, { ...c, visesForLaesere: true }] },
      { estateId: '-21', navn: 'Eksempellund', forhold: [{ ...b, visesForLaesere: true }] },
    ]);
  });

  it('beholder forpagter, ukendt rolle og »ikke et gods«, men markerer at læserne ikke ser dem', () => {
    const linjer = godsLinjer([
      gods({ rolle: 'forpagter' }),
      gods({ rolle: null }),
      gods({ estateId: '-22', ikkeGods: true }),
      gods({ estateId: '-23', rolle: 'panthaver' }),
    ]);
    expect(linjer.map((l) => l.forhold.map((f) => f.visesForLaesere))).toEqual([[false, false], [false], [true]]);
  });
});
