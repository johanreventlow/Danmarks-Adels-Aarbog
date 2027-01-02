// Én fil pr. side (#622 trin 4). Kun appen må importere dette modul, aldrig startfilen: ellers deler Rollup alt det
// fælles ud i mange små filer. Vite-tillægget læser linjerne herunder (vite.config.ts), så formen skal holdes.
import type { Mode } from './data/nav';

export const SIDER = {
  person: () => import('./components/PersonSide'),
  home: () => import('./components/HomeView'),
  slaegter: () => import('./components/SlaegterView'),
  tree: () => import('./components/StamtraeSide'),
  relate: () => import('./components/RelateView'),
  estates: () => import('./components/EstatesView'),
  arms: () => import('./components/ArmsView'),
  about: () => import('./components/AboutView'),
  bookmarks: () => import('./components/BookmarksView'),
  minSide: () => import('./components/MinSide'),
  kort: () => import('./components/OverviewMapView'),
  faelleskort: () => import('./components/FaelleskortView'),
  praesens: () => import('./components/PresensView'),
  soeg: () => import('./components/SoegView'),
} satisfies Record<Exclude<Mode, 'slaegtVenter' | 'ukendtSlaegt' | 'ukendtSide'>, () => Promise<unknown>>;
