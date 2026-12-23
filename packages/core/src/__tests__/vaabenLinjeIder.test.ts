// Forsidens personkort: hvilke linjers våben en person kan føre. Alle personer er opdigtede.
import { describe, expect, it } from 'vitest';
import { vaabenLinjeIder } from '../vaabenOversigt';
import type { Model } from '../types';

const raekke = (sourceId: string, lineageId: string | null) => ({
  sourceId, lineageId, udgave: sourceId, entry: { code: 'X', label: null }, navn: 'X', provenance: 'placement' as const,
});
const model = {
  lineage: { byPerson: { foedt: ['slaegt:1:lineage:5'], udenRaekker: ['slaegt:1:lineage:5'], teknisk: ['legacy-source:3:1939'] } },
  udgaver: [{ sourceId: 'gammel', aar: 1939 }, { sourceId: 'ny', aar: 2018 }],
  linjeRaekkerBy: { foedt: [raekke('gammel', '4'), raekke('ny', '5'), raekke('ny', '5'), raekke('ny', null)] },
} as unknown as Model;

describe('vaabenLinjeIder', () => {
  it('bruger den nyeste udgaves linjer', () => expect(vaabenLinjeIder(model, 'foedt')).toEqual(['5']));
  it('født i slægten uden kendt linje giver en tom liste (slægtens våben)', () => expect(vaabenLinjeIder(model, 'udenRaekker')).toEqual([]));
  it('en indgift og en teknisk linjenøgle giver null (intet våben)', () => {
    expect(vaabenLinjeIder(model, 'indgift')).toBeNull();
    expect(vaabenLinjeIder(model, 'teknisk')).toBeNull();
  });
});
