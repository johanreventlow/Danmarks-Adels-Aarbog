import { AARBOGSFOTO_AFPROEVET_SVG, INSTALLERET_SVG, aarbogsfotoUnderstoettet } from '../aarbogsfotoVersion';

test('årbogsfoto bruger den afprøvede version af react-native-svg', () => {
  if (INSTALLERET_SVG !== AARBOGSFOTO_AFPROEVET_SVG) {
    throw new Error(
      `Installeret react-native-svg: ${INSTALLERET_SVG}. Tallene i @daa/feed's aarbogsfotoKaede er afstemt til ` +
      `${AARBOGSFOTO_AFPROEVET_SVG} (Android-arithmetic i 0–255, iPhone i lineært lys). Indtil videre viser appen ` +
      'originalbillederne uden tone. Tjek udviklerskærmen /dev/aarbogsfoto på en Android- og en iPhone-telefon, ' +
      'og ret først derefter AARBOGSFOTO_AFPROEVET_SVG i mobile/src/components/aarbogsfotoVersion.ts.',
    );
  }
});

test('kun den afprøvede version tænder tonen', () => {
  expect(aarbogsfotoUnderstoettet(AARBOGSFOTO_AFPROEVET_SVG)).toBe(true);
  expect(aarbogsfotoUnderstoettet('15.15.5')).toBe(false);
  expect(aarbogsfotoUnderstoettet('16.0.0')).toBe(false);
});
