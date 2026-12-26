# Læsereglen for fakta: udrulning i prod

Blokken `fakta-laeseregel` i `db-migrations.sql`: et faktum, hvis konklusion er `tilbagetrukket`, læses kun af redaktøren. Påstande,
konklusion, kilder og noter arver reglen. Ingen data ændres. Kræver projektejerens ja og §114 i prod.

Ændringen rummer ét delvist indeks på `conclusion`, funktionen `private.fakta_tilbagetrukne()` og politikkerne `anon_read` og `auth_read`
på `fact`. Fra politikskiftet til COMMIT er `fact` låst, også for læsning (og dermed læsning af påstande, konklusioner, kilder og noter), og
der kan ikke skrives i `conclusion`. Holdetiden omfatter verify-enheden og en kort gæstekontrol; den fulde optælling
kører først i `--efter`. Generalprøven udskriver tiden som `MAAL blok_til_commit` og stopper over 1 sekund (gæsten har 3 sekunder pr. kald).
Kan låsen ikke tages inden for 2 sekunder, afbrydes transaktionen.

**Ingen må gemme i redaktionen, mens blokken køres.** En redaktør, der gemmer i samme øjeblik, kan låse sig fast med udrulningen; databasen
afbryder så en af dem. Rammer det udrulningen, er intet ændret, og den kan køres igen.

## Forløb

Fra roden af et rent checkout af det godkendte commit:

```bash
zsh tools/fakta-laeseregel-ddl/koer-blok.zsh                      # tørløb: kontrol af filerne
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi                  # frisk kopi (docs/runbooks/sikkerhedskopi.md)
zsh tools/fakta-laeseregel-ddl/koer-blok.zsh --backup             # dump til generalprøven, ~/.private/fakta-laeseregel/
zsh tools/fakta-laeseregel-ddl/koer-blok.zsh --generalproeve <dumpfil>
zsh tools/fakta-laeseregel-ddl/koer-blok.zsh --foer
zsh tools/fakta-laeseregel-ddl/koer-blok.zsh --jeg-mener-det      # kalder selv kraev-frisk
zsh tools/fakta-laeseregel-ddl/koer-blok.zsh --efter
```

Kør `--efter` med det samme: den tæller, at gæst og medlem ser præcis de fakta, de skal. Er den rød, så rul tilbage.

Generalprøvens kopi og dumpet rummer oplysninger om nulevende: slet kopien, som scriptet beder om, og dumpet, når udrulningen er bekræftet.

Bagefter: et nyt afsnit i `docs/database-historik.md`, opdatér `docs/database-current-state.md`, og se en personside og kortet efter
som gæst. Tag også en ny sikkerhedskopi: `gendan` på en kopi fra før udrulningen stopper med `AELDRE_DATABASE`, når den bruger mains
`db-rls.sql`, indtil blokken er lagt på kopien (kør blokken `fakta-laeseregel` fra `db-migrations.sql`, og prøv igen).

`db-rls.sql` må kun køres i sin helhed i én transaktion: undervejs mangler gæsten rettigheden til `private.fakta_tilbagetrukne()`.

## Hvis noget går galt

- `STOP FL_INGEN_FRISK_KOPI`: tag en ny kopi med `kopi`, og kør igen. Intet er ændret.
- `STOP FL_RULLET_TILBAGE`: hele transaktionen er rullet tilbage. Koden over linjen siger hvorfor; udskriften ligger i `~/.private/fakta-laeseregel/`.
- `STOP FL_UDFALD_UKENDT`: kør `--foer`. Grøn betyder, at intet blev lagt på; `FL_FOER_BLOK_FINDES` betyder, at det blev det (ved en
  udrulning: kør `--efter`; ved en tilbagerulning: kør den igen).
- **Efter `vielse-synlighed` (26/12) gælder dette ikke:** scriptet stopper med `FL_SHA`. Rul først den tilbage (dens egen runbook), og kør så fortryd-filen herunder med `psql -1`.
- **Tilbagerulning:** `zsh tools/fakta-laeseregel-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det` (kører
  `2026-12-25-fakta-laeseregel-ddl-fortryd.sql`). Reglen fra før gælder igen; data er urørte.
