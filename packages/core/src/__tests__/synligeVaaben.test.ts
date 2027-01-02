import { describe, expect, test } from 'vitest';
import { synligeVaaben } from '../slaegtsvisning';

const SLAEGTER = [{ id: '1', slug: 'reventlow', navn: 'Reventlow' }]; // slægt 2 er skjult for brugeren
const vaaben = ['kobletTilLinje', 'fri'].map((id) => ({ id, blasonering: '', note: '' }));
const koblinger = [{ ejerType: 'lineage' as const, ejerId: '21', vaabenId: 'kobletTilLinje' }];
const vis = (k: typeof koblinger | null, linjer: { id: string; navn: string; slaegtId?: string }[]) =>
  synligeVaaben({ grundlag: { koblinger: k, linjer, medierPrVaaben: {} }, vaaben }, SLAEGTER, '1').map((v) => v.id);

describe('synligeVaaben: kun et våben, der helt sikkert er ukoblet, er Reventlows', () => {
  test('linjen er i en skjult slægt', () => expect(vis(koblinger, [{ id: '21', navn: 'Prøvelinje', slaegtId: '2' }])).toEqual(['fri']));
  test('linjen kunne ikke hentes', () => expect(vis(koblinger, [])).toEqual(['fri']));
  test('linjen har ingen slægt', () => expect(vis(koblinger, [{ id: '21', navn: 'Prøvelinje' }])).toEqual(['fri']));
  test('våbnet er sat på en person: det følger personens slægt, og skjules med den', () => {
    const paa = (slaegtIder: string[]) => synligeVaaben({ grundlag: { linjer: [], medierPrVaaben: {},
      koblinger: [{ ejerType: 'person', ejerId: '7', vaabenId: 'kobletTilLinje', baerer: { relationId: '1', navn: 'Opdigtet', nedarves: true, slaegtIder } }] }, vaaben }, SLAEGTER, '1').map((v) => v.id);
    expect(paa(['1'])).toEqual(['kobletTilLinje', 'fri']);
    expect(paa(['2'])).toEqual(['fri']);
  });
  test('koblingerne kunne ikke hentes: ingen vises', () => expect(vis(null, [])).toEqual([]));
});
