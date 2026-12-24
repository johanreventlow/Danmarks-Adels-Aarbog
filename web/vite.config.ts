import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { defineConfig, type HtmlTagDescriptor, type Plugin } from "vite";
import react from "@vitejs/plugin-react";

// Skriver i index.html, hvad der kan hentes samtidig (#622 trin 4): appens filer (modulepreload), forbindelsen til
// databasen (preconnect) og hvilke filer hver side består af, som data til start.ts. Intet inline-script (CSP).
function sidefiler(): Plugin {
  let base = '/';
  let src = '';
  let database: string | undefined;
  return {
    name: 'daa-sidefiler',
    configResolved(c) { base = c.base; src = resolve(c.root, 'src'); database = c.env.VITE_SUPABASE_URL; },
    transformIndexHtml: {
      order: 'post',
      handler(_html, ctx) {
        const tags: HtmlTagDescriptor[] = [];
        if (database) tags.push({ tag: 'link', attrs: { rel: 'preconnect', href: new URL(database).origin, crossorigin: true }, injectTo: 'head' });
        if (!ctx.bundle) return tags; // udviklingsserveren har ingen samlede filer

        const chunks = Object.values(ctx.bundle).flatMap((f) => (f.type === 'chunk' ? [f] : []));
        const filFor = (modul: string) => {
          const sti = resolve(src, modul);
          const chunk = chunks.find((c) => c.moduleIds.some((id) => id.replace(/\.tsx?$/, '') === sti));
          if (!chunk) throw new Error(`daa-sidefiler: ingen fil rummer ${modul}`);
          return chunk.fileName;
        };
        // Filen og alt, den importerer almindeligt.
        const medImports = (fil: string, set = new Set<string>()) => {
          if (set.has(fil)) return set;
          set.add(fil);
          for (const c of chunks) if (c.fileName === fil) for (const i of c.imports) medImports(i, set);
          return set;
        };
        const start = chunks.find((c) => c.isEntry)!.fileName; // står allerede som <script>
        const app = medImports(filFor('app'));
        for (const fil of app) if (fil !== start) tags.push({ tag: 'link', attrs: { rel: 'modulepreload', crossorigin: true, href: base + fil }, injectTo: 'head' });

        // Sidernes navne og moduler læses af sider.ts, så listen kun står ét sted.
        const kilde = readFileSync(resolve(src, 'sider.ts'), 'utf8');
        const sider = [...kilde.matchAll(/^\s*(\w+): \(\) => import\('\.\/([^']+)'\)/gm)];
        // En linje med en anden form ville ellers lydløst miste sin forhåndshentning.
        if (!sider.length || sider.length !== kilde.match(/\bimport\(/g)?.length) throw new Error('daa-sidefiler: kunne ikke læse alle sider i sider.ts');
        const filer = Object.fromEntries(sider.map(([, navn, modul]) => [navn,
          [...medImports(filFor(modul))].filter((fil) => fil !== start && !app.has(fil)).map((fil) => base + fil)]));
        tags.push({ tag: 'meta', attrs: { name: 'daa-sidefiler', content: JSON.stringify(filer) }, injectTo: 'head' });
        return tags;
      },
    },
  };
}

// https://vitejs.dev/config/
export default defineConfig({
  plugins: [react(), sidefiler()],
  // Review 37 C11: mobilen trækker React 19 ind i rodens node_modules; web skal altid bundte sin egen React 18.
  // Live-opdateringer bruges ikke, men supabase-js tager dem altid med (src/udenRealtime.ts).
  resolve: { dedupe: ['react', 'react-dom'], alias: { '@supabase/realtime-js': resolve(__dirname, 'src/udenRealtime.ts') } },
});
