# Hastighed trin 2: adgangsreglen (R38-26, #397 Y6)

Del af #622. Bygger oven på trin 1 (#825), men deler ingen kode med det.

## Problemet

Hver række, en gæst læser i fakta, forhold, fortællinger, noter og kildehenvisninger, vurderes af `entitet_offentlig`, som kalder
`person_offentlig`, som kalder `person_gruppe_skjult`. De to første var `language sql`. En SQL-funktion med `SECURITY DEFINER` kan ikke
foldes ind i forespørgslen, og når den kaldes inde fra en anden funktion, lægger databasen en ny plan for den ved hvert kald. Det kostede
mere end selve opslaget. `person_gruppe_skjult` blev af samme grund skrevet i plpgsql 21/11 (#415).

## Valget

`person_offentlig`, `family_offentlig` og `entitet_offentlig` bliver plpgsql. Betingelserne er ordret de samme, og navn, argumenter,
ejerret, `search_path` og adgang er uændret. Politikkerne røres ikke.

**Fravalgt:**
- **En gemt kolonne »offentlig« på personen:** hurtigere, men en ny kopi af reglen, som skal holdes ajour af triggere. En glemt trigger
  ville vise en nulevende. Prisen er for høj, så længe den enkle ændring rækker.
- **Politikker, der slår op i en samlet liste over offentlige personer:** ændrer de 20 politikker, der kalder reglerne, og dermed langt flere
  steder, der kan gå galt.
- **Ændring af `media_synlig_anon`:** få billeder, ikke målt som et problem.

## Målt

Lokalt på opdigtede data, skiftevis gammel og ny regel, median. En kopi af produktionen blev fravalgt, fordi den rummer nulevende.
Opslagene er dem, web sender som gæst.

| Opslag | 1.200 personer (5 runder) | 20.000 personer (3 runder) |
|---|---|---|
| Ejerforhold person til gods | 55 → 19 ms | 127 → 39 ms |
| Påstande bag 200 fakta | 275 → 137 ms | 43 → 17 ms |
| Kilder til 200 påstande | 23 → 7 ms | 37 → 16 ms |
| Konklusioner bag 200 fakta | 358 → 107 ms | 21 → 10 ms |
| Fakta af én type | 55 → 19 ms | 95 → 37 ms |
| Fakta om én person | 2,5 → 1,4 ms | 6 → 2 ms |
| Fortællinger om én person | 5 → 2 ms | 8 → 4 ms |
| Familiemedlemmer, 1.000 rækker | 21 → 20 ms | 63 → 35 ms (støj) |

Gevinsten er 2-3 gange for de tabeller, der går gennem `entitet_offentlig`. Familiemedlemmer og selve personlisten kalder kun
`person_offentlig` direkte fra politikken og bliver ikke hurtigere (reviewets måling af alle 20.000 personer: 956 → 809 ms).
Opslagene bag 200 fakta er langsommere i den lille base, fordi databasen dér vælger at vurdere alle fakta på én gang.

**Det løser den ikke:** et bredt opslag uden filter i kildehenvisningerne vurderer stadig alle fakta og forhold først (20.000 personer:
75 → 16 sekunder, én kørsel). Web sender ikke det opslag, men trin 4 må ikke indføre det.

## Bevis for uændret synlighed

`tests/sql/test-adgangsregel-622-upgrade.sh` bygger prods SQL, lægger opdigtede data i (levende, ukendt, privat, kladde, samme person på
tværs af udgaver, familier uden medlemmer og med usikre led, billeder af skjulte, ukendte typer, NULL) og sammenligner 14 tabeller for
gæst og medlem før og efter blokkene: hele rækken i 12 af dem, id'erne i `media` og `story`, som har adgang pr. kolonne. Vagten
`adgangsregel-622` i `db-verify.sql` låser sproget og kalder de tre regler.

## Udrulning

Runbook: [2026-12-22-adgangsregel-622-ddl](../../runbooks/2026-12-22-adgangsregel-622-ddl.md). Scriptet kører punkt 3 og stopper ved den
mindste forskel i, hvad en gæst ser.

1. Backup uden for repoet og projektejerens ja.
2. Læsende kontrol: krop, ejer, adgang og indstillinger for de tre funktioner i prod er de samme som i main.
3. I én transaktion: de tre DO-blokke `adgangsregel_622_person`, `review37_s3_tom_familie` og `adgangsregel_622_entitet` fra `db-rls.sql`,
   derefter verify-enheden. plpgsql slår først tabeller og funktioner op ved kaldet, så enheden kalder reglerne, før ændringen gemmes.
   Antal synlige rækker for en gæst tælles før og efter og skal være ens. Blokkene tager ingen lås på læsernes tabeller.
4. Tilbagerulning: de tre funktioner fra main før denne PR. Verify-enheden `adgangsregel-622` er derefter rød, og det er rigtigt.
