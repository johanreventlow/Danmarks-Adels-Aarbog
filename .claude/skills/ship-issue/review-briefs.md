# Review-briefs (trin 5 og 6)

Start begge i **én besked** (trin 5): A går til Codex (`gpt-6.2-sol`, prompten starter med »START STRAKS«), og B
går til en Agent med `model: "opus"` og `effort: "high"`. Erstat `<…>`, og tilføj intet om din egen vurdering af
koden.

## Fælles ramme (indsættes øverst i begge)

```
Du reviewer en gren i repoet danmarksadelsaarbog (et digitalt supplement til Danmarks Adels Aarbog:
Supabase/Postgres + React-web + React Native-mobil; persondata om levende og afdøde).

Arbejdstræ: <absolut worktree-sti>
Diff: git diff <merge-base-sha>..<head-sha>   (eller: git log -p <merge-base-sha>..<head-sha>)
Issue #<N>: <titel>
Acceptkriterier (fra planen):
<nummereret liste>
<Runde 2–3: forrige fundliste med løsning pr. fund. Efterprøv hver løsning, og se også frisk på resten.>

Regler:
- Kun læsning. Ingen commits, ingen ændrede filer, ingen push.
- Du må køre enkelte tests: `npm run test -w <workspace> -- <fil>`, `python3 tools/ci-lokalt/ci_lokalt.py --typecheck`
  og pytest på enkelte filer. Start ikke databaser, og kør ikke ci_lokalt.py uden --typecheck.
- Ingen kommando på ~/.private, heller ikke ls. Læs aldrig work_presens*/. Ingen find/grep -r fra / eller ~.
- Drop, slet eller omdøb ingen databaser eller filer. Ingen forbindelse til prod.
- Hvert fund skal være efterprøvet i koden. Skriv det ikke, hvis du ikke kan pege på linjen.

Svarformat, ét fund pr. blok, de alvorligste først:
  [vigtig|mindre] <fil>:<linje> — <defekten i én sætning>
  Scenarie: <konkret input eller tilstand → forkert resultat>
  Test der ville fange det: <testfil · hvad den skal påstå>
Er der ingen fund, så skriv "INGEN FUND" og de 3–5 ting, du specifikt har efterprøvet.
```

## Brief A: korrekthed og manglende tests

```
Fokus: korrekthed og testdækning.
1. Opfylder diffen hvert acceptkriterium? Tag dem ét ad gangen, og peg på koden og testen.
2. Logikfejl og kanttilfælde: tomme lister, null/undefined, fuzzy datoer (date_min/date_max), flere værdier,
   rækkefølge, fejlveje og dry-run-veje.
3. Tester testene adfærden? Ville de fejle uden ændringen? Er der påstande, der altid er sande, eller mocks, der
   skjuler det testede?
4. Manglende tests: hvilket kriterium eller kanttilfælde har ingen test?
5. Er alle fixtures, mocks og e2e-fixtures, der bygger en ændret type, et felt eller et RPC-svar, opdateret? Se
   også i web/e2e/**, */__mocks__/*, tests/fixtures/ og .mjs-filer. De typetjekkes ikke i CI.
6. Paritet mellem web og mobil: er logikken delt i packages/core, eller rettet begge steder? Fanger
   paritetstesten (packages/core/src/__tests__/paritet.test.ts) et nyt databasekald?
7. Datamodellens invarianter (CLAUDE.md):
   - Påstande overskrives aldrig.
   - person.visning_* og relation.ejerperiode_* skrives aldrig direkte.
   - Vocab-felter trækker på vocab.
```

## Brief B: privatliv, GDPR og sletning

```
Fokus: privatliv, GDPR og sletning. Levende personer kræver samtykke (person.levende), anon-nøglen er offentlig,
og robotter kalder …supabase.co/rest/v1 og /rpc direkte.
1. Kan en levende person eller dens data nå en anonym bruger eller en, der ikke er redaktør? Tjek:
   - RLS-politikker, views (security_invoker?) og SECURITY DEFINER-funktioner.
   - Feed, søgning, kort, billeder og Storage-stier.
   - OG-billeder og Vercel-funktioner (web/api).
   - Caches, mobilens lokale kopi (kun afdøde) og logs eller console.
2. Nye anon-grants eller public-funktioner?
   - Står de på verify-enheden c1's liste?
   - Er der en linje i docs/decisions.md?
   - Afgrænser anon-RPC'er input og output server-side (cardinality-loft, limit afvist med 22023)?
3. Sletning: dækker fuld personsletning (red_slet_person_helt og purge-inventaret) nye tabeller, kolonner,
   tekstfelter, Storage-objekter og change_event-snapshots? Ny private-tekstkolonne →
   person_purge_undtagelser? Ny tabel → creation_import_tabelklasse?
4. Overlever slettede eller tilbagetrukne oplysninger i en cache, en projektion (visning_*), et snapshot, en
   eksport eller i mobilens kopi?
5. Data i tests, fixtures, spec og PR-tekst: er eksemplerne opdigtede? Repoet er offentligt, så virkelige navne,
   datoer, id'er og adresser må ikke stå der.
6. Hemmeligheder: service_role, nøgler eller .env-indhold i web/, mobile/ eller i tests? Nye eksterne kilder uden
   for CSP i web/vercel.json?
```
