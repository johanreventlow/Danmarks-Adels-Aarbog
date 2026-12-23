// @vitest-environment jsdom
// Startfilen selv beder om sidens filer (#622 trin 4). Uden det kom de først, når appen er landet, og ingen anden CI-test så det.
import { expect, it, vi } from 'vitest';

const kaldt: string[] = [];
vi.mock('../app', () => { kaldt.push('app'); return {}; });
vi.stubGlobal('fetch', (url: string) => { kaldt.push(url.split('/rpc/')[1]); return new Promise(() => {}); });

it('beder om adressens sidefiler og personens kreds, før appen er hentet', async () => {
  window.history.replaceState({}, '', '/person/12');
  document.head.innerHTML = '<meta name="daa-sidefiler">';
  document.querySelector('meta')!.content = JSON.stringify({ person: ['/assets/PersonSide.js', '/assets/visning.js'], home: ['/assets/HomeView.js'] });
  await import('../start');
  expect([...document.querySelectorAll('link[rel="modulepreload"]')].map((l) => l.getAttribute('href'))).toEqual(['/assets/PersonSide.js', '/assets/visning.js']);
  // Personens kreds og kontraktens version hentes samtidig med appen, ikke først når den kører (#622 trin 4, opgave 11).
  await vi.waitFor(() => expect(kaldt).toContain('app'));
  expect(kaldt).toEqual(['public_person_kreds', 'narrative_record_contract_version', 'app']);
});
