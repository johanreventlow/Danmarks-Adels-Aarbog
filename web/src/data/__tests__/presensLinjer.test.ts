import { mapPresensLinjer, pickPresensIntro } from '../presensLinjer';

test('mapPresensLinjer: nøgles på presens_kode, ikke kode — kobler til våben-media via relation', () => {
  const lineageRows = [
    { id: 4, kode: 'IV', navn: 'Den lensgrevelige linje af 1767', slaegtsnavn: 'Reventlou', presens_kode: 'I', parent_lineage_id: null },
    { id: 5, kode: 'V', navn: 'Den grevelige linje af 1673', slaegtsnavn: 'Reventlow', presens_kode: 'II', parent_lineage_id: null },
  ];
  const vaabenRel = [{ subjekt_id: 4, objekt_id: 100 }];
  const media = {
    id: 'm1', slags: 'foto', titel: '', kunstner: '', datering: '', url: 'https://x/1.png', thumbUrl: null,
    altTekst: null, kreditlinje: null, kildeUrl: null, kildeInstitution: null,
    beskrivelse: null, teknik: null, fysiskeMaal: null, dateringFakt: null,
  };
  const mediaByArm = new Map([['100', [media]]]);
  const result = mapPresensLinjer(lineageRows, vaabenRel, mediaByArm);
  expect(result['I']).toEqual({ titel: 'Den lensgrevelige linje af 1767', slaegtsnavn: 'Reventlou', vaaben: media });
  expect(result['II']).toEqual({ titel: 'Den grevelige linje af 1673', slaegtsnavn: 'Reventlow', vaaben: null });
});

test('mapPresensLinjer: linje uden vaaben-relation får vaaben=null', () => {
  const lineageRows = [{ id: 5, kode: 'V', navn: 'Den grevelige linje af 1673', slaegtsnavn: 'Reventlow', presens_kode: 'II', parent_lineage_id: null }];
  const result = mapPresensLinjer(lineageRows, [], new Map());
  expect(result['II'].vaaben).toBeNull();
});

test('mapPresensLinjer: uddød linje uden presens_kode udelades — kollisionsfri selvom kode="I" allerede findes', () => {
  const lineageRows = [
    { id: 1, kode: 'I', navn: 'Den holstenske linje', slaegtsnavn: null, presens_kode: null, parent_lineage_id: null }, // uddød, ikke i præsenslisten
    { id: 4, kode: 'IV', navn: 'Den lensgrevelige linje af 1767', slaegtsnavn: 'Reventlou', presens_kode: 'I', parent_lineage_id: null },
  ];
  const result = mapPresensLinjer(lineageRows, [], new Map());
  expect(Object.keys(result)).toEqual(['I']);
  expect(result['I'].titel).toBe('Den lensgrevelige linje af 1767'); // IKKE den uddøde Holstenske linje
});

test('pickPresensIntro: filtrerer til source.slags=præsens-intro, vælger seneste id', () => {
  const rows = [
    { id: 1, tekst: 'gammel intro', source: { slags: 'præsens-intro' } },
    { id: 2, tekst: 'ny intro', source: { slags: 'præsens-intro' } },
    { id: 3, tekst: 'anden kilde', source: { slags: 'DAA-udgave' } },
  ];
  expect(pickPresensIntro(rows)).toBe('ny intro');
});

test('pickPresensIntro: ingen matchende kilde giver null', () => {
  expect(pickPresensIntro([{ id: 1, tekst: 'x', source: { slags: 'DAA-udgave' } }])).toBeNull();
  expect(pickPresensIntro([])).toBeNull();
});

test('pickPresensIntro: tom tekst tælles ikke som kandidat', () => {
  expect(pickPresensIntro([{ id: 1, tekst: '  ', source: { slags: 'præsens-intro' } }])).toBeNull();
});

// --- Slægts-rod (B2): slaegtsnavn bor på roden og arves ned til grenene ---

test('mapPresensLinjer: gren uden eget slaegtsnavn arver slægts-rodens', () => {
  const lineageRows = [
    { id: 6, kode: null as never, navn: 'Reventlow', slaegtsnavn: 'Reventlow', presens_kode: null, parent_lineage_id: null },
    { id: 4, kode: 'IV', navn: 'Den lensgrevelige linje af 1767', slaegtsnavn: null, presens_kode: 'I', parent_lineage_id: 6 },
  ];
  const result = mapPresensLinjer(lineageRows, [], new Map());
  expect(result['I'].slaegtsnavn).toBe('Reventlow');
  // Roden selv har ingen presens_kode og optræder derfor ikke i præsenslisten.
  expect(Object.keys(result)).toEqual(['I']);
});

test('mapPresensLinjer: gren med EGET slaegtsnavn vinder over rodens', () => {
  const lineageRows = [
    { id: 6, kode: null as never, navn: 'Reventlow', slaegtsnavn: 'Reventlow', presens_kode: null, parent_lineage_id: null },
    { id: 7, kode: 'VI', navn: 'Den grevelige linje', slaegtsnavn: 'Haugwitz-Hardenberg-Reventlow', presens_kode: 'III', parent_lineage_id: 6 },
  ];
  expect(mapPresensLinjer(lineageRows, [], new Map())['III'].slaegtsnavn)
    .toBe('Haugwitz-Hardenberg-Reventlow');
});

test('mapPresensLinjer: foretrækker en umærket afbildning; våbnets eget mærke kun når intet andet findes; aldrig et andet våbens mærke', () => {
  const linjer = [{ id: 4, kode: 'IV', navn: 'Nordlinjen', slaegtsnavn: 'Skovstjerne', presens_kode: 'I', parent_lineage_id: null }];
  const relationer = [{ subjekt_id: 4, objekt_id: 100 }];
  const farve = {
    id: 'm1', slags: 'våben', titel: '', kunstner: '', datering: '', url: 'https://img.invalid/farve.png', thumbUrl: null,
    altTekst: null, kreditlinje: null, kildeUrl: null, kildeInstitution: null,
    beskrivelse: null, teknik: null, fysiskeMaal: null, dateringFakt: null,
  };
  const maerke = { ...farve, id: 'm2', url: 'https://img.invalid/maerke.png', maerke: true };
  const manglerUrl = { ...farve, id: 'm3', url: null };

  expect(mapPresensLinjer(linjer, relationer, new Map([['100', [maerke, manglerUrl, farve]]])).I.vaaben).toBe(farve);
  // Ét billede er både våben og mærke (projektejeren 7/12): har våbnet kun sit eget mærke, er det også farvebilledet.
  expect(mapPresensLinjer(linjer, relationer, new Map([['100', [maerke]]])).I.vaaben).toBe(maerke);
  // Et mærke for et andet våben bliver aldrig dette våbens farve.
  const kunAndetsMaerke = new Map([['100', [{ ...maerke, maerke: false }]], ['101', [maerke]]]);
  expect(mapPresensLinjer(linjer, relationer, kunAndetsMaerke).I.vaaben).toBeNull();
  const delt = new Map([['100', [{ ...maerke, maerke: false }, farve]], ['101', [maerke]]]);
  expect(mapPresensLinjer(linjer, relationer, delt).I.vaaben).toBe(farve);
  const kunLinjeMedier = new Map([['100', [{ ...maerke, maerke: false }, farve]]]);
  expect(mapPresensLinjer(linjer, relationer, kunLinjeMedier, new Set([maerke.id])).I.vaaben).toBe(farve);
});
