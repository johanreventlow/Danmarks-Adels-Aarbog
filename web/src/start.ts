// Startfilen (#622 trin 4): stilark og skrifter (så de ligger som <link> i siden), personens kreds eller slægtens første kald, adressens sidefiler og derefter appen.
// import('./app') er dens eneste import(): hentes sider.ts herfra, deler Rollup det fælles i mange små filer.
import './fonts';
import './base.css';
import { sidensFiler } from './data/sidefiler';
import { begyndSiden, spoergIndledning } from './data/tidligeKald';
import { begynd } from './data/tidligKreds';

begynd();
spoergIndledning(window.location.pathname, window.location.search);
// Resten først, når appens fil er hentet: på et langsomt net ville svarene ellers dele linjen med den, og siden vise sig senere. Kommer hændelsen ikke
// (filen lå i browserens lager), begynder appen selv.
document.querySelector('link[rel="modulepreload"][href*="/app-"]')?.addEventListener('load', begyndSiden);

const data = document.querySelector<HTMLMetaElement>('meta[name="daa-sidefiler"]')?.content;
for (const href of sidensFiler(window.location.pathname, window.location.search, data)) {
  const link = document.createElement('link');
  link.rel = 'modulepreload';
  link.crossOrigin = '';
  link.href = href;
  document.head.append(link);
}

// Kan appen ikke hentes (nettet, eller en ny udgave har fjernet filen), ville siden ellers være hvid.
import('./app').catch((e) => {
  console.error('[start]', e);
  const besked = document.createElement('div');
  besked.setAttribute('role', 'alert');
  besked.style.cssText = 'max-width:560px;margin:48px auto;padding:0 24px;font:16px/1.5 system-ui,sans-serif';
  const tekst = document.createElement('p');
  tekst.textContent = 'Aarbogen kunne ikke hentes.';
  const knap = document.createElement('button');
  knap.type = 'button';
  knap.textContent = 'Genindlæs siden';
  knap.style.cssText = 'font:inherit;padding:10px 18px;cursor:pointer';
  knap.addEventListener('click', () => window.location.reload());
  besked.append(tekst, knap);
  document.getElementById('root')!.replaceChildren(besked);
});
