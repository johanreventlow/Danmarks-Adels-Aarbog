// #600 del 2: efterprøver, at ceremoniens SQL-regel giver præcis samme tekst som rensOrddeling (packages/core).
// Input (argv[2]): fil med linjer »id<TAB>base64(tekst)«. Argv[3]: sti til orddeling.ts.
// Udskriver kun id og md5, aldrig tekst (invariant 8: teksterne forlader ikke projektejerens maskine).
import { readFileSync } from 'node:fs';
import { createHash } from 'node:crypto';

const FORVENTET = {
  247: '615ea507c01f8dd042b46fae3b3fc12c',
  571: '57e04bc20788f5b74bafd6ed160e9dec',
  384: 'e0da28a263de9f55313c9949918191b1',
  478: '44e3d68ff6bab08f2967b9e781cbce64',
};

const { rensOrddeling } = await import(process.argv[3]);
const md5 = (s) => createHash('md5').update(s, 'utf8').digest('hex');
let fejl = 0;
let set = 0;
for (const linje of readFileSync(process.argv[2], 'utf8').split('\n')) {
  if (!linje) continue;
  const [id, b64] = linje.split('\t');
  const renset = rensOrddeling(Buffer.from(b64, 'base64').toString('utf8'));
  const ok = md5(renset) === FORVENTET[id] && !renset.includes('­');
  console.log(`${id} ${md5(renset)} ${ok ? 'OK' : 'AFVIGER'}`);
  if (!ok) fejl++;
  set++;
}
if (set !== 4 || fejl) {
  console.error(`STOP: ${set} tekster, ${fejl} afviger`);
  process.exit(1);
}
console.log('KRYDSTJEK_OK');
