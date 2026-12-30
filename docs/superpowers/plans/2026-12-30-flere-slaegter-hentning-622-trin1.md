# Udsnit af registret, trin 1: databasen (#622 punkt 1b)

> **For den, der udfører planen:** brug superpowers:subagent-driven-development, opgave for opgave. Trinene er afkrydsningsfelter.

**Mål:** Fire opslag, som giver en gæst én slægt, to personers aner, navnelisten eller besiddelsernes slægter uden at hente hele registret.

**Opbygning:** Rækkerne læses af `SECURITY INVOKER`-funktioner under tabellernes egne regler. Kun udvælgelsen af en slægts personer og besiddelsernes slægter er `SECURITY DEFINER`, fordi den
læser lukkede tabeller og kun må prøve hver person én gang. Alt ligger i én navngiven blok, `udsnit-622`, sidst i `db-migrations.sql`, ordret som i `schema.sql`.

**Teknik:** PostgreSQL 17 (plpgsql), bash og python3 til tests, vitest til paritet med appens kode.

**Design:** [flere slægter, hentning](../specs/2026-12-30-flere-slaegter-hentning-622-design.md). Klienterne bruger ikke opslagene endnu; det er trin 2 og frem.

## Regler for alle opgaver

- Ingen ny tabel, kolonne, politik eller indeks. Ingen eksisterende funktion ændres.
- Alle funktioner: `STABLE`, `SET search_path=pg_catalog`, `plan_cache_mode=force_generic_plan`, svar med `version` 1. Tomme lister er `[]`, aldrig `null`.
- Adgang: `REVOKE ALL … FROM PUBLIC,anon,authenticated,service_role`, derefter `GRANT EXECUTE … TO anon,authenticated`.
- Synlighed i en `SECURITY DEFINER`-krop: `v_red OR public.entitet_offentlig('person', id)`, prøvet **før** der gås videre gennem personen. Slægter: `v_red OR status IN ('active','historical')`.
- Ugyldigt input giver `22023`. Et svar afkortes aldrig. En ukendt og en skjult person eller slægt giver samme svar: `NULL`.
- Roller sammenlignes med små bogstaver. Forældre er `partner`-rækkerne i den familie, hvor personen er `barn`, som i `byggFamilier`.
- `samme_som` tæller kun med en afklaret konklusion, i begge retninger, til gruppen er udtømt.
- Testdata er opdigtede. Prøvekopien bruges kun til antal og tider, og prototyper rulles tilbage.
- Prod røres ikke i denne plan. Hver opgave er én commit. Ingen push af en halv PR.

## Aftalen: navne og svar

| Funktion | Svar |
|---|---|
| `public_slaegt_udsnit_grundlag(p_slaegt_id bigint, p_person_id bigint) returns jsonb` (DEFINER) | `ider`, `kant`, `slaegter`, `koordinater`, `slaegter_uden_linje` |
| `public_slaegt_udsnit(p_slaegt_id bigint DEFAULT NULL, p_person_id bigint DEFAULT NULL) returns jsonb` | grundlaget uden `ider`, og rækkefelterne nedenfor |
| `public_ane_kreds(p_person_ids bigint[]) returns jsonb` | rækkefelterne, `koordinater`, `slaegter_uden_linje` |
| `public_navneliste(p_del integer) returns jsonb` | `del`, `personer` (med `er_barn`), `koordinater`, `slaegter_uden_linje`; i del 0 også `dele`, `samme_som`, `kontrolraekker` |
| `public_besiddelse_slaegter() returns jsonb` (DEFINER) | `besiddelser`: `[{estate_id, slaegter: [id]}]` efter `estate_id` |

**Rækkefelterne** har samme kolonner og orden som `public_slaegt_personer` og `public_slaegt_familier`, begrænset til udsnittet: `personer`, `familiemedlemmer`, `ugifte_familier`, `samme_som`,
`postmarkeringer`, `skilsmisser`, `foedenavne`, `adelsnavne`, `foraeldre_ukendt`. En familierække er med, når personen er med. `adelsnavne` gælder alle linjer.

- **`kant`**: id'er i udsnittet, der ikke er i kernen. Kun de kan mangle ægtefæller, børn eller søskende. Deraf bygger trin 2 `ikkeHeltHentet`.
- **`slaegter`**: de slægter, personen vises under. Kun udfyldt ved opslag på en person; ellers `[p_slaegt_id]`.
- **`koordinater`**: kolonner og orden som `public_person_koordinater_for`, uden dubletter og med linjernes stiftere, også når en stifter ikke selv er i udsnittet.
- **`kontrolraekker`**: `family_id, person_id, rolle` for (a) familier, hvor en post i en gruppe er barn: forældrene og gruppens poster; (b) familier, hvor mindst to partnere er i grupper: partnerne.
- **`dele`**: `1 + (højeste id, kalderen kan se) / 4000`. Del *n* dækker id `n*4000` til `n*4000+3999`.

**Kerne, kant og aner** i `public_slaegt_udsnit_grundlag`:

1. Kernen begynder med slægtens medlemmer (`person_slaegt_membership`, art `agnatic` eller `editorial`) og deres poster. Ved opslag på en person findes først `slaegter`: personens egne, ellers dem,
   vandringen fører til (`visesUnder`). Er der præcis én, bruges den slægt. Ellers begynder kernen med personen.
2. Fra hver post går den videre til alle i postens familier, og derfra videre fra poster, der ikke selv har et medlemskab i en slægt, kalderen kan se. En fundet post med medlemskab er med i kernen, men
   der gås ikke videre fra den.
3. Ét led mere omkring kernen (`kant`), og derefter alle aner til alle i kerne og kant (også `kant`). Poster for samme person hører sammen i hvert led.

Lofter: grundlaget 8.000 poster (`UDSNIT_STOR`), 100 led (`UDSNIT_LED`); anekredsen 600 poster (`ANE_KREDS_STOR`), 60 led (`ANE_KREDS_LED`). De 600 er loftet i
`public_person_koordinater_for`, som anekredsen genbruger; den største målte kreds for et par er 172. Forkerte parametre: `UDSNIT_INPUT`, `ANE_KREDS_INPUT`, `NAVNELISTE_INPUT`.

## Det skal prøves særskilt

Fem tilfælde, der let overses. Hver har en test i den nævnte opgave.

1. Tabellen med gemte slægtled venter på at blive bygget om, fx midt i en import: samme svar, beregnet højst én gang pr. kald (opgave 3).
2. En gæst spørger om en slægt, der er importeret, men ikke udgivet: `NULL`, også når nogle af dens personer er synlige (opgave 3).
3. To spurgte personer, hvor den ene er skjult: hele svaret er `NULL`, aldrig den synlige alene (opgave 4).
4. Et id-spænd uden synlige personer: tomme lister, ikke fejl, og klienten kan fortsætte (opgave 5).
5. Et gods, hvis eneste ejer er skjult: godset har `slaegter: []`, og svaret røber ikke ejeren (opgave 6).

---

### Opgave 1: Måleporten (afgør, om resten bygges)

**Filer:** `tools/udsnit-622/maal.sql` (prototype og måling i én transaktion, der ender med `ROLLBACK`). Kør mod en lokal kopi over unix-socket.

- [ ] Skriv prototypen af `public_slaegt_udsnit_grundlag` og `public_slaegt_udsnit` med **alle** felter fra aftalen. Slægtled læses direkte fra `private.person_kilde_koordinat` for de id'er, funktionen
      allerede har prøvet. Genbrug af `public_person_koordinater_for` er fravalgt: 71 ms for 1.321 poster i bidder à 600, målt 30/12, mod 62 ms for hele registret.
- [ ] Mål som gæst med prods indstillinger (`jit=off`, `random_page_cost=1.1`, `work_mem='2184kB'`, `max_parallel_workers_per_gather=0`): bedste af fem og første kald i en ny session, for hver slægt,
      og i samme kørsel de tre nuværende kald.
- [ ] **Porten:** for både Ahlefeldt og Reventlow højst 60 % af de tre nuværende kald tilsammen (30/12: 350 ms, altså ca. 210). Skønnet er tæt på grænsen: 136 ms for personer og familierækker, plus
      slægtled og evidens.
- [ ] Er det over: flyt `samme_som` og `postmarkeringer` til grundlaget (begge ender er allerede prøvet), og mål igen. Personer, familierækker, fakta og kilder må **ikke** flyttes; dér er tabellernes
      regler det sidste værn. Er det stadig over, så stop, og læg tallene frem for projektejeren.
- [ ] Mål den pakkede størrelse af svarene. Skriv alle tal i PR'en. Commit: `test(db): mål udsnit af registret på en lokal kopi (#622)`

### Opgave 2: Testdata og facit

**Filer:** opret `tests/sql/fixtures/udsnit-622-data.sql`, `tests/sql/udsnit_622_facit.py`, `tests/sql/test-udsnit-622.sh <præfiks> [--skriv]`.

Byg efter `tests/sql/test-person-kreds-622.sh`: to baser, gæst, medlem og redaktør, baserne slettes til sidst, og scriptet nægter at køre, hvis en af dem findes. Facit regnes i python af tabellernes rækker
(`pk.fuld()`), hentet som samme kalder, og medlemskaber hentet som ejer. Det må ikke kalde de nye funktioner.

- [ ] Testdata oven på `person-kreds-622-data.sql`, id'er fra 920000, tre slægter A og B (udgivet) og C (ikke udgivet):

| Tilfælde | Skal vise |
|---|---|
| A-medlem gift med person uden slægt, hvis far er B-medlem | faderen er i A's kerne, hans øvrige børn kun i kanten, hans aner er med |
| `samme_som` mellem en A-post og en B-post | personen er i begge udsnit med begge poster |
| Person med medlemskab i A og B | begge udsnit; `slaegter` har to; træet begynder hos personen |
| Person uden slægt og uden vej til en | `slaegter` er `[]`, og udsnittet er familien |
| Skjult (levende) person mellem to synlige | der gås ikke gennem ham, og hans id står ingen steder |
| Synlig person, hvis eneste slægt er C | for gæst: uden slægt, vandringen går videre. For redaktør: standser |
| Gruppe med to poster, den ene uden medlemskab | vandringen går videre fra posten uden |
| Gruppe, der skal afvises, fordi forældrene er forskellige, og hvor kun en `samme_som` tre led oppe afgør det | samme dom i udsnit og helt register |
| Ring i forældrene | funktionen standser |
| Gods ejet af en B-person, ét ejet af en ægtefælle uden slægt, ét kun af en skjult, ét uden ejer | B, ægtefællens slægt, `[]`, `[]` |

- [ ] Prøv, at facittet selv er følsomt: fjern én regel ad gangen i python, og se en forskel. Kør testen: rød med »funktionen findes ikke«.
- [ ] Commit: `test(db): testdata og facit til udsnit af registret (#622)`

### Opgave 3: Slægtsudsnittet

**Filer:** `schema.sql` lige efter `GRANT` for `public_slaegt_familier`; testen fra opgave 2. **Giver:** `public_slaegt_udsnit_grundlag` og `public_slaegt_udsnit` som i aftalen.

- [ ] Tilføj påstandene, og se dem fejle: for hver slægt og hver person i testdata er alle felter lig facit, i samme orden, for de tre roller. Mængden `ider` må i facit være regnet af rækkerne og skal være
      **lig**, ikke blot rumme.
- [ ] Parametre: begge sat, ingen sat → `22023 UDSNIT_INPUT`. Ukendt og skjult person, ukendt slægt og C som gæst → `NULL`; C som redaktør → svar.
- [ ] Samme svar, mens `private.koordinat_foraeldet` har en række, og `person_kilde_koordinat_beregn` kaldes højst én gang.
- [ ] Lofterne: 8.000 poster går, 8.001 giver `UDSNIT_STOR`; kædelængden tilsvarende.
- [ ] Skriv funktionerne. Den tredobbelte evidensløkke følger `public_slaegt_familier`, med id-lister som i `public_person_kreds`.
- [ ] Mutationer i hånden, noteret i PR'en: fjern synlighedsprøven i vandringen, i anerne og i `samme_som`; fjern anerne; fjern ét `ORDER BY`. Hver skal gøre testen rød.
- [ ] Commit: `feat(db): én slægts personer og familier i ét opslag (#622)`

### Opgave 4: Anekredsen

**Giver:** `public_ane_kreds(bigint[])`.

- [ ] Påstande: for alle par blandt 40 personer i testdata er svaret lig facit. Kredsen er: de spurgte, deres poster, deres ægtefæller og disses poster, og alle aner til dem alle.
- [ ] Input: `NULL`, `{}`, tre id'er eller `NULL` i listen → `ANE_KREDS_INPUT`. Samme id to gange = én person. Én skjult af to → `NULL`.
- [ ] Lofter: 600 poster går, 601 giver `ANE_KREDS_STOR`; 60 led går, 61 giver `ANE_KREDS_LED`; en ring standser uden fejl.
- [ ] Skriv funktionen (INVOKER). Commit: `feat(db): to personers aner i ét opslag (#622)`

### Opgave 5: Navnelisten

**Giver:** `public_navneliste(integer)`.

- [ ] Påstande: delene lagt sammen giver præcis alle synlige personer én gang, i id-orden, og `koordinater` og `slaegter_uden_linje` svarer til hele registrets, når dubletter af stiftere er fjernet.
- [ ] `kontrolraekker` er lig facit. Kun del 0 har de tre ekstra felter. Tomt spænd og en del efter den sidste → tomme lister. `NULL`, `-1`, `1000` → `NAVNELISTE_INPUT`.
- [ ] `dele` røber ikke en skjult: gør den højeste person levende, og se tallet følge den højeste synlige.
- [ ] `koordinater` for et spænd kan være over 600 poster. Hent dem i bidder à 600 gennem `public_person_koordinater_for`, eller filtrér `public_person_source_coordinates()`; vælg den hurtigste på kopien,
      og skriv tallet i PR'en. En del må højst tage 120 ms på kopien.
- [ ] Skriv funktionen (INVOKER). Commit: `feat(db): navnelisten i dele (#622)`

### Opgave 6: Besiddelsernes slægter

**Giver:** `public_besiddelse_slaegter()`.

- [ ] Påstande: for hvert gods, kalderen kan se, er `slaegter` foreningen af `visesUnder` for de synlige ejere, sorteret efter id. Ejerrollerne er `BESIDDELSE_ROLLER` i `packages/core`; en test læser
      konstanten og sammenligner med listen i funktionen.
- [ ] Skriv funktionen (DEFINER). Vandringen gøres samlet for alle ejere, ikke én ad gangen; højst 150 ms på kopien.
- [ ] Commit: `feat(db): hvilke slægter en besiddelse hører til (#622)`

### Opgave 7: Samme svar i appens egen kode

**Filer:** opret `web/src/data/__tests__/udsnit622.test.ts` og `tests/fixtures/udsnit-622.json` (skrives af testen i opgave 2 med `--skriv`). Ingen produktionskode.

- [ ] For hver slægt: `bygModel` på udsnittet og på hele registret giver samme `modelForSlaegt(...).persons`, og for alle i kernen samme navn, årstal, ægtefæller, børn, forældre og slægtled.
- [ ] For alle par: samme `computeRelationship` og samme `slaegtskabsKontekst` på anekredsen som på hele registret.
- [ ] For udsnit og anekreds: `canonicalIdById` er ens for alle poster i udsnittet, også i 100 runder med tilfældige, forkerte `samme_som`-kanter (fast frø). Uden anerne skal prøven kunne fejle.
- [ ] `besiddelsensSlaegter` på hele registret giver samme slægter som databasen, når standardslægten ikke regnes med.
- [ ] Commit: `test(web): udsnit giver samme svar som hele registret (#622)`

### Opgave 8: Blok, vagter og CI

**Filer:** `db-migrations.sql`, `db-verify.sql`, `tests/sql/test-udsnit-622-upgrade.sh`, `.github/workflows/ci.yml`, `tests/ikke-i-ci.txt`, `docs/decisions.md`.

- [ ] Blokken `udsnit-622` sidst i `db-migrations.sql`, uden egen transaktion, afsluttet med `NOTIFY pgrst, 'reload schema';`. Kroppene ordret som i `schema.sql`.
- [ ] Verify-enheden `udsnit-622` sidst: de fem funktioner findes i én form, rettigheder, `STABLE`, hvem der er DEFINER, og at INVOKER-kroppene hverken nævner `private.`, `_offentlig` eller `current_rolle`.
      Som gæst for hver udgivet slægt: ingen skjult i `personer`, `familiemedlemmer`, `kant` eller `koordinater`.
- [ ] Listen `c1` (S9) får de fem funktioner under `begge`.
- [ ] Opgraderingstesten efter `test-slaegtsmedlem-uden-linje-upgrade.sh`: rød før, grøn efter, to gange ændrer intet, tilbagerulningen giver prods katalog. `PROD_SQL` er det commit, hvis SQL er i
      prod den dag, PR'en åbnes; rækkefølgen er #990 → #991 → #976, så det skifter.
- [ ] `test-udsnit-622.sh` i samme CI-job som `test-person-kreds-622.sh`. Opgraderingstesten i `tests/ikke-i-ci.txt`, hvis de forrige også står dér.
- [ ] `docs/decisions.md`: hvorfor gæster må kalde de fem, hvorfor to er DEFINER, lofterne, og at de lukkes sammen med tabellerne, når web og app kommer bag betaling.
- [ ] Hele databasejobbet, `Rscript run-tests.R` og web-testene lokalt. Commit: `feat(db): udsnit-622 som blok med vagter og opgraderingstest (#622)`

### Opgave 9: Prod-script og generalprøve på kopien

**Filer:** `tools/udsnit-622-ddl/{koer-blok.zsh,foer.sql,fortryd.sql,gaest.sql}`, `docs/runbooks/2026-12-30-udsnit-622-ddl.md`, bygget efter `tools/nyeste-visninger-ddl/`.

- [ ] Kontrolsummer, tørløb, `--generalproeve`, `kraev-frisk` før prod, én transaktion med blok og verify-enhed. Tilbagerulningen er `DROP FUNCTION` for de fem.
- [ ] Gæstemålingen kører i en ny session: hvert kald højst 1,5 s ved første kald, for alle slægter og alle dele af navnelisten.
- [ ] Generalprøve på en lokal kopi. Uafhængigt review (Opus, high) af hele PR'en med særlig vægt på de to DEFINER-kroppe.
- [ ] Kladde-PR med titlen `[MERGE IKKE – prod-DDL først] feat(db): udsnit af registret (#622)` og målingerne fra opgave 1.

**Her stopper planen.** Udrulningen i prod kræver projektejerens særskilte ja, en frisk sikkerhedskopi og grøn CI, og kommer efter #990, #991 og #976 eller mellem dem efter aftale. Bagefter måles kaldene
i prod som gæst, og trin 2 får sin egen plan.
