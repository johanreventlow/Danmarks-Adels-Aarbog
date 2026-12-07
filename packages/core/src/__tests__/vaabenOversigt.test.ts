import { describe, expect, it } from 'vitest';
import { vaabenOversigt, type VaabenKobling } from '../index';

const vaaben = ['1', '2', '3'].map((id) => ({ id, blasonering: '', note: '' }));
const linjer = [{ id: '4', navn: 'Nordlinjen' }, { id: '5', navn: 'Sydlinjen' }];
const farve = { id: '11', url: '/farve.png' };
const maerke = { id: '12', url: '/maerke.png', maerke: true };
const slaegtsKobling = { ejerType: 'slaegt', ejerId: '9', vaabenId: '1' } as const;

function oversigt(
  koblinger: VaabenKobling[],
  medierPrVaaben: Record<string, (typeof farve & { maerke?: boolean })[]> = { '1': [maerke, farve] },
) {
  return vaabenOversigt({ vaaben, koblinger, medierPrVaaben, linjer, slaegtId: '9', brugbar: (m) => !!m.url });
}

describe('vaabenOversigt', () => {
  it('vælger kun slægtens våben ved en kobling til slægten', () => {
    expect(oversigt([{ ...slaegtsKobling, ejerId: '8' }]).slaegt).toBeNull();
    expect(oversigt([]).slaegt).toBeNull();
  });

  it('bruger farven som mærke, hvis mærket mangler', () => {
    expect(oversigt([slaegtsKobling], { '1': [farve] }).slaegt?.maerke).toBe(farve);
  });

  it('foretrækker et billede uden mærke som farve', () => {
    expect(oversigt([slaegtsKobling], { '1': [maerke, farve] }).slaegt).toMatchObject({ farve, maerke });
  });

  it('bruger våbnets eget mærke som farve, når våbnet ikke har andet billede (ét billede er begge dele)', () => {
    const resultat = oversigt([slaegtsKobling], { '1': [maerke] });
    expect(resultat.slaegt).toMatchObject({ farve: maerke, maerke });
    expect(resultat.maerkeIder).toEqual(new Set(['12']));
  });

  it('viser delt våben for både slægt og linje, uden at gentage det i øvrige', () => {
    const resultat = oversigt([slaegtsKobling, { ejerType: 'lineage', ejerId: '4', vaabenId: '1' }]);
    expect(resultat.slaegt).toMatchObject({ vaaben: vaaben[0], farve, maerke });
    expect(resultat.linjer).toEqual([{ linje: linjer[0], vaaben: resultat.slaegt }]);
    expect(resultat.oevrige.map((v) => v.vaaben.id)).toEqual(['2', '3']);
  });

  it('viser kun ukoblede våben i øvrige, selv når ejeren ikke er i oversigten', () => {
    const resultat = oversigt([
      { ejerType: 'lineage', ejerId: '6', vaabenId: '2' },
      { ...slaegtsKobling, ejerId: '8' },
    ]);
    expect(resultat.oevrige.map((v) => v.vaaben.id)).toEqual(['3']);
  });

  it('bruger ikke et mærke som farve, selv om samme medie også afbilder et andet våben', () => {
    const resultat = oversigt([slaegtsKobling], {
      '1': [maerke],
      '2': [{ id: maerke.id, url: maerke.url }, farve],
      '3': [{ id: maerke.id, url: maerke.url }],
    });
    expect(resultat.slaegt?.maerke).toBe(maerke);
    expect(resultat.oevrige.map((v) => v.farve)).toEqual([farve, null]);
  });

  it('springer medier uden url over og registrerer stadig deres mærke-id', () => {
    const resultat = oversigt([slaegtsKobling], { '1': [
      { id: '13', url: '' }, { ...maerke, url: '' }, farve,
    ] });
    expect(resultat.slaegt).toMatchObject({ farve, maerke: farve });
    expect(resultat.maerkeIder).toEqual(new Set(['12']));
  });

  it('udelader linjer uden kobling og bevarer rækkefølgen fra inputtet', () => {
    const nord = { ejerType: 'lineage', ejerId: '4', vaabenId: '2' } as const;
    const syd = { ejerType: 'lineage', ejerId: '5', vaabenId: '3' } as const;
    expect(oversigt([syd]).linjer.map((v) => v.linje)).toEqual([linjer[1]]);
    expect(oversigt([syd, nord]).linjer.map((v) => v.linje)).toEqual(linjer);
  });
});
