# Runbook: henvisnings- og fejlposter i prod (#541)

Spec: `docs/superpowers/specs/2026-12-01-henvisningsposter-design.md` (tabellen »Klassifikation af de 17 grupper« og
»Ceremoni i prod«). SQL: `docs/runbooks/2026-12-01-henvisningsposter.sql` (trinene MÅL, PRØVE, SKRIV og ANON-TJEK).
DDL: blokken `-- BEGIN henvisningsposter` … `-- END henvisningsposter` i `db-migrations.sql` (vocab-rollerne
`henviser_til`/`fejlpost_af`, `trg_postmarkering_vagt`, den udskudte `trg_postmarkering_udskudt` og `red_marker_post`).

**Hvad læseren får:** personsiden viser et faktum én gang, når bogen har en henvisningspost eller redaktionen har
markeret en fejlpost for personen i udgaven. Det, hovedopslaget ikke dækker, står som dæmpet note. Christiane-barnet,
som 1939 har to gange (IV-1 og IV-3), får mærket »Formentlig fejl i DAA 1939« i træet.

## Data (alle afdøde, publicerede udgaver; kilde 1 = DAA 2018-20, kilde 3 = DAA 1939)

| # | Kald | Udgave | Kilde i citationen |
|---|---|---|---|
| 1 | `red_samme_som(58, 137)` | 2018-20 | (ingen; samme_som har ingen citation) |
| 2 | `red_marker_post(178, 298, 'henviser_til', 1, <citat>)` | 2018-20 | postens ordlyd, kvalitet primær |
| 3 | `red_marker_post(255, 392, 'henviser_til', 1, <citat>)` | 2018-20 | postens ordlyd, kvalitet primær |
| 4 | `red_marker_post(1772, 1035, 'henviser_til', 3, <citat>)` | 1939 | postens ordlyd, kvalitet primær |
| 5 | `red_marker_post(58, 137, 'henviser_til', 1, <citat>)` | 2018-20 | postens ordlyd, kvalitet primær |
| 6 | `red_marker_post(1355, 1359, 'fejlpost_af', NULL, <begrundelse>)` | 1939 | begrundelsen, kvalitet sekundær |
| 7 | `red_marker_post(1235, 1237, 'fejlpost_af', NULL, <begrundelse>)` | 1939 | begrundelsen, kvalitet sekundær |

`<citat>` er henvisningspostens egen tekst: `narrative.tekst` for (person = fra, kilde = udgaven). Der skal være præcis
én sådan række, ellers stopper trinnet. Teksten læses i SQL og gives direkte videre; den står aldrig i en rapport (kun
md5 og længde). `<begrundelse>` = »DAA 2018-20 kender kun den rigtige post; projektejeren 2026-12-01«.

Alle syv kald sker i én transaktion som redaktør. Hvert kald får sit eget ændringssæt, så de kan fortrydes enkeltvis
(runbooken rydder `app.change_set_id` før hvert kald; ellers ville `begin_change_set` samle dem i ét sæt).

Ikke med: de 12 oversigtsrækker (942 944 948 974 977 978 991 992 1013 1017 1021 1802) markeres ikke; klienten udleder
dem. MÅL bekræfter, at klientens regel og `private.overview_mention_narratives` giver netop de 12. 1804/937 (Gotskalk)
røres ikke.

## Hvad trinene tjekker

Hvert trins **sidste udsagn** bærer svaret, for MCP `execute_sql` returnerer kun det sidste resultat (og ingen NOTICE).
MÅL, PRØVE og ANON-TJEK slutter derfor med `RAISE EXCEPTION '<TRIN> OK: {…}'` (intet skrives; under psql giver det
exit-kode 3, som er forventet). SKRIV slutter med et `SELECT` af rapporten efter `COMMIT`. Alle trin starter med
**aktøren slået op i SQL**: den eneste profil med `rolle = 'redaktion'` (ellers `HP_AKTOER_FEJL`). Uuid'en står aldrig i
teksten, i en kommando eller i et svar, og psql og MCP bruger samme tekst.

- **MÅL** (skriver intet; svaret er `MÅL OK: {…}`). Rapporten er én jsonb med id'er, antal og md5.
  - **(a) Forhåndsvagt (`HP_MAAL_FEJL`):**
    - aktøren er redaktør, og blokken er i basen (funktion, to triggere og vocab);
    - kilde 1 og 3 er DAA-udgaver;
    - de 12 rækker findes, er `levende = false` og offentlige;
    - hver række har en koordinat (`public_person_source_coordinates()`) i sin udgave: 58/137/178/298/255/392 → 1,
      1772/1035/1355/1359/1235/1237 → 3;
    - 58 har ingen samme_som/ikke_samme_som, og 137 er kanonisk for netop {937, 1804};
    - 178↔298, 255↔392, 1772↔1035 og 1355↔1359 er samme komponent (afklarede samme_som-kanter), og 1235/1237 er
      forskellige;
    - der findes ingen `henviser_til`/`fejlpost_af`;
    - de fire citatkilder findes præcis én gang, er ikke tomme og ikke private.
  - **(b) Oversigt-accept (`HP_OVERSIGT_FEJL`):**
    - Klientens regel (koordinat `legacy_external_id` i K, og komponenten har præcis én `placement`-række i K) skal give
      samme mængde (person, kilde) som `private.overview_mention_narratives`, kaldt med alle rækker med koordinat og
      begrænset til (person, kilde) med koordinat.
    - Personerne skal være netop de 12.
    - En afvigelse stopper med diffen (kun i reglen / kun i serveren / forventet / fik). Så må klientreglen rettes før
      merge; markeringerne skal ikke skrives for at få tallet til at passe.
- **PRØVE**:
  - De samme vagter, de syv kald og `SET CONSTRAINTS ALL IMMEDIATE`, så den udskudte vagt (KOMPONENT, KOORDINAT) også
    prøves.
  - **Kontrol (`HP_KONTROL_FEJL`):**
    - 7 forskellige ændringssæt (1 `red_samme_som` + 6 `red_marker_post`, alle `actor_rolle = redaktion`);
    - samme_som-relationen er præcis 58 → 137 med én påstand og afklaret konklusion;
    - 58 og 137 er nu samme komponent, og 1235/1237 er det stadig ikke;
    - hver af de 6 markeringer har den ventede rolle og ender med præcis én uforanderlig påstand, én afklaret konklusion
      og én citation med ventet kilde, kvalitet og md5 (= md5 af den trimmede narrativtekst, hhv. af begrundelsen);
    - hver markering er logget med sine 4 rækker i eget sæt;
    - der er 6 markeringer i alt.
  - Slutter med `RAISE EXCEPTION 'PRØVE OK: {…}'`, så intet skrives.
- **SKRIV**: præcis samme tekst som PRØVE (de samme markerede stykker). Halen gemmer rapporten i en sessions-GUC
  (`hp.rapport_ud`, overlever `COMMIT`), laver `COMMIT` og slutter med `SELECT` af rapporten (`"commit": true`).
- **ANON-TJEK**: som `anon` uden uid (`request.jwt.claim.sub` og `request.jwt.claims` ryddet): `count(*)` af de to
  roller = 6, ellers `HP_ANON_FEJL`. Svaret er `ANON OK: {"trin": "anon", "anon_markeringer": 6}`.

Rapporten fra PRØVE/SKRIV indeholder:
- `change_sets` (rækkefølgen ovenfor);
- `markeringer` (relation-id'er);
- `samme_som_relation`;
- `events_pr_saet`;
- `citater` (md5);
- `fortryd_nyeste_foerst`;
- `oversigt_efter`: oplysning, ikke vagt. Klientreglen skal være uændret. Serverens mængde kan få 58 med, hvis 58 ingen
  gældende linjemedlemskab har i 2018-20 og 137 har. Det er i så fald korrekt (58 er en henvisningspost), men noteres
  i §67.

## Rækkefølge (hvert skridt kræver projektejerens ja)

0. **Parallelle DB-ændringer.** Kør `git fetch` og
   `git diff f94047bf origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql`. f94047bf er den seneste
   DB-commit i prod (#546, §66). #550 (main 1/12) ændrede kun en verify-assert i `db-verify.sql`
   (`verify_publiceringsgate_opslag`, ingen prod-DDL), og denne gren er forgrenet fra f94047bf. Ud over #550's assert
   må diffen kun vise denne PR's blok. Er der kommet en
   anden DB-blok, skal blokken stå sidst, og `tests/sql/test-henvisningsposter-upgrade.sh <base> <prods commit>` køres
   igen. Tjek igen lige før prod-DDL (memory »parallel DB-ændring ugyldiggør generalprøve«).
1. **Prod-DDL: blokken alene i ÉN transaktion, på et roligt tidspunkt.** Blokkens `DROP TRIGGER IF EXISTS` (og
   `CREATE … TRIGGER`) tager `ACCESS EXCLUSIVE` på `relation`. Det spærrer alle læsere af `relation`, mens det står på.
   `lock_timeout` 2 s gør, at forsøget opgives i stedet for at stille læserne i kø.
   ```zsh
   awk '/^-- BEGIN henvisningsposter$/,/^-- END henvisningsposter$/' db-migrations.sql > /tmp/hp-blok.sql   # 178 linjer
   shasum -a 256 /tmp/hp-blok.sql    # f4deca95…a5fe2f ved commit af denne runbook; afviger den, så gennemgå diffen først
   psql "$DSN" -X -1 -v ON_ERROR_STOP=1 -c "SET LOCAL lock_timeout = '2s'" -f /tmp/hp-blok.sql
   awk '/^-- BEGIN-VERIFY henvisningsposter$/,/^-- END-VERIFY henvisningsposter$/' db-verify.sql > /tmp/hp-verify.sql
   psql "$DSN" -X -v ON_ERROR_STOP=1 -f /tmp/hp-verify.sql    # NOTICE 'OK: henvisningsposter — …'
   ```
   Via MCP: ét `execute_sql`-kald med `BEGIN; SET LOCAL lock_timeout = '2s';` + blokken + `COMMIT;`, og derefter
   verify-enheden i et kald for sig. Fejler låsen, er alt rullet tilbage; prøv igen senere. Backup (`pg_dump -Fc` til
   `~/.private/…`, som §66) før DDL efter projektejerens valg.
   Klienten tåler både blokken og rækkerne (se nedenfor).
2. **`get_advisors`** (security og performance): ingen nye fund om `relation`, de to triggere eller `red_marker_post`.
3. **MÅL** (`-v trin=maal`). Svaret begynder med `MÅL OK:`. Gennemgå rapporten:
   - 12 personer, koordinater i de ventede udgaver;
   - `aliaser_for_137` = [937, 1804], de fire par samme komponent og 1235_1237 false;
   - fire citatkilder;
   - oversigten giver 12 og `regel_lig_server` true.
4. **PRØVE** (`-v trin=proeve`): svaret begynder med `PRØVE OK:`. Prøven bruger ændringssæt- og relations-id'er fra
   sekvenserne, så SKRIV får andre id'er.
5. **Projektejerens ja** til skrivningen.
6. **SKRIV** (`-v trin=skriv`). Svaret er rapporten (sidste udsagn, efter `COMMIT`). Gem den; `change_sets` og
   `fortryd_nyeste_foerst` skal i §67. Kør bagefter
   verify-enheden igen (`/tmp/hp-verify.sql`): »0 markeringer bryder reglerne« gælder nu de 6.
7. **ANON-TJEK** (`-v trin=anon`): `ANON OK: {"trin": "anon", "anon_markeringer": 6}`.
8. **Projektejeren tjekker Vercel-previewet** (PR'ens preview-URL; begge udgaver i udgavevælgeren):
   - `/person/178`, `/person/255`, `/person/137` (nu med 58's forældre) og `/person/342`;
   - de to Christiane-sider `/person/1235` og `/person/1237` (mærket »Formentlig fejl i DAA 1939« og spejllinjen);
   - træet omkring dem.
9. **»ja merge«** → merge PR'en. Vercel deployer main ~3 min efter.
10. **Prod-tjek** på `danmarks-adels-aarbog.vercel.app` af de samme sider (sekventielt, én browser ad gangen).
11. **Noter:** `docs/database-current-state.md` **§67** (§66 er publiceringsgaten) med ændringssæt, relation-id'er,
    fortryd og evt. `oversigt_efter`. Derudover en post i `docs/changelog.md`.

**Mellem SKRIV og merge** kører prod den gamle klient mod de nye rækker. Det er ufarligt. Alle eksisterende læsere af
`relation` i web og mobil filtrerer på rolle, så de to nye roller ikke dukker op som personrelationer. Det er gennemgået
2026-12-01:
- `redaktionRead.ts` 729/911/983/1124/1136/1556/1564;
- `model.ts`, `public.ts`, `presensLinjer.ts` og `sammeSomKanter.ts`;
- mobilens `load.ts:283` og `redaktionRead.ts`.

Den eneste synlige ændring før merge er `samme_som` 58 → 137: 137 får sine forældre via 58, og 58 foldes ind under 137.

## Kørsel

**psql (projektejerens shell):**
```zsh
R=docs/runbooks/2026-12-01-henvisningsposter.sql
psql "$DSN" -X -v trin=maal   -f $R      # exit 3 med 'MÅL OK: …' er forventet
psql "$DSN" -X -v trin=proeve -f $R      # exit 3 med 'PRØVE OK: …' er forventet
psql "$DSN" -X -v trin=skriv  -f $R      # exit 0; sidste resultat er rapporten med "commit": true
psql "$DSN" -X -v trin=anon   -f $R      # exit 3 med 'ANON OK: …' er forventet
```

**Supabase MCP `execute_sql`:** ét kald pr. trin med de markerede stykker i filens rækkefølge. Intet skal erstattes:
```zsh
udtraek() { awk -v want="$1" 'BEGIN{n=split(want,w,",")} /BEGIN-MARKØR /{for(i=1;i<=n;i++) if(index($0,"BEGIN-MARKØR " w[i])) on=1} on{print} /SLUT-MARKØR /{on=0}' "$R"; }
udtraek "FÆLLES,MÅL-HALE"              # MÅL: svaret er en fejl, der begynder med 'MÅL OK:'
udtraek "FÆLLES,CEREMONI,PRØVE-HALE"   # PRØVE: svaret er en fejl, der begynder med 'PRØVE OK:'
udtraek "FÆLLES,CEREMONI,SKRIV-HALE"   # SKRIV: svaret er rapporten
udtraek "ANON-TJEK"                    # ANON-TJEK: svaret er en fejl, der begynder med 'ANON OK:'
```
Tjek, at teksten ingen linjer med `\` har. Klassifikatoren kan blokere prod-skrivninger via psql fra Claudes shell
(memory); SKRIV går så gennem projektejerens shell eller MCP efter ja.

## Fortryd

**Data:** hvert sæt for sig, **nyeste først** (rækkefølgen står i rapportens `fortryd_nyeste_foerst`). I én transaktion
som redaktør:
```sql
BEGIN;
-- aktøren som i runbooken: den eneste redaktør-profil; uuid'en vises aldrig
DO $hp_aktoer$
DECLARE v_n int;
BEGIN
  SELECT count(*) INTO v_n FROM public.profiles p WHERE p.rolle = 'redaktion';
  IF v_n <> 1 THEN
    RAISE EXCEPTION 'HP_AKTOER_FEJL: % profiler har rollen redaktion (forventet præcis 1)', v_n;
  END IF;
  PERFORM set_config('request.jwt.claim.sub', (SELECT p.id::text FROM public.profiles p WHERE p.rolle = 'redaktion'), true);
END $hp_aktoer$;
SELECT public.red_fortryd_change_set(<sæt 7>) IS NOT NULL;   -- fejlpost 1235 → 1237
SELECT public.red_fortryd_change_set(<sæt 6>) IS NOT NULL;   -- fejlpost 1355 → 1359
SELECT public.red_fortryd_change_set(<sæt 5>) IS NOT NULL;   -- henviser_til 58 → 137
SELECT public.red_fortryd_change_set(<sæt 4>) IS NOT NULL;   -- henviser_til 1772 → 1035
SELECT public.red_fortryd_change_set(<sæt 3>) IS NOT NULL;   -- henviser_til 255 → 392
SELECT public.red_fortryd_change_set(<sæt 2>) IS NOT NULL;   -- henviser_til 178 → 298
SELECT public.red_fortryd_change_set(<sæt 1>) IS NOT NULL;   -- samme_som 58 → 137
COMMIT;
SELECT count(*) AS markeringer_tilbage FROM public.relation WHERE rolle IN ('henviser_til','fejlpost_af');   -- 0 efter alle 7
```
Fortrydes kun nogle af sættene, tages kun de linjer med; det sidste `SELECT` viser, hvor mange markeringer der er
tilbage.

Én markering kan også fortrydes alene. Men **samme_som 58 → 137 (sæt 1) må kun fortrydes, når markeringen 58 → 137 (sæt
5) er fortrudt først.** Den udskudte vagt fyrer kun ved INSERT/UPDATE af en markering, så den ser ikke, at markeringens
samme_som forsvinder. Kontrollørens afgørelse: en kendt rest (komponent-drift efter fjernet samme_som); klienten
ignorerer så markeringen.

**DDL** (kun hvis blokken skal ud igen, og efter at markeringerne er fortrudt; samme låseforbehold som ved deploy):
```sql
BEGIN;
SET LOCAL lock_timeout = '2s';
DO $hp_ddl_fortryd$ BEGIN
  IF EXISTS (SELECT 1 FROM public.relation WHERE rolle IN ('henviser_til','fejlpost_af')) THEN
    RAISE EXCEPTION 'HP_DDL_FORTRYD: fortryd markeringerne først';
  END IF;
END $hp_ddl_fortryd$;
DROP TRIGGER IF EXISTS trg_postmarkering_udskudt ON public.relation;
DROP TRIGGER IF EXISTS trg_postmarkering_vagt ON public.relation;
DROP FUNCTION IF EXISTS public.red_marker_post(bigint,bigint,text,bigint,text);
DROP FUNCTION IF EXISTS private.relation_postmarkering_udskudt();
DROP FUNCTION IF EXISTS private.relation_postmarkering_guard();
DROP FUNCTION IF EXISTS private.postmarkering_tjek(text,bigint,bigint,bigint);
DELETE FROM public.vocab WHERE scheme = 'rolle' AND code IN ('henviser_til','fejlpost_af');
COMMIT;
```

## Øvelse (lokalt 2026-12-01, opdigtet fixtur)

Lokal klynge (port 5541) med en frisk base som CI: bootstrap → schema → rls → migrations ×2 → rls. Fixturen genbruger
prods række-id'er med opfundne navne og tekster:
- kilde 3 har en placement-kæde (fixtures `relation-5b`, `placement-150`, `relation-2a` og `test-overview-mention.sql`'s
  `f6d_*`/`ov_*`). Den giver 12 oversigtsrækker, hver med en placement-partner;
- kilde 1 er ren legacy;
- samme_som-kanterne er som i prod.

- **MÅL:** grøn. 12 personer, oversigten giver netop de 12, og regel = server.
- **PRØVE:** `PRØVE OK` med 7 sæt, events 3/4/4/4/4/4/4 og md5'er, der passer (også for en tekst med mellemrum om sig).
  Bagefter uændret: 0 markeringer og samme antal ændringssæt.
- **MCP-formen** (ny base hp7_r2_fix/hp7_r2_skriv med præcis én redaktør-profil): hvert trin er udtrukket med
  `udtraek` fra denne fil og sendt som ét kald med `psql -v SHOW_ALL_RESULTS=off`, som MCP kun viser det sidste resultat.
  - MÅL gav `MÅL OK: {…}`, PRØVE `PRØVE OK: {…}` og SKRIV rapporten med `"commit": true`.
  - ANON-TJEK gav `ANON OK: {… 6}`, og fortryd-blokken nedenfor gav `markeringer_tilbage` 0, hvorefter MÅL var grøn igen.
  - Ingen tekst havde `\`-linjer eller uuid'er.
- **Fejlveje**, hver en ændring i en ydre transaktion, der rulles tilbage:

  | Ændring | Resultat |
  |---|---|
  | række mangler | `HP_MAAL_FEJL … mangler {1237}` |
  | levende | `… ikke levende = false {1355}` |
  | forkert udgave | `… uden koordinat i den forventede udgave {1772}` |
  | eksisterende markering | `… allerede 1 markeringer`, også i PRØVE |
  | to narrativer | `citatkilden (person 178, kilde 1) har 2 narrativer` |
  | regel ≠ server | `HP_OVERSIGT_FEJL: kun i klientreglen [[944, 3]]` |
  | ≠ forventede 12 | `HP_OVERSIGT_FEJL` med de 11 |
  | 58 har samme_som | `HP_MAAL_FEJL` |
  | 1235/1237 koblet | `HP_MAAL_FEJL` |
  | ikke redaktør (første runde) | `HP_MAAL_FEJL … rolle: medlem` |
  | 0 eller 2 redaktør-profiler | `HP_AKTOER_FEJL: 0/2 profiler har rollen redaktion` |
  | trigger mangler | `HP_MAAL_FEJL … blokken … er ikke i basen` |
- **SKRIV** på en kopi: COMMIT og rapport. ANON-TJEK = 6, og på en base uden markeringer `HP_ANON_FEJL … 0`. Gentaget
  SKRIV stopper i forhåndsvagten.
- **Verify-enheden** efter ceremonien: OK.
- **Fortryd:** fortryd af alle 7 nyeste først giver 0 markeringer, ingen samme_som for 58 og ingen forældreløs evidens,
  og MÅL er grøn igen.
- **Blokken:** udtræk, `psql -1` med `lock_timeout` og verify-enheden er øvet. Det samme er DDL-fortryd (rullet
  tilbage).
