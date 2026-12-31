import { expect, test } from 'vitest';
import { skriveFejlTekst } from '../skriveFejl';

// Hver app har sine egne test af de fleste tekster; her står dem, som kun den ene app oversatte, før reglerne blev delt (#860 R39-21).
test.each([
  ['FORTRYD_DOED_LINK: place 17', /slettet siden/],
  ['Relation 17 har evidens og kan ikke slettes direkte', /rettet siden/],
  ['LEVENDE_UAENDRET', /allerede den markering/],
  ['PAASTAND_DRIFT', /ændret siden indlæsning/],
  ['VAABEN_UKENDT', /findes ikke/],
  ['Ugyldigt køn x', /^Vælg køn/],
  ['deadlock detected', /^En anden ændring var i gang/],
  ['canceling statement due to lock timeout', /^En anden ændring var i gang/],
  ['red_x: canceling statement due to statement timeout', /^Databasen var for længe/],
])('%s får en dansk tekst', (raa, tekst) => {
  expect(skriveFejlTekst(raa)).toMatch(tekst);
});

test('koden vinder over de brede mønstre', () => {
  expect(skriveFejlTekst('PAASTAND_ROLLE_FORBUDT: kun redaktion, unique')).toBe('Kræver redaktør-rettigheder.');
  expect(skriveFejlTekst('DATO_INTERVAL_OMVENDT: unique')).toMatch(/forkert rækkefølge/);
});

test('en ukendt besked giver null, så appen selv kan vise den', () => {
  expect(skriveFejlTekst('noget helt andet')).toBeNull();
});
