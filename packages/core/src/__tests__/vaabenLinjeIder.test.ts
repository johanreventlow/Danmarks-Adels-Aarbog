// Forsidens personkort: hvilke linjers våben en person kan føre. Alle personer er opdigtede.
import { describe, expect, it } from 'vitest';
import { vaabenLinjeIder } from '../vaabenOversigt';
import type { Model } from '../types';

const raekke = (sourceId: string, lineageId: string | null) => ({
  sourceId, lineageId, udgave: sourceId, entry: { code: 'X', label: null }, navn: 'X', provenance: 'placement' as const,
});
const model = {
  lineage: { byPerson: { foedt: ['slaegt:1:lineage:5'], grundlaegger: ['slaegt:1:lineage:4', 'slaegt:1:lineage:5'], ukendtLed: ['slaegt:1:lineage:4', 'slaegt:1:lineage:5'], udenRaekker: ['slaegt:1:lineage:5'], teknisk: ['legacy-source:3:1939'] } },
  udgaver: [{ sourceId: 'gammel', aar: 1939 }, { sourceId: 'ny', aar: 2018 }],
  linjeRaekkerBy: { foedt: [raekke('gammel', '4'), raekke('ny', '5'), raekke('ny', '5'), raekke('ny', null)],
    grundlaegger: [raekke('ny', '4'), raekke('ny', '5')], ukendtLed: [raekke('ny', '4'), raekke('ny', '5')] },
  sourcesBy: { grundlaegger: [
    { work: '', ref: '', sourceId: 'ny', lineageId: '4', slaegtled: 6 }, { work: '', ref: '', sourceId: 'ny', lineageId: '5', slaegtled: 1 }] },
} as unknown as Model;

describe('vaabenLinjeIder', () => {
  it('bruger den nyeste udgaves linjer', () => expect(vaabenLinjeIder(model, 'foedt')).toEqual(['5']));
  it('en linjegrundlægger får den linje, han er stamfar til, ikke den, han er født i', () => expect(vaabenLinjeIder(model, 'grundlaegger')).toEqual(['5']));
  it('uden slægtled at skille linjerne på gælder de begge', () => expect(vaabenLinjeIder(model, 'ukendtLed')).toEqual(['4', '5']));
  it('født i slægten uden kendt linje giver en tom liste (slægtens våben)', () => expect(vaabenLinjeIder(model, 'udenRaekker')).toEqual([]));
  it('en indgift og en teknisk linjenøgle giver null (intet våben)', () => {
    expect(vaabenLinjeIder(model, 'indgift')).toBeNull();
    expect(vaabenLinjeIder(model, 'teknisk')).toBeNull();
  });
});
