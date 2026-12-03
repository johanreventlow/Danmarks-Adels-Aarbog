// #536 før/efter-måling (3/12): kører læserens egen model (loadModel, med samme_som-collapse) som anon og skriver for
// de seks døtre og Henrik Holck (1828): vist navn, forældre, forældrenes børn, statuslinje og »født i slægten«.
//
//   cd web && VITE_SUPABASE_URL=… VITE_SUPABASE_ANON_KEY=<offentlig anon-nøgle> \
//     npx vite-node ../tools/maal-536/maal.ts -- --ud <absolut mappe uden for repo'et> --navn foer|efter
//
// Kun anon og kun læsning. Personerne er afdøde og fra den trykte DAA 1939. Resultatet skrives til <ud>/<navn>.json.
import { mkdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { loadModel, childrenOf, parentsOf } from '../../web/src/data/model';
import { byggStatuslinje, foedtISlaegten } from '@daa/core';

const REPO = path.resolve(__dirname, '..', '..');
const argv = process.argv.slice(2);
const arg = (n: string) => { const i = argv.indexOf(n); return i >= 0 ? argv[i + 1] : undefined; };
const ud = arg('--ud');
const navn = arg('--navn');
if (!ud || !path.isAbsolute(ud)) throw new Error('--ud <absolut mappe> mangler');
if (ud === REPO || ud.startsWith(REPO + path.sep)) throw new Error('--ud må ikke ligge i repo\'et');
if (navn !== 'foer' && navn !== 'efter') throw new Error('--navn foer|efter');
mkdirSync(ud, { recursive: true });

const IDS = ['1797', '1798', '1799', '1800', '1801', '947', '1828'];

const model = await loadModel();
const kanon = (id: string) => model.canonicalIdById?.[id] ?? id;
const vist = (id: string) => model.byId[id]?.name ?? `(mangler ${id})`;

const ud_ = IDS.map((raa) => {
  const id = kanon(raa);
  const foraeldre = parentsOf(model, id);
  return {
    id: raa, kanonisk: id, navn: vist(id),
    foraeldre: foraeldre.map((p) => p.name),
    soeskende: foraeldre.length
      ? [...new Set(foraeldre.flatMap((p) => childrenOf(model, p.id).map((c) => c.name)))]
      : [],
    statuslinje: byggStatuslinje(model, id, null),
    foedtISlaegten: foedtISlaegten(model, id),
  };
});
writeFileSync(path.join(ud, `${navn}.json`), JSON.stringify(ud_, null, 2));
console.log(JSON.stringify(ud_, null, 2));
