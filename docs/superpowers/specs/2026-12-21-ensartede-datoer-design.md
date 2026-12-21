# Ensartede datoer i faktafelterne

**Status:** rettet efter spec-review (Opus), afventer projektejerens godkendelse · **Størrelse:** lille ændring · **Dato:** 2026-12-21

## Hvorfor

Samme dato vises i dag forskelligt, alt efter hvor den kommer fra: »3 Juni 1977« (DAA 1939), »3. juni 1977«
(DAA 2018-20) og »03 JUN 1977« (TNG). Personsidens fakta viser kildens tekst direkte.

**Mål:** en dato, der kan læses sikkert, vises ens i web og mobil. Årstal alene og måned + år er i orden.

**Må ikke ske:** at et forbehold, et spørgsmålstegn, et interval eller anden betydning forsvinder, eller at en dato
bliver mere præcis, end kilden er. Ord med samme betydning må samles: `ABT`, `o.`, `omkr.`, `omkring` og `circa` → »ca.«.

## Valgt løsning

Én ren funktion i `packages/core` omskriver kildens tekst, når fakta vises. Databasen ændres ikke, så `date_raw` og
`vaerdi_tekst` forbliver ordrette (invariant 1 og 5).

| Tilgang | Vurdering |
|---|---|
| **A. Omskriv teksten ved visning (valgt)** | Virker også, hvor datogrænser mangler. Forstås teksten ikke, vises den ordret. |
| B. Byg visningen af `date_min`/`date_max` | 1.598 datotekster har ingen grænser, og grænserne kan ikke gengive fx »1475?«. |
| C. Gem en pæn tekst i databasen | Kræver prod-DDL og vedligeholdelse af endnu en afledt kolonne uden at give læseren mere. |

## Regler

### Datoform

Aarbogens korte form, som vielser og forsiden allerede bruger: jan., feb., marts, april, maj, juni, juli, aug., sept.,
okt., nov., dec.

### Hele teksten er en dato

| Kilden skriver | Vises |
|---|---|
| `3 Juni 1977`, `03 JUN 1977`, `3. juni 1977`, `03.06.1977` | 3. juni 1977 |
| `14. febr. 1645`, `14 FEB 1645` | 14. feb. 1645 |
| `1712 (25. marts)` | 25. marts 1712 |
| `JUN 1977`, `1977 (juni)` | juni 1977 |
| `1977` | 1977 |
| `ABT 1767`, `o. 1767`, `omkr. 1767`, `omkring 1767`, `circa 1767`, `* ca. 1767` | ca. 1767 |
| `ABT JUN 1977` | ca. juni 1977 |
| `AFT 1834`, `eft. 1834`, `† efter 1834` | efter 1834 |
| `BEF 1606`, `† før 1606` | før 1606 |
| `AFT 17 JAN 1670` | efter 17. jan. 1670 |
| `senest 1414` | senest 1414 |

- Linjeskift og dobbelte mellemrum samles til ét mellemrum.
- Danske og engelske månedsnavne og forkortelser genkendes, også `MAY` og `OCT`.
- Tal med punktum læses som dag.måned.år.
- En dag, der ikke findes (`31. april 1500`), vises ordret. Reglen i `gyldigDag` bruges, så 29. februar 1500 (juliansk
  kalender) godtages; JavaScripts `Date` bruges ikke.
- Andre GEDCOM-ord (`BET`, `EST`, `CAL` m.fl.) står ikke først i nogen datotekst i prod (målt 2026-12-21) og vises ordret.

### Datoen står inde i en længere tekst

Kun skrivemåden af en hel dag-måned-år-dato rettes: »døbt 03 Juni 1977 i X Kirke« → »døbt 3. juni 1977 i X Kirke«.
Forbeholdsord, taldatoer (`03.06.1977`) og måned + år i teksten røres ikke. Datoen røres heller ikke, når den støder op til `?`, en skråstreg eller et
interval (»21-22 April 1644«).

### Alt andet vises ordret

Fx `1475?`, `147(5?)`, `1342/1353`, `1708-1712`, `-1353`, `ung`, `s.d.` og uopløste `10. s.m.`.

## Hvor det gælder

- **Personsidens fakta i web og mobil**, begge via `byggUdgaveFakta`: hovedlinjer, »Kun i …«, andre udsagn og noter.
- **Alle faktatyper undtagen navnetyperne** (navn, tilnavn, fødenavn) og overhoved.
- **Leveårslinjen under navnet** (`fmtVisningsAar`, web og mobil). For de fleste personer viser den kildens rå datoer,
  så »* 03 JUN 1977« ellers ville stå lige over »Født 3. juni 1977«. Samme linje bruges ved bl.a. slægtninge, søgning
  og stamtræ. 1.166 personer i prod har en fuld dato her.
- **De korte leveår** (`kortLivsdato`) for personer samlet på tværs af udgaver. `ABT 1767` og `AFT 1860` mister her
  forbeholdet og vises som »1767« og »1860«. De bliver »ca. 1767« og »efter 1860«.

`foedtTekst`, `doedTekst` og årstallene i modellen forbliver rå; kun den viste linje omskrives.

**Uden for opgaven:** biografier og citater, redaktionens felter og kvalitetsark (skal vise kildens tekst), feedets
arkiv- og historiekort (viser også `dateRaw`, mulig opfølgning) samt ejerperioder. Vielser og skilsmisser har allerede
den korte form.

## Teknisk placering

- Omskrivningen sker i `factValue` på både `vaerdi_tekst` og `date_raw`, **efter** opløsning af relative datoer.
- **Dobbelt værdi:** datofeltet udelades, hvis det står i teksten **enten** før **eller** efter omskrivningen. Ellers
  ville »Kammerherre 1712 (25. marts)« + `1712 (25. marts)` blive vist med datoen to gange.
- **`daekker` i `editionFacts.ts`** får samme enten/eller-regel. Den opløste, ikke-omskrevne værdi følger derfor med
  internt, så en omtale, der i dag er dækket af egen post, ikke bliver en ekstra linje.
- Et uopløst relativt led bevares ordret, så `erRelativDato` stadig genkender det.
- `maanedNummer` udvides med de engelske navne. Listen med korte månedsnavne flyttes fra `vielse.ts` til
  `factEquality.ts` for at undgå en importcyklus; `vielse.ts` importerer den derfra.
- Modulet bruger kun relative importer, fordi `fields.ts` indgår i forsidens Edge-funktion. Det nye modul føjes
  til fillisten i `edgeImporter.test.ts`.
- `ABT`, `AFT` og `BEF` føjes til `FORBEHOLD` (`fields.ts`) og `USIKKER` (`relativeDates.ts`).
- Skrivevejen er ikke berørt: `ocrPaastand.ts` læser de rå kolonner og bruger ikke `factValue`.

## Følger for sammenligning af udgaver

Udgaverne sammenlignes på den viste værdi. Datoer, der kun er skrevet forskelligt, bliver derfor ens: flere »✓ også
i …« og færre »… skriver«.

»DAA 1939 skriver: …« viser datoen i den ensartede form og ikke bogstav for bogstav. En note vises stadig, når datoen
eller forbeholdet reelt er forskelligt.

## Andre følger

- **Relative datoer:** `ABT 1767` regnes i dag som en sikker dato, så »s.å.« opløses til 1767. Fremover er den usikker,
  og »s.å.« vises ordret. Omvendt kan »s.d.« nu opløses ud fra `1712 (25. marts)`.
- **Feed og kort:** personer med `ABT`/`AFT` får ikke længere kort om et rundt jubilæum på et usikkert årstal, og
  kortet viser deres år som omtrentligt.
- **Redaktionens »Sammenlign udgaver«** viser forbeholdet i de korte leveår.

## Færdigbevis

1. Enhedstest af hver række i tabellen, af ordret-tilfældene og af datoer inde i tekst. Kun opdigtede datoer.
2. Kørsel over alle afdøde i prod (kun læsning), før og efter: hele faktarækker (tekst + datofelt) gennem
   `factValue`, hele personer gennem `byggUdgaveFakta` og leveårslinjen. Listen »kilde → vist« gennemgås.
3. Et tjek med sin egen, uafhængige datolæsning (ikke den nye funktions) kræver samme år, dag, måned og forbehold, at
   intet `?` forsvinder, og at ingen værdi får flere datoer eller årstal end før.
   Ændringer i »✓«, »… skriver«, antal linjer og opløste relative datoer tælles hver for sig og forklares.
4. Testene for core, web og mobil samt typetjek er grønne. Tests, der fastholder ordrette datoer, opdateres bevidst,
   også `web/e2e/person-facts.spec.ts`. e2e køres lokalt.
5. Beslutningen skrives i `docs/decisions.md`.

**Prod:** ingen databaseændring. Web går i luften ved merge; mobil kræver et nyt telefonbyg. Mobil følger med i samme PR.

## Valg, der ikke er drøftet endnu

1. »febr.« bliver til »feb.«, så fakta passer med vielser og forside.
2. `1712 (25. marts)` vendes til »25. marts 1712« (115 påstande, mest titler og dekorationer).
3. Noten »DAA 1939 skriver: …« bruger den ensartede datoform.
4. Leveårslinjen under navnet får samme datoform, og det tabte forbehold i de korte leveår rettes.
5. »omkr.«, »omkring«, »circa« og »o.« vises alle som »ca.«.
