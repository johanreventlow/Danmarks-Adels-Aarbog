# Runbook: kort spor 2 — datablokken (koordinater og godssteder fra Wikidata) og fortrydelsen

Spec: `docs/superpowers/specs/2026-12-03-kort-spor2-wikidata-design.md` (B, C, G.3–G.4). Værktøj:
`tools/kort-wikidata/runbook.py`; fortryd: `docs/runbooks/2026-12-03-kort-spor2-fortryd.sql`; test:
`tests/sql/test-kort-spor2-datablok.sh`.

**Forudsætninger:** DDL-blokken `kort-spor2-koordinater` er i prod (spec G.1). Web/mobil merges EFTER datablokken
(rækkefølgen er DDL → data → merge, spec G; slutreview M4): datablokken kræver kun DDL'en, og ellers ser læserne en
mellemtilstand med hule godspunkter og en kildelinje uden data. Merge FØR DDL lægger godslisten ned. Før DDL'en køres
`docs/runbooks/2026-12-03-kort-spor2-forudsaetning.sql` read-only; slutlinjen skal være
`KORT_SPOR2_FORUDSAETNING brud=0 koordinatændringer=0 live_brud=0 7b_finaliseret=0` (et tal > 0 stopper). Den
godkendte fil fra `flet.py` ligger i en privat mappe `P` (fx `~/.private/kort-spor2-wikidata/run1`):
`match-godkendt.jsonl` + `.sha256` + `.godkendt.json`, og `alle_steder.json` fra `udtraek.R`.

**Ingen skrivning til prod uden projektejerens ja.** Alle private filer (input, datablok, backup, udskrifter) bliver i
`~/.private/` — aldrig i repoet. Datablokken rummer steds- og godsnavne, ingen personer.

## Hvorfor data i filen og en sha ved siden af

Datablokken bærer data som SQL-literaler (som #409's runbook) i stedet for at indlæse den private fil i databasen.
Bindingen til det godkendte grundlag er:
- filens hoved og udskriftens sidste linje `KORT_SPOR2_BEVIS …` bærer sha256 for:
  - inputfilen og godkendelsesmærket;
  - matchfilen, arket og svarene (fra mærket);
  - `alle_steder.json`;
- beviset bærer desuden generatorens forventede tal (klynger, godsklynger, stedklynger, godser, nye godssteder);
- generatoren skriver `<fil>.sha256` ved siden af SQL'en. Operatøren tjekker den før hver kørsel, og den gemte udskrift
  bærer beviset.

Filen kan ikke bære sin egen sha. Derfor tjekkes `<fil>.sha256` uden for databasen.

## Hvorfor ingen BEGIN/COMMIT i filerne

Projektejeren har måske kun Supabase-MCP'en (ingen shell). Derfor har både datablokken og fortrydelsen ingen
psql-metakommandoer og ingen egen BEGIN/COMMIT. Kalderen omslutter dem med én transaktion:
- `psql -1`;
- MCP `apply_migration` (som kører indholdet i én transaktion). `execute_sql` på serveren `supabase` er read-only og kan
  ikke bruges til filerne; `supabase-write.execute_sql` kører multi-statement som én implicit transaktion, så vagten
  består, men `apply_migration` er vejen her;
- til prøver: `-c BEGIN -f <fil> -c ROLLBACK`.

Køres en fil alligevel uden en omsluttende transaktion, stopper dens første vagt med `KORT_SPOR2_IKKE_EN_TRANSAKTION`,
før noget er skrevet.

Gennem MCP vises SELECT-udskrift og NOTICE'er muligvis ikke. Kør i så fald kontrolforespørgslerne i trin 6 bagefter
(read-only `execute_sql`) og gem deres resultat som bevis.

## Trin

1. **Generér** (fra repo-roden):
   `python3 -I tools/kort-wikidata/runbook.py P/match-godkendt.jsonl P/kort-spor2-datablok.sql`
   - Udskriften er `datablok: … sha256 <sha>` og `sha-fil: …`. Notér sha'en.
   - En afvisning (`runbook afviser: …`) skriver intet. Ret årsagen (typisk i arket/flet) og generér igen under et nyt
     filnavn; generatoren overskriver aldrig.

2. **sha-tjek** (før hver kørsel, også prøverne): `cd P && shasum -a 256 -c kort-spor2-datablok.sql.sha256` (Linux:
   `sha256sum -c …`). Forvent `kort-spor2-datablok.sql: OK`, og at sha'en er den fra trin 1.

3. **Backup** af `place` og `estate` til `~/.private/kort-spor2-wikidata/` (mode 600) før prod-kørslen:
   - eksempel: `pg_dump -Fc --no-owner -t public.place -t public.estate -f ~/.private/kort-spor2-wikidata/daa-prod-<UTC>-foer-kort-spor2-data.dump`
     (forbindelsen fra `~/.Renviron`, vises aldrig);
   - notér filens sha256 og størrelse;
   - med kun MCP: projektejeren tager backup'en selv, eller den tages som tidligere ceremonier (se
     `docs/database-current-state.md`).

4. **Generalprøve** på en stand-in (lokal restore af et prod-dump efter DDL'en, eller en prod-kopi):
   1. **Datablok-prøve:** `psql -X -v ON_ERROR_STOP=1 -c BEGIN -f P/kort-spor2-datablok.sql -c ROLLBACK` (rulles
      tilbage). Forvent:
      - `KORT_SPOR2_DATABLOK skrevet=<n> sprunget=<m>`;
      - beviset som sidste linje før `ROLLBACK`.

      Gennemgå listen `KORT_SPOR2_SPRUNGET …`: hver linje skal have en forklaring (omdøbt gods, 7b, sammenlagt_i,
      ændret sted).
   2. **Kørsel:** `psql -X -1 -v ON_ERROR_STOP=1 -f P/kort-spor2-datablok.sql`, så verify-enheden
      `kort-spor2-koordinater` (skal give `OK`).
   3. **Fortryd-prøve og fortrydelse:**
      - prøve: `psql -X -v ON_ERROR_STOP=1 -c BEGIN -f docs/runbooks/2026-12-03-kort-spor2-fortryd.sql -c ROLLBACK`;
      - kørsel: `psql -X -1 -v ON_ERROR_STOP=1 -f docs/runbooks/2026-12-03-kort-spor2-fortryd.sql`;
      - forvent `KORT_SPOR2_FORTRYD fortrudt=<n> sprunget=0 fuld`, og at `place`/`estate` er som før datablokken
        (sammenlign md5 over rækkerne). Verify-enheden skal igen være grøn.
   4. **Tidsmåling (I4, OBLIGATORISK før prod):** mål vægtid for datablokken og for fortrydelsen (`\timing` eller `time psql …`). Mål også den
      længste enkeltsætning:
      - datablokken: én sætning pr. klynge, loft 110 s pr. sætning;
      - fortrydelsen: ÉT DO-statement for alle sæt, loft 15 min.

      Ligger fortrydelsen over ~10 min, så del den op, før den bruges i prod. Fx tilføj en `cs.id`-grænse i filen og
      kør den i bidder, nyeste først.

      Fortrydelsen bruger `lower(x_type) = 'place'` over ca. 12 tabeller pr. indsat sted (ingen indeks, seq scans), så
      tiden vokser med antallet af nye godssteder; den er ikke målt før generalprøven (slutreview M6). Skal
      fortrydelsen gå gennem MCP, skal den målte tid ligge godt under MCP's HTTP-timeout; ellers må kun psql bruges.
   5. Notér tal og tider i `docs/database-current-state.md`'s nye §, og læg udskrifterne i `~/.private/`.

   MCP-operatøren (uden shell) har ingen prøvevej: generalprøven (trin 4) sker altid på en stand-in med shell, og
   prod-kørslen gennem MCP gentager kun det, der er prøvet dér.

5. **Prod** — kun på projektejerens ja, i et vindue uden andre redaktører:
   1. sha-tjek (trin 2) og backup (trin 3);
   2. `origin/main` uden nye DB-commits siden generalprøven (memory: parallel DB-ændring ugyldiggør generalprøven);
   3. prøve: `psql -X -v ON_ERROR_STOP=1 -c BEGIN -f P/kort-spor2-datablok.sql -c ROLLBACK`. Tallene skal være som i
      generalprøven, eller forskellen skal være forklaret;
   4. kørsel: `psql -X -1 -v ON_ERROR_STOP=1 -f P/kort-spor2-datablok.sql 2>&1 | tee P/kort-spor2-datablok.udskrift`.
      Med kun MCP: `apply_migration` med filens indhold;
   5. gem udskriften (`KORT_SPOR2_SAET …`-listen og sidste linje `KORT_SPOR2_BEVIS …`) i `~/.private/` som bevis.

6. **Efter kørslen:**
   - verify-enheden `kort-spor2-koordinater` skal give `OK`;
   - kontrol, read-only:
     ```sql
     SELECT count(*) FROM public.change_set WHERE operation = 'kort_spor2' AND summary LIKE 'kort-spor2: %';
     SELECT count(*) FROM public.estate WHERE godssted_id IS NOT NULL;
     SELECT koord_kilde, count(*) FROM public.place GROUP BY 1;
     ```
     Antallet af sæt = `skrevet`. Ingen DDL, så `get_advisors` er ikke nødvendig.
   - Notér § i `docs/database-current-state.md`, `docs/changelog.md` og `docs/decisions.md` (spec G.6).

7. **Fortryd** — kun på ja, i et vindue uden aktive redaktører:
   1. prøve: `psql -X -v ON_ERROR_STOP=1 -c BEGIN -f docs/runbooks/2026-12-03-kort-spor2-fortryd.sql -c ROLLBACK`;
   2. kørsel: `psql -X -1 -v ON_ERROR_STOP=1 -f docs/runbooks/2026-12-03-kort-spor2-fortryd.sql`, eller MCP
      `apply_migration`;
   3. `KORT_SPOR2_FORTRYD … fuld` betyder, at alt er fortrudt. `delvis` betyder, at de listede sæt står:
      - `…_AFVIST`: et sted er i brug uden for sættet;
      - `…_DIVERGENS`: en nyere ændring;
      - `…_FEJL`: anden afvisning, med SQLSTATE.

      Afklar dem, og kør igen; filen er idempotent;

      **Kontrol efter fortrydelsen, read-only (kør den altid):** MCP viser ikke NOTICE, så en »delvis« fortrydelse kan
      ellers gå tabt. Sæt, der stadig står uden reversal (samme WHERE som `…-fortryd.sql` bruger til at finde dem),
      listes med:
      ```sql
      SELECT cs.id, cs.summary FROM public.change_set cs
       WHERE cs.operation = 'kort_spor2' AND cs.summary LIKE 'kort-spor2: %'
         AND cs.reverterer_id IS NULL
         AND NOT EXISTS (SELECT 1 FROM public.change_set r WHERE r.reverterer_id = cs.id)
       ORDER BY cs.id DESC;
      ```
      Tom liste = fuld fortrydelse. Hver række er et sæt, der står, og skal afklares (se koderne ovenfor);
   4. `KORT_SPOR2_FORTRYD_AKTIV_REDAKTOER` betyder, at en anden session har et åbent ændringssæt. Det kan også være
      autovacuum på `change_set`; er ingen redaktør aktiv, så kør igen;
   5. DDL'en bliver stående (spec G.5).

## Koder

**Datablok:**

| Kode | Hvornår | Hvad sker der |
|---|---|---|
| `KORT_SPOR2_IKKE_EN_TRANSAKTION` | filen køres uden omsluttende transaktion | fejl, intet skrevet |
| `KORT_SPOR2_STANDARD_STRINGS` | `standard_conforming_strings` er ikke `on` | fejl, intet skrevet |
| `KORT_SPOR2_AKTOER` | ingen redaktionsprofil | fejl, intet skrevet |
| `KORT_SPOR2_DDL_MANGLER` | DDL-blokken er ikke i basen | fejl, intet skrevet |
| `KORT_SPOR2_7B_MANGLER` | 7b's skriveliste findes ikke | fejl, intet skrevet |
| `KORT_SPOR2_ESTATE_SAET_EFTER_DDL` | et af filens godser er redigeret efter spor 2's DDL i et sæt uden for kort spor 2; fortryd/genkørsel kræver afklaring | fejl, intet skrevet |
| `KORT_SPOR2_SAET` | sætgrænsen holder ikke | fejl, alt rulles tilbage |
| `KORT_SPOR2_KONTROL` | retur-id, målværdier eller sætgrænse er forkerte | fejl, alt rulles tilbage |
| `KORT_SPOR2_SPRUNGET` | førtilstanden afviger, eller rækken står på en åben 7b-liste | klyngen springes over; resten skrives |

Slutlinjer: `KORT_SPOR2_DATABLOK` og `KORT_SPOR2_BEVIS`.

**Fortryd:**

| Kode | Hvornår | Hvad sker der |
|---|---|---|
| `KORT_SPOR2_IKKE_EN_TRANSAKTION` | filen køres uden omsluttende transaktion | fejl, intet fortrudt |
| `KORT_SPOR2_FORTRYD_AKTOER` | ingen redaktionsprofil | fejl, intet fortrudt |
| `KORT_SPOR2_FORTRYD_DDL_MANGLER` | inventaret findes ikke | fejl, intet fortrudt |
| `KORT_SPOR2_FORTRYD_AKTIV_REDAKTOER` | en anden session har et åbent ændringssæt | fejl, intet fortrudt |
| `KORT_SPOR2_FORTRYD_KONTROL` | uventet svar fra `red_fortryd_change_set` | fejl, intet fortrudt |
| `KORT_SPOR2_FORTRYD_AFVIST` | et indsat sted er i brug uden for sættet, eller dets id mangler | sættet springes over og listes |
| `KORT_SPOR2_FORTRYD_DIVERGENS` | en nyere ændring, eller en fremmednøgle i brug | sættet springes over og listes |
| `KORT_SPOR2_FORTRYD_FEJL` | `red_fortryd_change_set` afviser sættet af en anden grund | sættet springes over og listes med SQLSTATE |

Lock timeout og baglås stopper hele fortrydelsen. Slutlinje: `KORT_SPOR2_FORTRYD fortrudt=<n> sprunget=<m> <fuld|delvis>`.
