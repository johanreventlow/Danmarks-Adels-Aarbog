---
name: verify
description: Efterprøv en ændring ved at åbne hjemmesiden, appen eller databasen og forsøge at ødelægge den. Brug før en PR, når ændringen kan ses eller mærkes i web/, mobile/, packages/ eller databasens funktioner. Ikke ved rene ændringer af docs eller tests.
---

# verify — brug det, du har bygget, og prøv at ødelægge det

Grønne tests viser kun det, nogen har tænkt på. Her bruger du selv ændringen, som en læser eller redaktør ville gøre.

**Faste regler:** kun opdigtede data, og aldrig prod-databasen. Alle kald til Supabase mockes. Prøvefilen
`web/e2e/proev-tmp.spec.ts` slettes bagefter og committes aldrig.

## 1. Skriv ned, hvad der skal passe

Ét til tre udsagn i hverdagssprog, fx »en person med to ægteskaber viser begge i bogens rækkefølge«. Tilføj for hvert,
hvad der ville vise, at det *ikke* passer.

## 2. Åbn det

**Hjemmesiden** (fra roden; `UD` er en mappe uden for repoet):

```bash
cp .claude/skills/verify/proev.spec.ts web/e2e/proev-tmp.spec.ts
cd web && PROEV_UD=$UD CI=1 PLAYWRIGHT_PORT=5293 npx playwright test e2e/proev-tmp.spec.ts --retries=0 --trace off
```

Ret kopien til: siden, ændringen rammer, data, der udløser den, og de klik, en bruger ville lave. Redaktionen har egne
mocks: `mockRedaktion` og `logIndSomRedaktoer` i `web/e2e/fixtures.ts`.

**Med mange data:** rører ændringen kort, stamtræ, lister eller søgning, så se den også med den store prøvebase (4.800 opdigtede personer
i en lokal database): [`tools/proevebase/`](../../../tools/proevebase/README.md).

**Appen** bygges som webudgave og åbnes med den samme prøvefil:

```bash
(cd mobile && EXPO_OFFLINE=1 CI=1 EXPO_PUBLIC_SUPABASE_URL=https://e2e.invalid EXPO_PUBLIC_SUPABASE_ANON_KEY=e2e-dummy \
  npx expo export --platform web --output-dir $UD/app)
(cd web && npx vite preview --outDir $UD/app --port 5394 --strictPort)   # i baggrunden; stop den bagefter
```

Kør derefter prøvefilen med `PROEV_BASE=http://localhost:5394`. Webudgaven er ikke telefonen: søgesiden fejler altid med
»metrics is not a function« (tastaturkald, der kun findes på telefonen), og kort, bevægelser og tastatur skal ses på
telefonen (`/phone-build`). Skriv det som ikke afprøvet.

**Databasen** får en engangsserver (i skyen: root må ikke starte PostgreSQL, derfor brugeren `ci`):

```bash
export PATH=/opt/mm/envs/daa/bin:$PATH PGHOST=/tmp PGPORT=55999 PGUSER=postgres
id ci >/dev/null 2>&1 || useradd -m ci
D=$(mktemp -d) && chown ci $D
runuser -u ci -- env PATH=$PATH initdb -D $D/pg -U postgres -A trust --locale=C.UTF-8 >/dev/null
runuser -u ci -- env PATH=$PATH pg_ctl -D $D/pg -l $D/log -o "-p 55999 -k /tmp -c listen_addresses=" -w start
for f in tests/sql/evidence-promotion-bootstrap.sql schema.sql db-rls.sql db-migrations.sql db-rls.sql; do
  psql -X -q -v ON_ERROR_STOP=1 -f $f >/dev/null 2>$D/fejl.txt || { tail -5 $D/fejl.txt; break; }; done
```

Kald funktionen som den rolle, der bruger den: `BEGIN; SET LOCAL ROLE anon; SELECT …; ROLLBACK;`. Prøv også med en
nulevende person (`levende`), som gæsten ikke må se. Stop serveren med `pg_ctl -D $D/pg stop` på samme måde som ved start.

## 3. Prøv at ødelægge det

Vælg dem, der kan ramme ændringen, og find selv på flere:

- tomme data, én række, rigtig mange rækker, et meget langt navn, `<b>`, `%` og `'`
- manglende eller usikre oplysninger: ingen datoer, »formodet«, to udgaver, der er uenige
- telefonbredde (390 px) og 320 px, kun tastatur, dobbeltklik, Tilbage midt i noget
- nettet falder ud, databasen svarer 403, 409 eller langsomt
- en nulevende eller privat person: vises noget, der ikke må vises?

## 4. Se efter

Åbn hvert skærmbillede med Read. En grøn prøve uden et kig på billedet tæller ikke. Finder du en fejl, så skriv en rigtig
test, der fejler, ret koden, og kør verify igen.

## 5. Ryd op, og rapportér

Slet `web/e2e/proev-tmp.spec.ts`, og stop det, du selv startede. Skriv i PR'ens »Bevis«:

- hvad du gjorde, og hvad du så (ikke kun »virker«)
- hvad du forsøgte at ødelægge, og hvad der skete
- hvad der ikke er afprøvet, og hvorfor. Kunne siden ikke starte, så vis fejlen.
