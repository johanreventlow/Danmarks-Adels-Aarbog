import { buildModel, collapseSameAs, type AppPerson, type Db } from '@daa/core';
import { sammenlignSvar, type StartEtiket } from '../ditStamtrae';

jest.mock('@/store/useStore', () => ({}));

const person = (id: string, name: string, koen: AppPerson['koen']): AppPerson => ({
  id, name, koen, born: null, died: null, years: '', title: '', bio: '', privat: false,
});

const db: Db = {
  persons: [
    person('far', 'Asger Prøvesen', 'mand'),
    person('soen', 'Birk Prøvesen', 'mand'),
    person('soen-alias', 'Birk Prøvesen', 'mand'),
    person('aegtefaelle', 'Alma Testlund', 'kvinde'),
    person('ubeslaegtet', 'Dag Eksempelsen', 'mand'),
  ],
  unions: [{ id: 'par', p1: 'soen', p2: 'aegtefaelle', p2_name: null, year: null }],
  parentChild: [{ child: 'soen', parent: 'far', union: 'foraeldre', konfidens: 'formodet' }],
};
const foldet = collapseSameAs(db, [{ alias: 'soen-alias', canonical: 'soen' }], new Map());
const model = { ...buildModel(foldet.db), canonicalIdById: foldet.canonicalIdById };

describe('sammenlignSvar', () => {
  test('før valg uden Til', () => {
    expect(sammenlignSvar(model, 'far', null, 'Dig')).toEqual({ art: 'foer-valg' });
    expect(sammenlignSvar(model, 'far', 'ukendt', 'Dig')).toEqual({ art: 'foer-valg' });
    expect(sammenlignSvar(model, null, 'soen', 'Dig')).toEqual({ art: 'foer-valg' });
    expect(sammenlignSvar(model, 'ukendt', 'soen', 'Dig')).toEqual({ art: 'foer-valg' });
    expect(sammenlignSvar(null, 'far', 'soen', 'Dig')).toEqual({ art: 'foer-valg' });
  });

  test('samme person bruger selvteksten', () => {
    const svar: Record<StartEtiket, string> = {
      Dig: 'Det er dig selv',
      'Din forfar': 'Det er din forfar',
      Startperson: 'Det er startpersonen',
    };
    for (const [etiket, tekst] of Object.entries(svar) as [StartEtiket, string][]) {
      expect(sammenlignSvar(model, 'far', 'far', etiket)).toEqual({
        art: 'samme', til: model.byId.far, svar: tekst,
      });
    }
  });

  test('blod giver svar og trin med forbehold på leddet', () => {
    expect(sammenlignSvar(model, 'soen', 'far', 'Dig')).toEqual({
      art: 'blod', til: model.byId.far, svar: 'Far & søn',
      trin: [
        expect.objectContaining({ id: 'soen', usikkertLed: null, led: null }),
        expect.objectContaining({ id: 'far', usikkertLed: 'formodet', led: 'far til Birk Prøvesen' }),
      ],
    });
  });

  test('ægteskab: egen ægtefælle', () => {
    expect(sammenlignSvar(model, 'soen', 'aegtefaelle', 'Dig')).toEqual({
      art: 'aegteskab', til: model.byId.aegtefaelle, svar: 'Din ægtefælle',
      trin: [
        expect.objectContaining({ id: 'soen', foerste: true, anden: false, led: null }),
        expect.objectContaining({ id: 'aegtefaelle', foerste: false, anden: true, led: 'ægtefælle til Birk Prøvesen', aegteskab: true }),
      ],
    });
  });

  test('ægteskab: Til gift med en blodslægtning', () => {
    expect(sammenlignSvar(model, 'far', 'aegtefaelle', 'Dig')).toEqual({
      art: 'aegteskab', til: model.byId.aegtefaelle, svar: 'Gift med Birk Prøvesen, sandsynligvis din søn',
      trin: [
        expect.objectContaining({ id: 'far', foerste: true }),
        expect.objectContaining({ id: 'soen', anden: false, usikkertLed: 'formodet' }),
        expect.objectContaining({ id: 'aegtefaelle', anden: true, led: 'ægtefælle til Birk Prøvesen', aegteskab: true }),
      ],
    });
  });

  test('ægteskab: vejen gennem fætteren slutter ved hans ægtefælle', () => {
    const faettersModel = buildModel({
      persons: [
        ...db.persons,
        person('ane', 'Ebbe Eksempelsen', 'mand'),
        person('onkel', 'Finn Eksempelsen', 'mand'),
        person('faetter', 'Carl Eksempelsen', 'mand'),
      ],
      unions: [{ id: 'faetterpar', p1: 'faetter', p2: 'aegtefaelle', p2_name: null, year: null }],
      parentChild: [
        ...db.parentChild,
        { child: 'far', parent: 'ane', union: 'anepar' },
        { child: 'onkel', parent: 'ane', union: 'anepar' },
        { child: 'faetter', parent: 'onkel', union: 'onkelpar' },
      ],
    });
    expect(sammenlignSvar(faettersModel, 'soen', 'aegtefaelle', 'Dig')).toMatchObject({
      art: 'aegteskab',
      trin: [
        { id: 'soen', foerste: true },
        { id: 'far' },
        { id: 'ane', faellesAne: true },
        { id: 'onkel' },
        { id: 'faetter', anden: false },
        { id: 'aegtefaelle', name: 'Alma Testlund', years: '', foerste: false, anden: true,
          faellesAne: false, usikkertLed: null, led: 'ægtefælle til Carl Eksempelsen', aegteskab: true },
      ],
    });
  });

  test('ingen blodsforbindelse', () => {
    expect(sammenlignSvar(model, 'far', 'ubeslaegtet', 'Dig')).toEqual({
      art: 'ingen', til: model.byId.ubeslaegtet, svar: 'Ingen blodsforbindelse registreret',
    });
  });

  test('Til kanoniseres via samme_som', () => {
    expect(model.byId['soen-alias']).toBeUndefined();
    expect(sammenlignSvar(model, 'soen', 'soen-alias', 'Dig')).toEqual({
      art: 'samme', til: model.byId.soen, svar: 'Det er dig selv',
    });
  });
});
