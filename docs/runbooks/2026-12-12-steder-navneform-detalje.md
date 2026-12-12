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
| `navneformer_med_detalje` og `detalje_md5` | Gemt til efterkontrollen. Efter DDL skal begge være uændrede (ingen detalje må ændres af deployen). |
| `foer_ugyldige_detaljer` og `efter_ugyldige_detaljer` | **Begge er 0.** En udfyldt detalje må aldrig være tom efter normalisering. En umarkeret detalje skal stå i formens ordlyd. Snapshots uden markørnøglen regnes som umarkerede. Ved et andet tal stopper filen med `STEDER_NAVNEFORM_DETALJE_FOER_SNAPSHOT` (`55000`) og begge tællinger. |
| `7b-efterhash på eksisterende navneformer` | **0.** Ellers stopper filen med `STEDER_NAVNEFORM_DETALJE_7B_HASH`. Den nye kolonne ændrer rækkens hash selv ved `false`. Vagten ser på den sidste logrække pr. batch og nøgle for hver eksisterende form, også efter et lukket vindue. |
| `navneformer_med_aabent_7b_vindue` | Notér tallet særskilt. Det viser åbne vinduer efter `private.kortred_7b_aaben` og erstatter ingen af nulkravene. |

Tæl først markerede former efter DDL. På fase 3 springer før-filen tællingen over, fordi kolonnen mangler.

**Stop, ikke nyt forsøg:** er en af snapshotsiderne eller 7b-nulvagten ikke 0, stopper ceremonien her. Det kræver en
ny afklaring og beslutning (fx en 7b-finalize siden generalprøven), ikke at kommandoen køres igen.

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
SHA-256 for låsefilen, før-filen, eksklusiv-filen og fortrydelsesfilen:

```sh
grep -c '^-- BEGIN steder-navneform-detalje$' "$blok"   # forvent 1
grep -c '^-- END steder-navneform-detalje$' "$blok"     # forvent 1
git rev-parse HEAD
shasum -a 256 "$blok" "$laase" "$foer" "$eksklusiv" docs/runbooks/2026-12-12-steder-navneform-detalje-ddl-fortryd.sql
```

Kør kun dette udsnit i prod. Hele `db-migrations.sql` genkøres kun på isolerede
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
Kontrollér begge nultal for ugyldige detaljer og 7b-nulvagten i kørslens udskrift. Kør derefter efterkontrollen:

```sh
psql -X -v ON_ERROR_STOP=1 -f "$foer"                    # navneformer_med_detalje + detalje_md5 = som før; »Markerede navneformer: 0«
awk '$0=="-- BEGIN-VERIFY steder-navneform"{p=1} p{print} $0=="-- END-VERIFY steder-navneform"{p=0}' db-verify.sql > "$blok.verify"
psql -X -v ON_ERROR_STOP=1 -f "$blok.verify"             # »OK: steder-navneform«; kræver red_ret_navneform_detalje(bigint,text)
psql -X -c "SET ROLE anon; SELECT detalje_redaktion FROM public.place_navneform LIMIT 1;"           # forvent 42501
psql -X -c "SET ROLE authenticated; SELECT detalje_redaktion FROM public.place_navneform LIMIT 1;"  # forvent 42501
psql -X -c "SET ROLE anon; SELECT count(*) FROM public.fact_steddetalje;"                          # samme tal som før DDL (kør den også før deploy)
```

Forvent også samme antal navneformhændelser pr. `op` som før. Kør kun verify-enheden på prod og på prod-kopier: hele
`db-verify.sql` stopper på kendte prod-afvigelser, der ikke kommer fra repo'et (`service_role` på
`red_ret_ocr_paastand` med `EVIDENCE_PUBLIC_RED_ACL_DRIFT`, og prods standardrettigheder for funktioner med
`EVIDENCE_PUBLIC_RED_DEFAULT_ACL_ANON_OPEN`). Hele verify er dækket af CI på et frisk skema.

**Samtidighed og låsetid på kopien.** Kør deploykommandoen én gang mere på en ny kopi, mens to andre sessioner arbejder:
(a) en læser, der i en løkke kalder `SELECT count(*) FROM public.fact_steddetalje` som anon, og (b) en stedwriter, der
har en åben transaktion med `red_sammenlaeg_sted` på opdigtede prøvesteder. Forvent:

- Mens writerens transaktion er åben: deployen afbryder efter ca. 2 sekunder med `55P03` (`lock_timeout` på
  `daa-fortryd-slet`), **ikke** `40P01` (deadlock). Writeren påvirkes ikke.
- Efter writerens `COMMIT`: samme kommando lykkes.
- Læseren står kun stille fra eksklusiv-filen til commit. Mål den tid med denne variant af kommandoen:

```sh
psql -X -1 -v ON_ERROR_STOP=1 -f "$laase" -f "$foer" -c '\timing on' -f "$eksklusiv" -f "$blok"
```

Læg tiderne for eksklusiv-filen og blokkens sætninger sammen, og skriv tallet i generalprøvens udfald. **Under 1 sekund:
fortsæt. 3 sekunder eller mere: stop**, for anons kald har en statement-timeout på 3 sekunder og ville fejle. Ind
imellem: forelæg tallet for projektejeren.

Prøv DDL-fortryd straks på kopien som beskrevet nedenfor og kontrollér fase 3-kataloget og de bevarede data. Sæt
blokken på igen, og prøv redaktørens rettelse, fjernelse og fortryd på kopien med opdigtede prøverækker. Den
almindelige fortrydelse skal genskabe detaljen og markøren. DDL-fortryd skal nu afvise, også når den sidste
markering er fortrudt, fordi historikken stadig har nøglen. Gem udfaldet fra generalprøven til projektejeren.

## 3. Prod i projektejerens eget shell

1. Projektejeren giver ja til det commit og de filer, der er afprøvet. Hvis prod-kataloget eller SQL-grundlaget
   har flyttet sig fra generalprøven, skal forskellen afklares og generalprøven gentages på det nye grundlag.
2. Brug prods godkendte forbindelse fra projektejerens shell, og kontrollér projekt og database. Hold **al
   redigering** og 7b-import på pause fra den nye før-måling til efterkontrollen: låsen på `change_event` stopper
   alle redaktionens writere, ikke kun stedwriterne, og pausen holder snapshot-tallene stabile, så DDL-fortryd
   stadig kan bruges. Tag en frisk backup, gem den og kørselsudskriften privat, og notér backupens SHA-256.
3. I prods shell, fra repo-roden på det godkendte commit: gentag udtræk og variabler fra trin 2 (blokken
   `umask 077 … > "$blok"`) og SHA-256-kommandoerne, og kontrollér tallene mod generalprøven. Gentag før-målingen i
   trin 1 (også anon-tallet for `fact_steddetalje`). Fortsæt kun med 0 ugyldige detaljer i **begge** snapshotsider
   og **0** i 7b-nulvagten; ellers stop (se trin 1). Kør derefter præcis den testede kommando med fire filer:

   ```sh
   psql -X -1 -v ON_ERROR_STOP=1 -f "$laase" -f "$foer" -f "$eksklusiv" -f "$blok"
   ```

   - **`55P03`** (`lock_timeout` eller NOWAIT) eller **`57014`** (`statement_timeout`): ufarligt; transaktionen er
     rullet tilbage uden ændringer. Find den, der holder låsen, og kør kommandoen igen, når den er sluppet:

     ```sql
     SELECT a.pid, a.usename, a.application_name, a.state, l.mode, a.query_start, left(a.query, 80)
       FROM pg_locks l JOIN pg_stat_activity a ON a.pid = l.pid
      WHERE l.granted AND (l.relation = 'public.place_navneform'::regclass OR l.locktype = 'advisory')
        AND a.pid <> pg_backend_pid();
     ```

     Gentager det sig, fx på grund af autovacuum eller en enkelt læser, så vent et øjeblik og prøv igen.
   - **Mistet forbindelse:** afklar først, om blokken nåede at committe, før du beslutter, om kørslen skal gentages:

     ```sql
     SELECT to_regprocedure('public.red_ret_navneform_detalje(bigint,text)') IS NOT NULL AS writer_findes,
            EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid = 'public.place_navneform'::regclass
                      AND attname = 'detalje_redaktion' AND NOT attisdropped) AS kolonne_findes;
     ```

     Begge `true`: gå til efterkontrollen. Begge `false`: kør kommandoen igen. Blandet: stop og afklar (bør ikke
     kunne ske, da alt er én transaktion).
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
har ændret definitionerne. Filen genskaber fase 3's versioner fra `7e712234`. Kør før-filen først og kræv
**0** i 7b-nulvagten: fortryd-filen hverken låser eller kontrollerer 7b-tabellerne, og når kolonnen fjernes, ændres
rækkernes hash igen.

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
