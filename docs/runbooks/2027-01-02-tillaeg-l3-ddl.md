# Skriveren til godser og embeder (7b L3): udrulning og import i prod

**Ikke kørt i prod endnu.**

Vejledningen har fire dele, og de to første kræver hver sit ja fra projektejeren:

1. [Databaseændringen](#del-1-databaseændringen): blokken `tillaeg-l3`. Ingen oplysninger om personer, godser eller embeder ændres.
2. [Importen af L3](#del-2-importen-af-l3): de 105 godkendte oplysninger skrives. Det giver 109 forhold, 19 nye godser og 34 nye organisationer på 29 personer.
3. [Når noget går galt](#del-3-når-noget-går-galt).
4. [Redaktørens regler, mens importen kan fortrydes](#del-4-redaktørens-regler-i-de-14-dage).

Kør én kommando ad gangen fra mappens rod. Programmerne viser kun tal, OK-linjer og koder, og dem må du gerne dele. **Del aldrig filerne i `~/.private/` eller i importens mappe;** de kan
rumme bogens ord og oplysninger om nulevende.

## Er andre i vejen?

Kør dette før og efter hver af de to første dele, i Supabases SQL-editor eller som en fil med `psql -f` i vinduet **Prod** (2.3 trin 3). I del 1 er det nok at læse de to tal, `--foer` og `--efter` skriver. Det læser kun:

```sql
SELECT pid, application_name, state, round(extract(epoch FROM clock_timestamp() - xact_start) / 60) AS minutter
  FROM pg_stat_activity
 WHERE datname = current_database() AND pid <> pg_backend_pid()
   AND (state LIKE 'idle in transaction%' OR application_name ILIKE '%dump%' OR state = 'active' AND query ILIKE 'COPY %TO stdout%')
 ORDER BY xact_start;
```

Svaret skal være tomt. Ellers:

- **En backup er i gang** (`pg_dump` eller en `COPY`): vent, til den er færdig.
- **`idle in transaction` med mange minutter:** en forbindelse er glemt. En sikkerhedskopi, der fejler eller afbrydes, kan efterlade sådan en, og den bliver ikke lukket af sig selv.
  Den kan holde på en tabel, så alle andre venter. Spørg de andre sessioner, om den er deres. Den lukkes kun efter projektejerens ja.

`--foer` og `--efter` tæller de samme to ting og skriver `BEMÆRK L3_ANDRE`, når der er nogen. Før-kontrollen stopper selv (`L3_FOER_OPTAGET`), når en af dem har holdt netop reglernes
tabel i over 10 sekunder.

---

# Del 1: Databaseændringen

Blokken ændrer tolv funktioner, tilføjer ti og lægger syv regler ind (godser, køb, udnævnelser, embeder, hofembeder, rang og militær tjeneste). Rækkefølgen er database først, merge bagefter.

**Det mærker gæster:** hjemmesiden virker hele tiden. I et kort øjeblik venter opslag af personfakta, fordi reglernes tabel er låst.

| Målt lokalt på en base med 30.000 bindinger | Tid |
|---|---|
| Låsen ved udrulningen, med kontrollen | 6,6-7,7 millisekunder |
| Låsen ved tilbagerulningen | 44-51 millisekunder |
| Opslag af fakta for 200 personer, før og efter | 16,0 og 16,0 millisekunder (ingen forskel ud over støj) |

Tiden svinger med, hvad maskinen ellers laver: i kørescriptets egen prøve holdt udrulningen låsen 22 millisekunder den ene gang og 107 den anden, og tilbagerulningen 59 og 153.

Selve kontrollen af 8.000 bindinger gik fra 325 til 333 millisekunder for dem, der gælder, og fra 201 til 254 for dem, der ikke gør. Det sidste er 26 % mere og over planens grænse på 10 %. Det er 53 millisekunder for 8.000 kontroller, og opslaget af fakta bliver ikke langsommere (tabellen). Derfor er det accepteret.

**Tallene kan ikke omregnes til prod.** Den forrige blok af samme slags (L2) holdt låsen 86 millisekunder i prod og under 20 lokalt. Et skøn er derfor 0,1 til 0,3 sekund, men det er et skøn.
Det sikre er grænserne: kan scriptet ikke få låsen inden for 0,3 sekund, giver det op, lader gæsterne komme til og prøver igen, højst 10 gange. Hver sætning under låsen stoppes efter
1 sekund, og så er intet ændret. Generalprøven stopper, hvis låsen varer over 1 sekund, eller opslaget bliver over 10 % langsommere.

**Det mærker redaktøren:** ingenting, før importen i del 2 er kørt. Gem ikke i Redaktionen, mens del 1 kører.

## 1.1 Før du begynder

1. **Varsl alle sessioner, der arbejder med databasen, og vent på svar.** Aftal rækkefølgen: kun én ændring i prod ad gangen. Venter en anden blok også, så aftal, hvem der er først;
   den anden skal bygges om bagefter (1.2).
2. CI på PR'en er grøn, og mappen er et rent checkout af det godkendte commit.
3. `main` skal være uændret for databasen. Denne kommando skal svare med ingenting; skriver den noget, så stop, og se 1.2:

```sh
git fetch origin main && git log --oneline HEAD..origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql
```

4. De to prøver, CI ikke kører, er grønne på det samme commit. Skriv selv to nye navne (små bogstaver, tal og `_`) og en mappe, der ikke findes:

```sh
PGHOST=/tmp bash tools/tillaeg-l3-ddl/proev-lokalt.sh <nyt navn> <ny mappe uden for git>
```

```sh
PGHOST=/tmp bash tests/sql/test-tillaeg-l3-opgradering.sh <andet nyt navn>
```

5. Er andre i vejen? Se ovenfor.

## 1.2 Er en anden blok kommet i prod først?

Så skal denne blok bygges om på den, før noget køres:

1. Flet `main` ind i grenen. `tillaeg-l3` skal stadig stå sidst i `db-migrations.sql` og `db-verify.sql`.
2. Ret linjen `PROD_SQL=` i `tests/sql/test-tillaeg-l3-upgrade.sh` til det commit, hvis SQL nu er i prod.
3. Lad `byg.py` skrive resten: de gamle kroppe, summerne og SHA-linjerne.

```sh
python3 tools/tillaeg-l3-ddl/byg.py
```

4. Kør de to prøver fra 1.1 og denne, og vent på grøn CI:

```sh
PGHOST=/tmp bash tests/sql/test-tillaeg-l3-upgrade.sh <nyt navn>
```

## 1.3 Forløb

1. Backup til generalprøven:

```sh
zsh tools/tillaeg-l3-ddl/koer-blok.zsh --backup
```

2. Generalprøven: backuppen skriver kommandoen til sidst. Kør den linje. Den skal slutte med `OK generalproeve`. Slet derefter kopien med den `dropdb`-kommando, scriptet skriver.

3. Frisk sikkerhedskopi. Fejler den, så se »Er andre i vejen?«, før du prøver igen:

```sh
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi
```

4. Før-kontrol; skal skrive `OK foer` og `OK backup_passer`, og `ANTAL glemte_transaktioner` og `ANTAL backup_i_gang` skal være 0:

```sh
zsh tools/tillaeg-l3-ddl/koer-blok.zsh --foer
```

5. Selve ændringen; kræver den friske sikkerhedskopi og skal slutte med `OK udrulning`:

```sh
zsh tools/tillaeg-l3-ddl/koer-blok.zsh --jeg-mener-det
```

6. Efterkontrol, med det samme; skal slutte med `OK efter`:

```sh
zsh tools/tillaeg-l3-ddl/koer-blok.zsh --efter
```

**Det ser du undervejs:** `ANTAL udrulning_forsoeg` er, hvor mange gange scriptet måtte prøve. `MAAL laas_til_commit` er tiden, gæster kan have ventet.
`ANTAL laas_AccessExclusiveLock_…` skal nævne præcis én: `interpretation_promotion_rule`.

**Det kan generalprøven ikke vise,** fordi den kører på en kopi uden besøgende: hvor længe scriptet må vente på låsen i prod, hvad nettet og forbindelsespuljen koster, om funktionerne i
prod har den rigtige ejer og de rigtige adgange (det ser `--foer` efter), og at siden henter det nye skema.

## 1.4 Efter udrulningen

1. Merge PR'en.
2. Kør Supabases rådgiver (`get_advisors`); der må ikke være nye fund.
3. Skriv det næste afsnit i `docs/database-historik.md`, og opdatér `docs/database-current-state.md`.
4. Er andre i vejen? Se ovenfor. Sig til de andre sessioner, at du er færdig med del 1.
5. Behold `~/.private/tillaeg-l3/` til del 2 er færdig; slet så mappen, for dumpene rummer oplysninger om nulevende.

---

# Del 2: Importen af L3

Kræver projektejerens særskilte ja. Skrivningen er én transaktion på højst 6 minutter; L2's tog 112 sekunder i prod og 37 på kopien. En redaktør, der gemmer imens, venter og kan få en fejl.

## 2.1 Det skal du have

- **Den godkendte mappe** (`ark.html`, `plan.json`, `udtraek.json`, `udsnit.json` og `godkendelse.json`).
- **L3's mappe** med udtræk, plan og `binding-L3.json`. Den blev lavet, før L2 blev skrevet, og kan ikke laves igen nu.
- To vinduer i Terminal: **Kopi** og **Prod**. Bland dem ikke sammen.

Skriv først dette i **begge** vinduer, med dine egne stier. Begge mapper skal ligge uden for git, og stierne må ikke have mellemrum. `L` skal være en **kopi** af L3's mappe; originalen røres ikke:

```sh
G=<den godkendte mappe>
L=<L3's mappe>
S=.claude/skills/daa-extract/scripts
L2=daa-2018-20-7b-l2
L3=daa-2018-20-7b-l3
```

### Er bindingen fornyet før?

Bindingen er den sum, der siger, at intet i L3's 450 godser, 323 organisationer og 33 personer er ændret, siden arket blev godkendt. Da L2 blev skrevet, skulle den fornys én gang. Se, om det er sket:

```sh
python3 -c 'import json, sys; print(json.load(open(sys.argv[1])).get("efter_import") or "ikke fornyet")' $L/binding-L3.json
```

- **`ikke fornyet`:** godt. Tag en kopi af mappen, før du går videre, og forny altid i kopien (2.3): `faktatillaeg_binding.py` kan kun forny den samme fil én gang.
- **Nøglen på L2:** den er fornyet og kan ikke fornys igen. Har du en ufornyet kopi af mappen, så brug den. Ellers spring fornyelsen over i 2.3: arkprogrammet regner selv summen ud på den
  friske kopi og stopper med `FAKTATILLAEG_ARK_KOPI_UENIG`, hvis noget er ændret. Går det igennem, passer bindingen stadig.

**Har en redaktør ændret ét af godserne, organisationerne eller personerne siden,** stopper begge veje, og intet program kan i dag lave L3's ark om, når L2 er skrevet. Stop så, og sig det. Derfor
skal Redaktionen ligge stille fra den friske kopi i 2.3, til importen er udgivet, og der må helst ikke rettes i godser og organisationer før da.

## 2.2 Øv det hele på en kopi først

Gå 2.3 til 2.6 igennem på en kopi af prod, taget efter del 1, og med kopier af de to mapper (`cp -Rp <mappe> <mappe>-oevelse`). I øvelsen køres også Prod-vinduets kommandoer mod kopien: brug opsætningen for
Kopi i begge vinduer, føj `--lokal-kopi` til hver `apply_reimport.R`, og spring sikkerhedskopierne over. Øvelsen er grøn, når:

- der er 109 forhold, 19 nye godser og 34 nye organisationer, intet hul i dækningen og ingen nulevende,
- `synlige.sql` giver samme fil før og efter,
- L3 er **fortrudt** (del 3), og `synlige.sql` igen giver samme fil, og
- L3 er **udgivet igen:** `public.red_genaabn_import(<L3's id>)` som redaktør, og så 2.5 og 2.6 med en ny pakke af samme ark.

Slet kopien bagefter.

## 2.3 Opret importen, og tag en frisk kopi

1. **Varsl de andre sessioner, og vent på svar.** Ingen anden ændring i prod, før 2.7 er færdig. Sig til redaktørerne: **gem ikke i Redaktionen fra nu af.** Er andre i vejen? Se øverst.

2. Frisk sikkerhedskopi, før noget skrives:

```sh
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi
```

3. Gør vinduet **Prod** klar. Blokken viser intet på skærmen. Luk vinduet, når du er færdig med del 2: det kan skrive i prod.

```zsh
unset PGHOSTADDR PGSERVICE PGSERVICEFILE PGOPTIONS
while IFS='=' read -r k v; do
  v=${v%\"}; v=${v#\"}; v=${v%\'}; v=${v#\'}
  case $k in
    SUPABASE_HOST) export PGHOST=$v;; SUPABASE_PORT) export PGPORT=$v;; SUPABASE_USER) export PGUSER=$v;;
    SUPABASE_PASSWORD) export PGPASSWORD=$v;; SUPABASE_DB) export PGDATABASE=$v;;
  esac
done < <(grep -E '^SUPABASE_(HOST|PORT|USER|PASSWORD|DB)=' ~/.Renviron)
export PGDATABASE=${PGDATABASE:-postgres} PGSSLMODE=verify-full PGSSLROOTCERT=$PWD/tools/sikkerhedskopi/supabase-ca.crt PGAPPNAME=tillaeg-l3-import
```

4. **Prod:** hvilken base er det, hvem skriver, og hvem kan gæster og medlemmer se nu:

```sh
psql -X -q -At -v ON_ERROR_STOP=1 -f $S/maal.sql > $L/maal-prod.json
```

```sh
export DAA_REIMPORT_ACTOR_ID=$(psql -X -q -At -v ON_ERROR_STOP=1 -c "SELECT id FROM public.profiles WHERE rolle = 'redaktion' ORDER BY id LIMIT 1")
```

```sh
psql -X -q -At -v ON_ERROR_STOP=1 -f tools/praesensliste-import/synlige.sql > $L/synlige-foer.json
```

5. **Prod:** lav skriveprofilen. Det læser kun. Profilen er L2's med de syv nye slags oplysninger:

```sh
psql -X -q -At -v ON_ERROR_STOP=1 -v l2=$L2 -v l3=$L3 -f tools/tillaeg-l3-ddl/profil.sql > $L/profiler.json
```

6. **Prod:** opret importen. Den skriver kun profilen og importens navn, og ingen kan se den. Den første kommando finder kilden, den næste er en prøve, der rulles tilbage:

```sh
KILDE=$(psql -X -q -At -v ON_ERROR_STOP=1 -v l2=$L2 <<< "SELECT source_id FROM private.creation_import WHERE import_key = :'l2'")
```

```sh
psql -X -q -At -v ON_ERROR_STOP=1 -v noegle=$L3 -v kilde=$KILDE -v aktoer=$DAA_REIMPORT_ACTOR_ID -v profiler="$(<$L/profiler.json)" -v skriv=0 -f tools/praesensliste-import/opret.sql
```

   **Denne skriver i prod:**

```sh
psql -X -q -At -v ON_ERROR_STOP=1 -v noegle=$L3 -v kilde=$KILDE -v aktoer=$DAA_REIMPORT_ACTOR_ID -v profiler="$(<$L/profiler.json)" -v skriv=1 -f tools/praesensliste-import/opret.sql
```

7. Tag et dump med importen i. Scriptet skriver filens navn:

```sh
zsh tools/tillaeg-l3-ddl/koer-blok.zsh --backup
```

8. **Kopi:** læg dumpet ind på maskinen. De to første linjer holder bogens ord ude af den lokale logfil. `pg_restore` melder fejl i Supabases egne skemaer; det er ventet:

```sh
export PGHOST=/tmp PGDATABASE=l3_kopi && unset PGPORT PGUSER PGPASSWORD PGHOSTADDR PGSERVICE PGSERVICEFILE && createdb l3_kopi
```

```sh
psql -X -q -c "ALTER DATABASE l3_kopi SET log_min_messages = panic" -c "ALTER DATABASE l3_kopi SET log_min_error_statement = panic" -c "ALTER DATABASE l3_kopi SET log_statement = none"
```

```sh
LC_ALL=C pg_restore --no-owner -d l3_kopi <dumpfil> > /dev/null 2>&1; psql -X -q -At -c ANALYZE -c "SELECT count(*) FROM public.change_event"
```

   Tallet skal være det samme som `ANTAL change_event` i filen `<dumpfil>.antal`. Ellers er kopien ikke hel; stop.

9. **Kopi: forny bindingen.** Det er det sidste, før arket laves. Er bindingen allerede fornyet (2.1), så spring det over:

```sh
python3 $S/faktatillaeg_binding.py --mappe $L --leverance L3 --efter-import $L2
```

   Den skal svare med `"fornyet": true`. Svarer den `FAKTATILLAEG_AENDRET_SIDEN_GODKENDELSEN`, er noget ændret: stop, og se 2.1.

## 2.4 Ark og pakke

Alt i vinduet **Kopi**.

1. Importens nummer og forslagene:

```sh
ID=$(psql -X -q -At -v ON_ERROR_STOP=1 -v l3=$L3 <<< "SELECT id FROM private.creation_import WHERE import_key = :'l3'")
```

```sh
psql -X -q -At -v ON_ERROR_STOP=1 -v import_id=$ID -v maal="$(python3 -c 'import json, sys; print(json.dumps(json.load(open(sys.argv[1]))["p_maal"]))' $L/binding-L3.json)" -f $S/tillaeg_forslag.sql > $L/forslag.json
```

2. Arket:

```sh
python3 $S/faktatillaeg_ark.py --godkendt $G --mappe $L --leverance L3
```

   - **`FAKTATILLAEG_ARK_KORT`:** nogle af bogens udsnit kan nævne en anden person. De står i `kort.json`. Svarene skrives i `afgoerelser.json` under `citater` (og `steder`, når et læst ord står flere steder), hvert kort ord for ord med sit
     `svar` (øverst i `faktatillaeg_ark.py` står formen). Kør kommandoen igen.
     Vælg aldrig et udsnit, der viser en anden persons navn, så det kan misforstås: svaret er den sidste kontrol af, hvad gæster kan læse. Er mappen den, øvelsen blev lavet i, eller er `afgoerelser.json` kopieret
     fra den, gælder svarene stadig, så længe arket og planen er de samme.
   - **`FAKTATILLAEG_ARK_KONFLIKTER`:** serveren ville stoppe på noget; alt står i `konflikter.json`, fx at et nyt gods nu findes i forvejen. Stop, og vis koderne og antallet. `PLANEN_BEKRAEFTER` betyder, at forholdet allerede findes
     fra en anden kilde; det kræver en ny plan og en ny godkendelse. Øvelsen 2/1 2027 gav ingen konflikter.

3. **Se `forhold.json` igennem, før pakken bygges:** hvert forhold, som det bliver gemt, med person, rolle, tid og mål. Programmet kan ikke se, om en rolle er læst forkert. `nye-godser-sted.json` er de nye godser,
   hvor bogen nævner et sted; gem den til redaktøren.
   Skærmen skal sige 105 oplysninger, 109 forhold, 19 nye godser, 34 nye organisationer, 103 dispositioner og 0 uden grund.

4. Pakken, og dens sum. `ARK_SUM` er `ark_json_sha256` fra arkets sidste svar i trin 2; kopiér den fra skærmen, så en ændret `ark.json` bliver opdaget. Skriv den også ned: den skal bruges, hvis L3 skal tages tilbage.

```sh
ARK_SUM=<ark_json_sha256 fra skærmen>
```

```sh
python3 $S/build_import_manifest.py --tillaeg $L/ark.json --forslag $L/forslag.json --ud-mappe $L/pakke --ark-sha256 $ARK_SUM
```

```sh
SUM=$(shasum -a 256 $L/pakke/pakke.json | cut -d' ' -f1)
```

5. Prøv pakken på kopien. Intet gemmes, og svaret skal sige `prøvet`:

```sh
psql -X -q -At -v ON_ERROR_STOP=1 -f $S/maal.sql > $L/maal-kopi.json
```

```sh
DAA_REIMPORT_ACTOR_ID=$(psql -X -q -At -c "SELECT id FROM public.profiles WHERE rolle = 'redaktion' ORDER BY id LIMIT 1") Rscript --no-environ $S/apply_reimport.R --tillaeg $L/pakke/pakke.json --pakke-sha256 $SUM --forventet-maal $L/maal-kopi.json --lokal-kopi --dry-run
```

## 2.5 Udgiv

Alt i vinduet **Prod**.

1. Frisk statistik, så databasen vælger den hurtige vej. Uden den kan udgivelsen ramme tidsgrænsen:

```sh
psql -X -q -v ON_ERROR_STOP=1 -f tools/praesensliste-import/analyse.sql
```

2. Prøvekørsel i prod. Intet gemmes, men den låser som den rigtige. Se `sekunder`: er den over 180, så stop, og prøv på et roligere tidspunkt:

```sh
SUM=$(shasum -a 256 $L/pakke/pakke.json | cut -d' ' -f1)
```

```sh
Rscript --no-environ $S/apply_reimport.R --tillaeg $L/pakke/pakke.json --pakke-sha256 $SUM --forventet-maal $L/maal-prod.json --dry-run
```

3. Endnu en frisk sikkerhedskopi, og kontrollen af den:

```sh
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi
```

```sh
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kraev-frisk
```

4. Tilladelserne. De gælder i 10 minutter og kun netop denne pakke, så kør trin 5 lige bagefter. Programmet stopper selv, hvis sikkerhedskopien ikke er frisk. Kommandoen skriver den sum, trin 5 skal bruge:

```sh
python3 tools/tillaeg-l3-ddl/klar.py --pakke $L/pakke/pakke.json --forventet-maal $L/maal-prod.json --jeg-mener-det
```

5. Udgivelsen. Svaret skal sige `publiceret`:

```sh
Rscript --no-environ $S/apply_reimport.R --tillaeg $L/pakke/klar.json --pakke-sha256 <summen fra trin 4> --forventet-maal $L/maal-prod.json --apply
```

## 2.6 Kontrol, med det samme

Alt i vinduet **Prod**.

1. Hvem gæster og medlemmer kan se, må ikke være ændret. Kommandoen skal slutte med `ens`:

```sh
psql -X -q -At -v ON_ERROR_STOP=1 -f tools/praesensliste-import/synlige.sql > $L/synlige-efter.json; cmp $L/synlige-foer.json $L/synlige-efter.json && echo ens
```

   **Er de ikke ens, så fortryd importen nu** (del 3), og sig det til projektejeren. Find årsagen bagefter.

2. Antallene, og om to godser eller to organisationer nu har samme navn. Svaret skal være `relation 109`, `estate 19`, `organisation 34`, `bindinger 109` og `samme_navn 0`:

```sh
psql -X -q -At -v ON_ERROR_STOP=1 -v l3=$L3 -f - <<'SQL'
WITH w AS MATERIALIZED (SELECT w.tabel, w.pk->>'id' AS id FROM private.creation_import_write w JOIN private.creation_import i ON i.id = w.import_id
    WHERE i.import_key = :'l3' AND w.op = 'INSERT' AND w.tabel IN ('relation', 'estate', 'organisation', 'private.interpretation_promotion')),
  navne AS (SELECT 'estate' AS art, id, navn FROM public.estate UNION ALL SELECT 'organisation', id, navn FROM public.organisation)
SELECT CASE tabel WHEN 'private.interpretation_promotion' THEN 'bindinger' ELSE tabel END || ' ' || count(*) FROM w GROUP BY tabel
UNION ALL
SELECT 'samme_navn ' || count(*) FROM navne n JOIN w ON w.tabel = n.art AND w.id = n.id::text
  JOIN navne a ON a.art = n.art AND a.id <> n.id AND private.tillaeg_maal_navneform(a.navn) = private.tillaeg_maal_navneform(n.navn);
SQL
```

   Er L3 fortrudt og udgivet igen, tæller de første fire begge udgivelser og er dobbelt så store.
   Er `samme_navn` over 0, har en redaktør oprettet det samme imens. Det er ingen skade. **Læg dem ikke sammen, før de 14 dage er gået:** en sammenlægning spærrer for en fortrydelse.

3. Se som gæst på hjemmesiden: en persons side med et nyt gods, et nyt gods' egen side og en person med et nyt embede.

## 2.7 Lige bagefter

1. Kør `analyse.sql` fra 2.5 trin 1 igen, så siden ikke bliver langsom af de nye rækker.
2. Er andre i vejen? Se øverst. Sig til de andre sessioner, at du er færdig, og til redaktørerne, at Redaktionen må bruges igen, **og giv dem del 4**.
3. Skriv det næste afsnit i `docs/database-historik.md`, med importens nøgle, antal, tid og navnet på sikkerhedskopien.
4. Luk begge vinduer. Slet kopien og `~/.private/tillaeg-l3/`. **Behold `$L` og `$G`, til de 14 dage er gået:** fortrydelsen skal bygges af samme ark.

```sh
dropdb -h /tmp l3_kopi
```

---

# Del 3: Når noget går galt

## Koder fra databaseændringen

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `L3_INGEN_FRISK_KOPI` | Intet er ændret | Tag en ny kopi med `kopi`, og kør igen |
| `L3_SHA`, `L3_UDTRAEK` | En fil er ikke den godkendte. Intet er kørt | Stop, og vis linjerne |
| `L3_RULLET_TILBAGE` | Hele ændringen er rullet tilbage; koden over linjen siger hvorfor | Se koden |
| `SQLSTATE 55P03` eller `57014` | En lås eller et trin tog for lang tid. Intet er ændret | »Er andre i vejen?« øverst. Kør igen, når svaret er tomt |
| `VERIFY_FAILED` | En kontrol fandt noget uventet. Før COMMIT er intet ændret | Stop, og vis linjerne. Kommer den fra `--efter`, er blokken på plads |
| `L3_FOER_BLOK_FINDES`, `L3_BLOK_FINDES` | Ændringen er der allerede. Intet er sket | Kør `--efter` |
| `L3_FOER_DELVIST` | Noget af blokken er der, men ikke det hele | Stop, og vis linjerne |
| `L3_FOER_KROP`, `L3_FOER_REGEL` | En funktion eller reglernes kontrol i prod er ikke den, blokken er bygget på | Stop: blokken skal bygges om (1.2) |
| `L3_FOER_ADGANG` | Andre end ventet må kalde en af funktionerne | Stop, og vis linjerne |
| `L3_FOER_IMPORT` | En import er midt i en udgivelse eller er skjult | Vent, til den er afsluttet |
| `L3_FOER_OPTAGET` | En anden forbindelse har holdt reglernes tabel i over 10 sekunder; linjen siger, om det er en backup eller en glemt transaktion | »Er andre i vejen?« øverst |
| `L3_FOER` | Før-kontrollen er ikke grøn; koden over linjen siger hvorfor | Se koden |
| `L3_ANDRE` (kun en bemærkning) | En backup eller en glemt transaktion er i gang. Den stoppede intet | »Er andre i vejen?« øverst, før du går videre |
| `L3_INGEN_BACKUP`, `L3_NYE_DATA` (kun bemærkninger) | Der mangler en backup til generalprøven, eller der er gemt noget siden | Tag en ny med `--backup`. Er der kun gemt almindelige rettelser, behøver generalprøven ikke køres igen |
| `L3_IKKE_PROEVET` (kun en bemærkning) | Generalprøven minder om det, en kopi ikke kan vise (1.3) | Intet |
| `L3_LAASE`, `L3_GP_KATALOG`, `L3_GP_DATA`, `L3_GP_RUNDTUR` | Generalprøven så andet end ventet på kopien | Stop, og vis linjerne |
| `L3_LAAS_LANG`, `L3_SVARTID` | Kopien var for langsom | Sørg for ro på maskinen, og kør generalprøven igen. Bliver den ved, så stop |
| `L3_UDFALD_UKENDT` | Forbindelsen røg, så det vides ikke, om ændringen blev gemt | Kør `--foer`: `OK foer` = databasen er som før; `L3_FOER_BLOK_FINDES` = ændringen er der |
| `L3_STADIG_I_GANG` | Den forrige kørsel arbejder stadig i basen | Vent et par minutter, og kør `--foer` |
| `L3_AFBRUDT_EFTER`, `L3_OK_MANGLER` | Ændringen er gemt, men kørslen blev ikke færdig med at sige det | Kør `--efter`; kør ikke ændringen igen |
| `L3_EFTER`, `L3_MAAL`, `L3_MAAL_TOM` | Ændringen er gemt, men efterkontrollen er rød | Stop, og vis linjerne |
| `L3_FORTRYD_BRUGT` | Reglerne er i brug; linjen siger af hvad. Intet er rullet tilbage | »Databaseændringen skal tilbage« nedenfor |
| `L3_FORTRYD_DRIFT`, `L3_FORTRYD_TRANSAKTION` | En senere ændring bygger på blokken, eller filen er kørt uden om scriptet. Intet er rullet tilbage | Stop, og vis linjerne |
| Andre med `L3_GP_`, `L3_BACKUP`, `L3_FORBINDELSE`, `L3_CHECKOUT`, `L3_IKKE_LOKAL`, `L3_IKKE_READ_ONLY`, `L3_TESTFLAG` | Scriptet kom ikke i gang, eller kopien duer ikke. Prod er ikke ændret, medmindre linjen siger, at blokken er på plads | Læs teksten efter koden, ret det, og kør igen |

## Koder fra importen

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `L3_PROFIL` | L2 står ikke som udgivet under den nøgle | Stop: uden L2 passer bindingen ikke |
| `FAKTATILLAEG_BINDING_UGYLDIG` | Bindingen er allerede fornyet, eller filen er ikke hel | Se 2.1 |
| `FAKTATILLAEG_AENDRET_SIDEN_GODKENDELSEN`, `FAKTATILLAEG_ARK_KOPI_UENIG` | Et gods, en organisation eller en person i arket er ændret, eller nogen har rettet i L2's oplysninger | Stop, og se 2.1 |
| `L3_KLAR_PAKKE` | Pakken er ændret, siden den blev bygget | Byg den igen i en ny mappe (2.4 trin 4) |
| `L3_KLAR_TILLADELSE` | En tilladelse kunne ikke udstedes. Intet er udgivet; de andre udløber af sig selv | Se koden efter. `KAEDE_MAAL_AFVIGER` = vinduet peger på en anden base |
| `REIMPORT_WRITER_AUTHORIZATION_INVALID` | Tilladelserne er udløbet eller brugt. Intet er skrevet | Kør 2.5 trin 4 og 5 igen |
| `TILLAEG_LAAS_OPTAGET`, `TILLAEG_TRIN_AFBRUDT`, `TILLAEG_TIDSGRAENSE`, `TILLAEG_FORBINDELSE_AFBRUDT` | En anden var i vejen, det tog for længe, eller nettet røg. Intet er skrevet | »Er andre i vejen?« øverst, og så 2.5 trin 4 og 5 igen med samme pakke |
| `TILLAEG_GRUNDLAG_AENDRET`, `TILLAEG_MAAL_UGYLDIG` | Noget i L3's mål er ændret eller slettet siden den friske kopi. Intet er skrevet | Stop, og se 2.1 |
| `TILLAEG_MAAL_FINDES`, `TILLAEG_FORHOLD_FINDES` | Et af de nye godser, organisationer eller forhold er oprettet imens. Intet er skrevet | Stop, og vis koden |
| `TILLAEG_VAEKST` | Gæster eller medlemmer ville kunne se andet, end arket siger. Intet er skrevet | Stop, og vis linjerne |
| `TILLAEG_STATUS_UKENDT` | Forbindelsen røg, og det vides ikke, om importen blev gemt | Kør kommandoen nedenfor, **før** noget køres igen |
| `TILLAEG_GEMT_UDEN_SVAR` | Importen er gemt; kun svaret mangler | Gå til 2.6. Kør den ikke igen |

Importens status (vinduet Prod):

```sh
psql -X -q -At -v l3=$L3 <<< "SELECT status FROM private.creation_import WHERE import_key = :'l3'"
```

`publiceret` = gemt. `forberedt` = intet er skrevet. `fortrudt` = taget tilbage.

## L3 skal tages tilbage

Det virker i 14 dage, og kun når ingen har rettet i det, importen skrev (del 4). **Vent ikke, hvis noget er galt:** hver rettelse i Redaktionen kan lukke for fortrydelsen. Varsl de andre, tag en frisk sikkerhedskopi, og
brug vinduet **Prod** fra 2.3 trin 3 og 4 med `ID` fra 2.4 trin 1:

1. Nye forslag og en ny pakke af samme ark. De gamle filer passer ikke længere. Sæt `ARK_SUM` til den sum, der blev skrevet ned i 2.4 trin 4:

```sh
psql -X -q -At -v ON_ERROR_STOP=1 -v import_id=$ID -v maal="$(python3 -c 'import json, sys; print(json.dumps(json.load(open(sys.argv[1]))["maal"]))' $L/ark.json)" -f $S/tillaeg_forslag.sql > $L/forslag-fortryd.json
```

```sh
python3 $S/build_import_manifest.py --tillaeg $L/ark.json --forslag $L/forslag-fortryd.json --ud-mappe $L/pakke-fortryd --fortryd --ark-sha256 $ARK_SUM
```

2. Frisk statistik først. Uden den tog fortrydelsen 242 sekunder på kopien og ellers 23:

```sh
psql -X -q -v ON_ERROR_STOP=1 -f tools/praesensliste-import/analyse.sql
```

   Prøv den så. Svaret har en linje med `fortryd_preview_sha256`; den skal bruges i trin 3:

```sh
Rscript --no-environ $S/apply_reimport.R --tillaeg $L/pakke-fortryd/pakke.json --pakke-sha256 $(shasum -a 256 $L/pakke-fortryd/pakke.json | cut -d' ' -f1) --forventet-maal $L/maal-prod.json --fortryd --dry-run
```

   `IMPORT_FORTRYD_AFVIGELSE`: nogen har rettet i eller bygget oven på det, importen skrev. Filen, programmet nævner, siger hvad. Se del 4.

3. Tilladelserne, og lige bagefter selve fortrydelsen. Svaret skal sige `fortrudt`:

```sh
python3 tools/tillaeg-l3-ddl/klar.py --pakke $L/pakke-fortryd/pakke.json --forventet-maal $L/maal-prod.json --jeg-mener-det --preview-sha256 <summen fra trin 2>
```

```sh
Rscript --no-environ $S/apply_reimport.R --tillaeg $L/pakke-fortryd/klar.json --pakke-sha256 <summen fra klar.py> --forventet-maal $L/maal-prod.json --fortryd --apply
```

4. Kør 2.6 trin 1 igen; filerne skal være ens.

## Hvad kan fortrydes, mens L3 ligger der?

| Det, du vil fortryde | Kan det, mens L3 er udgivet? | Gør sådan |
|---|---|---|
| **Grundbogen** (de tre slægter, `daa-2018-20-7b-l1a`) | Nej. Den stopper, og `INDGAAENDE_POLYMORF` og `TILLAEG_FORTRYD_FOERST` står blandt grundene: L3's forhold peger på bogens personer | **Fortryd L3 først**, så L2. Grundbogens egen frist er desuden udløbet (§142), så i prod kan den ikke længere fortrydes alligevel |
| **L2** (de 87 øvrige oplysninger) | Ja, hvis dens egen frist er åben. L3 bliver stående og er hel | Følg [L2's vejledning](2027-01-01-tillaeg-l2-ddl.md), afsnit 6. Skal L2 **udgives igen** bagefter, stopper den med `TILLAEG_GRUNDLAG_AENDRET`, fordi L3's forhold er kommet til på de samme personer: fortryd L3, udgiv L2, og så L3 |
| **L3** | Ja | Ovenfor |

Det er prøvet med opdigtede data i `tests/sql/test-tillaeg-l3-opgradering.sh`. Skal begge væk, så tag altid L3 først.

Skjules grundbogen, forsvinder også L2's og L3's oplysninger om dens personer fra siden, og de kommer igen, når den udgives igen. De 19 nye godser og 34 nye organisationer står der stadig.

## Databaseændringen skal tilbage

Tilbagerulningen giver de tolv funktioner deres tidligere kroppe og fjerner de ti nye funktioner, de syv regler og regeltypen. Den kræver en frisk sikkerhedskopi, og gæster kan vente et øjeblik på samme måde.
Den er kun til, hvis noget er gået galt, og står derfor ikke som en blok, der kan kopieres: scriptet med `fortryd-ddl --jeg-mener-det`.

Den nægter med `L3_FORTRYD_BRUGT`, når reglerne er i brug, og siger af hvad. Scriptet låser, før det ser efter, så ingen kan nå at skrive imens:

- **`importer` eller `raekker`:** en import af godser og embeder er begyndt eller udgivet. Fortryd den først (ovenfor). En import, der er helt fortrudt, eller kun er oprettet, står ikke i vejen.
- **Kun `bindinger`:** en redaktør har selv knyttet en af bogens læsninger til en oplysning med en af de syv regler. Den kobling kan ikke slettes, for databasen gemmer altid, hvad der blev besluttet.
  Stop, lad blokken ligge, og sig det til projektejeren. Slå ikke databasens spærring fra.

Er fristen på L3 udløbet, kan blokken ikke rulles tilbage uden at miste data. Så er svaret en rettelse fremad: en ny blok.

---

# Del 4: Redaktørens regler i de 14 dage

I 14 dage efter udgivelsen kan hele importen tages tilbage. Giv redaktørerne dette:

**Det må du gerne:** rette i godser, der fandtes før importen, og i alt andet på personerne. Det står ikke i vejen for noget.

**Vent med dette til efter de 14 dage:**

- **Omdøbe, flytte eller lægge de nye godser sammen.** Redaktionen siger selv nej: »godset er oprettet af en import, der stadig kan fortrydes«. Det gælder også at flytte et af importens forhold til et andet gods.
- **Lægge to godser med samme navn sammen,** når det ene er nyt. Har du oprettet et gods, mens importen kørte, kan der være to.
- **Rette rolle eller tid på et af importens forhold.** Det kan du, men så kan importen ikke længere fortrydes.
- **Sætte dit eget forhold, et embede eller en note på et nyt gods eller en ny organisation.** Det kan du, men det standser en fortrydelse. Et forhold, du selv har sat på, kan du slette igen, og så kan importen fortrydes.

**Gør ikke dette:** fortryd ikke i Historik, at du selv oprettede et gods, hvis importen har sat et forhold på det. Godset bliver slettet uden en advarsel, og forholdet peger så på ingenting. Det er en gammel fejl i systemet,
som ikke er rettet, og ingen kontrol finder det. Er det sket, så sig det straks: importen kan stadig fortrydes helt, hvis forholdet ikke er rettet imens.

**Kassér eller ret ikke selve forslagene** til de 109 forhold. Redaktionen siger nej (`FORSLAG_BINDING_TABT`), også efter de 14 dage. Er noget forkert, så ret forholdet på personens eller godsets side.

**»Slet helt« af en af de 29 personer** sletter også personens nye forhold. De nye godser og organisationer bliver stående. Bagefter kan importen ikke længere fortrydes.

**Siger Redaktionen stadig nej, selv om fristen er lukket?** Har nogen rettet et af importens forhold, er fristen i praksis lukket, men det bliver først skrevet ned, når nogen spørger til importen. Senest når de 14 dage er gået,
kan godserne rettes. Skal det være før, kan den, der kører importen, spørge i vinduet Prod (`lukket` skal være `true`, og det kan ikke laves om):

```sh
psql -X -q -At -v ON_ERROR_STOP=1 -v aktoer=$DAA_REIMPORT_ACTOR_ID -v l3=$L3 <<'SQL'
SELECT set_config('request.jwt.claim.sub', :'aktoer', false) \g /dev/null
SELECT public.red_luk_import_vindue(id) ->> 'lukket' FROM private.creation_import WHERE import_key = :'l3';
SQL
```
