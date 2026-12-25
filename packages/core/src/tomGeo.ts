import type { Geo } from './types';

/** Kortet, før stederne er hentet, og når de ikke kan hentes. En fil for sig, så siderne ikke trækker buildGeo med ind i webbens startpakke. */
export const EMPTY_GEO: Geo = { points: [], byPerson: {}, byEstate: {} };
