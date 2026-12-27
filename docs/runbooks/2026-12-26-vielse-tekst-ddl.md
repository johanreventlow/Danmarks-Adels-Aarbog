# Fri tekst på vielser: udrulning i prod

> **Kørt i prod 2026-12-27:** se [§126](../database-historik.md).

Blokken `vielse-tekst` i `db-migrations.sql` (#883): fri tekst på vielser og skilsmisser følger hele familien, ligesom kilde og note. Dato og sted ses fortsat, når
begge ægtefæller må ses. Ingen data ændres. Kræver projektejerens ja, §121 i prod, og at ingen import er åben.
Bygget og prøvet på prods SQL efter §125 (`00253ce7f`).

Ændringen rummer funktionen `private.er_kun_dato(text)`, politikkerne `anon_read` og `auth_read` på `assertion` og `fact_stedform_laes` og `redaktion_read` på
`fact_stedform`. De to tabeller er låst, også for læsning, fra politikkerne til COMMIT, og gæster venter imens. Vinduet er gjort så kort som muligt:

- Uden låse: `foer.sql`, funktionen og kontrollen af den.
- Med låsene, som én besked til serveren: politikkerne, en kontrol af deres tekst, ét opslag som gæst og COMMIT. Ingen ture over nettet undervejs.
- Efter COMMIT, uden låse: hele verify-enheden og den fulde gæstekontrol i `--efter`.

Generalprøven udskriver vinduet som `MAAL blok_til_commit` og stopper over 1 sekund. Lokalt er det målt til 5-13 ms.

**Prod kan være langsommere end målt.** Ved en tidligere udrulning tog 97 sætninger 23 sekunder i prod og under 1 sekund på kopien. En gæsts kald stopper efter 3 sekunder.
Derfor har hver del med låsene en grænse, tilsammen 2,2 sekunder; overskrides en af dem, rulles alt tilbage. COMMIT selv er ikke målt og har ingen grænse. Kør, når der er få på siden.

En gæst, der læser imens, kan låse sig fast med udrulningen, og databasen afbryder den, der har ventet i 1 sekund. Scriptet venter derfor højst
300 ms på hver lås, giver op først og prøver igen, højst 10 gange (`ANTAL udrulning_forsoeg`).

**Ingen må gemme i redaktionen, mens blokken køres.**

## Forløb

Fra roden af et rent checkout af det godkendte commit:

```bash
zsh tools/vielse-tekst-ddl/koer-blok.zsh                      # tørløb: kontrol af filerne
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi              # frisk kopi (docs/runbooks/sikkerhedskopi.md)
zsh tools/vielse-tekst-ddl/koer-blok.zsh --backup             # dump til generalprøven, ~/.private/vielse-tekst/
zsh tools/vielse-tekst-ddl/koer-blok.zsh --generalproeve <dumpfil>
zsh tools/vielse-tekst-ddl/koer-blok.zsh --foer
zsh tools/vielse-tekst-ddl/koer-blok.zsh --jeg-mener-det      # kalder selv kraev-frisk
zsh tools/vielse-tekst-ddl/koer-blok.zsh --efter              # med det samme
```

**Før udrulningen** skriver `--foer` kun antal:

- `ANTAL paastande_skjules` (ventet 0): påstande med anden tekst end en dato ved de berørte vielser og skilsmisser.
- `ANTAL vielser_uden_dato` (ventet 0): heraf den valgte påstand med en dato, så vielsen fremover vises uden dato. Er tallet over 0, stopper `--jeg-mener-det` med `VT_UDEN_DATO`. Se
  datoerne efter i Redaktionen: står der fx »9. okt.1670«, kan en ny påstand med »9. okt. 1670« vælges. Skal vielserne vises uden dato, så kør
  `--jeg-mener-det --uden-dato-ok`.
- `ANTAL andre_stempler` (ventet 0): berørte vielser, hvor `conclusion.blaastemplet_af` har en anden tekst end dem, skriverne i `schema.sql` og indlæsningsscripterne sætter. Er
  tallet over 0, stopper `--jeg-mener-det` med `VT_BLAASTEMPLET`. Se afvigelserne efter i databasen: skal de rettes til en af de faste tekster, eller er de i orden
  (`--blaastemplet-ok`)? De to flag kan bruges sammen.
- `ANTAL steddetaljer_skjules`: berørte vielser, hvor en gade eller kirke ved stedet ikke længere vises; stedet selv ses stadig.

**Kør `--efter` med det samme.** Først den kører hele verify-enheden og tæller, at gæst og medlem ser præcis de påstande og steddetaljer, de skal. Den korte kontrol under
udrulningen læser politikkernes tekst og slår kun op som gæst, og kun i `assertion`; medlemmets læsning og steddetaljerne prøves altså først her. **Er den rød, er svaret
`fortryd-ddl --jeg-mener-det`.**

Tiden mellem COMMIT og `--efter` er ikke værre end tiden før udrulningen: reglerne bliver kun strammere, så intet bliver synligt, som ikke var det i forvejen. Er noget galt, er
det enten uændret i forhold til før eller skjult for meget.

Generalprøvens kopi og dumpet rummer oplysninger om nulevende: slet kopien, som scriptet beder om, og dumpet, når udrulningen er bekræftet.

Bagefter: et nyt afsnit i `docs/database-historik.md`, opdatér `docs/database-current-state.md` og linjen i `docs/changelog.md`, og se en af de berørte familier efter som gæst.
Tag også en ny sikkerhedskopi: `gendan` på en kopi fra før udrulningen stopper med `AELDRE_DATABASE`, når den bruger mains `db-rls.sql`, indtil blokken er lagt på kopien (kør blokken
`vielse-tekst` fra `db-migrations.sql`, og prøv igen).

`db-rls.sql` må kun køres i sin helhed i én transaktion: undervejs mangler gæsten rettigheden til `private.er_kun_dato(text)`.

Kommer en anden databaseændring i prod først, skal `PROD_SQL` i `tests/sql/test-vielse-tekst-upgrade.sh` skiftes, og blokken stå sidst i `db-migrations.sql`. Scriptets seks SHA-256 ændres
ikke af det.

## Efter hver import

```bash
zsh tools/vielse-tekst-ddl/koer-blok.zsh --optael
```

Læser kun og skriver de samme fem antal som `--foer`. `vielser_uden_dato` og `andre_stempler` skal være 0; ellers er svaret exit 1 med `STOP VT_OPTAEL_TAB`:

- `FEJL VT_UDEN_DATO`: så mange vielser og skilsmisser har en dato, som gæster ikke ser, fordi teksten rummer andet end en dato. Se datoerne efter i Redaktionen.
- `FEJL VT_BLAASTEMPLET`: så mange stempler har en anden tekst end de faste. Se teksterne i `conclusion.blaastemplet_af` efter.

Blev et tab godtaget ved udrulningen, er tallet fortsat over 0; så er det ændringen i tallet, der tæller. `proev-lokalt.sh` prøver optællingen.

## Hvis noget går galt

- `STOP VT_INGEN_FRISK_KOPI`: tag en ny kopi med `kopi`, og kør igen. Intet er ændret.
- `STOP VT_RULLET_TILBAGE` med `FEJL SQLSTATE 55P03`: låsen kom ikke efter 10 forsøg. Intet er ændret; prøv igen, når der er færre på siden.
- `STOP VT_RULLET_TILBAGE` med `FEJL SQLSTATE 57014`: en del tog længere end sin grænse, eller kaldet blev afbrudt, før COMMIT. Intet er ændret; prøv igen, når der er færre på
  siden. Kommer fejlen under eller efter COMMIT, skriver scriptet i stedet `STOP VT_UDFALD_UKENDT`.
- `STOP VT_EFTER`: blokken er lagt på, men den fulde kontrol er rød. Rul tilbage med `fortryd-ddl --jeg-mener-det`.
- `STOP VT_UDEN_DATO`: så mange vielser ville miste deres dato. Intet er ændret; se »Før udrulningen«.
- `STOP VT_BLAASTEMPLET`: så mange stempler har en anden tekst end de faste. Intet er ændret; se »Før udrulningen«.
- `STOP VT_RULLET_TILBAGE` ellers: hele transaktionen er rullet tilbage. Koden over linjen siger hvorfor; udskriften ligger i `~/.private/vielse-tekst/`.
- `STOP VT_UDFALD_UKENDT`: forbindelsen gik tabt, eller fejlen kom under eller efter COMMIT, så ændringen kan være gennemført. Kør `--foer`. Grøn betyder, at intet blev lagt på; `VT_FOER_BLOK_FINDES` betyder, at det blev det (ved en
  udrulning: kør `--efter`; ved en tilbagerulning: kør den igen).
- **Tilbagerulning:** `zsh tools/vielse-tekst-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det` (kører `2026-12-26-vielse-tekst-ddl-fortryd.sql`). Reglen fra §121 gælder igen; data er
  urørte. Den prøver op til 100 gange, hvis siden er travl, og kræver en frisk kopi: kør `kopi` først, hvis den stopper med `VT_INGEN_FRISK_KOPI`. Kør derefter `--fritekst` fra
  [vielsesreglens runbook](2026-12-26-vielse-synlighed-ddl.md).
- Kommer scriptet ikke igennem: kør hele indholdet af `2026-12-26-vielse-tekst-ddl-fortryd.sql` i Supabases SQL-vindue mellem `BEGIN;` og `COMMIT;`. Det ændrer kun regler, ingen data.
