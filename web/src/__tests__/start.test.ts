// @vitest-environment jsdom
// Startfilen selv beder om sidens filer (#622 trin 4). Uden det kom de først, når appen er landet, og ingen anden CI-test så det.
import { expect, it, vi } from 'vitest';

vi.mock('../app', () => ({}));

it('beder om adressens sidefiler', async () => {
  window.history.replaceState({}, '', '/person/12');
  document.head.innerHTML = '<meta name="daa-sidefiler">';
  document.querySelector('meta')!.content = JSON.stringify({ person: ['/assets/PersonSide.js', '/assets/visning.js'], home: ['/assets/HomeView.js'] });
  await import('../start');
  expect([...document.querySelectorAll('link[rel="modulepreload"]')].map((l) => l.getAttribute('href'))).toEqual(['/assets/PersonSide.js', '/assets/visning.js']);
});
