# Placering af V-82..V-92 (#423 punkt 13): tillæg til trin 5c-1

**Dato:** 2026-12-23 · **Status:** reviewet af Opus 23/12 (0 kritiske, 4 vigtige fund, alle indarbejdet); intet er kørt i prod

## Hvorfor

Elleve søskende i DAA 2018-20 (V-82..V-92) blev stående `unresolved`, da de øvrige 580 poster fik deres plads i bogens
struktur (trin 5c-1, `database-current-state.md` §13). Krydstjekket slog fejlagtigt ud, fordi begge forældre er født i
linjen på hver sit slægtled. Reglen er rettet (#859, decisions 2026-12-23), og de elleve kan nu placeres efter bogens
egne overskrifter: linje V, 6. slægtled (gennem: 17.), kuld IV.

## Kobling til genimportprogrammet

| Punkt | Svar |
|---|---|
| Roadmapmål | Lukker en kendt rest i trin 5 (placement og membership for 2018-20); ingen omprioritering af trin 7b |
| Led i kæden | Placement → promotion af medlemskab → revalidering af publicering |
| Leverancetype | Engangskørsel (data) oven på de fælles skrivefunktioner; ingen ny tabel, funktion eller permanent flade |
| Værdi | Redaktionen har ikke længere 11 uafklarede poster i den eneste færdige udgave. Læseren ser det samme som før |
| Færdigbevis | 591 af 591 poster placeret, 0 `unresolved` i kilden, 0 forældede publiceringer, læserne uændrede |
| Erstatter | Ledgerens 11 `unresolved`; ingen parallel vej |

## Hvad læseren ser

Målt i prod 23/12 (kun læsning): alle 11 er afdøde og offentlige, og alle har en publiceret 2018-20-tekst. Linjen er den
samme som i dag, og bognummer, slægtled og kuld er de samme tal. Personer, der er koblet som »samme som« en af de 11, har
kun tekst fra 1939 eller ingen, så reglen om oversigtsomtaler (6d-2a) skjuler ikke noget nyt. Den eneste ventede forskel
er, at koordinaternes oprindelse skifter fra `legacy_external_id` til `placement`. Kørslen **kræver** det: alt andet i
læsernes svar skal være ens før og efter, ellers rulles den tilbage.

## Løsning

En lille tillægskørsel for netop de navngivne poster i `tools/placering-423/`:

| Fil | Indhold |
|---|---|
| `poster.json` | De 11 poster: nøgle, linje, nummer, slægtled (tal og trykt betegnelse), kuld, afsnitssti og overskrifternes tegnpositioner, samt kilde, renditionens sha og antal og fingeraftryk af de 580 eksisterende placeringer. Ingen navne. Bygges af `byg.py` ud fra bogens tekst |
| `indlaes.sql` | Starter transaktionen, læser filen, finder record, persona, helpost, person og linje |
| `skriv.sql` | Forhåndstjek, skrivning, eftertjek |
| `fortryd.sql` | Fortryder de samme poster i runbook 150's rækkefølge |
| `efter.sql` | Læsende kontrol efter COMMIT |
| `koer.zsh` | Prod-script for projektejeren (sha-bundet, `--jeg-mener-det`) |

**Forhåndstjek (`FIX423_PRE_*`):** redaktørrolle; intet åbent ændringssæt; renditionens sha; de 580 placeringer har
præcis det fingeraftryk, bogens tekst giver; posterne er præcis kildens gældende `unresolved` i ledgeren; ingen af dem har nogensinde haft en placering
(genkørsel stopper her); én record, ét anker, én helpost og én hovedperson pr. post; identiteten er accepteret og lig
personen; ingen medlemskaber; hver overskrift findes med den rigtige type, og afsnitssti og trykt
betegnelse svarer til dem; ingen forældede publiceringer i kilden; `read committed`, så de gemte koordinater bygges om.

**Skrivning:** record- og persona-placering, ledger-version 2 `mapped`, medlemskab gennem redaktørens
preview/promote (præcis de 11 må være egnede, resten `already_current`/`not_accepted` som før), revalidering af de
publicerede tekster blandt de 11. Overskrifterne findes allerede og skrives ikke igen.

**Eftertjek (`FIX423_POST_*`):** alle poster placeret og publiceret som før; 0 forældede publiceringer i hele kilden; 0
`unresolved`; 0 brud på nærmeste-overskrift-reglen; 0 ikke-gældende medlemskaber; de eksisterende placeringer er uændrede
(hash før = efter); læsernes svar er ens (samme fem læsere som 5c-1, for kildens personer og
hele kæden af `samme_som`-koblede personer); identitetskomponenter uden en af de 11 er uændrede, og ingen får en ny
linjekonflikt;
koordinaterne er ens for alle personer i alle kilder, bortset fra oprindelsen på de 11.

**Efter COMMIT:** de gemte koordinater (#622) bygges om ved COMMIT, og en fejl dér vælter ikke kørslen. `--efter` kræver
derfor, at intet mærke står tilbage, og at de 11 har oprindelsen `placement`.

**Evidens:** placeringerne får samme regelversion som de 580 (`header-2018-20-v1`, grundlag `machine`), sha256 af
`poster.json` og `decided_by_name` »#423 punkt 13«.

**Skrivepause:** den første revalidering låser ændringsloggen til COMMIT, så redaktører venter imens. Ingen må redigere
under kørslen. `lock_timeout` 10 s og `statement_timeout` 15 min gælder kun i transaktionen.

## Valg

- **Ikke genkørsel af `fix_150_placement.sql`.** Den stopper med vilje, når kilden har placeringer, og de 580's
  evidens er bundet til det gamle manifest.
- **Fortrydelse er ikke nulstilling.** Placeringerne er uforanderlige og får en ny afgørelse, `superseded`. Kørslen kan
  derefter ikke køres igen for de samme poster; det kræver en ny regelversion. Dumpet er den reelle nødudvej.
- **Ingen prøvekørsel i prod.** Prøven sker på en lokal kopi af en frisk backup (kørsel, fortrydelse, rullet tilbage;
  derefter kørsel med COMMIT og `--efter`).

## Afhængighed af trin 7b

`tools/krydstjek_reventlow.sh` er bygget på, at afvigerne er præcis de uplacerede. Når de 11 er placeret, viser den 591
placerede og 11 afvigere blandt dem, fordi importens port med vilje beholder den strenge regel til efter 7b's første
import. Derfor køres tillægget først, når 7b-sessionen har sagt ja, og scriptets forventning rettes i samme omgang.
`krydstjek_placerede_eksport.sql` tæller desuden alle placeringer, også fortrudte; den skal da kun tælle gældende.

## Prøver

Syntetisk ceremonitest i CI (`tests/sql/test-423-placering.sh`; prod-scriptet prøves med `tools/placering-423/proev-lokalt.sh`, som
kræver en lokal socket): 150-ceremonien køres først med en publiceret, uafklaret
post, derefter tillægget. Negativer: genkørsel, forkert overskrift, for få poster, afvigende identitet, forkert antal
eksisterende. Fortrydelse og kørsel efter fortrydelse. Bagefter generalprøve på en frisk kopi af prod (projektejeren).
