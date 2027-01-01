# Tillægskernen: udrulning i prod (#883)

> **Alle fire blokke er kørt i prod:** `tillaeg-status` ([§127](../database-historik.md)) og `tillaeg-binding` ([§129](../database-historik.md)) 27/12,
> `tillaeg-kerne` ([§136](../database-historik.md)) 31/12 og `tillaeg-nye-personer` ([§139](../database-historik.md)) 1/1-2027. Afsnit 1-5 er derfor historik, bortset fra kodernes forklaring og tilbagerulningerne.
> **`tillaeg-nye-personer`** står i [afsnit 8](#8-blokken-tillaeg-nye-personer). Kør ikke `koer-blok.zsh tillaeg-kerne --efter` mere. Den er bygget
> oven på slægtsnavnene i mandslinjen (`slaegtsnavn-mandslinje`, [§137](../database-historik.md)), som var den nyeste ændring i prod før den.

Runbooken dækker tre blokke i [planen](../superpowers/plans/2026-12-26-tillaegskerne.md): `tillaeg-status` (opgave 5a, kørt; afsnit 1-3),
`tillaeg-binding` (opgave 2 og 3, kørt; [afsnit 4](#4-blokken-tillaeg-binding)) og `tillaeg-kerne` (opgave 4-12, kørt; afsnit 5-7). Hvordan et tillæg selv
udgives, og hvad man gør, når det går galt, står i [afsnit 7](#7-når-et-tillæg-skal-udgives). En fjerde blok, `tillaeg-nye-personer`, har sin
[egen plan](../superpowers/plans/2026-12-28-tillaeg-nye-personer.md) og står i [afsnit 8](#8-blokken-tillaeg-nye-personer).

Blokken `tillaeg-status` i `db-migrations.sql` tilføjer to funktioner, der kun læser:

- `private.tillaeg_tilstand`: en kontrolsum over alt det, et tillæg bygger på. Kan ikke kaldes udefra.
- `public.red_tillaeg_status`: viser redaktøren summen, og hvor en import står.

**Ingen data, tabeller eller andre funktioner ændres, og hjemmesiden og appen mærker intet.** Kræver projektejerens ja, og at blokken
`vielse-tekst` (#958, §126) er i prod og er den nyeste databaseændring dér (ellers: afsnit 3). Før-kontrollen stopper, hvis den mangler.
Blokken er prøvet på det SQL, der står som `PROD_SQL` i `tests/sql/test-tillaeg-upgrade.sh` (nu `6a83dd2f5`, fletningen af #958).

**Låse:** ingen tabel låses, så ingen læser eller redaktør venter. Blokken, verify-enheden og COMMIT sendes som én besked til serveren. Hver sætning har
højst 1 sekund, og en optaget lås venter scriptet højst 300 ms på; så rulles alt tilbage, og det prøves igen, højst 10 gange (`ANTAL udrulning_forsoeg`).
Generalprøven udskriver tiden som `MAAL blok_til_commit` og stopper over 1 sekund. Lokalt er den målt til 16 ms (tilbagerulningen 3 ms). COMMIT selv er ikke målt og har ingen grænse.

Scriptet viser kun tal, OK-linjer og koder. **Send aldrig filerne i `~/.private/tillaeg-kerne/` til nogen:** fejltekster og kopier kan rumme
oplysninger om nulevende.

## 1. Forløb

CI på PR'en er grøn, ingen anden session ændrer databasen imens, og PR'en er ikke merget endnu. Fra roden af et rent checkout af det
godkendte commit, én kommando ad gangen:

```bash
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-status                      # tørløb: kontrol af filerne
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi                             # frisk kopi (docs/runbooks/sikkerhedskopi.md)
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-status --backup             # dump til generalprøven, ~/.private/tillaeg-kerne/
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-status --generalproeve <dumpfil>
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-status --foer
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-status --jeg-mener-det      # kalder selv kraev-frisk
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-status --efter
```

Generalprøvens kopi og dumpet rummer oplysninger om nulevende: slet begge, når udrulningen er bekræftet.

`--generalproeve` og `--efter` måler kontrolsummen over 400 af basens personer. Kravet er under 2 sekunder. `BEMÆRK TILLAEG_LANGSOM` betyder, at det ikke er
overholdt: funktionerne må blive, men sig det til den, der bygger opgave 5b, for summen regnes dér to gange under lås.

Bagefter:

1. Kør Supabases sikkerhedstjek. Den eneste nye linje må være `authenticated_security_definer_function_executable` for `red_tillaeg_status`.
2. Skriv et afsnit i `docs/database-historik.md`, og opdatér `docs/database-current-state.md` og `docs/changelog.md`. Først derefter merges PR'en.

## 2. Hvis noget går galt

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `TILLAEG_TESTFLAG` | En variabel, der kun hører til de lokale prøver, er sat i din terminal; linjen siger hvilken. Intet er kørt | Skriv `unset <variablen>`, og kør igen |
| `TILLAEG_INGEN_FRISK_KOPI` | Kopien mangler, er for gammel, eller der er gemt noget siden. Intet er ændret | Tag en ny kopi, og kør igen |
| `TILLAEG_STATUS_FOER_FORGAENGER` | Blokken `vielse-tekst` er ikke i databasen. Intet er ændret | Læg den på først ([runbook](2026-12-26-vielse-tekst-ddl.md)) |
| `TILLAEG_STATUS_FOER_FINDES` | Funktionerne ligger der allerede | Kør `--efter` |
| `TILLAEG_STATUS_FOER_AFVIGER` | Databasen er ændret, siden blokken blev prøvet. Intet er ændret | Stop, og vis linjerne |
| `TILLAEG_RULLET_TILBAGE` | Hele transaktionen er rullet tilbage; linjen `FEJL` ovenover siger hvorfor | Ved `SQLSTATE 55P03` (låsen kom ikke efter 10 forsøg): vent et minut, og kør igen. Ved `57014` (en sætning tog over sin grænse på 1 sekund): vent, til basen er i ro, og prøv **én** gang til. **Kommer 57014 igen, så stop:** det er mængden af data, der er for stor til grænsen, og hvert nyt forsøg låser tabellerne et sekund for ingenting. Vis linjerne. Ellers stop, og vis linjerne |
| `TILLAEG_UDFALD_UKENDT` | Forbindelsen røg, eller fejlen kom under eller efter COMMIT, så ændringen kan være gennemført | Kør `--foer`. `OK foer`: intet er lagt på. `TILLAEG_STATUS_FOER_FINDES`: den er lagt på (ved en udrulning: kør `--efter`; ved en tilbagerulning: kør den igen) |
| `TILLAEG_AFBRUDT_EFTER` | Scriptet blev afbrudt, **efter** at ændringen var gemt; linjen siger, om blokken er lagt på eller fjernet | Kør den ikke igen. Efter en udrulning: kør `--efter`. Efter en tilbagerulning: kør `--foer` |
| `TILLAEG_STADIG_I_GANG` | En tidligere kørsel af scriptet arbejder stadig i databasen, selv om din egen forbindelse er væk. Så længe kan `--foer` ikke sige, om blokken er lagt på. Intet er ændret | Vent et par minutter, og kør `--foer`. Bliver det ved i over 10 minutter, så stop, og vis linjen; afbryd ikke noget i databasen selv |
| `TILLAEG_FOER` | Før-kontrollen er ikke grøn; linjen `FEJL` ovenover siger hvorfor. Intet er ændret | Slå koden i `FEJL`-linjen op |
| `TILLAEG_EFTER`, `TILLAEG_MAAL`, `TILLAEG_MAAL_TOM` | Efterkontrollen er ikke grøn, eller målingen af personsiderne svarede ikke eller målte på ingen rækker | Stop, og vis linjerne. Rul ikke tilbage uden at spørge |
| `TILLAEG_OK_MANGLER` | Kørslen gik igennem, men den linje, der skal bevise det, mangler | Kør den ikke igen. Kør `--efter`, og vis linjerne |
| `TILLAEG_FORBINDELSE` | Scriptet kan ikke forbinde, `psql` er for gammel, eller `~/.Renviron` peger ikke på prod. Intet er ændret | Se efter netforbindelsen, og om `psql --version` er mindst 15. Kør igen |
| `TILLAEG_IKKE_LOKAL` | Generalprøven må kun køre mod en lokal PostgreSQL, og noget i terminalen peger et andet sted hen. Intet er kørt | Åbn en ny terminal, og kør igen |
| `TILLAEG_IKKE_READ_ONLY` | En kontrol, der kun må læse, kørte ikke skrivebeskyttet | Stop, og vis linjen |
| `TILLAEG_CHECKOUT` | Scriptet er flyttet ud af repoet. Intet er kørt | Kør det fra roden af et helt checkout |
| `TILLAEG_BACKUP` | Der er ingen brugbar backup; linjen siger hvorfor. Blev der gemt noget imens, er dumpet kasseret | Kør `--backup` igen, når ingen redigerer. En fil, der ender på `.ufuldstaendig`, skal slettes |
| `TILLAEG_INGEN_BACKUP`, `TILLAEG_NYE_DATA` (kun en bemærkning) | Der er ingen backup, eller der er gemt noget siden den | Begynd forfra ved backuppen |
| `TILLAEG_LANGSOM` (kun en bemærkning) | Kontrolsummen over 400 personer tog over 2 sekunder | Blokken må blive. Sig det til den, der bygger videre |
| `TILLAEG_GP_DUMP`, `TILLAEG_GP_PLADS`, `TILLAEG_GP_KOPI`, `TILLAEG_GP_LOG` | Generalprøven kom ikke i gang: dumpet kan ikke læses eller ligger i repoet, disken er for fuld, eller kopien kunne ikke oprettes. Prod er ikke rørt | Ret det, linjen nævner, slet kopien, og kør generalprøven igen |
| `TILLAEG_GP_COPY`, `TILLAEG_GP_RESTORE_POST`, `TILLAEG_GP_RESTORE` | Kopien er ikke hel: rækkerne i en tabel, eller noget uden for Supabases egne skemaer, kom ikke med. Så kan resten af prøven være grøn uden at have set det, den skal. Prod er ikke rørt | Udrul ikke. Fejlfilen står i linjen (den kan rumme oplysninger om nulevende: del den ikke). Tag et nyt dump. Sker det igen, så stop, og find årsagen |
| `TILLAEG_GP_ANTAL` | Kopien har et andet antal rækker end basen, dumpet er taget af; linjerne siger i hvilke tabeller. Eller filen `<dump>.antal` mangler | Som ovenfor. Mangler filen, så tag et nyt dump med `--backup` |
| `TILLAEG_GP` | Et trin på kopien svarede ikke; linjen siger hvilket. Prod er ikke rørt | Udrul ikke. Kør én gang til på et nyt dump; sker det igen, så stop |
| `TILLAEG_SVARTID` | Personsiderne blev over 10 % langsommere på kopien | Er maskinen belastet, så kør generalprøven igen, når den er i ro. Ellers udrul ikke |
| `TILLAEG_GP_ROLLER` | Den lokale PostgreSQL mangler en af rollerne `anon`, `authenticated`, `service_role` og `postgres`. Prod er ikke rørt | Opret den, der mangler, med `createuser --no-login <navn>`, og kør generalprøven igen |
| `TILLAEG_SHA`, `TILLAEG_UDTRAEK` | Filerne er ikke dem, der blev godkendt. Intet er kørt | Stop |
| `TILLAEG_STATUS_FORTRYD_KERNE` | Kernen (opgave 5b) er lagt på og bruger funktionen. Intet er ændret | Rul blokken `tillaeg-kerne` tilbage først |

**Tilbagerulning.** Fjerner de to funktioner; ingen data røres. Kræver også en frisk kopi:

```bash
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-status fortryd-ddl --jeg-mener-det
```

## 3. Når en anden databaseændring kommer først

Kommer en anden databaseændring imellem: flet main ind, og sørg for, at blokken og verify-enheden stadig står sidst. Skift `PROD_SQL` til det, der nu er i
prod, pensionér den andens opgraderingstest (`tests/ikke-i-ci.txt`), og lad trin 5 rulle den nye ændring tilbage først. Har ændringen rørt en af de tre
funktioner i `foer.sql`, så ret md5 dér og `SHA_FOER` i `koer-blok.zsh`. Får en af de elleve tabeller en ny kolonne, er den med i summen af sig selv; ark fra
før skal laves om. Kommer der en ny tabel, bliver `test-tillaeg-kerne.sql` rød, indtil det er besluttet, om den skal dækkes. Bruger en funktion dynamisk SQL,
skal den også stå i `tests/sql/tillaeg-laase-inventar.py`. Projektejeren skal sige ja til det nye commit.

## 4. Blokken tillaeg-binding

**I prod 2026-12-27** ([§129](../database-historik.md)).

**Hvad den gør:** bogens ord om erhverv, vielse og skilsmisse kan bindes til oplysningerne, og der kan tages et ordret udsnit af bogens tekst. Fem nye
funktioner, seks ændrede (deriblandt læserens `public_person_facts`), tre nye regelrækker og en udvidet regel på tabellen
`private.interpretation_promotion_rule`. Ingen andre data ændres, og læserne skal ikke kunne se forskel.

### Forudsætninger

- Projektejerens ja til det bestemte commit, grøn CI på PR'en, ingen anden session ændrer databasen imens, og PR'en er ikke merget endnu.
- Blokkene `tillaeg-status` (§127) og `klassisk-import` (§128) er i prod og er de nyeste databaseændringer dér. Blokken er prøvet på det SQL, der står som
  `PROD_SQL` i `tests/sql/test-tillaeg-binding-upgrade.sh` (nu `22cda8f0b`). Ellers: flet main ind, skift `PROD_SQL`, se md5-summerne efter i
  `tools/tillaeg-kerne-ddl/foer-tillaeg-binding.sql` og i tilbagerulningen, og ret `SHA_BINDING_*` i `koer-blok.zsh`.

### Låse

Reglernes tabel låses helt fra det sted, hvor reglen skiftes, til COMMIT, og **læserens `public_person_facts` læser den tabel**. Mens låsen holdes,
venter læsere. Skiftet står derfor sidst i blokken, men verify-enheden kører også inden COMMIT. En optaget lås venter scriptet højst 300 ms på; så rulles
alt tilbage og prøves igen, højst 10 gange. Nye læsere stiller sig også i kø bag en ventende lås, så hvert forgæves forsøg kan give en pause på op til 300 ms.
Køres blokken igen, låses intet.

**Regn aldrig låsetiden ud fra kopien:** ved §128 var låsene holdt i 6,9 sekunder i prod mod 60-70 ms i generalprøven, altså omkring 100 gange længere.
For denne blok er den målt til 13-14 ms lokalt (tilbagerulningen 17 ms) på en lille, opdigtet base. Vælg et tidspunkt med få besøgende.

### Kommandoer

Fra roden af et rent checkout af det godkendte commit, én ad gangen:

```bash
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-binding                      # tørløb: kontrol af filerne
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi                              # frisk kopi
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-binding --backup             # dump til generalprøven
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-binding --generalproeve <dumpfil>
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-binding --foer
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-binding --jeg-mener-det      # kalder selv kraev-frisk
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-binding --efter
```

Vent med at åbne hjemmesiden, til `--efter` er færdig: målingen belaster basen og kan få forsiden til at ramme tidsgrænsen.

Bagefter som i afsnit 1: sikkerhedstjek (blokken gav ingen nye linjer 2026-12-27), slet generalprøvens kopi og dumpet, og skriv afsnittet i
`docs/database-historik.md`, før PR'en merges.

### Hvad man ser

- Generalprøven måler læserens svartid for 200 personer før og efter blokken: `MAAL person_facts_foer` og `MAAL person_facts_efter` (den hurtigste af
  mindst 5 og højst 40 kørsler, `ANTAL svartid_koersler`; efter cirka 10 sekunder stopper målingen). Er den efter over 10 % langsommere, stopper den med `TILLAEG_SVARTID`. Er
  `ANTAL svartid_raekker` 0, er intet målt, og både generalprøven og `--efter` stopper med `TILLAEG_MAAL_TOM`.
  `--efter` viser kun `MAAL person_facts`; hold den op mod tallet fra generalprøvens kopi med forbehold for, at prod er en anden maskine.
- `ANTAL laas_AccessExclusiveLock_interpretation_promotion_rule 1` i udrulningen er ventet. Generalprøven stopper ved andre låse.
- `MAAL blok_til_commit` er tiden med blokken i gang.

### Hvis noget går galt

Koderne i afsnit 2 om kopi, forbindelse, SHA og udfald gælder også her. Desuden:

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `TB_FOER_FORGAENGER` | `tillaeg-status` eller `klassisk-import` mangler. Intet er ændret | Læg dem på først |
| `TB_FOER_FINDES` | Blokken ligger der allerede | Kør `--efter` |
| `TB_FOER_AFVIGER` | En af de seks funktioner i prod er ikke den, blokken er prøvet på. Intet er ændret | Stop, og vis linjerne |
| `TILLAEG_SVARTID` | Læseren blev over 10 % langsommere på kopien. Prod er ikke rørt | Kør generalprøven igen, når maskinen er i ro. Gentager det sig, så udrul ikke |
| `TILLAEG_UDFALD_UKENDT` | Se afsnit 2 | Kør `--foer`: `OK foer` betyder, at intet er lagt på; `TB_FOER_FINDES`, at den er |

### Tilbagerulning

Sætter de seks gamle funktioner og den gamle regel tilbage og fjerner de fem nye funktioner og tre regelrækker. Kræver en frisk kopi:

```bash
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-binding fortryd-ddl --jeg-mener-det
```

Den låser begge regeltabeller helt og venter højst 300 ms på låsen ad gangen, som udrulningen; er den optaget, prøver scriptet igen (`ANTAL fortryd_ddl_forsoeg`).
Køres SQL-filen uden scriptet, skal det ske i én transaktion (`psql -1 -f …`).
Den nægter, og intet er ændret, med:

- `TB_FORTRYD_TRANSAKTION`: filen blev kørt uden `-1`; intet er ændret.
- `TB_FORTRYD_KERNE`: blokken `tillaeg-kerne` findes; rul den tilbage først.
- `TB_FORTRYD_BRUGT`: en binding bruger en af de tre nye regler. Vejen frem er en rettelse.
- `TB_FORTRYD_DRIFT`: en senere ændring har rørt en funktion eller en regel.

## 5. Blokken tillaeg-kerne

**Kørt i prod 31/12 (§136).** Afsnittet står, som det var før kørslen. Skal kernen rulles tilbage, så rul først de nyere blokke tilbage: `tillaeg-nye-personer`, hvis den er
lagt på, og derefter `slaegtsnavn-mandslinje` ([dens vejledning](2026-12-31-slaegtsnavn-mandslinje-ddl.md)).

**Hvad den gør:** gør det muligt senere at føje nye oplysninger fra en trykt liste til personer, der allerede er i databasen (et »tillæg«), i én samlet
udgivelse, der kan fortrydes. Blokken selv udgiver intet. 42 nye funktioner, 36 ændrede, én ny tom tabel (`private.tillaeg_udgivelse`), en ny trigger på
`private.creation_import`, to nye tomme kolonner på `private.creation_import_godkendelse` og to udvidede tabelregler. **Ingen rækker ændres, og hverken gæst,
medlem eller redaktør skal kunne se forskel.**

### Rækkefølgen i prod

**993 → Ahlefeldts import → 990 → 991 → denne blok (PR 976).** Hver kørsel har sit eget ja fra projektejeren. Bekræft rækkefølgen med ham, når der spørges om ja til
denne. Merge ikke til main, før Ahlefeldt-sessionen har meldt, at deres import er færdig, og projektejeren har sagt ja. Kommer noget andet i prod først, gælder
[afsnit 6](#6-når-udgangspunktet-skifter), før du går videre her.

### Forudsætninger

- Projektejerens ja til det bestemte commit, grøn CI på PR'en, ingen anden session ændrer databasen imens, og PR'en er ikke merget endnu.
- `tools/tillaeg-kerne-ddl/udgangspunkt.sh` peger på det SQL, der er i prod **nu** (`PROD_SQL`). Det er det eneste sted, udgangspunktet står.
- **Ingen udgivet bog er skjult** (7b, Bardenfleth og, når den er ført ind, Ahlefeldt). Se »En skjult bog« nedenfor.
- Bogprøven er grøn med det commit, bøgerne er ført ind med (`BOG_COMMIT` i samme fil): `bash tests/sql/test-tillaeg-bog.sh <præfiks>` på en lokal
  PostgreSQL over en socket. Den tager over en halv time og kører ikke i CI. Hele scriptet prøves lokalt med
  `tools/tillaeg-kerne-ddl/proev-lokalt-kerne.sh` på den base, bogprøven gemmer (`BEHOLD=<navn>`).
- Lokalt findes rollerne `anon`, `authenticated`, `service_role` og `postgres` (se afsnit 2, `TILLAEG_GP_ROLLER`), og generalprøvens dump er taget **efter**
  Ahlefeldts import.

### Låse

Funktionerne lægges på først og låser ingen tabeller. Til sidst i blokken låses importens fire tabeller (`creation_import`, `creation_import_godkendelse`,
`creation_import_disposition` og `reimport_event`), og verify-enheden kører, før der gemmes. Læsere af personsiderne bruger ikke de tabeller; en redaktør, der gemmer,
kan komme til at vente. En optaget lås venter scriptet højst 300 ms på; så rulles alt tilbage og prøves igen, højst 10 gange.

`MAAL laas_til_commit` er tiden fra den første låsende sætning, til der er gemt. Kravet er højst 1 sekund, og generalprøven stopper over det. **Tallet fra
kopien siger ikke, hvor lang tid det tager i prod:** §128 tog cirka 100 gange længere i prod end lokalt. Vælg et tidspunkt, hvor ingen redigerer.

### Kommandoer

Fra roden af et rent checkout af det godkendte commit, én ad gangen. Gå kun videre, når den forrige sluttede med en linje, der begynder med `OK`:

```bash
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-kerne                      # 1. tørløb: kontrol af filerne, ingen forbindelse
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi                            # 2. frisk kopi (docs/runbooks/sikkerhedskopi.md)
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-kerne --backup             # 3. dump til generalprøven
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-kerne --generalproeve <dumpfil>   # 4. hele forløbet på en lokal kopi
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-kerne --foer               # 5. før-kontrol i prod; læser kun
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-kerne --jeg-mener-det      # 6. blokken; kalder selv kraev-frisk
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-kerne --efter              # 7. efterkontrol; læser kun
```

Kun nr. 6 ændrer noget i prod. Uden et flag skrives der aldrig. Er der gemt noget siden backuppen, siger nr. 5 `BEMÆRK TILLAEG_NYE_DATA`: begynd
forfra ved nr. 2.

**Fejlfiler og kopier.** Alt, scriptet skriver, ligger i `~/.private/tillaeg-kerne/`, som kun du kan læse. En fejltekst fra databasen kan citere en række om en
nulevende. Efter en grøn kørsel sletter scriptet selv sine fejlfiler. Efter en rød nævner det dem i en `HUSK`-linje, uanset om det var `--backup`, generalprøven,
`--foer`, udrulningen, `--efter` eller tilbagerulningen: slet dem, når årsagen er fundet, og efter en rød generalprøve også kopien og dumpet. Efter en grøn
generalprøve nævner `HUSK`-linjerne kopien, som skal slettes med det samme, og dumpet, som `--foer` bruger endnu; slet det, når blokken er lagt på. Blev
generalprøven afbrudt, kan hjælpebasen `<kopi>_frisk` også ligge der; så står den i en `HUSK`-linje for sig.

**`MAAL reimport_event_tjek` og `MAAL creation_import_disposition_tjek`** i `--foer` er tiden, det tager at læse de to tabeller med de nye regler. Så længe er de helt
låst, når blokken lægges på, og grænsen er 1 sekund. Over 500 ms skriver scriptet `BEMÆRK TILLAEG_LANG_LAESNING`: læg så ikke blokken på, før du har talt med den,
der byggede den, for den bliver sandsynligvis afbrudt (57014). Prods server er ujævn (31/12: 12 til 2.679 ms for samme læsning), så kør først `--foer` igen: er begge tal
under 100 ms, så læg blokken på straks efter.

### Første generalprøve på en rigtig kopi: de øvrige afvigelser

Prod er ikke tegn for tegn som `schema.sql`. De forskelle, der er set på og er i orden, står med en begrundelse i
`tools/tillaeg-kerne-ddl/kendte-afvigelser.txt`; i dag kun de 22, prøvebasen har. En ny stopper med `TILLAEG_GP_AFVIGELSE`. **Regn med, at den første
generalprøve på en rigtig kopi stopper her**, måske to gange: først på det, blokken bruger (linjer med `foer`), så på resten af kataloget (`katalog`).
En linje med `ejer` er en funktion eller tabel, der i dumpet har en anden ejer end resten; kopien selv har kun én ejer. Gør sådan:

1. Åbn forslaget (filnavnet står i `STOP`-linjen). Det rummer navne på funktioner og tabeller, summer og tekniske beskrivelser, ingen data.
2. Find ud af for hver linje, hvorfor prod er anderledes, og om blokken stadig virker med det. En linje med `foer` er alvorligst: godkendes den, siger både `--foer` og
   udrulningen ja til den. Skriv begrundelsen til sidst på linjen, efter `prod: `, som siger, at den lokale prøve
   ikke skal vente afvigelsen på sin opdigtede base. Kan du ikke begrunde den, så stop.
3. Læg linjerne ind i `kendte-afvigelser.txt`, kør `python3 tools/tillaeg-kerne-ddl/synk.py`, commit, og få projektejerens ja til det **nye** commit.
4. Tag generalprøven forfra. Siger den `BEMÆRK TILLAEG_AFVIGELSE_VAEK`, passer en linje ikke på kopien. Er det en med `prod: `, er den forældet og kan fjernes ved
   lejlighed. De øvrige gælder prøvebasen og skal blive stående.

### Hvad generalprøven viser

Den tager længere tid end ved de to første blokke, for den fortryder hver udgivet bog helt på kopien, både før og efter blokken. Se efter disse linjer:

| Linje | Betyder |
|---|---|
| `ANTAL visning_afviger 0` | De gemte navne og leveår er dem, databasen selv regner ud |
| `OK efter_kerne` | Opsætningen (`private.import_tillaeg_config`) kan læses for alle importer |
| `OK katalog` | Alt, blokken lagde på, er som i en ny base af `schema.sql` og `db-rls.sql` |
| `ANTAL katalog_oevrige_forskelle_fra_schema` | Forskelle fra `schema.sql`, der var i forvejen; ikke blokkens. På prøvebasen er tallet 44: 20 gamle skrivefunktioner, hvis rettigheder er anderledes end i `schema.sql` (prod bruger kontraktversion 2 for livsbeskrivelserne: 14 er åbne for `authenticated` eller `service_role`, og 6 er lukkede), og to triggere, der skrives med andre parenteser efter en genindlæsning (hver tæller to linjer). Hver af dem skal stå i `kendte-afvigelser.txt` |
| `OK raekketal` | Hver tabel har lige så mange rækker på kopien som i dumpet |
| `OK afvigelser` | Alle forskelle mellem basen og `schema.sql` er kendte og begrundede |
| `OK gaest` | Gæst og medlem ser det samme som før og kan ikke kalde noget nyt |
| `OK fortryd_ens` | Hver udgivet bog kan skjules og fortrydes med præcis samme resultat som før blokken |
| `BEMÆRK TILLAEG_INGEN_FORTRYDELIG` | Ingen bog kunne fortrydes på kopien, heller ikke **før** blokken, fordi de 14 dage er gået, eller nogen har rettet i bogens personer. Så er kun beregningen sammenlignet. Sig det til projektejeren |
| `OK rundtur_foer`, `OK rundtur_efter` | Tilbagerulningen gav præcis det gamle katalog, og blokken kunne lægges på igen |

**Alt dette er indtil nu kun prøvet på opdigtede data** (én lille bog, 16 synlige personer). Generalprøven på kopien af prod er den første prøve af:

- om de rigtige bøger (7b, Bardenfleth og Ahlefeldt) fortrydes ens før og efter blokken, og hvor lang tid det tager
- om nogen rigtig person har en gemt visning, der afviger, og om alle importers opsætning kan læses
- om databasens funktioner i prod er præcis dem i `PROD_SQL`, og hvor mange øvrige forskelle der er fra `schema.sql` (44 på prøvebasen)
- svartiden for personsiderne med prods mængde af data

Låsetiden i prod kan heller ikke kopien vise; den ses først ved udrulningen.

### Bagefter

1. Kør Supabases sikkerhedstjek. Nye linjer må kun være `authenticated_security_definer_function_executable` for blokkens nye `red_`-funktioner. Alt om `anon` er en fejl.
2. Slet generalprøvens kopi (scriptet skriver kommandoen), dumpet med dets `.antal`-fil og de fejlfiler, en rød kørsel har nævnt. De kan alle rumme oplysninger om nulevende.
3. Skriv et afsnit i `docs/database-historik.md`, og opdatér `docs/database-current-state.md` og `docs/changelog.md`. Først derefter merges PR'en.
4. Skift udgangspunktet som i [afsnit 6](#6-når-udgangspunktet-skifter), næste gang der kommer en databaseændring.

### Hvis noget går galt

Koderne i afsnit 2 om kopi, forbindelse, SHA og udfald gælder også her. Desuden:

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `TK_FOER_FORGAENGER` | En af de blokke, der skal være der først, mangler; linjen siger hvilken. Intet er ændret | Læg den på først |
| `TK_FOER_FINDES` | Blokken, eller en del af den, ligger der allerede | Kør `--efter` |
| `TK_FOER_AFVIGER` | En funktion, blokken erstatter, er ikke den, blokken er bygget på; linjen siger hvilken. Intet er ændret | En anden ændring er kommet i prod. Stop, og følg [afsnit 6](#6-når-udgangspunktet-skifter) |
| `TK_FOER_REGEL` | En af de to tabelregler, blokken udvider, er ændret. Intet er ændret | Som ovenfor |
| `TK_FOER_TILSTAND` | En funktion eller tabel, blokken bruger, er ikke, som `PROD_SQL` giver den. I parentes står hvad: krop (tegn for tegn), egenskaber, adgang (ejer og rettigheder), kommentar/samme_navn, kolonner, regler (også indekser) eller triggere (også slået fra, og RULE). `event trigger <navn>` med `(ny)` er en event trigger, der ikke er en af Supabases egne; den kører, når blokken lægges på. Intet er ændret | I generalprøven: se `TILLAEG_GP_AFVIGELSE`. Kun i prod, og ikke på kopien: noget er ændret siden dumpet, eller det er en ejer eller en event trigger, som ikke kommer med over på kopien. Stop, og find ud af hvad. Er det i orden, så skriv selv linjen i `kendte-afvigelser.txt`: `foer`, navnet, summen efter `=`, `-` og begrundelsen |
| `TILLAEG_GP_AFVIGELSE` | Basen er anderledes end `schema.sql` på en måde, ingen har set på | Se »Første generalprøve på en rigtig kopi« ovenfor |
| `TK_FOER_RAEKKER` | En række i en af importens tabeller overholder ikke den nye tabelregel. Intet er ændret | Stop, og vis linjen |
| `TK_FOER_SKJULT` | En udgivet bog er skjult. Intet er ændret | Se »En skjult bog« nedenfor |
| `TK_FOER_PROFIL` | En import peger på en opsætning, der ikke findes. Blokken ville gøre den import umulig at skjule og fortryde. Intet er ændret | Stop, og vis linjen |
| `TILLAEG_GP_VISNING` (`TK_GP_VISNING: <antal>`) | Så mange personer har et gemt navn eller leveår, der ikke er det, databasen selv regner ud. Et tillæg, der rører en af dem, ville blive afvist med `TILLAEG_VISNING_AENDRET`. Prod er ikke rørt | Find personerne på kopien, og find årsagen. Rettelsen er `public.regen_person_visning(<id>)` for netop dem i prod; det er en ændring af data og kræver projektejerens særskilte ja. Tag så en ny kopi, og begynd forfra |
| `TILLAEG_EFTER` med `TK_EFTER_PROFIL` | En imports opsætning kan ikke læses efter blokken | Stop, og vis linjen. I prod: rul blokken tilbage |
| `TILLAEG_EFTER` med `TK_EFTER_TILLAEG` | En af importerne er et tillæg | Er et tillæg lagt ind siden, er det ventet. Ellers stop |
| `TILLAEG_EFTER` med `VERIFY_FAILED: tillaeg-kerne` | Blokken ligger der ikke, som den skal; teksten i udskriftens fil siger hvad. Også en række i `private.tillaeg_udgivelse` giver den: tabellen er altid tom, når ingen udgivelse er i gang | I prod: stop, og vis linjen |
| `TILLAEG_GAEST` med `TK_GAEST_ADGANG` | Gæst eller medlem kan kalde eller læse noget nyt | Rul blokken tilbage med det samme |
| `TILLAEG_GAEST` med `TK_GAEST_TOM` | Gæsten ser slet ingen personer. Kopien er tom eller ikke hel | Tag en ny backup. I prod: stop, og se efter, om hjemmesiden virker |
| `TILLAEG_GP_KATALOG`, `TILLAEG_KATALOG` | Kataloget er ikke, som det skal være efter blokken | Udrul ikke. I prod: stop, og vis linjerne; noget andet kan være ændret imens |
| `TILLAEG_KATALOG_TOM`, `TILLAEG_GP_FRISK` | Kataloget kunne ikke læses, eller den friske base af `schema.sql` kunne ikke bygges, så der er intet at sammenligne med. Prod er ikke rørt | Er checkoutet helt? Slet kopien og `<kopi>_frisk`, og kør generalprøven igen |
| `TILLAEG_INTET_KATALOG` (kun en bemærkning) | Der er ingen **grøn** generalprøve af præcis denne blok på maskinen, så `--efter` kunne ikke sammenligne kataloget | Var generalprøven grøn på en anden maskine, er det ventet. Ellers sig det til projektejeren |
| `TK_GP_IKKE_KOPI`, `TK_GP_REDAKTOER` | En kontrolfil er kørt mod andet end generalprøvens kopi, eller kopien har ingen redaktør at fortryde som | Kør kun filerne gennem `--generalproeve`. Mangler redaktøren, er kopien ikke hel: tag et nyt dump |
| `TILLAEG_GP_FORTRYD_IMPORT` | En udgivet bog kan ikke fortrydes på samme måde efter blokken som før, eller beregningen fejlede | Udrul ikke. Udskriftens navn står i linjen; den rummer kun id'er, tabelnavne og antal. Find årsagen, og læg den frem for projektejeren |
| `TILLAEG_GP_RUNDTUR` | Tilbagerulningen gav ikke det gamle katalog | Udrul ikke: så er der ingen vej tilbage |
| `TILLAEG_LAASE`, `TILLAEG_LAAS_LANG` | Blokken låste en tabel, den ikke må, eller holdt låsene over 1 sekund | Er maskinen belastet, så kør generalprøven igen, når den er i ro. Ellers udrul ikke |
| `TILLAEG_UDFALD_UKENDT` | Se afsnit 2 | Kør `--foer`: `OK foer` betyder, at intet er lagt på; `TK_FOER_FINDES`, at den er. `TILLAEG_STADIG_I_GANG`: vent; udfaldet er ikke afgjort endnu |

### En skjult bog

En bog har tre tilstande: udgivet, skjult og fortrudt. Med `tools/ny-udgave/bogstart.py` kan man gå fra udgivet til skjult og derfra enten udgive igen eller fortryde.

- **Før blokken** skal hver bog være enten udgivet eller fortrudt. Er en skjult, stopper `--foer` med `TK_FOER_SKJULT`. Afgør med projektejeren, om den skal udgives
  igen eller fortrydes, og gør det først.
- **Efter blokken** kan en bog stadig skjules og fortrydes som før; de to trin bruger ikke bogens facit. Fortrydelse kræver som altid, at de 14 dage ikke er gået,
  og at ingen har rettet i bogens personer.
- **Efter blokken kan en skjult bog ikke bare udgives igen.** `bogstart.py … udgiv` stopper med `BOG_FUNKTIONER: databasens funktioner er ikke dem, prøven kørte
  med`. Det er meningen: facit er bundet til de gamle funktioner. Vejen er at gentage prøveimporten på en frisk kopi, lave et nyt facit og så udgive. Skjul derfor
  ikke en bog »for en sikkerheds skyld« uden at regne med det arbejde.

### Tilbagerulning

Sætter de 36 gamle funktioner og de to gamle tabelregler tilbage og fjerner alt det nye. Ingen data røres. Kræver en frisk kopi:

```bash
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-kerne fortryd-ddl --jeg-mener-det
```

Kør derefter `--foer`; `OK foer` betyder, at alt er som før. Køres SQL-filen uden scriptet, skal det ske i én transaktion (`psql -1 -f …`).

**Der er en grænse, man ikke kan gå tilbage over:** tilbagerulningen nægter, så snart der er det mindste spor af et tillæg, også et forberedt, afvist eller fortrudt.
De gamle funktioner kender ikke tillæg og ville ikke længere kunne finde bogens ord om en nulevende. Det første spor er tillæggets profil. **Registrér derfor ingen
profil til et tillæg, før I er sikre på, at blokken skal blive.** Den nægter, og intet er ændret, med:

- `TK_FORTRYD_TRANSAKTION`: filen blev kørt uden `-1`.
- `TK_FORTRYD_BRUGT`: et tillæg er begyndt. Vejen frem er en rettelse i en ny blok.
- `TK_FORTRYD_DRIFT`: en senere ændring har rørt blokkens funktioner, tabel eller regler, eller kun en del af blokken findes. Rul den senere ændring tilbage først.

## 6. Når udgangspunktet skifter

Blokken `tillaeg-nye-personer` er bygget mod det SQL, der var i prod, da den blev skrevet. Hver gang en anden databaseændring kommer i prod først, skal udgangspunktet
flyttes; senest efter slægtsnavnene (§137). Ellers stopper `--foer` med `TN_FOER_AFVIGER` eller `TN_FOER_TILSTAND`, eller tilbagerulningen ville sætte forældede funktioner
ind. Prøver og scripts skal ikke skrives om. Gør det på PR'ens gren, i denne rækkefølge:

1. **Flet main ind** (`git merge origin/main`). Blokken og dens verify-enhed skal stadig stå **sidst** i `db-migrations.sql` og `db-verify.sql`.
2. **Løs funktioner, begge har ændret, i hånden**, både i blokkens sektion i `schema.sql` og i blokken; de to skal være ens. Uden for sektionen skal `schema.sql` være prods.
   En funktion, som en anden blok har ændret, og som denne også erstatter, skal bygge på den **nye** krop. Tag begge regler med, og prøv dem begge.
3. **Ret `tools/tillaeg-kerne-ddl/udgangspunkt.sh`:** `PROD_SQL` til main-commit'et med det SQL, der nu er i prod (hele id'et på én linje; CI henter det), en ny linje
   **øverst** i `TIDLIGERE` for hver ny blok (glemmes den, stopper `synk.py` og opgraderingstestens trin 0), og `BOG_COMMIT`, hvis bøgerne er ført ind med et nyere commit, eller den nye blok har erstattet en af importens funktioner. Ret kun `FORGAENGERE`, hvis denne blok bruger noget fra den nye.
4. **Kør `python3 tools/tillaeg-kerne-ddl/synk.py`.** Den henter de gamle funktioner fra `PROD_SQL`, skriver dem i før-kontrollen og tilbagerulningen og retter summerne i
   `koer-blok.zsh`. Kør den også, hver gang blokken, verify-enheden eller en af hjælpefilerne ændres. `synk.py --tjek` ændrer intet og siger, om noget mangler.
   Stopper den, er intet skrevet. Tre af stoppene skal et menneske tage stilling til:
   - **»tillaeg-nye-personer er ikke bygget på de nuværende udgaver«.** Prods udgave af en funktion er en anden end den, blokken er skrevet ud fra
     (`tools/tillaeg-kerne-ddl/byggegrundlag-nye-personer.txt`), så den andens regel kan være faldet ud i punkt 2, **selv om `schema.sql` og blokken er enige**. Sammenlign
     blokkens udgave med prods, og se især efter linjer, prod har **fjernet**, og som blokken stadig har. Skriv derefter den nye sum, som beskeden viser, i filen.
   - **»tilstanden … passer ikke til blokken«.** Før-kontrollens liste over de funktioner og tabeller, blokken bruger, er læst af det gamle `PROD_SQL`. Beskeden viser også de
     funktioner, blokken kun **kalder**, og som er ændret siden. Dem skal ingen bekræfte, så læs dem nu: virker blokken stadig med dem? Læs så listen igen på en
     lokal PostgreSQL: `python3 tools/tillaeg-kerne-ddl/synk.py --udgangspunkt <navn på en ny base>`. Den bygger basen, læser den og fjerner den igen.
     **Se også `kendte-afvigelser.txt` efter:** en godkendt linje med `foer` gælder én bestemt sum. Har den nye blok ændret en tabel eller funktion, der står dér, passer
     linjen ikke mere, og `--foer` siger nej i prod. Efter §137 er det seks tabeller med en ny trigger; deres nye summer er regnet ud og ikke målt i prod.
   - **»db-verify.sql passer ikke til blokken«.** Blokkens egen enhed skal have blokkens summer. En ældre enhed, der også kontrollerer en af funktionerne, skal have to:
     `CASE WHEN <blokken er der ikke> THEN '<sum>' ELSE '<sum>' END`, hvor den efter `THEN` er **prods** og den efter `ELSE` er **blokkens**. Når en anden blok har ændret
     funktionen, skal begge altså som regel skiftes.

   De øvrige stop siger, at noget mangler eller er skrevet forkert:

   | Beskeden begynder med eller rummer | Hvad gør du |
   |---|---|
   | »PROD_SQL skal være hele commit-id'et«, »… findes ikke ved …«, »… skal stå præcis én gang i …/udgangspunkt.sh« | Ret `udgangspunkt.sh`; kør `git fetch`, hvis commit'et ikke er hentet |
   | »TIDLIGERE … mangler en linje for«, »den nyeste blok i prod er«, »TIDLIGERE_FRA=… er ikke en blok« | Skriv den nye blok øverst i `TIDLIGERE` (punkt 3) |
   | »funktioner i schema.sql er hverken prods eller i blokken« | En funktion er rettet i `schema.sql` uden for blokkens sektion, `PROD_SQL` er forældet, eller mains udgave kom ikke med i fletningen |
   | »tillaeg-kerne er i prod og må ikke rettes« | Kernens blok, før-kontrol eller tilbagerulning er ændret. Læg prods udgave tilbage; en rettelse hører til i en ny blok |
   | »… er ikke ens med sin sektion i schema.sql«, »… må kun have funktioner og deres rettigheder«, »… skifter mere end kroppen på« | Blokken og sektionen er ikke ens, eller blokken gør noget, dens før-kontrol og tilbagerulning ikke kender |
   | »… erstatter funktioner, der er ens med dem før«, »… har linjer for funktioner, blokken ikke erstatter« | En anden blok har allerede lavet samme ændring. Tag funktionen ud af blokken og ud af `byggegrundlag-nye-personer.txt` |
   | »funktioner findes i mere end én form« | En funktion har fået nye argumenter, og den gamle er der stadig. Fjern den ene i `schema.sql` |
   | »kendte-afvigelser.txt linje …« | Ret linjen; en afvigelse skal have en skrevet begrundelse |
   | »… skal stå præcis én gang i koer-blok.zsh«, et mærke, der mangler, eller en funktion, der ikke kan læses (»argumentet«, »har intet sprog«, »har ingen krop«, »forventede netop ét SET«) | Filen er rettet i hånden, hvor den ikke må, eller en funktion er skrevet på en ny måde. Se efter i `git diff` |
   | »ikke ens med blokken og prods SQL« (kun `--tjek`) | Kør `synk.py` uden `--tjek` |
   | »kun en lokal PostgreSQL er tilladt«, »er ikke et nyt navn til en base«, »kunne ikke bygges«, »har ikke:«, »tilstanden kunne ikke læses«, »psql mod …« (kun med en base) | Basens navn eller miljøet er forkert. En halvt bygget base bliver liggende: slet den, og prøv igen |
   | »tilstanden … er ikke den, … har« (kun `--tjek-base`) | Kør `--udgangspunkt` igen, hvis basen er en ren base af `PROD_SQL` |

   Se til sidst ændringen igennem med `git diff`: står der en funktion, du ikke ventede, så find ud af hvorfor.
5. **Pensionér de andre blokkes opgraderingstests:** `tests/sql/test-tillaeg-nye-personer-upgrade.sh` afløser dem. Tag dem ud af `ci.yml`, og giv dem en linje i
   `tests/ikke-i-ci.txt`. `TIDLIGERE` sørger for, at deres tilbagerulning stadig prøves.
6. **Kør igen:** `test-tillaeg-nye-personer-upgrade.sh`, `test-tillaeg-kerne.sh`, `test-tillaeg-binding.sh`, `test-tillaeg-program.sh`, `test-tillaeg-ende-til-ende.sh`, `test-bogtekst.sh`,
   bogprøven `test-tillaeg-bog.sh`, `tools/tillaeg-kerne-ddl/proev-lokalt-nye.sh`, `python3 tests/sql/tillaeg-laase-inventar.py`, R-suiten og Python-suiten. Dan `laesere.tsv` igen
   (`docs/evidensbaseret-genimport/praesenslister-forundersoegelse/bogtekst/README.md`), hvis en ændring læser bogens tekst.
7. **Kør importprogrammet på en base, der er opgraderet fra prods SQL,** og ikke kun på en frisk. CI gør det ikke. Opgraderingstesten gemmer basen `<præfiks>_n`:
   `TILLAEG_PROGRAM_SKABELON=<præfiks>_n bash tests/sql/test-tillaeg-program.sh <nyt præfiks>`.
   **Tidskravene:** er maskinen optaget af andet, kan prøverne køres med `TILLAEG_TID_FAKTOR=3`, som ganger kravene. Så er alt andet end farten vist. De rigtige krav
   skal være vist mindst én gang uden faktoren på en maskine i ro. `koer-blok.zsh` nægter at køre med den (`TILLAEG_TESTFLAG`), så generalprøven og udrulningen
   altid har de rigtige grænser.
8. Commit, og få projektejerens ja til det **nye** commit.

**Om 991** (en nyligt død er skjult i ti år): hun er ikke nulevende, men gæsten ser hende ikke. En udgivelse med hende lykkes, og gæsten ser intet nyt om hende.
Et tillæg må ikke selv ændre, hvem der kan ses. Det kan ellers ske på to måder: listen giver det manglende dødsår for en skjult afdød, så personen bliver synlig, eller den
giver en fødselsdato efter 110-års-grænsen til en synlig afdød uden datoer, så personen skjules. Programmet sammenligner personerne én for én, stopper med `TILLAEG_VAEKST`,
nævner deres numre og skriver intet. Skriv datoen i Redaktionen først, og lav arket igen. Prøves af `nyligt_doed` i `tests/sql/test-tillaeg-program.sh` og i
`tests/testthat/test-apply-tillaeg.R`.

## 7. Når et tillæg skal udgives

Ikke en del af blokkens udrulning. Udgivelsen af hvert tillæg kræver projektejerens særskilte ja.

**Hvornår:** når ingen redigerer, og aldrig samtidig med en anden ændring i prod, en sikkerhedskopi eller en import. Udgivelsen er én transaktion på højst 360 sekunder; på en kopi med 14.000 fakta tog den 32, i prod omkring 150.
En redaktør, der gemmer imens, venter og kan efter cirka 8 sekunder få en fejl; så gemmer hun igen.

**Frisk statistik først.** Kør dette efter forslagskørslen og før udgivelsen, for sig selv og ikke i udgivelsens transaktion:

```sql
ANALYZE private.interpretation, private.interpretation_promotion, private.source_persona_identity, private.creation_import_write,
  private.creation_import_batch, public.fact, public.assertion, public.conclusion, public.citation, public.family, public.family_member;
```

Uden den læser databasen alle vielser igennem ved hvert tjek, og udgivelsen kan ramme tidsgrænsen, mens den holder redaktørerne ude.

| Hvad sker der | Hvad betyder det | Hvad gør du |
|---|---|---|
| `TILLAEG_LAAS_OPTAGET` | Nogen bruger de samme rækker. Programmet har selv prøvet tre gange. Intet er skrevet. Teksten efter koden siger hvilken lås; `P7` er ændringsloggen | Luk Redaktionen. Se i `pg_stat_activity`, om en sikkerhedskopi eller databasens egen oprydning (autovacuum) kører, og vent, til den er færdig. Kør **samme** pakke igen |
| `TILLAEG_GRUNDLAG_AENDRET` | Noget om personerne er ændret, siden arket blev lavet. Intet er skrevet | Lav et nyt ark, få det godkendt, og udgiv det |
| `TILLAEG_VISNING_AENDRET` | En persons gemte navn eller leveår ville ændre sig på en måde, arket ikke viste. Teksten siger hvilken person og hvilket felt. Intet er skrevet | Er personens gemte visning gammel, så se `TILLAEG_GP_VISNING` i afsnit 5. Ellers skal arket laves om |
| `TILLAEG_VAEKST` | Gæst eller medlem ville kunne se andet, end arket siger. Intet er skrevet | Nævnes en person, der bliver synlig eller skjult, så se »Om 991« i afsnit 6. Ellers stop: det kan være en fejl i en læseregel |
| `TILLAEG_STATUS_UKENDT` | Forbindelsen røg, og programmet kunne ikke se, om tillægget blev gemt | Se importens status med `red_tillaeg_status`, før du gør noget |

**En oplysning er koblet til den forkerte person:** fortryd **tillægget** først, og kør det igen med et nyt ark. Ret ikke koblingen i Redaktionen: så får den en ny
version, og hele tillægget kan ikke længere fortrydes (`INDHOLD_AENDRET`), heller ikke når koblingen sættes tilbage.

**En person i et fortrudt eller genåbnet tillæg er slettet helt.** Det gamle ark kan ikke bruges; det stopper med `TILLAEG_MAAL_UGYLDIG` (`personer`) eller
`IMPORT_SKREVET_DAEKNING_MANGLER`, og intet er skrevet. Sådan laves et nyt:

1. Er tillægget fortrudt, så genåbn det med `red_genaabn_import`. Er det allerede genåbnet, så gå videre.
2. Lav arket forfra med `red_tillaeg_status`, uden den slettede i målets `personer` og i arkets `personer`.
3. Behold hendes forslag i målets `fortolkninger` og i arkets `antal`, og giv hvert af dem en disposition med grunden `afvist`. Bogens ord i dem er dækket (`█`).
4. Få arket godkendt igen, for dets sum er en anden, og udgiv det.

Er alle tillæggets personer slettet, er der intet at udgive, og det genåbnede tillæg kan blive stående. Er den slettede med i et **udgivet** tillæg, kan tillægget ikke
længere fortrydes, og der skal intet nyt ark til.

**Før den første kilde mærkes som sletbar**, skal projektejeren tage stilling til de tre kendte rester i planens opgave 10 (tabellen under »Slet helt« efter et fortrudt tillæg).

## 8. Blokken tillaeg-nye-personer

**Kørt i prod 1. januar 2027** ([§139](../database-historik.md)). Generalprøven på en kopi af prod var grøn 1. januar 2027. Supabases rolle `service_role` må i prod kalde `_version_delete_row`; før-kontrollen,
verify-enheden og tilbagerulningen siger ja til præcis den ene rolle på den ene funktion (`tools/tillaeg-kerne-ddl/kendte-afvigelser.txt`).

**Hvad den gør:** et tillæg kan også oprette de børn og ægtefæller, en trykt liste har, og databasen mangler. Uden blokken kan et tillæg kun opdatere dem, der er der i forvejen.
27 nye funktioner og 24 ændrede; ingen tabeller, og ingen rækker ændres. **Gæster og medlemmer skal ikke kunne se forskel, når blokken er lagt på.**

**Redaktøren mærker én forskel med det samme, også uden et tillæg:** slettes et barn med »Slet helt«, bliver forældrenes vielse stående. Før blev den slettet med barnet
(`docs/decisions.md`, 31/12). Er den slettede selv en af ægtefællerne, slettes vielsen som før. Kontrollisten viser det, der bliver.

### Hvad der kan ses, når et tillæg bruger den

Det sker først ved den første liste med nye personer, som kræver sit eget ja. Alle nye oprettes som levende og private, også når listen viser en død; en redaktør gør en død synlig bagefter.

- **En gæst eller et medlem kan se, at en kendt person har fået et ægteskab mere, men ikke med hvem.** Den nye ægtefælles navn og oplysninger vises ikke.
- **Får et afdødt par et nyt barn, der lever, lukkes parrets familie for gæster og medlemmer,** som reglen er for alle familier med en nulevende. Kilden på parrets vielse kan de så ikke se
  mere, og familiens årstal tæller ikke med i forældrenes viste årsspænd. Arket viser hvilke familier, før det godkendes.

### Rækkefølge og forudsætninger

- `tillaeg-kerne` (§136) og `slaegtsnavn-mandslinje` (§137) er i prod; mangler en af dem, stopper `--foer` med `TN_FOER_FORGAENGER`. `PROD_SQL` i
  `tools/tillaeg-kerne-ddl/udgangspunkt.sh` er det SQL, der er i prod **nu**.
- Bogprøven er grøn: `BEHOLD=<navn> bash tests/sql/test-tillaeg-bog.sh <præfiks>` (over en halv time, ikke i CI), og derefter hele scriptet på den base, den gemmer:
  `bash tools/tillaeg-kerne-ddl/proev-lokalt-nye.sh <navn> <nyt præfiks> <ny mappe>`.
- **Læg blokken på, før det første tillæg udgives.** Ligger der allerede et tillæg i databasen, er blokken stadig prøvet med det, men kernens sammenligning af bøgernes fortrydelse
  i generalprøven kan så afvige, og det skal først forklares.
- Ingen import er i gang: halvt skrevet, skrevet uden at være udgivet, eller skjult (`TN_FOER_IMPORT`). En, der kun er oprettet, gør ikke noget.
- Som ellers: projektejerens ja til det bestemte commit, grøn CI, frisk kopi, og ingen anden ændrer databasen imens.

### Låse

Blokken udskifter kun funktioner og låser ingen tabel, så ingen læser eller redaktør venter. Lokalt tager den omkring 40 ms; tallet fra prod er ukendt. Tilbagerulningen
låser ni af importens tabeller for skrivning, mens den ser efter spor. Læsere venter ikke; en udgivelse i gang får lov at blive færdig, og scriptet prøver igen
op til 10 gange (omkring 13 sekunder). Varer udgivelsen længere, giver scriptet op, og intet er ændret; kør det igen, når udgivelsen er færdig.

### Kommandoer

Som i [afsnit 5](#kommandoer-1), med det andet bloknavn:

```bash
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-nye-personer                      # 1. tørløb: kontrol af filerne, ingen forbindelse
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi                                   # 2. frisk kopi
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-nye-personer --backup             # 3. dump til generalprøven, taget efter kernen
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-nye-personer --generalproeve <dumpfil>   # 4. hele forløbet på en lokal kopi
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-nye-personer --foer               # 5. før-kontrol i prod; læser kun
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-nye-personer --jeg-mener-det      # 6. blokken; kalder selv kraev-frisk
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-nye-personer --efter              # 7. efterkontrol; læser kun
```

Linjerne er dem fra afsnit 5. `OK efter_nye` kommer i stedet for `OK efter_kerne`: hver imports opsætning kan læses, rollekontrollen siger nej til gæst og medlem, og tallet er antallet af
tillæg i databasen. **Kør ikke `koer-blok.zsh tillaeg-kerne --efter` bagefter:** den sammenligner med
databasen, som den var før denne blok, og kan derfor sige `TILLAEG_KATALOG`, selv om alt er i orden.

### Hvis noget går galt

Koderne i afsnit 2 og 5 gælder også her. Desuden:

| Kode | Hvad er sket | Hvad gør du |
|---|---|---|
| `TN_FOER_FORGAENGER` | En af de blokke, der skal være der først, mangler; linjen siger hvilken. Intet er ændret | Læg den på først |
| `TN_FOER_FINDES` | Blokken, eller en del af den, ligger der allerede | Kør `--efter` |
| `TN_FOER_AFVIGER` | En funktion, blokken erstatter, er ikke kernens; linjen siger hvilken. Intet er ændret | En anden ændring er kommet i prod. Stop, og byg blokken om, så den tager den med |
| `TN_FOER_IMPORT` | En import er ikke lukket; linjen siger hvilken. Intet er ændret | Gør importen færdig, eller fortryd den, og prøv igen |
| `TN_FOER_TILSTAND` | En funktion eller tabel, blokken bruger, er ikke, som kernen og prods SQL giver den. Ordene i parentes er forklaret ved `TK_FOER_TILSTAND` i afsnit 5. Intet er ændret | Som ved `TK_FOER_TILSTAND` |
| `TILLAEG_EFTER` med `TN_EFTER_PROFIL` | En imports opsætning kan ikke læses efter blokken | Stop, og vis linjen. I prod: rul blokken tilbage |
| `TILLAEG_EFTER` med `TN_EFTER_ADGANG` | Redaktionens rollekontrol lader en gæst eller et medlem komme igennem | Rul blokken tilbage med det samme, og find årsagen |
| `TILLAEG_EFTER` med `VERIFY_FAILED: tillaeg-nye-personer`, eller udskriften mangler blokkens linje | Blokken ligger der ikke, som den skal | I prod: stop, og vis linjen |

### Slægtsnavnene i mandslinjen (§137)

De to blokke deler ingen funktion, men de virker sammen:

- Får en far et slægtsnavn, og opretter et tillæg et barn til ham, får barnet det arvede navn med det samme. Kendte personers viste navne ændres ikke.
- Rettes farens slægtsnavn bagefter, lukker det ikke tillæggets frist og hindrer ikke fortrydelsen; børnenes viste navn følger med.
- Slettes et barn med »Slet helt«, søges det også under sit eget registrerede slægtsnavn, når det afgøres, om forældrenes vielse kan blive.

### Når blokken skal bygges om

Kommer en anden databaseændring i prod imellem, så følg [afsnit 6](#6-når-udgangspunktet-skifter).

### Tilbagerulning

Sætter prods nuværende udgave af de 24 funktioner tilbage og fjerner de 27 nye. Ingen data røres. **Bagefter sletter »Slet helt« af et barn igen forældrenes vielse, og det kan ikke
fortrydes.** Kræver en frisk kopi:

```bash
zsh tools/tillaeg-kerne-ddl/koer-blok.zsh tillaeg-nye-personer fortryd-ddl --jeg-mener-det
```

Kør derefter `--foer`; `OK foer` betyder, at alt er som før blokken. Skal slægtsnavnene (§137) eller kernen (§136) også rulles tilbage, så gør det bagefter og i den
rækkefølge. Så længe denne blok ligger der, nægter kernens tilbagerulning med `TK_FORTRYD_DRIFT`. **Slægtsnavnenes tilbagerulning nægter ikke, men må heller ikke køres først:**
»Slet helt« bruger derefter en funktion, der er væk, og fejler, til blokken også er rullet tilbage eller slægtsnavnene er lagt på igen.

**Efter det første gemte tillæg med en ny person er der ingen vej tilbage, heller ikke når tillægget er fortrudt, eller de nye er slettet helt.** Kernens funktioner kan
kun fortryde og slette det, kernen selv skriver. De ville lade den nye person ligge, eller ikke finde alle steder, hun er nævnt. Vejen frem er da en rettelse i en ny blok.
Tillæg med kun kendte personer hindrer ikke tilbagerulningen; dem kan kernen fortryde bagefter. Den nægter, og intet er ændret, med:

- `TN_FORTRYD_TRANSAKTION`: filen blev kørt uden `-1` eller med et andet isolationsniveau end `read committed`. Brug scriptet; det sætter begge dele.
- `TN_FORTRYD_BRUGT`: et tillæg har haft en ny person. Linjen siger, hvor mange spor der er på kort, i godkendelser, trin og koblinger og i det skrevne; aldrig hvem.
- `TN_FORTRYD_IMPORT`: en import er ikke lukket. Gør den færdig, eller fortryd den, og prøv igen.
- `TN_FORTRYD_DRIFT`: en senere ændring har rørt en af de 51 funktioner, eller kun en del af blokken findes. Rul den senere ændring tilbage først.

**Kør ikke `db-rls.sql` eller `schema.sql` fra et checkout med blokken efter en tilbagerulning.** De ville lægge dele af den på igen.
