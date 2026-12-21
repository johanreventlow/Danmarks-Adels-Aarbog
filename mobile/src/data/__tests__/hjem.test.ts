import { buildModel } from '@daa/core';
import { hjemEtiket, hjemForslag, hjemMaal } from '../hjem';
import { useStore } from '@/store/useStore';

jest.mock('../../lib/supabase', () => ({ supabase: null, supabaseEnabled: false }));

test('hjemknappens tekst følger træet og den valgte rolle', () => {
  expect(hjemEtiket('dit', 'mig')).toBe('★ Til dig');
  expect(hjemEtiket('dit', 'forfar')).toBe('★ Til din forfar');
  expect(hjemEtiket('slaegt', 'mig')).toBe('Til stamfaderen');
});

test('Dit stamtræ har intet hjem uden en identitet', () => {
  expect(hjemMaal({ ...useStore.getInitialState(), meId: null }, 'dit')).toBeNull();
});

test('et gemt mig uden for den lokale kopi giver ingen eksempeltekst', () => {
  const grundlag = { ...useStore.getInitialState(), meId: 'udenfor', harGemtMe: true };
  expect(hjemForslag({ ...grundlag, source: 'seed' }, 'dit', null)).toEqual({
    etiket: '★ Til dig – du findes ikke i eksemplet', deaktiveret: true,
  });
  expect(hjemForslag({ ...grundlag, source: 'cache' }, 'dit', null)).toBeNull();
});

test('Slægtens stamtræ går til stamfaderen', () => {
  const model = buildModel({
    persons: [{ id: '1', name: 'Alma Prøvesen' }, { id: '2', name: 'Bertel Eksempelsen' }]
      .map((p) => ({ ...p, born: null, died: null, years: '', title: '', bio: '', privat: false })),
    unions: [{ id: 'u1', p1: '2', p2: null, p2_name: null, year: null }],
    parentChild: [{ child: '1', parent: '2', union: 'u1' }],
  });
  expect(hjemMaal({ ...useStore.getInitialState(), model, rootId: '1' }, 'slaegt')).toBe('2');
});
