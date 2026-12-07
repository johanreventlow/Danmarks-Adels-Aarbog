/**
 * Årbogsfotoets filterkæde (`aarbogsfotoKaede` i @daa/feed) er afstemt til særheder i react-native-svg 15.15.4:
 * Android regner arithmetic i heltal 0–255, iPhone regner i lineært lys. Retter en anden version en af dem,
 * bliver billederne forkert farvede. Derfor slår appen selv tonen fra og viser originalerne, når den
 * installerede version ikke er den afprøvede. Udviklerskærmen /dev/aarbogsfoto viser stadig filtret, så en ny
 * version kan afprøves på telefonerne; først derefter rettes versionstallet her.
 */
export const AARBOGSFOTO_AFPROEVET_SVG = '15.15.4';

export const INSTALLERET_SVG: string = require('react-native-svg/package.json').version;

export function aarbogsfotoUnderstoettet(version: string = INSTALLERET_SVG): boolean {
  return version === AARBOGSFOTO_AFPROEVET_SVG;
}
