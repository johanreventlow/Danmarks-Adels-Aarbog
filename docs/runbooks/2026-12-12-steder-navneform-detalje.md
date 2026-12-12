# Prod-runbook for redaktørens navneformsdetalje (#602)

En redaktør kan rette eller fjerne en eksisterende detalje for alle begivenheder, der bruger navneformen. Databasen
husker valget med `detalje_redaktion`, også ved en fjernelse. Alle eksisterende former starter med markøren `false`.
»Ret« og »Fjern« kommer i opgave 13's web-PR, efter at databasedelen er i prod og DB-PR'en er merget.
[Design](../superpowers/specs/2026-12-12-steder-navneform-detalje-design.md)

## 1. Udgangspunkt og før-måling

- Prod har fase 3's SQL fra `7e712234`. De fire DB-filer er byte-ens med `7dec19d4` (PR #693). Fase 4 har
  siden ændret data. Brug derfor en frisk prod-kopi til generalprøven. [Prodloggen, afsnit 93–94](../database-current-state.md)
- Vent på grøn CI. Opgraderingstesten `tests/sql/test-steder-navneform-detalje-upgrade.sh` bruger `7e712234`
  som udgangspunkt og prøver blandt andet 7b-nulvagten med én syntetisk række med efterhash.
- Kør før-filen som læsemåling før DDL. Den kan køre på fase 3. Gem udskriften privat, og læs tallene før du går
  videre. [Før-filen](2026-12-12-steder-navneform-detalje-foer.sql)

```sh
psql -X -v ON_ERROR_STOP=1 -f docs/runbooks/2026-12-12-steder-navneform-detalje-foer.sql
```

| Måling | Fortsæt når |
|---|---|
| Hændelser på `place_navneform` pr. `op` | Antallene er gemt til efterkontrollen. |
| `foer_ugyldige_detaljer` og `efter_ugyldige_detaljer` | **Begge er 0.** En udfyldt bogdetalje må hverken være tom efter normalisering eller stå uden for formens ordlyd (`private.stedform_norm`). Stop ved et andet tal. |
| `7b-efterhash på eksisterende navneformer` | **0.** Ellers stopper filen med `STEDER_NAVNEFORM_DETALJE_7B_HASH`. Den nye kolonne ændrer rækkens hash selv ved `false`. Vagten ser på den sidste logrække pr. batch og nøgle for hver eksisterende form, også efter et lukket vindue. |
| `navneformer_med_aabent_7b_vindue` | Notér tallet særskilt. Det viser åbne vinduer efter `private.kortred_7b_aaben` og erstatter ingen af nulkravene. |

Tæl først markerede former efter DDL. På fase 3 springer før-filen tællingen over, fordi kolonnen mangler.

## 2. Generalprøve på en frisk kopi

Brug en lokal restore med samme PostgreSQL-hovedversion som prod. Brug kopiens egen forbindelse, og kontrollér
værten og databasen før kørsel. Gem udskrifter og dump privat uden for checkoutet. Brug et rent checkout af det
commit, der skal prøves. Kør fra repo-roden og udtræk den sidste navngivne blok:

```sh
umask 077
foer=docs/runbooks/2026-12-12-steder-navneform-detalje-foer.sql
blok=$(mktemp)
awk '$0 == "-- BEGIN steder-navneform-detalje" { skriv = 1 }
     skriv { print }
     $0 == "-- END steder-navneform-detalje" { skriv = 0 }' db-migrations.sql > "$blok"
```

Kontrollér, at udtrækket har præcis ét matchende BEGIN/END-par, og gem commit og blokkens SHA-256 sammen med
før- og fortrydelsesfilens SHA-256. Kør kun dette udsnit i prod. Hele `db-migrations.sql` genkøres kun på isolerede
baser med grøn slutverify, før baserne tages i brug.

Kør før-filen som i trin 1. Kør derefter før-filen og blokken i **samme transaktion** med denne kommando, både
her og i trin 3. Låsene spærrer skrivning til navneformerne og 7b's skrivelog fra målingen til commit. Hvis en
skriver allerede holder en modstridende lås, afbryder `NOWAIT` kørslen. `READ COMMITTED` gør, at målingen ser
det, der blev skrevet, før låsene blev taget.

```sh
psql -X -1 -v ON_ERROR_STOP=1 \
  -c 'SET TRANSACTION ISOLATION LEVEL READ COMMITTED' \
  -c 'LOCK TABLE public.place_navneform IN SHARE ROW EXCLUSIVE MODE NOWAIT' \
  -c 'LOCK TABLE private.creation_import_write IN SHARE MODE NOWAIT' \
  -f "$foer" -f "$blok"
```

Kontrollér begge nultal for ugyldige detaljer og 7b-nulvagten i kørslens udskrift. Kør `steder-navneform`-enheden
i `db-verify.sql` og tæl markerede former med `SELECT count(*) FROM public.place_navneform WHERE detalje_redaktion`.
Forvent grøn verify, 0 markerede og samme bogdetaljer og antal navneformhændelser som før. Tjek også, at anon og et
almindeligt medlem stadig kun ser detaljer ved synlige fakta, og at ingen af rollerne kan læse den nye kolonne.

Prøv DDL-fortryd straks på kopien som beskrevet nedenfor og kontrollér fase 3-kataloget og de bevarede data. Sæt
blokken på igen, og prøv redaktørens rettelse, fjernelse og fortryd på kopien med opdigtede prøverækker. Den
almindelige fortrydelse skal genskabe detaljen og markøren. DDL-fortryd skal nu afvise, også når den sidste
markering er fortrudt, fordi historikken stadig har nøglen. Gem udfaldet fra generalprøven til projektejeren.

## 3. Prod i projektejerens eget shell

1. Projektejeren giver ja til det commit og de filer, der er afprøvet. Hvis prod-kataloget eller SQL-grundlaget
   har flyttet sig fra generalprøven, skal forskellen afklares og generalprøven gentages på det nye grundlag.
2. Brug prods godkendte forbindelse fra projektejerens shell, og kontrollér projekt og database. Hold stedskrivninger
   og 7b-import på pause fra den nye før-måling til efterkontrollen, så snapshot-tallene holder og DDL-fortryd
   stadig kan bruges. Tag en frisk backup, gem den og kørselsudskriften privat, og notér backupens SHA-256.
3. Gentag før-målingen i trin 1. Fortsæt kun med 0 ugyldige detaljer i **begge** snapshotsider og **0** i
   7b-nulvagten. Kontrollér filernes SHA-256 mod generalprøven, og kør samme `psql -1`-kommando fra trin 2 med
   begge `-f`-argumenter i rækkefølgen før-fil og blok. Separate transaktioner ville give 7b mulighed for at skrive
   mellem måling og DDL. Ved mistet forbindelse skal du afklare, om kolonnen og de nye definitioner er installeret,
   før du beslutter, om kørslen skal gentages.
4. Gentag de læsende efterkontroller fra generalprøven. Blokken beder selv PostgREST om at genindlæse kataloget.
   Kør Supabase `get_advisors` for security og performance. Gennemgå nye fund, især rettighederne til
   `red_ret_navneform_detalje`, hvor kun `authenticated` skal have klient-EXECUTE og selve writeren kræver redaktion.
   Gem verify, tællinger og advisor-udfald sammen med commit og backupens SHA-256 i prodloggen.
5. Når efterkontrollen er godkendt, kan DB-PR'en merges. Redaktørens første brug er at ensrette de to par fra
   fase 4. Web følger i opgave 13's web-PR.

## DDL-fortryd

DDL-fortryd kan i praksis kun bruges lige efter deploy. Ethvert navneformkald, der ændrer en navneform efter
deploy, skriver snapshots med `detalje_redaktion`, også ved `false`. Historikvagten afviser det bevidst, fordi
fase 3 ikke kan genskabe den historik. Markeringer og snapshots kontrolleres hver for sig.

Kør kun på projektejerens ja, mens skrivningerne stadig er på pause, og kontrollér først, at ingen senere DDL
har ændret definitionerne. Filen genskaber fase 3's versioner fra `7e712234`.

```sh
psql -X -1 -v ON_ERROR_STOP=1 \
  -f docs/runbooks/2026-12-12-steder-navneform-detalje-ddl-fortryd.sql
```

Ved afvisning rulles hele forsøget tilbage. Brug `red_fortryd_change_set` til at fortryde en redaktørrettelse,
også efter at DDL-fortryd er lukket. Efter vellykket DDL-fortryd skal fase 3-kataloget og data være tilbage,
og nutidens `steder-navneform`-verify skal igen melde, at markørkolonnen mangler.

## Kendte rester

- Fortryd kan generelt overse en senere ændring frem og tilbage til samme værdi (A→B→A).
- Fortryd kan også overse turen frem og tilbage, når den sletter en række, der blev indsat som markeret
  (INSERT-invers). Det er latent, da ingen writer indsætter markerede rækker.
- Opslaget efter en nyere ændring kan tage længere tid uden indeks på `change_event(tabel,row_pk)`. Det kører
  kun i den sjældne gren, hvor fortryd vil fjerne markeringen (`true` → `false`).
