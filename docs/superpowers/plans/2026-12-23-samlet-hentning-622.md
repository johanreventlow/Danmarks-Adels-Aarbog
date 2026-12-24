# Plan: hele slægten i få, kompakte kald (#622 trin 4, del C)

Design: `docs/superpowers/specs/2026-12-23-samlet-hentning-622-design.md`. Tre PR'er: database, web, mobil. Hver opgave er én commit.

## Aftalen mellem database og klient

`public_slaegt_personer()` → `{version: 1, personer: [...]}`. Kolonner: `id, visning_navn, visning_fuldt_navn, visning_foedt, visning_doed, visning_floruit,
visning_titel, koen, privat, levende`, sorteret på `id`.

`public_slaegt_familier()` → `{version: 1, familiemedlemmer, samme_som, postmarkeringer, skilsmisser, foedenavne, adelsnavne, foraeldre_ukendt}`:

| Felt | Rækker | Orden |
|---|---|---|
| `familiemedlemmer` | `family_id, person_id, rolle, ordinal, konfidens` | `family_id, person_id, rolle` |
| `samme_som` | `alias, canonical`; kun person → person med afklaret konklusion | relationens `id` |
| `postmarkeringer` | `subjekt_id, objekt_id, rolle`; `henviser_til`, `fejlpost_af` | relationens `id` |
| `skilsmisser`, `foedenavne`, `adelsnavne` | `{fakta, konklusioner, paastande}`, præcis som i `public_person_kreds` | `id` |
| `foraeldre_ukendt` | samme tre lister, og `henvisninger`: `assertion_id, citat_tekst, source_id, side_trykt, source: {udgave, titel} eller null` | `id` |

Tomme lister er `[]`, aldrig `null`. Nye felter er tilføjelser; alt andet kræver et nyt funktionsnavn.

## PR 1: databasen (gren `feat/622-slaegt-samlet-db`)

### 1. Funktionerne, i `schema.sql` lige efter `public_person_kreds` og ens i blokken `slaegt-samlet-622` i `db-migrations.sql`

```sql
CREATE OR REPLACE FUNCTION public.public_slaegt_personer()
RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $$
  SELECT jsonb_build_object('version',1,'personer',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.id),'[]') FROM (
    SELECT p.id,p.visning_navn,p.visning_fuldt_navn,p.visning_foedt,p.visning_doed,p.visning_floruit,p.visning_titel,p.koen,p.privat,p.levende
      FROM public.person p) x))
$$;

CREATE OR REPLACE FUNCTION public.public_slaegt_familier()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=pg_catalog SET plan_cache_mode=force_generic_plan AS $$
DECLARE
  v_art text; v_fakta jsonb; v_konklusioner jsonb; v_fakta_ids bigint[]; v_paastand_ids bigint[]; v_evidens jsonb:='{}';
BEGIN
  -- Fakta → afklaret konklusion → valgt påstand, som i public_person_kreds.
  FOREACH v_art IN ARRAY ARRAY['skilsmisser','foedenavne','adelsnavne','foraeldre_ukendt'] LOOP
    SELECT array_agg(f.id),jsonb_agg(jsonb_build_object('id',f.id,'subjekt_id',f.subjekt_id) ORDER BY f.id) INTO v_fakta_ids,v_fakta
      FROM public.fact f
     WHERE f.subjekt_type=CASE v_art WHEN 'skilsmisser' THEN 'family' WHEN 'adelsnavne' THEN 'lineage' ELSE 'person' END
       AND f.faktatype=CASE v_art WHEN 'skilsmisser' THEN 'skilsmisse' WHEN 'foedenavne' THEN 'fødenavn' WHEN 'adelsnavne' THEN 'adelsnavn'
                                  ELSE 'forældre_ukendt' END;
    SELECT array_agg(c.valgt_assertion_id),
           jsonb_agg(jsonb_build_object('target_id',c.target_id,'valgt_assertion_id',c.valgt_assertion_id)
                     ||CASE v_art WHEN 'skilsmisser' THEN jsonb_build_object('status',c.status) ELSE '{}' END ORDER BY c.id)
      INTO v_paastand_ids,v_konklusioner
      FROM public.conclusion c WHERE c.target_type='fact' AND c.status='afklaret' AND c.target_id=ANY(v_fakta_ids);
    v_evidens:=v_evidens||jsonb_build_object(v_art,jsonb_build_object(
      'fakta',coalesce(v_fakta,'[]'),'konklusioner',coalesce(v_konklusioner,'[]'),
      'paastande',(SELECT coalesce(jsonb_agg(CASE v_art
             WHEN 'skilsmisser' THEN jsonb_build_object('id',a.id,'date_min',a.date_min,'date_max',a.date_max)
             ELSE jsonb_build_object('id',a.id,'vaerdi_tekst',a.vaerdi_tekst) END ORDER BY a.id),'[]')
           FROM public.assertion a WHERE a.id=ANY(v_paastand_ids)))
      ||CASE v_art WHEN 'foraeldre_ukendt' THEN jsonb_build_object('henvisninger',(SELECT coalesce(jsonb_agg(jsonb_build_object(
             'assertion_id',t.assertion_id,'citat_tekst',t.citat_tekst,'source_id',t.source_id,'side_trykt',public.side_trykt(t),
             'source',(SELECT jsonb_build_object('udgave',s.udgave,'titel',s.titel) FROM public.source s WHERE s.id=t.source_id)) ORDER BY t.id),'[]')
           FROM public.citation t WHERE t.assertion_id=ANY(v_paastand_ids))) ELSE '{}' END);
  END LOOP;
  RETURN jsonb_build_object(
    'version',1,
    'familiemedlemmer',(SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.family_id,x.person_id,x.rolle),'[]') FROM (
        SELECT m.family_id,m.person_id,m.rolle,m.ordinal,m.konfidens FROM public.family_member m) x),
    'samme_som',(SELECT coalesce(jsonb_agg(jsonb_build_object('alias',r.subjekt_id,'canonical',r.objekt_id) ORDER BY r.id),'[]')
        FROM public.relation r WHERE r.rolle='samme_som' AND r.subjekt_type='person' AND r.objekt_type='person'
         AND EXISTS (SELECT 1 FROM public.conclusion c WHERE c.target_type='relation' AND c.target_id=r.id AND c.status='afklaret')),
    'postmarkeringer',(SELECT coalesce(jsonb_agg(jsonb_build_object('subjekt_id',r.subjekt_id,'objekt_id',r.objekt_id,'rolle',r.rolle) ORDER BY r.id),'[]')
        FROM public.relation r WHERE r.subjekt_type='person' AND r.objekt_type='person' AND r.rolle IN ('henviser_til','fejlpost_af'))
  )||v_evidens;
END $$;
REVOKE ALL ON FUNCTION public.public_slaegt_personer(),public.public_slaegt_familier() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.public_slaegt_personer(),public.public_slaegt_familier() TO anon,authenticated;
```

Blokken slutter med `NOTIFY pgrst, 'reload schema';` som forbilledet.

`force_generic_plan`: ellers skriver plpgsql id-listen ind i planen ved de første kald på en forbindelse, og databasen gennemgår hele `fact` med
synlighedsreglen på hver række. Målt i planreviewet ved 20.000 personer og 9.000 fødenavne: 6,6 s første gang mod 2,0 s med indstillingen. De 9.000 er langt flere end ventet:
prod har 108 (23/12), altså ca. 1.100 ved ti gange så mange personer. Den byggede funktion er målt til 0,10 s ved 2.000 personer og 397 fødenavne og 0,74 s
ved 20.000 og 3.961, begge første kald på en ny forbindelse.

### 2. Indholdstesten, i `tests/sql/test-person-kreds-622.sh`

- Udvid `pk.fuld()` med `foraeldre_ukendt` (tabelvejen: fakta → konklusioner → påstande → henvisninger med `source`).
- Udvid testdata (`tests/sql/fixtures/person-kreds-622-data.sql`) med: »forældre ukendt« på en synlig, en levende og en privat person, én uden
  afklaret konklusion, og én henvisning uden `source_id`. Mindst ét sæt fakta, konklusioner og påstande indsættes i omvendt id-orden, ellers prøves
  rækkefølgen ikke.
- For gæst, medlem og redaktør, i begge baser: svarene fra de to funktioner er **lig** `pk.fuld()` for deres felter, også i rækkefølge.
- For gæst og medlem: ingen skjult person i personfelterne (`personer.id`, `familiemedlemmer.person_id`, `samme_som`, `postmarkeringer`, og
  `subjekt_id` i `foedenavne.fakta` og `foraeldre_ukendt.fakta`). Ikke »noget sted i svaret«: familier og fakta har egne nummerserier med de samme tal.
- `tests/fixtures/person-kreds-622.json` skrives på ny med `--skriv` i samme commit, fordi `pk.fuld()` udvides.
- Mutationsprøve i hånden, noteret i PR'en: fjern ét filter og ét `ORDER BY` ad gangen, og se testen blive rød.

### 3. Verify-enheden `slaegt-samlet-622` i `db-verify.sql`

Begge findes, er `STABLE`, `SECURITY INVOKER`, `search_path=pg_catalog` (og `public_slaegt_familier` også
`plan_cache_mode=force_generic_plan`), kan kaldes af `anon` og `authenticated` og ingen andre, og kroppene nævner hverken
`private.`, `_offentlig`, `current_rolle` eller `narrative`. Som gæst: antal personer og familierækker er lig tabellernes, og `version` er 1.
Listen `c1` (S9) får de to navne. Kredsens regel mod `citation` røres ikke.

### 4. Opgraderingstesten `tests/sql/test-slaegt-samlet-622-upgrade.sh`

Som `test-person-kreds-622-upgrade.sh`, fra prods SQL-commit (main efter #864): rød før blokken, grøn efter, `schema.sql` = blokken, kataloget ændres kun
med to funktioner, to gange ændrer intet, hele `db-migrations.sql` + `db-rls.sql` oveni ændrer intet. Ind i `ci.yml` og `tests/ikke-i-ci.txt` som sidst.

### 5. Prod-script og runbook

`tools/slaegt-samlet-622-ddl/` og `docs/runbooks/2026-12-23-slaegt-samlet-622-ddl.md`, bygget over `tools/person-kreds-622-ddl/`: backup, generalprøve på
lokal kopi, blok, kontrol, fortryd. Hver funktions **første kald i en ny session** måles som gæst, både i generalprøven og efter udrulningen; **over 1,5 s
er en fejl**. Målingen må ikke ligge i samme session som verify-enheden, der allerede har kaldt funktionerne.

### 6. Beslutning

`docs/decisions.md`: gæster må kalde de to funktioner, fordi de giver de samme rækker som tabellerne; ingen parametre at begrænse, og svaret er altid det samme
udsnit; lukkes sammen med tabellerne, når web og app kommer bag betaling.

**Porte:** `run-tests.R` (opgørelsen over funktioner med faste id'er kan kræve en linje), de fire PostgreSQL-jobs lokalt, Opus-review af PR'en. Prod kræver
projektejerens ja, manuel backup og grøn CI, og kommer før merge. SQL til main venter, til #864 er merget. Dens
`test-import-maaling-upgrade.sh` og `test-person-kreds-622-upgrade.sh` kører fuld verify på ældre baser og kan blive røde, når `c1` kræver de nye funktioner.
Prøv begge; den, der kun beviser en ændring, som allerede er i prod, pensioneres i `tests/ikke-i-ci.txt`, som sidst.

## PR 2: webben (gren `feat/622-slaegt-samlet-web`, oven på PR 1)

1. **Flyt tabelvejen** fra `loadModel` til `web/src/data/slaegtTabeller.ts` uden at ændre den: `hentSlaegtFraTabeller({ collapse }): Promise<{ raekker, ufuldstaendig }>`
   (`collapse: false` henter stadig ikke `samme_som`).
   De små tabeller og koordinaterne bliver i `loadModel`. `kredsKolonner.test.ts` prøver begge filer og får fire opslag mere (»forældre
   ukendt«: fakta, konklusioner, påstande, henvisninger). Ingen adfærd ændres; alle tests er grønne.
2. **`web/src/data/slaegtSamlet.ts`**: `hentSlaegtSamlet(sb)` kalder de to funktioner samtidig. Udfald:
   - begge svar har `version` 1 → rækkerne;
   - `PGRST202`/`42883` eller ukendt version (også `[]` og `null`) på én af dem → `null` straks, og `loadModel` henter tabelfilen med `import()`;
   - anden fejl → ét genforsøg efter 500 ms af det kald, der fejlede, og derefter afvises `loadModel`.
   Test hvert udfald, også at tabelfilen ikke hentes ved 57014.
3. **`loadModel`** bruger 2 og ellers 1. `collapse: false` giver `sammeSom: []`. `modelRaekker` deles med kredsen, men ikke uændret: `boern` udelades
   (det nye svar har ikke `er_barn`; `bygModel` regner det ud af familierne), og `foraeldre_ukendt` oversættes til `facts/conclusions/assertions/citations`.
   Test: `bygModel` på de to veje giver samme model på `tests/fixtures/person-kreds-622.json`, også »Unavngivet barn« og ringene for ukendte forældre.
4. **Tests omkring:** `RPCER` i `paritet.test.ts` (`web('mobilen følger i egen PR (#622)')`), `web/e2e/fixtures.ts` svarer på de to kald ud fra de samme
   testdata, og `mockRedaktion` ud af `mock.tabeller`. Alle browsertests, der henter hele modellen, skal bruge den nye vej; svarer en test `[]`, går den tavst
   gennem tilbagefaldet. Gennemgå `laeseflade`, `laeserens-veje`, `person-facts`, `router-historik`, `tilgaengelighed`, `web-rest`, `feed`, `kort-fejler`,
   `steder-detalje`, `personvaelger`, `estates`. Også `attrapBase.ts`, `facitKreds.ts` og `modelGenforsoeg.test.ts` skal kende kaldene. Funktionsnavnene står
   som tekst i `.rpc('…')`, ellers ser paritetstesten dem ikke. Ny browsertest: ny vej, »funktionen mangler«, og 500 → fejlskærm og »Prøv igen«.
5. **Mål** med `klar.cjs` og på en prøveudgave (`preview/`), når funktionerne er i prod. Tallene i PR'en.

**Porte:** web-, core- og feed-tests, `tsc`, lint, byggetesten på et **frisk** byg (højst 185 kB), e2e lokalt, uafhængigt review af hele grenen.

## PR 3: mobilen

Egen plan, når PR 2 er i drift og målt.

## Bagefter

Status i #622: tal, tilbagefaldets udløb (30 dage efter prod), og grænsen for næste skridt (5.000 personer eller 4 s) med måden at måle på.
