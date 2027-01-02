import { describe, expect, it } from 'vitest';
import { baererTekst, laesPersonvaaben, personensVaaben, vaabenOversigt, vaabenPersonIder, type VaabenKobling } from '../index';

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

describe('personensVaaben', () => {
  const nord = { ejerType: 'lineage', ejerId: '4', vaabenId: '2' } as const;
  const syd = { ejerType: 'lineage', ejerId: '5', vaabenId: '3' } as const;
  const medier = { '1': [maerke], '2': [farve], '3': [{ id: '13', url: '/syd.png' }] };

  it('viser linjens eget våben for en person i én linje', () => {
    const o = oversigt([slaegtsKobling, nord, syd], medier);
    expect(personensVaaben(o, ['5'])?.vaaben.id).toBe('3');
  });

  it('viser slægtens våben uden linje, for en linje uden eget våben og ved flere linjevåben', () => {
    const o = oversigt([slaegtsKobling, nord, syd], medier);
    expect(personensVaaben(o, [])?.vaaben.id).toBe('1');
    expect(personensVaaben(oversigt([slaegtsKobling, nord], medier), ['5'])?.vaaben.id).toBe('1');
    expect(personensVaaben(o, ['4', '5'])?.vaaben.id).toBe('1');
  });

  it('viser linjevåbnet, når personens linjer deler det', () => {
    const o = oversigt([slaegtsKobling, nord, { ...syd, vaabenId: '2' }], medier);
    expect(personensVaaben(o, ['4', '5'])?.vaaben.id).toBe('2');
  });

  it('falder ikke tilbage til slægtens mærke, når linjevåbnet mangler billede', () => {
    const o = oversigt([slaegtsKobling, syd], { '1': [maerke] });
    expect(personensVaaben(o, ['5'])).toMatchObject({ vaaben: { id: '3' }, maerke: null });
  });
});

describe('våben på en person', () => {
  const koblinger = laesPersonvaaben({
    baerere: [
      { relation_id: 1, person_id: 70, vaaben_id: 2, nedarves: true, navn: 'Opdigtet Prøvesen', slaegter: [9] },
      { relation_id: 2, person_id: 80, vaaben_id: 3, nedarves: false, navn: null, slaegter: [8] },
    ],
    arvinger: [[71, 2]],
  });
  const o = oversigt([slaegtsKobling, { ejerType: 'lineage', ejerId: '4', vaabenId: '1' }, ...koblinger]);

  it('personens eget og det arvede går forud for linjens; andre får linjens', () => {
    expect(personensVaaben(o, ['4'], ['70'])?.vaaben.id).toBe('2');
    expect(personensVaaben(o, ['4'], ['71'])?.vaaben.id).toBe('2');
    expect(personensVaaben(o, ['4'], ['99', '71'])?.vaaben.id).toBe('2');
    expect(personensVaaben(o, ['4'], ['99'])?.vaaben.id).toBe('1');
  });

  it('våbensiden viser slægtens egne personer, ikke arvingerne, og våbnet er ikke »øvrigt«', () => {
    expect(o.personer.map((p) => [p.personId, baererTekst(p.baerer)])).toEqual([['70', 'Opdigtet Prøvesen og efterkommerne i mandslinjen']]);
    expect(baererTekst({ relationId: '1', navn: 'Opdigtet', nedarves: false, slaegtIder: [] })).toBe('Opdigtet');
    expect(o.oevrige).toEqual([]);
  });

  it('en ukendt svarform er en fejl', () => {
    for (const svar of [null, [], { baerere: [] }]) expect(() => laesPersonvaaben(svar)).toThrow('PERSONVAABEN_SVAR_UGYLDIGT');
  });

  it('personens andre poster tæller med', () => {
    expect(vaabenPersonIder({ byId: { a: { mergedFrom: [{ personId: 'a' }, { personId: 'b' }] } } } as never, 'a')).toEqual(['a', 'b']);
    expect(vaabenPersonIder({ byId: {} } as never, 'x')).toEqual(['x']);
  });
});
