// #609 før/efter-måling (3/12): kører læserens egen model (loadModel, med samme_som-collapse) som anon og skriver
// for de seks flyttede børn deres forældre og statuslinje, og for fædrene (1439, 1440, 1448) og mødrene (1741, 1743,
// 1744, 1751) ægtefæller og børn pr. ægteskab (childrenByUnion). Efter: børnene har to forældre, og 732/733/735
// (kun faderen, uden børn) giver ingen tom ægteskabsgruppe hos faderen.
//
//   cd web && VITE_SUPABASE_URL=… VITE_SUPABASE_ANON_KEY=<offentlig anon-nøgle> \
//     npx vite-node ../tools/maal-609/maal.ts -- --ud <absolut mappe uden for repo'et> --navn foer|efter
//
// Kun anon og kun læsning. Personerne er afdøde og fra den trykte DAA 1939. Resultatet skrives til <ud>/<navn>.json.
import { mkdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { loadModel, parentsOf } from '../../web/src/data/model';
import { byggStatuslinje } from '@daa/core';

const REPO = path.resolve(__dirname, '..', '..');
const argv = process.argv.slice(2);
const arg = (n: string) => { const i = argv.indexOf(n); return i >= 0 ? argv[i + 1] : undefined; };
const ud = arg('--ud');
const navn = arg('--navn');
if (!ud || !path.isAbsolute(ud)) throw new Error('--ud <absolut mappe> mangler');
if (ud === REPO || ud.startsWith(REPO + path.sep)) throw new Error('--ud må ikke ligge i repo\'et');
if (navn !== 'foer' && navn !== 'efter') throw new Error('--navn foer|efter');
mkdirSync(ud, { recursive: true });

const BOERN = ['1441', '1442', '1443', '1444', '1453', '1454'];
const FORAELDRE = ['1439', '1440', '1448', '1741', '1743', '1744', '1751'];

const model = await loadModel();
const kanon = (id: string) => model.canonicalIdById?.[id] ?? id;
const vist = (id: string | null | undefined) => (id ? model.byId[id]?.name ?? `(mangler ${id})` : '(ingen)');
const ix = model.indexes;

const boern = BOERN.map((raa) => {
  const id = kanon(raa);
  return {
    id: raa, kanonisk: id, navn: vist(id),
    foraeldre: parentsOf(model, id).map((p) => p.name),
    statuslinje: byggStatuslinje(model, id, null),
  };
});

const foraeldre = FORAELDRE.map((raa) => {
  const id = kanon(raa);
  const grupper = Object.entries(ix.childrenByUnion[id] ?? {}).map(([unionId, boernIder]) => {
    const u = ix.unionById[unionId];
    const anden = u ? (u.p1 === id ? u.p2 : u.p1) : null;
    return { union: unionId, anden_part: anden ? vist(anden) : (u?.p2_name ?? '(ingen)'), boern: boernIder.map(vist) };
  });
  return {
    id: raa, kanonisk: id, navn: vist(id),
    aegtefaeller: (ix.spousesBy[id] ?? []).map((s) => s.name),
    boern_pr_aegteskab: grupper.sort((a, b) => a.union.localeCompare(b.union)),
  };
});

const ud_ = { boern, foraeldre };
writeFileSync(path.join(ud, `${navn}.json`), JSON.stringify(ud_, null, 2));
console.log(JSON.stringify(ud_, null, 2));
