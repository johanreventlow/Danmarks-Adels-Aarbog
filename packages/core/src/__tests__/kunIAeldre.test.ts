import { buildModel, type BogNr } from '../index';
import { describe, expect, it } from 'vitest';
import type { Model } from '../types';
import { kunIAeldreTekst, fejlpostSpejl } from '../kunIAeldre';

const N = (sourceId: string): BogNr => ({ sourceId, linje: 'V', nr: 1, nrLabel: null });
const model: Model = {
  ...buildModel({ persons: [], unions: [], parentChild: [] }),
  indexes: { ...buildModel({ persons: [], unions: [], parentChild: [] }).indexes, parentsByChild: { B: ['F'] } },
  bogNrBy: { F: [N('20')], B: [N('10')] },
  udgaver: [
    { sourceId: '20', aar: 2018, label: 'DAA 2018-20' },
    { sourceId: '10', aar: 1939, label: 'DAA 1939' },
  ],
};

describe('kunIAeldreTekst', () => {
  it('giver den præcise mærke-, forklarings- og sidetekst', () => {
    expect(kunIAeldreTekst(model, 'B')).toEqual({
      maerke: 'Kun i DAA 1939', forklaring: 'Står i DAA 1939, men ikke i DAA 2018-20.',
      linje: 'Nævnes kun i DAA 1939 og er ikke med i DAA 2018-20.',
      kunISourceIds: ['10'],
    });
  });

  it('flere udgaver forbindes med og, nyeste først', () => {
    expect(kunIAeldreTekst({
      ...model, bogNrBy: { F: [N('20')], B: [N('10'), N('15')] },
      udgaver: [...model.udgaver!, { sourceId: '15', aar: 1982, label: 'DAA 1982' }],
    }, 'B')).toEqual({
      maerke: 'Kun i DAA 1982 og DAA 1939',
      forklaring: 'Står i DAA 1982 og DAA 1939, men ikke i DAA 2018-20.',
      linje: 'Nævnes kun i DAA 1982 og DAA 1939 og er ikke med i DAA 2018-20.',
      kunISourceIds: ['15', '10'],
    });
  });

  it('person i begge udgaver giver null', () => {
    expect(kunIAeldreTekst({ ...model, bogNrBy: { F: [N('20')], B: [N('10'), N('20')] } }, 'B')).toBeNull();
  });

  it('ukendt kilde udelades fra barnets liste', () => {
    const r = kunIAeldreTekst({ ...model, bogNrBy: { F: [N('20')], B: [N('ukendt'), N('10')] } }, 'B');
    expect(r?.maerke).toBe('Kun i DAA 1939');
    expect(r?.kunISourceIds).toEqual(['10']);
  });

  it('kun ukendte kilder eller manglende udgaver giver null', () => {
    expect(kunIAeldreTekst({ ...model, bogNrBy: { F: [N('20')], B: [N('ukendt')] } }, 'B')).toBeNull();
    expect(kunIAeldreTekst({ ...model, udgaver: undefined }, 'B')).toBeNull();
  });

  // Projektejeren 2026-11-21: en nulevende står også i den nyere udgave (fx 381/453/454: i 2018-20, men med
  // 1939-alias); mærket må aldrig sige »kun i 1939« om en levende, uanset hvad numrene viser.
  it('levende person giver null', () => {
    const levende = buildModel({ persons: [{ id: 'B', name: 'B', born: 1931, died: null, years: '', title: '', bio: '', privat: false, levende: true }], unions: [], parentChild: [] });
    expect(kunIAeldreTekst({ ...model, byId: levende.byId }, 'B')).toBeNull();
  });

  it('person uden forældre giver null', () => {
    expect(kunIAeldreTekst(model, 'F')).toBeNull();
  });
});

describe('fejlposter (#541)', () => {
  const pers = (id: string, born: number | null) => ({ id, name: id, born, died: null, years: '', title: '', bio: '', privat: false, koen: 'kvinde' as const });
  const base = buildModel({ persons: [pers('700', 1743), pers('701', 1745)], unions: [], parentChild: [] });
  const lav = (over: Partial<Model> = {}): Model => ({
    ...base,
    udgaver: [{ sourceId: '3', aar: 1939, label: 'DAA 1939' }],
    canonicalIdById: { '700': '700', '701': '701' },
    koordinatForPersonRaekke: {
      '700': { sourceId: '3', nr: null, side: '57', provenance: 'placement' },
      '701': { sourceId: '3', nr: null, side: '58', provenance: 'placement' },
    },
    postMarkeringer: [{ fra: '700', til: '701', rolle: 'fejlpost_af' }],
    ...over,
  });

  it('fejlposten får mærke, forklaring og rigtigId', () => {
    expect(kunIAeldreTekst(lav(), '700')).toMatchObject({
      maerke: 'Formentlig fejl i DAA 1939', fejl: true, rigtigId: '701', kunISourceIds: ['3'],
      forklaring: 'DAA 1939 nævner hende to gange: født 1743 (s. 57) og født 1745 (s. 58). Redaktionen vurderer, at den første er en fejl.',
    });
  });

  it('uden fødselsår på fejlposten udelades »født …« for den', () => {
    const m = lav({ byId: { ...base.byId, '700': { ...base.byId['700'], born: null } } });
    expect(kunIAeldreTekst(m, '700')?.forklaring).toMatch(/^DAA 1939 nævner hende to gange: \(s\. 57\) og født 1745 \(s\. 58\)\./);
  });

  it('spejllinje på den rigtige post', () => {
    expect(fejlpostSpejl(lav(), '701')).toEqual([
      { tekst: 'DAA 1939 nævner også hende på s. 57 (født 1743); redaktionen vurderer, at den post er en fejl.', fejlId: '700' },
    ]);
  });

  it('to rækker af samme fejlpost giver én spejllinje (ingen dublet, ingen dobbelt React-nøgle)', () => {
    const k = lav().koordinatForPersonRaekke!;
    const m = lav({
      canonicalIdById: { '700': '700', '702': '700', '701': '701' },
      koordinatForPersonRaekke: { ...k, '702': { sourceId: '3', nr: null, side: '59', provenance: 'placement' } },
      postMarkeringer: [{ fra: '700', til: '701', rolle: 'fejlpost_af' }, { fra: '702', til: '701', rolle: 'fejlpost_af' }],
    });
    const spejl = fejlpostSpejl(m, '701');
    expect(spejl.map((s) => s.fejlId)).toEqual(['700']);
    expect(spejl[0].tekst).toBe('DAA 1939 nævner også hende på s. 57 (født 1743); redaktionen vurderer, at den post er en fejl.');
  });

  it('samme kanoniske id giver intet', () => {
    const m = lav({ canonicalIdById: { '700': '701', '701': '701' } });
    expect(kunIAeldreTekst(m, '700')).toBeNull();
    expect(fejlpostSpejl(m, '701')).toEqual([]);
  });

  it('henviser_til giver aldrig fejl-variant', () => {
    const m = lav({ postMarkeringer: [{ fra: '700', til: '701', rolle: 'henviser_til' }] });
    expect(kunIAeldreTekst(m, '700')).toBeNull();
    expect(fejlpostSpejl(m, '701')).toEqual([]);
  });

  it('fejlpost der ikke findes i byId giver ingen spejllinje', () => {
    const { '700': _, ...rest } = base.byId;
    expect(fejlpostSpejl(lav({ byId: rest }), '701')).toEqual([]);
  });

  it('manglende koordinat eller forskellig udgave giver intet', () => {
    expect(kunIAeldreTekst(lav({ koordinatForPersonRaekke: {} }), '700')).toBeNull();
    const k = lav().koordinatForPersonRaekke!;
    const m = lav({ koordinatForPersonRaekke: { ...k, '701': { ...k['701'], sourceId: '9' } } });
    expect(kunIAeldreTekst(m, '700')).toBeNull();
    expect(fejlpostSpejl(m, '701')).toEqual([]);
  });
});
