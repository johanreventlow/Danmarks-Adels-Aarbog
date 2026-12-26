import { linjeMaerkeMedier, linjeMaerker, personVaabenMedier, vaabenSide, variantTitel } from '../vaaben';

const m = (id: number, maerke = false) => ({ id, slags: 'våben', titel: `prøveskjold ${id}`, maerke });
const linjeVaaben = m(11);
const oevrigtVaaben = m(21);
const oevrigtMaerke = m(22, true);
const slaegtsVaaben = m(31);
const slaegtsMaerke = m(32, true);
const usignerbar = m(33);
const bogvaaben = m(41);

const grundlag = {
  vaaben: [
    { id: '1', blasonering: 'Nordlinjens blasonering', note: '' },
    { id: '2', blasonering: '', note: 'Sølvvariant' },
    { id: '3', blasonering: 'Slægtens blasonering', note: '' },
  ],
  vaabenKoblinger: [
    { ejerType: 'lineage' as const, ejerId: '4', vaabenId: '1' },
    { ejerType: 'slaegt' as const, ejerId: '9', vaabenId: '3' },
  ],
  vaabenLinjer: [{ id: '4', navn: 'Nordlinjen' }],
  slaegtIdBySlug: { reventlow: '9' },
  mediaByObjekt: {
    'coat_of_arms:1': [linjeVaaben],
    'coat_of_arms:2': [oevrigtMaerke, oevrigtVaaben],
    'coat_of_arms:3': [usignerbar, slaegtsMaerke, slaegtsVaaben],
  },
  mediaById: Object.fromEntries(
    [linjeVaaben, oevrigtVaaben, oevrigtMaerke, slaegtsVaaben, slaegtsMaerke, usignerbar, bogvaaben]
      .map((medie) => [medie.id, { ...medie, maerke: false }]),
  ),
};
const signerede = Object.values(grundlag.mediaById).filter((medie) => medie.id !== usignerbar.id).map((media) => ({
  media, uri: `https://img.invalid/${media.id}.jpg`, thumbUri: `https://img.invalid/${media.id}-t.jpg`,
}));

test('vaabenSide: koblinger vælger slægtens og linjens våben, og kun ukoblede våben står under øvrige', () => {
  const r = vaabenSide(grundlag, 'reventlow', signerede);
  expect(r.slaegt).toMatchObject({
    vaaben: { id: '3' },
    farve: { id: '31', uri: 'https://img.invalid/31.jpg' },
    maerke: { id: '32', uri: 'https://img.invalid/32.jpg' },
  });
  expect(r.linjer).toMatchObject([{ linje: { navn: 'Nordlinjen' }, vaaben: { vaaben: { id: '1' }, farve: { id: '11' } } }]);
  expect(r.oevrige).toMatchObject([{ vaaben: { id: '2' }, farve: { id: '21' } }]);
  expect(r.galleri.map((m) => m.media.id)).toEqual([41]);
});

test('vaabenSide: uden kobling til slægten er hovedvåbnet tomt', () => {
  const r = vaabenSide({ ...grundlag, vaabenKoblinger: grundlag.vaabenKoblinger.slice(0, 1) }, 'reventlow', signerede);
  expect(r.slaegt).toBeNull();
  expect(r.linjer[0].vaaben.vaaben.id).toBe('1');
});

test('vaabenSide: et våben kan vises både øverst og under linjerne', () => {
  const r = vaabenSide({
    ...grundlag,
    vaabenKoblinger: [{ ...grundlag.vaabenKoblinger[0], vaabenId: '3' }, grundlag.vaabenKoblinger[1]],
  }, 'reventlow', signerede);
  expect(r.linjer[0].vaaben).toBe(r.slaegt);
  expect(r.oevrige.map((v) => v.vaaben.id)).toEqual(['1', '2']);
});

test('vaabenSide: før signering er der ingen brugbare billeder', () => {
  const r = vaabenSide(grundlag, 'reventlow', []);
  expect(r.slaegt).toMatchObject({ farve: null, maerke: null });
  expect(r.galleri).toEqual([]);
});

test('vaabenSide: en anden slægt får hverken ukoblede våben eller bogens galleri, og uden slægtslisten vises ingen andre slægters linjer', () => {
  const ask = vaabenSide({ ...grundlag, slaegtIdBySlug: { ...grundlag.slaegtIdBySlug, ask: '8' } }, 'ask', signerede);
  expect([ask.slaegt, ask.oevrige, ask.galleri]).toEqual([null, [], []]);
  const vaabenLinjer = [{ ...grundlag.vaabenLinjer[0], slaegtId: '9' }, { ...grundlag.vaabenLinjer[0], id: '99', slaegtId: '8' }];
  expect(vaabenSide({ ...grundlag, vaabenLinjer, slaegtIdBySlug: {} }, 'reventlow', signerede).linjer).toEqual([]);
});

test('variantTitel som web', () => {
  expect(variantTitel({ note: 'Nordlinjen', blasonering: 'x' })).toBe('Nordlinjen');
  expect(variantTitel({ note: '', blasonering: 'a'.repeat(50) })).toBe('a'.repeat(40));
  expect(variantTitel({ note: '', blasonering: '' })).toBe('variant');
});

test('linjeMaerker: linjens eget mærke, ellers slægtens; kun de valgte våbens billeder signeres', () => {
  expect(linjeMaerkeMedier(grundlag, 'reventlow', ['4']).map((m) => m.id)).toEqual([11]);
  expect(linjeMaerkeMedier(grundlag, 'reventlow', ['4', '7', null]).map((m) => m.id)).toEqual([11, 33, 32, 31]);
  expect(linjeMaerker(grundlag, 'reventlow', ['4', '7', null], signerede).map((m) => m?.id ?? null))
    .toEqual(['11', '32', '32']);
});

test('linjeMaerker: før signering er der intet mærke', () => {
  expect(linjeMaerker(grundlag, 'reventlow', ['4'], [])).toEqual([null]);
});

test('personVaabenMedier: linjens eget våben, ellers slægtens, ellers intet', () => {
  expect(personVaabenMedier(grundlag, 'reventlow', ['4'])).toEqual([linjeVaaben]);
  expect(personVaabenMedier(grundlag, 'reventlow', ['5'])).toEqual([usignerbar, slaegtsMaerke, slaegtsVaaben]);
  expect(personVaabenMedier(grundlag, 'reventlow', [])).toEqual([usignerbar, slaegtsMaerke, slaegtsVaaben]);
  expect(personVaabenMedier({ ...grundlag, vaabenKoblinger: [] }, 'reventlow', [])).toEqual([]);
});
