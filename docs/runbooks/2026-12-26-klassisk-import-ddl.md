# Import af ældre årbøger: databaseændringen i prod

Blokken `klassisk-import` gør databasen klar til at importere en ældre, klassisk opstillet stamtavle, fx Bardenfleth i DAA 1948.
[README'en for ældre udgaver](../evidensbaseret-genimport/ny-udgave/README.md) siger hvad og hvorfor.

**Status: i prod siden 2026-12-27** ([§128](../database-historik.md)). Selve importen af en bog er et særskilt skridt med sit eget ja.

**Udrulningen ændrer ingen data.** De nye regler gælder kun, når en bogs profil vælger dem. Læserne mærker intet, og andre importer opfører sig som før.

| Nyt | Antal |
|---|---|
| Nye funktioner; ingen klient må kalde dem, undtagen `red_apply_reimport_samme_som`, som kun en indlogget redaktør må kalde | 33 |
| Ændrede funktioner: 21 i importen og de to registre over kolonner, som personsletningen bruger | 23 |
| Ny kolonne: `private.relation_persona_profile.vielsesform`, `moderne` for alle nuværende rækker | 1 |
| Udvidede tabelregler: to på `private.creation_import_disposition` og én på `private.reimport_event` | 3 |

## Udrulning

Kræver projektejerens ja, grøn CI, og at blokken er bygget på den SQL, prod har **nu**: `PROD_SQL` i `tests/sql/test-klassisk-import-upgrade.sh` (main efter #957).
Blokkene `bogtekst-sletning` (§124), `slaegtsmedlem-uden-linje` (§125), `vielse-tekst` (§126) og `tillaeg-status` (§127) er i prod og er med i den SQL.
Er der kommet en anden blok i prod siden, så flet den ind, ret `PROD_SQL`, kør `python3 tools/klassisk-import-ddl/synk.py` og hele
opgraderingstesten igen, og lad ændringen godkende.

Kør fra roden af et rent checkout af det godkendte commit:

```bash
zsh tools/klassisk-import-ddl/koer-blok.zsh                      # tørløb: kontrol af filerne
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi                 # frisk kopi (docs/runbooks/sikkerhedskopi.md)
zsh tools/klassisk-import-ddl/koer-blok.zsh --backup             # dump til generalprøven, ~/.private/klassisk-import/
zsh tools/klassisk-import-ddl/koer-blok.zsh --generalproeve <dumpfil>
zsh tools/klassisk-import-ddl/koer-blok.zsh --foer
zsh tools/klassisk-import-ddl/koer-blok.zsh --jeg-mener-det      # kalder selv kraev-frisk
zsh tools/klassisk-import-ddl/koer-blok.zsh --efter
```

Varsl de andre sessioner først: kun én prod-ændring ad gangen, og ingen import må være i gang. En udgivet import, der er skjult igen, tæller som i gang.

**Hvad der låses.** Tre tabeller låses helt, fra blokken når dem, og til transaktionen er slut: `private.relation_persona_profile`,
`private.creation_import_disposition` og `private.reimport_event`. Kun importen, dens visninger i redaktionen og sletning af personer og steder bruger dem;
ingen læser gør. Kan en lås ikke tages inden for 2 sekunder, afbrydes alt, og intet er ændret. Blokken har ingen `DROP TRIGGER`. Generalprøven udskriver
tiden som `MAAL blok_til_commit` og stopper over 5 sekunder. På en tom testbase tog det 0,1-0,7 sekunder, mest når maskinen var travl; generalprøven på prods data tog 60-70 ms, men i prod tog det 6,9 sekunder.

`db-rls.sql` skal ikke køres for sig: blokken sætter selv alle rettigheder.

Bagefter:

1. Kør `--efter` med det samme, og derefter Supabases `get_advisors`.
2. Slet generalprøvens kopi, som scriptet beder om, og dumpet, når udrulningen er bekræftet. Begge rummer oplysninger om nulevende.
3. Tag en ny sikkerhedskopi. En kopi fra før udrulningen passer ikke til mains `db-rls.sql`, som nævner den nye funktion: kør blokken `klassisk-import` fra
   `db-migrations.sql` på kopien først.
4. Flet PR'en, og skriv et afsnit i `docs/database-historik.md` og `docs/database-current-state.md`.

## Hvis noget går galt

- `STOP KI_INGEN_FRISK_KOPI`: tag en ny kopi med `kopi`, og kør igen. Intet er ændret.
- `STOP KI_SHA`: en fil er ændret efter godkendelsen. Kør intet; find ud af hvorfor.
- `KI_FOER_BLOK_FINDES`: blokken er lagt på, helt eller delvist. Kør `--efter`.
- `KI_FOER_FUNKTION` eller `KI_FOER_REGEL`: en funktion eller tabelregel i prod er en anden end den, blokken er bygget på. Intet er ændret. Blokken skal bygges
  igen på prods SQL, ellers ruller den en nyere rettelse tilbage.
- `KI_FOER_IMPORT`: en import er i gang. Gør den færdig, eller fortryd den.
- `STOP KI_RULLET_TILBAGE`: hele transaktionen er væk. Koden over linjen siger hvorfor; udskriften ligger i `~/.private/klassisk-import/`.
- `STOP KI_UDFALD_UKENDT` (forbindelsen faldt): kør `--foer`. Grøn betyder, at intet blev lagt på. `KI_FOER_BLOK_FINDES` betyder, at det blev det; kør `--efter`.
- `STOP KI_LAASE` eller `KI_BLOK_LANGSOM` i generalprøven: blokken låser noget uventet, eller tager for længe. Udrul ikke; vis linjerne.

## Tilbagerulning

```bash
zsh tools/klassisk-import-ddl/koer-blok.zsh fortryd-ddl                    # tørløb
zsh tools/klassisk-import-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det    # kræver også en frisk kopi
```

Den kører `2026-12-26-klassisk-import-ddl-fortryd.sql`: funktionerne og reglerne fra før sættes tilbage, og alt nyt fjernes. **Den nægter**, når noget bruger
blokken, og så er vejen frem en ny rettelse:

- `KI_FORTRYD_IMPORT`: en import eller en importkørsel er åben.
- `KI_FORTRYD_VIELSESFORM`: en relationsprofil har vielsesform `klassisk`.
- `KI_FORTRYD_DISPOSITION`: en afgørelse har arten `vielse_konfidens` eller `samme_person`, eller den henviser til en flok.
- `KI_FORTRYD_SKRIVERPROFIL`: en skriverprofil har et af de nye valg. Profiler kan ikke slettes, så allerede en oprettet bog spærrer.
- `KI_FORTRYD_SAMME_SOM`: importen har skrevet eller fået lov til at skrive en `samme_som`-forbindelse.

**Rækkefølgen mellem tilbagerulninger.** De nyeste blokke rulles tilbage først. `bogtekst-sletning` og `ugift-union` må ikke rulles tilbage, mens `klassisk-import`
er i prod: deres tilbagerulning ville sætte gamle funktioner ind under denne blok, og enheden `klassisk-import` ville blive rød. Er en import skrevet, og kan
denne blok derfor ikke rulles tilbage, er vejen frem en ny rettelse, også for dem. Deres scripts kan ikke længere køres fra main (de stopper med en forkert
SHA-256), og de må ikke køres fra et ældre commit. Omvendt skal en senere blok, der ændrer en af de 23 funktioner, pensionere tilbagerulningen her:
den ser ikke efter, om en funktion er ændret siden.
