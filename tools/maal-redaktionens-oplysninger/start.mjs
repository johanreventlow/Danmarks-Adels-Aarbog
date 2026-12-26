// Kører et TypeScript-værktøj med webbens egen opsætning (repoets Vite, ingen ekstra pakke):
//   node start.mjs <værktøj.ts> [argumenter]
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createServer } from 'vite';

const web = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../../web');
const server = await createServer({
  root: web, configFile: path.join(web, 'vite.config.ts'), logLevel: 'error', appType: 'custom',
  cacheDir: process.env.VITE_MELLEMLAGER ?? path.join(tmpdir(), 'daa-maal-vite'), // uden for repoet
  server: { middlewareMode: true, hmr: false, ws: false, watch: null }, optimizeDeps: { noDiscovery: true, include: [] },
});
try {
  await server.ssrLoadModule(path.resolve(process.argv[2]));
} catch (e) {
  // kun fejlteksten: et råt fejlobjekt kan bære værdier
  console.error(`FEJL: ${e.message}`);
  process.exit(1);
}
