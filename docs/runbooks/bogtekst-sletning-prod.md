# Sletning af bogens tekst: udrulning, mærkning og sletning i prod (#883)

> **Når blokken `klassisk-import` er i prod, må blokken her ikke rulles tilbage**, heller ikke fra et ældre commit. Se afsnittet »Tilbagerulning« i
> [klassisk-import](2026-12-26-klassisk-import-ddl.md).

Slettes en nulevende helt, kan bogens tekst om personen nu også forsvinde. Hvert tegn erstattes med `█`, og rækkerne bliver, så alle henvisninger
holder. Det gælder kun kilder, der er **mærket**. [Designet](../superpowers/specs/2026-12-25-sletning-af-bogtekst-design.md) siger hvorfor.

| Hvad | Hvornår | Kan det fortrydes? |
|---|---|---|
| **1. Udrulning** af blokken `bogtekst-sletning` | Én gang, efter projektejerens ja | Ja, til den første kilde mærkes |
| **2. Mærkning** af en kilde | Én gang pr. kilde, med et eget ja | **Nej.** Mærket kan hverken ændres eller fjernes, og bagefter kan blokken ikke rulles tilbage |
| **3. Sletning** af en person | Når nogen beder om det | **Nej.** Teksten er væk fra databasen |

**Udrulningen mærker ingen kilde og ændrer ingen data.** Så længe ingen kilde er mærket, sletter personsletningen det samme som før.

## 1. Udrulning

Kræver projektejerens ja, grøn CI, og at blokken er bygget på den SQL, prod har **nu**. Den er bygget på §123 (`PROD_SQL` i `tests/sql/test-bogtekst-upgrade.sh`).
Er der kommet en anden blok i prod siden, så flet den ind, ret `PROD_SQL`, kør `python3 tools/bogtekst-sletning-ddl/synk.py` og hele
opgraderingstesten igen, og lad ændringen godkende. Har den anden blok ændret en af de 11 funktioner, denne erstatter, stopper `--foer` med `BT_FOER_FUNKTION`.

Kør fra roden af et rent checkout af det godkendte commit:

```bash
zsh tools/bogtekst-sletning-ddl/koer-blok.zsh                      # tørløb: kontrol af filerne
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi                   # frisk kopi (docs/runbooks/sikkerhedskopi.md)
zsh tools/bogtekst-sletning-ddl/koer-blok.zsh --backup             # dump til generalprøven, ~/.private/bogtekst-sletning/
zsh tools/bogtekst-sletning-ddl/koer-blok.zsh --generalproeve <dumpfil>
zsh tools/bogtekst-sletning-ddl/koer-blok.zsh --foer
zsh tools/bogtekst-sletning-ddl/koer-blok.zsh --jeg-mener-det      # kalder selv kraev-frisk
zsh tools/bogtekst-sletning-ddl/koer-blok.zsh --efter
```

Varsl de andre sessioner først: kun én prod-ændring ad gangen, og ingen import må være i gang.

**Hvad der låses.** I generalprøven mærker læserne intet. **I prod blev ti af tabellerne (alle undtagen `source`) også låst for læsning, og blokken tog
25 sekunder** ([§124](../database-historik.md)). Der kan ikke **skrives** i disse 11 tabeller, fra blokken når dem, og til transaktionen er slut: `source`,
`haendelse`, `lineage`, `lineage_scheme`, `lineage_scheme_entry` og i `private`: `interpretation_observation`, `reimport_authorization`,
`source_observation`, `source_observation_text`, `source_record_anchor_event`, `source_record_placement`. En redaktør, der gemmer i samme øjeblik, venter.
Kan en lås ikke tages inden for 2 sekunder, afbrydes alt, og intet er ændret. Generalprøven udskriver tiden som `MAAL blok_til_commit` og stopper over 5
sekunder. På en lille testbase tog det ca. 0,2 sekunder; tiden med prods data kendes først fra generalprøven.

`db-rls.sql` skal ikke køres for sig: blokken sætter selv alle rettigheder.

Bagefter:

1. Kør `--efter` med det samme, og derefter Supabases `get_advisors`. De to nye tabeller må gerne stå som »RLS uden politik«; det er meningen.
2. Slet generalprøvens kopi, som scriptet beder om, og dumpet, når udrulningen er bekræftet. Begge rummer oplysninger om nulevende.
3. Tag en ny sikkerhedskopi. `gendan` på en kopi fra før udrulningen stopper med `AELDRE_DATABASE`, når den bruger mains `db-rls.sql`: kør blokken
   `bogtekst-sletning` fra `db-migrations.sql` på kopien, og prøv igen.
4. Flet PR'en, og skriv et afsnit i `docs/database-historik.md` og `docs/database-current-state.md`.

### Hvis noget går galt

- `STOP BT_INGEN_FRISK_KOPI`: tag en ny kopi med `kopi`, og kør igen. Intet er ændret.
- `STOP BT_SHA`: en fil er ændret efter godkendelsen. Kør intet; find ud af hvorfor.
- `BT_FOER_FUNKTION`: en funktion i prod er en anden end den, blokken er bygget på. Intet er ændret. Blokken skal bygges igen på prods SQL
  (`tools/bogtekst-sletning-ddl/synk.py`), ellers ruller den en nyere rettelse tilbage.
- `BT_FOER_IMPORT`: en import er i gang. Gør den færdig, eller fortryd den.
- `STOP BT_RULLET_TILBAGE`: hele transaktionen er væk. Koden over linjen siger hvorfor; udskriften ligger i `~/.private/bogtekst-sletning/`.
- `STOP BT_UDFALD_UKENDT` (forbindelsen faldt): kør `--foer`. Grøn betyder, at intet blev lagt på. `BT_FOER_BLOK_FINDES` betyder, at det blev det; kør `--efter`.
- `STOP BT_GP_ROLLER`: generalprøven mangler Supabases roller på din egen maskine. Opret dem én gang (`CREATE ROLE anon NOLOGIN;` og tilsvarende for
  `authenticated` og `service_role`; `postgres` skal kunne eje objekter).
- `STOP BT_LAASE` eller `BT_BLOK_LANGSOM` i generalprøven: blokken låser noget uventet, eller tager for længe. Udrul ikke; vis linjerne.

### Tilbagerulning

```bash
zsh tools/bogtekst-sletning-ddl/koer-blok.zsh fortryd-ddl                    # tørløb
zsh tools/bogtekst-sletning-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det    # kræver også en frisk kopi
```

Den kører `2026-12-26-bogtekst-sletning-ddl-fortryd.sql`: prods funktioner fra før sættes tilbage, og alt nyt fjernes. De 11 tabeller låses imens **helt**,
også for læsning; generalprøven stopper, hvis det tager over 1 sekund. **Den nægter**, når en kilde er mærket (`BT_FORTRYD_MAERKET`), eller når noget er
dækket (`BT_FORTRYD_DAEKKET`). De gamle regler ville ellers afvise de dækkede rækker eller lade teksten komme ind igen. Er der først mærket en kilde, er
vejen frem en ny rettelse, ikke en tilbagerulning.

## 2. Mærk en kilde

En præsensliste mærkes, når kilden oprettes, som led i importens egen ceremoni og før noget af teksten skrives. En kilde, der allerede er i databasen, fx en
stamtavle, kræver projektejerens svar i designets afsnit 9 og en egen prøve på en kopi. **Hver mærkning kræver projektejerens ja til netop den kilde.**

**Før den første mærkning** skal tre ting være på plads. Databasen kan ikke selv se, om kontrollisten er besvaret; det er kun skærmen, der spørger.

- PR'en er flettet, og den nye hjemmeside er i luften.
- Alle redaktører har genindlæst **alle** faner med redaktionen. En gammel fane viser ingen kontrolliste, og en sletning derfra kan ikke fortrydes.
- Tiden er målt på en kopi med prods data, hvor kilden er mærket: forhåndsvis og slet både en person fra listen og en, der ikke står på den. Sletningen
  skal holde sig klart under redaktørens grænse på 8 sekunder. Fra den første mærkning søger **hver** »Slet helt« også i bogens tekst.

1. Tag en frisk sikkerhedskopi (`kopi`, derefter `kraev-frisk`).
2. Slå kilden op, og læs titlen højt for den, der sagde ja: `SELECT id, titel FROM public.source WHERE id = <id>;`
3. Kør som ejer, i én transaktion, og sammenlign den udskrevne titel, før du skriver `COMMIT`:

```sql
BEGIN;
INSERT INTO private.bogtekst_sletbar(source_id, grund)
VALUES (<id>, 'Præsensliste over nulevende, DAA <år>');
SELECT m.source_id, s.titel, m.grund FROM private.bogtekst_sletbar m JOIN public.source s ON s.id = m.source_id;
-- COMMIT;   eller   ROLLBACK;
```

`grund` handler om udgaven, aldrig om en person: feltet kan ikke rettes. Fra nu af kan tekst fra kilden dækkes, og blokken kan ikke rulles tilbage.

## 3. Slet en person

Sletningen sker i redaktionen, som den plejer, og bogens tekst dækkes i samme transaktion. En person, der kun findes i bogen og ikke har en profil, slettes
med `red_slet_kildetekst`.

1. **Se forhåndsvisningen.** Den siger, hvor mange poster der dækkes, og hvilke bøger teksten bliver stående i, fordi de ikke er mærket.
2. **Tag stilling til hver linje på kontrollisten.** Den viser steder, hvor navnet kan stå i en tekst om en anden. Databasen kan ikke selv afgøre det.
   Står navnet dér, så vælg stedet; det dækkes for sig med `red_slet_kildetekst` og kan ikke fortrydes, heller ikke hvis profilen alligevel ikke slettes.
3. **Slet profilen.** Er der kommet noget nyt på listen imens, stopper sletningen med `BOGTEKST_PREVIEW_AENDRET`: se forhåndsvisningen igen.
4. **Ryd databasens egne filer.** PostgreSQL gemmer den gamle række, til der er ryddet op. Kør samme dag, som ejer og uden for en transaktion (psql):

```sql
SELECT format('VACUUM (VERBOSE) %s', tabel)
  FROM (SELECT DISTINCT tabel FROM private.bogtekst_steder() WHERE handling <> 'bliver') t ORDER BY tabel \gexec
```

   `VACUUM` rydder ikke rækker, en ældre transaktion stadig kan se. Står der i udskriften, at døde rækker ikke kan fjernes endnu, så find den åbne
   transaktion (`SELECT pid, xact_start, state FROM pg_stat_activity WHERE xact_start IS NOT NULL ORDER BY 2;`), og kør igen, når den er slut.
   `VACUUM` gør pladsen fri, men skriver ikke straks hen over den. Kræver en sag, at det sker med det samme, så aftal `VACUUM FULL` med projektejeren: den
   låser tabellen helt, imens den kører.
5. **Ryd uden for databasen:** listens arbejdsmappe på computeren og kopien i det private kilderepo, også dets historik. Projektejeren gør det selv.
6. **Tag en ny sikkerhedskopi.** De gamle kopier rummer stadig teksten og slettes af sig selv, når de bliver for gamle (højst 90 dage for egne kopier).
   Skal en gammel kopi tages i brug, så slet personen igen bagefter.

`BOGTEKST_IMPORT_AABEN` betyder, at listens import er skrevet, men ikke udgivet: udgiv eller fortryd den først.

**Intet om personen i git, i en PR eller i et issue:** hverken navn, id, tal eller dato. [Personsletningens runbook](personsletning-prod.md) siger, hvor
udskrifterne så ligger.

### Kendte begrænsninger

- **En ældre udgave af en biografi uden kilde** i ændringsloggen vises på kontrollisten, men kan ikke dækkes. Redaktøren kan altså se, at navnet står dér,
  men ikke fjerne det ad denne vej.
- **En sletning kan tage flere sekunder**, når kilden har mange store importgodkendelser, for hver af dem rummer hele listens tekst. Redaktørens grænse er 8
  sekunder. Bliver den nået, afbrydes sletningen, og intet er ændret. Prøv igen på et roligt tidspunkt; sker det igen, så stop og mål på en kopi.
- **En meget lang kontrolliste.** Er flere hundrede oplysninger om andre udgivet fra en fortolkning om personen, bliver kontrollisten så lang, at allerede
  forhåndsvisningen kan ramme grænsen på 8 sekunder. Ingen nuværende import kan lave det.
- **En dækket note om en anden kildeperson, der venter på at blive oprettet.** Den anden bliver i køen. Er kildepersonen erklæret død på et afgørelsesark, dækkes
  årstallene bag erklæringen sammen med noten, og oprettelsen afvises (`RELATION_PERSON_CREATE_YEARS_DRIFT`), til kildepersonen er afgjort igen.
  Er kildepersonen i en kontrolkørsels stikprøve, bliver kørslen `failed`, når noten dækkes, for arkets kontrolsummer dækkes med. Den accepterer da intet
  mere af sig selv; kør en ny kontrol, hvis den skal bruges.

- **Et citat fra en bog, der ikke er mærket,** nævnes ikke på kontrollisten. Dialogen siger, at andre bøger ikke er søgt igennem.
- **En godkendelse, der aldrig blev brugt,** til en post, der aldrig blev oprettet, kan rumme postens tekst og står ikke på listen.

## Det, der aldrig kan fortrydes

- **Et mærke** på en kilde.
- **Dækket tekst.** »Fortryd« i redaktionen bringer den ikke tilbage. Den findes kun i bogen og i gamle sikkerhedskopier.
- **Listens importfortrydelse.** Når en person i en udgivet import er dækket, kan hele importen ikke længere fortrydes.

## Det, der bliver tilbage

- Teksten i bøger, der ikke er mærket. I dag er ingen kilde mærket.
- Kontrolsummer af den gamle tekst. De kan ikke læses som tekst, men kan bruges til at bekræfte et gæt; de fleste ligger kun i `private`.
- At en post er dækket, hvor lang den er, og hvilken side den står på. Kun redaktionen kan se det.

En ny liste kan nævne personen igen. Databasen kender ikke navnet mere, så det er redaktøren, der skal svare rigtigt, når listens ark siger »her er
tidligere slettet en tekst« (designets afsnit 6).
