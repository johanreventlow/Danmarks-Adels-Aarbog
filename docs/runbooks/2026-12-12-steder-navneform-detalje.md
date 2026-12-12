# Prod-runbook for redaktørens navneformsdetalje (#602)

En redaktør kan rette eller fjerne en eksisterende detalje for alle begivenheder, der bruger navneformen. Databasen
husker valget med `detalje_redaktion`, også ved en fjernelse. Alle eksisterende former starter med markøren `false`.
»Ret« og »Fjern« kommer i opgave 13's web-PR, efter at databasedelen er i prod og DB-PR'en er merget.
[Design](../superpowers/specs/2026-12-12-steder-navneform-detalje-design.md)

## 1. Udgangspunkt og før-måling

- Prod har fase 3's SQL fra `7e712234`. De fire DB-filer er byte-ens med `7dec19d4` (PR #693). Fase 4 har
  siden ændret data. Brug derfor en frisk prod-kopi til generalprøven. [Prodloggen, afsnit 93–94](../database-current-state.md)
- Vent på grøn CI. Opgraderingstesten `tests/sql/test-steder-navneform-detalje-upgrade.sh` bruger `7e712234`
  som udgangspunkt og prøver stopvagterne med én syntetisk 7b-efterhash og én ugyldig før-side.
- Kør før-filen som læsemåling før DDL. Den kan køre på fase 3. Gem udskriften privat, og læs tallene før du går
  videre. [Før-filen](2026-12-12-steder-navneform-detalje-foer.sql)

```sh
psql -X -v ON_ERROR_STOP=1 -f docs/runbooks/2026-12-12-steder-navneform-detalje-foer.sql
```

| Måling | Fortsæt når |
|---|---|
| Hændelser på `place_navneform` pr. `op` | Antallene er gemt til efterkontrollen. |
| `foer_ugyldige_detaljer` og `efter_ugyldige_detaljer` | **Begge er 0.** En udfyldt detalje må aldrig være tom efter normalisering. En umarkeret detalje skal stå i formens ordlyd. Snapshots uden markørnøglen regnes som umarkerede. Ved et andet tal stopper filen med `STEDER_NAVNEFORM_DETALJE_FOER_SNAPSHOT` (`55000`) og begge tællinger. |
| `7b-efterhash på eksisterende navneformer` | **0.** Ellers stopper filen med `STEDER_NAVNEFORM_DETALJE_7B_HASH`. Den nye kolonne ændrer rækkens hash selv ved `false`. Vagten ser på den sidste logrække pr. batch og nøgle for hver eksisterende form, også efter et lukket vindue. |
| `navneformer_med_aabent_7b_vindue` | Notér tallet særskilt. Det viser åbne vinduer efter `private.kortred_7b_aaben` og erstatter ingen af nulkravene. |

Tæl først markerede former efter DDL. På fase 3 springer før-filen tællingen over, fordi kolonnen mangler.

## 2. Generalprøve på en frisk kopi

Brug en lokal restore med samme PostgreSQL-hovedversion som prod. Brug kopiens egen forbindelse, og kontrollér
værten og databasen før kørsel. Gem udskrifter og dump privat uden for checkoutet. Brug et rent checkout af det
commit, der skal prøves. Kør fra repo-roden og udtræk den sidste navngivne blok:

```sh
umask 077
laase=docs/runbooks/2026-12-12-steder-navneform-detalje-laase.sql
foer=docs/runbooks/2026-12-12-steder-navneform-detalje-foer.sql
eksklusiv=docs/runbooks/2026-12-12-steder-navneform-detalje-eksklusiv.sql
blok=$(mktemp)
awk '$0 == "-- BEGIN steder-navneform-detalje" { skriv = 1 }
     skriv { print }
     $0 == "-- END steder-navneform-detalje" { skriv = 0 }' db-migrations.sql > "$blok"
```

Kontrollér, at udtrækket har præcis ét matchende BEGIN/END-par, og gem commit og blokkens SHA-256 sammen med
SHA-256 for låsefilen, før-filen, eksklusiv-filen og fortrydelsesfilen. Kør kun dette udsnit i prod. Hele `db-migrations.sql` genkøres kun på isolerede
baser med grøn slutverify, før baserne tages i brug.

Kør før-filen som i trin 1. Kør derefter låsefilen, før-filen, eksklusiv-filen og blokken i **samme transaktion** med
denne kommando, både her og i trin 3. Efter timeouts tager låsefilen `daa-fortryd-slet` eksklusivt, så aktive
stedwritere kan afslutte før tabellåsene, og tager derefter `private.steder_struktur_laas()`. Tabellåsene spærrer
skrivning til navneformerne, ændringshistorikken og 7b-tabellerne, som før-filen læser, men læsere kan fortsætte under
målingen. `READ COMMITTED` gør, at målingen ser de transaktioner, der blev committet, før låsene blev taget. Først efter
før-filen opgraderer eksklusiv-filen `place_navneform` til `ACCESS EXCLUSIVE` med `NOWAIT`, da blokkens `ALTER TABLE`
ellers ville vente. En modstridende tabellås afbryder kørslen straks. Ved succes blokeres læsning af `place_navneform`
kun fra denne opgradering gennem DDL frem til commit.
[Låsefilen](2026-12-12-steder-navneform-detalje-laase.sql) · [Eksklusiv-filen](2026-12-12-steder-navneform-detalje-eksklusiv.sql)

```sh
psql -X -1 -v ON_ERROR_STOP=1 -f "$laase" -f "$foer" -f "$eksklusiv" -f "$blok"
```

Ved fejl fra en af stopvagterne i før-filen afbryder `ON_ERROR_STOP` transaktionen, før blokken køres.
Kontrollér begge nultal for ugyldige detaljer og 7b-nulvagten i kørslens udskrift. Kør `steder-navneform`-enheden
i `db-verify.sql` og tæl markerede former med `SELECT count(*) FROM public.place_navneform WHERE detalje_redaktion`.
Forvent grøn verify med `red_ret_navneform_detalje(bigint,text)`, 0 markerede og samme bogdetaljer og antal
navneformhændelser som før. Tjek også, at anon og et almindeligt medlem stadig kun ser detaljer ved synlige fakta,
og at ingen af rollerne kan læse den nye kolonne.

**Samtidighed og låsetid på kopien.** Kør deploykommandoen én gang mere på en ny kopi, mens to andre sessioner arbejder:
(a) en læser, der i en løkke kalder `SELECT count(*) FROM public.fact_steddetalje` som anon, og (b) en stedwriter, der
har en åben transaktion med `red_sammenlaeg_sted` på opdigtede prøvesteder. Forvent, at deployen venter på writeren
(eksklusiv `daa-fortryd-slet`) i stedet for at deadlocke, og at læseren kun står stille fra eksklusiv-filen til commit.
Mål den tid med `\timing` omkring eksklusiv-filen og blokken, og skriv tallet i generalprøvens udfald. En afbrydelse med
`55P03` (NOWAIT) eller `lock_timeout` er ufarlig: transaktionen ruller tilbage uden ændringer, og kommandoen kan køres
igen, når den modstridende lås er sluppet.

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
   alle tre `-f`-argumenter i rækkefølgen låsefil, før-fil og blok. Ved mistet forbindelse skal du afklare, om kolonnen
   og de nye definitioner er installeret, før du beslutter, om kørslen skal gentages.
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
DDL-fortryd tager de to advisory-låse i samme rækkefølge som deploy. Under datavagterne kan tabellerne stadig læses.
Først når begge vagter er passeret, forsøger filen `ACCESS EXCLUSIVE NOWAIT` på `place_navneform` og kører DDL.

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
