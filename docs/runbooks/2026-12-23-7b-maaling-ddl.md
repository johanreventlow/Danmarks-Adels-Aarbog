# Blokken `import-maaling`: tre funktioner, der stoppede importen på rigtige data

**Status:** i prod 2026-12-23. Resultatet står i `docs/database-current-state.md` §112. Kør ikke trin 6 igen.

Målekørslen af importen (7b) på en kopi af prod fandt tre fejl i databasens egne funktioner. Læsere og redaktører mærker intet til rettelsen; der er ingen import i prod
endnu. Blokken skifter kun funktionskroppe: den låser ingen tabeller, rører ingen data og varer et øjeblik.

| Funktion | Hvad gik galt | Rettelsen |
|---|---|---|
| `private.foraeldre_par_vaerdi_ok` | Skriver bogen »2 børn« og ikke »sønner« eller »døtre«, er kønnet ukendt, og hele godkendelsen blev afvist | Ukendt køn (`null`) er tilladt. Alt andet end tekst og `null` afvises stadig |
| `public.red_apply_reimport_family_create` | Stedet i bogen blev slået op på præcis start og slut. Importens udsnit er kun selve henvisningen, og databasens klausul er ofte hele afsnittet, målt fra et andet nulpunkt. Intet blev fundet | Den ene klausul, der omslutter udsnittet, findes af den nye `private.boerneklausul_observation`. Se koderne nedenfor |
| `private.assertion_binding_current` | Hvert kald sorterede hele fortolkningstabellen | Samme svar; kun promotionens egen fortolkning slås op |

`family_create` stopper elementet med en af tre koder, når stedet i bogen ikke er entydigt: `FAMILY_CREATE_KLAUSUL_UKENDT` (ingen klausul omslutter udsnittet),
`FAMILY_CREATE_KLAUSUL_FLERTYDIG` (flere gør) og `FAMILY_CREATE_KLAUSUL_TEKST` (klausulens tekst er en anden på stedet, fx efter en rettet kildetekst).

## 1. Hvad der skal være på plads

- CI på PR'en er grøn, og du står i et rent checkout af netop det godkendte commit.
- Ingen andre ændrer databasen imens (heller ikke en anden session), og importkæden står stille.
- Prods SQL er main `754e3763` (§111, blokken `person-kreds-622`). Denne kommando skal svare med ingenting; skriver den noget, så stop:

  ```sh
  git fetch origin main && git log --oneline 754e37634a2be7fb5b18358a121fd5d84d266705..origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql
  ```

Alt køres med ét script, både i generalprøven og i prod: `tools/7b-maaling-ddl/koer-blok.zsh`. Målet skal skrives hver gang (`prod` eller `lokal:<database>`); der er ingen
standardværdi. Scriptet viser kun tal, OK-linjer og koder. **Send aldrig filerne i `~/.private/7b-maaling/` til nogen eller ind i en chat**; de kan rumme oplysninger om
nulevende.

Blokkens udtræk (præcis ét par `-- BEGIN import-maaling` / `-- END import-maaling` i `db-migrations.sql`) har SHA-256
  `9486688e0a4134fe9f5cb85ab01982296361289dcdb31b04adc325c206722ec2`.
Scriptet kontrollerer den og de fire andre filers sum, før det opretter en forbindelse.

## 2. Udrulning, trin for trin

Kør ét trin ad gangen, og gå kun videre, når linjen i højre kolonne står der. Står der `STOP`, så gå til afsnit 3.

| Trin | Kommando | Skal slutte med |
|---|---|---|
| 1. Tørløb uden forbindelse | `zsh tools/7b-maaling-ddl/koer-blok.zsh` | `OK toerloeb`; `checkout` er PR'ens seneste commit |
| 2. Backup af prod (læser kun) | `zsh tools/7b-maaling-ddl/koer-blok.zsh prod --backup` | `OK backup: <fil>`. Notér også `OK backup_sha256` |
| 3. Generalprøve på en ny lokal kopi (rører ikke prod) | `zsh tools/7b-maaling-ddl/koer-blok.zsh lokal:ny --generalproeve <fil>` | `OK generalproeve`. Sidste linje er kommandoen, der sletter kopien |
| 4. Slet kopien, når generalprøven er læst | `dropdb impm_gp_<tid>` (scriptet skriver navnet) | ingen fejl |
| 5. Før-kontrol i prod (læser kun) | `zsh tools/7b-maaling-ddl/koer-blok.zsh prod --foer` | `OK foer` og `OK backup_passer`. Står der `BEMÆRK IMPM_NYE_DATA`, så gentag trin 2; trin 3 behøver ikke gentages |
| 6. Blokken i prod | `zsh tools/7b-maaling-ddl/koer-blok.zsh prod --jeg-mener-det` | `OK udrulning` |
| 7. Efterkontrol i prod (ændrer intet) | `zsh tools/7b-maaling-ddl/koer-blok.zsh prod --efter` | `OK efter` |
| 8. Aflevér | Vis linjerne fra trin 2, 3, 6 og 7 | Current-state (§112) og changelog skrives, og først derefter merges PR'en |

**Trin 3** kører før-kontrol, blok, verify, bevis, tilbagerulning, blok og verify på kopien. **Beviset** læser de bøger, prod allerede har; der er ingen import i prod at
prøve på. Det finder børnehenvisningerne med importens eget mønster og viser kun antal:

| Linje | Betydning |
|---|---|
| `bevis_henvisning_uden_koen` | henvisninger, den gamle form afviste (»2 børn«). Skal være over 0 |
| `bevis_parrets_form_afvist` | henvisninger, den nye form afviser. Skal være 0 |
| `bevis_klausul_praecis_en` | henvisninger, hvis klausul nu findes. Skal være over 0; sammenlign med `bevis_klausul_gammelt_opslag`, som er det gamle opslags tal |
| `bevis_klausul_ingen`, `_flere`, `_anden_tekst` | henvisninger, hvor `family_create` ville stoppe. Ingen fejl i blokken, men vis tallene |
| `bevis_gaeldende_bindinger` | gældende bindinger, regnet enkeltvis med den nye funktion. Skal være det samme som den samlede beregning, ellers stopper beviset |

Blokken ændrer ikke dækningskontrollen. Hvornår `ANALYZE` skal køres i selve importkæden, står i [L1b-runbooken §8.4, punkt 3](2026-12-20-7b-l1b-import-ddl.md).

## 3. Hvis noget går galt

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `IMPM_UDFALD_UKENDT` | Forbindelsen røg, eller du afbrød. Vi ved ikke, om ændringen nåede frem | Kør **ikke** trin 6 igen endnu. Kør trin 5: `OK foer` = den nåede ikke frem, kør trin 6 igen. `IMPORT_MAALING_FOER_FINDES` = den nåede frem, kør trin 7 |
| `IMPORT_MAALING_FOER_FINDES` | Blokken ligger der allerede | Kør trin 7 |
| `IMPORT_MAALING_FOER_KROP` | En funktion i prod er ikke den, blokken forventer. Intet er ændret | Stop, og vis linjerne |
| `IMPM_RULLET_TILBAGE` | Intet er ændret | Stop, og vis linjerne |
| `IMPM_OK_MANGLER` | Ændringen er lagt på, men kontrollen svarede ikke | Kør trin 7 |
| `IMPM_SHA`, `IMPM_UDTRAEK`, `IMPM_CHECKOUT` | Filerne er ikke de godkendte. Intet er kørt | Stop. Du står nok på en forkert gren |
| `IMPM_FORBINDELSE`, `IMPM_IKKE_LOKAL` | Ingen eller forkert forbindelse. Intet er kørt | Tjek netværket, åbn et nyt Terminal-vindue, og prøv igen |
| `IMPM_GP_BEVIS` med `IMPORT_MAALING_BEVIS_TOM` eller `_AFVIGER` | Kopien havde intet at prøve rettelserne på, eller de gav et forkert svar. Prod er ikke rørt | Udrul ikke. Vis linjerne |
| `IMPM_BACKUP`, `IMPM_GP_…`, `IMPM_BLOK_LANGSOM`, `IMPM_LAASE` | Backup eller generalprøve er ikke i orden. Prod er ikke rørt | Udrul ikke. Vis linjerne, og slet kopien |

## 4. Tilbagerulning

Kun efter projektejerens ja: `zsh tools/7b-maaling-ddl/koer-blok.zsh prod fortryd-ddl --jeg-mener-det` (filen
[`2026-12-23-7b-maaling-ddl-fortryd.sql`](2026-12-23-7b-maaling-ddl-fortryd.sql)). De tre funktioner får deres gamle kroppe, og hjælpefunktionen fjernes.

- `IMPORT_MAALING_FORTRYD_DATA`: en import er forberedt eller delvist skrevet. De gamle funktioner kan ikke gøre den færdig. Gør den færdig, eller fortryd den først.
- `IMPORT_MAALING_FORTRYD_TILSTAND`: blokken er ikke (uændret) i basen. Intet er ændret.
- `FEJL SQLSTATE 55P03`: en import blev skrevet imens. Intet er ændret; prøv igen.
- **Rækkefølge:** skal også `import-l1b-rester` og selve L1b rulles tilbage, køres denne fil FØRST. `2026-12-20-7b-l1b-import-ddl-fortryd.sql` kender kun de gamle kroppe og stopper
  ellers med `L1B_DDL_FORTRYD_DRIFT`.

`tools/7b-l1b-ddl/koer-blok.zsh` må fortsat ikke bruges. Dens sum af verify-enhederne passer ikke mere, så den stopper selv, før den opretter en forbindelse.
