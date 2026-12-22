// Startfilens valg af filer (#622 trin 4): adressen afgør, hvilken sides filer der hentes samtidig med appen.
import { expect, it } from 'vitest';
import { sidensFiler } from '../data/sidefiler';

const DATA = JSON.stringify({ person: ['/assets/PersonSide.js', '/assets/visning.js'], home: ['/assets/HomeView.js'], estates: ['/assets/EstatesView.js'], kort: ['/assets/Kort.js'] });

it.each([
  ['/person/12', '', ['/assets/PersonSide.js', '/assets/visning.js']],
  ['/', '', ['/assets/HomeView.js']],
  ['/besiddelse/4', '', ['/assets/EstatesView.js']],
  ['/slaegt/reventlow/besiddelser', '?visning=kort', ['/assets/Kort.js']],
  ['/redaktion/person/12', '', []],
  ['/findes-ikke', '', []],
  ['/constructor', '', []],
])('%s%s', (sti, search, filer) => {
  expect(sidensFiler(sti, search, DATA)).toEqual(filer);
});

it('uden data i siden (udviklingsserveren) hentes intet på forhånd', () => {
  expect(sidensFiler('/person/12', '', undefined)).toEqual([]);
});
