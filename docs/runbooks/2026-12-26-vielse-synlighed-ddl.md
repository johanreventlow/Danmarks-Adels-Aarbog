# Vielsesreglen: udrulning i prod

Blokken `vielse-synlighed` i `db-migrations.sql` (#883, B0): må begge ægtefæller ses, ser gæster og medlemmer vielse og skilsmisse, også når et barn
er skjult. Barnet, kilden og noterne forbliver skjult. Ingen data ændres. Kræver projektejerens ja og §115 i prod.

Ændringen rummer funktionen `private.family_par_offentligt(bigint)` og politikkerne `anon_read` og `auth_read` på `fact`, `citation` og `note`.
De tre tabeller er låst, også for læsning, til COMMIT; holdetiden omfatter verify-enheden og en kort gæstekontrol. Generalprøven udskriver den som
`MAAL blok_til_commit` og stopper over 1 sekund. I prod kommer netværkstiden til, skønnet et halvt sekund; gæster venter imens, men får ingen fejl.

En gæst, der læser imens, kan låse sig fast med udrulningen, og databasen afbryder den, der har ventet i 1 sekund. Scriptet venter derfor højst
300 ms på hver lås, giver op først og prøver igen, højst 10 gange (`ANTAL udrulning_forsoeg`). Prøvet lokalt med seks læsere i ring: ingen fik en fejl.

**Ingen må gemme i redaktionen, mens blokken køres.**

## Forløb

Fra roden af et rent checkout af det godkendte commit:

```bash
zsh tools/vielse-synlighed-ddl/koer-blok.zsh                      # tørløb: kontrol af filerne
zsh tools/sikkerhedskopi/sikkerhedskopi.zsh kopi                  # frisk kopi (docs/runbooks/sikkerhedskopi.md)
zsh tools/vielse-synlighed-ddl/koer-blok.zsh --backup             # dump til generalprøven, ~/.private/vielse-synlighed/
zsh tools/vielse-synlighed-ddl/koer-blok.zsh --generalproeve <dumpfil>
zsh tools/vielse-synlighed-ddl/koer-blok.zsh --foer
zsh tools/vielse-synlighed-ddl/koer-blok.zsh --fritekst           # læs filen selv, se nedenfor
zsh tools/vielse-synlighed-ddl/koer-blok.zsh --jeg-mener-det      # kalder selv kraev-frisk
zsh tools/vielse-synlighed-ddl/koer-blok.zsh --efter
```

**Før udrulningen**
- `--fritekst` skriver al tekst, gæster får at se ved de berørte vielser og skilsmisser, til en fil i `~/.private/vielse-synlighed/`, sammen med navnene
  på de skjulte børn. Nævner dato, tekst eller sted et af børnene, så udrul ikke. Filen rummer nulevende: vis den ikke til andre, og slet den bagefter.
- `--foer` skriver `ANTAL nye_familier` (9 familier fik en synlig vielse i tællingen 26/12) og `ANTAL uenige_par`. Er `uenige_par` over 0, så stop: de par står i to
  familier, og siden kan komme til at vise en anden dato eller et andet sted end i dag. Så rettes `packages/core/src/vielse.ts` først.

Føjer en import nulevende børn til kendte familier (#883, B9), forbliver deres vielser synlige. Med blokken `vielse-tekst` ([runbook](2026-12-26-vielse-tekst-ddl.md)) følger fri tekst hele
familien, så `--fritekst` ikke skal køres igen. **Kør i stedet `zsh tools/vielse-tekst-ddl/koer-blok.zsh --optael` efter hver import:** den tæller, om en vielse mangler sin dato.
`--fritekst` kan stadig bruges til at læse stednavnene ved de berørte vielser. Er blokken ikke i prod, så kør den efter hver sådan import.

Kør `--efter` med det samme: den tæller, at gæst og medlem ser præcis de fakta, de skal. Er den rød, så rul tilbage.

Generalprøvens kopi og dumpet rummer oplysninger om nulevende: slet kopien, som scriptet beder om, og dumpet, når udrulningen er bekræftet.

Bagefter: et nyt afsnit i `docs/database-historik.md`, opdatér `docs/database-current-state.md`, og se en af de
berørte familier efter som gæst. Tag også en ny sikkerhedskopi: `gendan` på en kopi fra før udrulningen stopper med `AELDRE_DATABASE`, når den bruger mains
`db-rls.sql`, indtil blokken er lagt på kopien (kør blokken `vielse-synlighed` fra `db-migrations.sql`, og prøv igen).

`db-rls.sql` må kun køres i sin helhed i én transaktion: undervejs mangler gæsten rettigheden til `private.family_par_offentligt(bigint)`.

## Hvis noget går galt

- `STOP VS_INGEN_FRISK_KOPI`: tag en ny kopi med `kopi`, og kør igen. Intet er ændret.
- `STOP VS_RULLET_TILBAGE` med `FEJL SQLSTATE 55P03`: låsen kom ikke efter 10 forsøg. Intet er ændret; prøv igen, når der er færre på siden.
- `STOP VS_RULLET_TILBAGE` ellers: hele transaktionen er rullet tilbage. Koden over linjen siger hvorfor; udskriften ligger i `~/.private/vielse-synlighed/`.
- `STOP VS_UDFALD_UKENDT`: kør `--foer`. Grøn betyder, at intet blev lagt på; `VS_FOER_BLOK_FINDES` betyder, at det blev det (ved en
  udrulning: kør `--efter`; ved en tilbagerulning: kør den igen).
- **Tilbagerulning:** `zsh tools/vielse-synlighed-ddl/koer-blok.zsh fortryd-ddl --jeg-mener-det` (kører
  `2026-12-26-vielse-synlighed-ddl-fortryd.sql`). Reglen fra før gælder igen; data er urørte. Den
  prøver op til 100 gange, hvis siden er travl, og kræver en frisk kopi: kør `kopi` først, hvis den stopper med `VS_INGEN_FRISK_KOPI`.
- **Haster det, fordi en gæst ser noget forkert**, og scriptet ikke kommer igennem: kør hele indholdet af `2026-12-26-vielse-synlighed-ddl-fortryd.sql` i
  Supabases SQL-vindue mellem `BEGIN;` og `COMMIT;`. Det ændrer kun regler, ingen data.
