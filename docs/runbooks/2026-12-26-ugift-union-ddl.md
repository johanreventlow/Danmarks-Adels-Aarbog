# Forældre, der ikke var gift: udrulning i prod

Blokken `ugift-union` i `db-migrations.sql` lægger én ny funktion på, `red_set_familie_type`, og skifter kroppen på tre: historikkens
handlingsregel og de to læsekald `public_person_kreds` og `public_slaegt_familier`, der nu også nævner de ugifte familier. Ingen data, tabeller
eller politikker ændres, og blokken låser ingen tabeller. Kræver projektejerens ja.

Rækkefølge: først databasen, så merge. Hjemmeside og app fra før ignorerer det nye felt. En ny hjemmeside på den gamle database viser alt som før,
men valget »uden for ægteskab« i redaktionen giver en fejl, til blokken er lagt på.

## Forløb

Fra roden af et rent checkout af det godkendte commit:

```bash
zsh tools/ugift-union-ddl/koer-blok.zsh                      # tørløb: kontrol af filerne
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi                     # frisk kopi (docs/runbooks/sikkerhedskopi.md)
zsh tools/ugift-union-ddl/koer-blok.zsh --backup             # dump til generalprøven, ~/.private/ugift-union/
zsh tools/ugift-union-ddl/koer-blok.zsh --generalproeve <dumpfil>
zsh tools/ugift-union-ddl/koer-blok.zsh --foer
zsh tools/ugift-union-ddl/koer-blok.zsh --jeg-mener-det      # kalder selv kraev-frisk
zsh tools/ugift-union-ddl/koer-blok.zsh --efter
```

Generalprøvens kopi og dumpet rummer oplysninger om nulevende: slet kopien, som scriptet beder om, og dumpet, når udrulningen er bekræftet.

Bagefter: et nyt afsnit i `docs/database-historik.md`, og opdatér `docs/database-current-state.md`.

Kommer en anden databaseændring i prod først, skal `PROD_SQL` i `tests/sql/test-ugift-union-upgrade.sh` skiftes, og blokken stå sidst i
`db-migrations.sql`. Ændrer den en af de tre funktioner, skal før-kontrollen og tilbagerulningen skrives om.

## Hvis noget går galt

- `STOP UGIFT_INGEN_FRISK_KOPI`: tag en ny kopi med `kopi`, og kør igen. Intet er ændret.
- `STOP UGIFT_RULLET_TILBAGE`: hele transaktionen er rullet tilbage. Koden over linjen siger hvorfor: `UGIFT_FOER_FINDES` (blokken er allerede
  lagt på) eller `UGIFT_FOER_KROP` (en af de tre funktioner er ændret). Udskriften ligger i `~/.private/ugift-union/`.
- `STOP UGIFT_UDFALD_UKENDT`: kør `--foer`. Grøn betyder, at intet blev lagt på; `UGIFT_FOER_FINDES` betyder, at det blev det: kør `--efter`.
- **Tilbagerulning:** `zsh tools/ugift-union-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det`. Funktionerne fra før gælder igen. Familier, der er
  sat til »uden for ægteskab«, beholder værdien, men vises som gift.
