# Læsereglen for fakta: udrulning i prod

Blokken `fakta-laeseregel` i `db-migrations.sql`: et faktum, hvis konklusion er `tilbagetrukket`, læses kun af redaktøren. Påstande,
konklusion, kilder og noter arver reglen. Ingen data ændres. Kræver projektejerens ja og §114 i prod.

Ændringen rummer ét delvist indeks på `conclusion`, funktionen `private.fakta_tilbagetrukne()` og politikkerne `anon_read` og `auth_read`
på `fact`. Fra politikskiftet til COMMIT er `fact` låst, også for læsning (og dermed læsning af påstande, konklusioner, kilder og noter), og
der kan ikke skrives i `conclusion`. Holdetiden omfatter verify-enheden og gæstekontrollen; generalprøven udskriver den som
`MAAL blok_til_commit`. Gæsten har 3 sekunder pr. kald, så er tallet i nærheden af det, så kør uden for brugstiden. Kan låsen ikke tages
inden for 2 sekunder, afbrydes transaktionen.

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

Generalprøvens kopi og dumpet rummer oplysninger om nulevende: slet kopien, som scriptet beder om, og dumpet, når udrulningen er bekræftet.

Bagefter: et nyt afsnit i `docs/database-historik.md`, opdatér `docs/database-current-state.md`, og se en personside og kortet efter
som gæst.

## Hvis noget går galt

- `STOP FL_INGEN_FRISK_KOPI`: tag en ny kopi med `kopi`, og kør igen. Intet er ændret.
- `STOP FL_RULLET_TILBAGE`: hele transaktionen er rullet tilbage. Koden over linjen siger hvorfor; udskriften ligger i `~/.private/fakta-laeseregel/`.
- `STOP FL_UDFALD_UKENDT`: kør `--foer`. Grøn betyder, at intet blev lagt på; `FL_FOER_BLOK_FINDES` betyder, at det blev det (ved en
  udrulning: kør `--efter`; ved en tilbagerulning: kør den igen).
- **Tilbagerulning:** `zsh tools/fakta-laeseregel-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det` (kører
  `2026-12-25-fakta-laeseregel-ddl-fortryd.sql`). Reglen fra før gælder igen; data er urørte.
