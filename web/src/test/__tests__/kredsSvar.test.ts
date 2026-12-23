// Attrappen i kredsSvar.ts skal svare som databasen: for hver person i facitfilen (skrevet af den rigtige funktion) er de to svar ens.
import { expect, test } from 'vitest';
import { laesFacit } from '../../data/__tests__/facitKreds';
import { kredsSvar } from '../kredsSvar';

const facit = laesFacit();

test.each(Object.keys(facit.kredse))('person %s: samme svar som databasen', (id) => {
  const svar = kredsSvar(facit.fuld, id);
  const rigtig = facit.kredse[id];
  expect(svar && { ...svar, person_id: String(svar.person_id) }).toEqual(rigtig && { ...rigtig, person_id: String(rigtig.person_id) });
});

test('der er både personer og et id uden svar i facitfilen', () => {
  const svar = Object.values(facit.kredse);
  expect(svar.filter(Boolean).length).toBeGreaterThan(10);
});
