test('årbogsfoto bruger den afprøvede version af react-native-svg', () => {
  const { version } = require('react-native-svg/package.json');
  if (version !== '15.15.4') {
    throw new Error(
      `Installeret react-native-svg: ${version}. Tallene i @daa/feed's aarbogsfotoKaede er afstemt til 15.15.4 ` +
      '(Android-arithmetic i 0–255, iPhone i lineært lys). Ved en opdatering skal udviklerskærmen ' +
      '/dev/aarbogsfoto tjekkes på en Android- og en iPhone-telefon. Først derefter må versionstallet her rettes.',
    );
  }
});
