# Spor: ned følger linjen, tæller i slægtled, faldlinje · kort design

Dato 29/11. Udspringer af projektejerens telefontest (fund C) og en afprøvning på telefonen af tre ned-regler
(lokal gren `lokal/spor-proeve`, pushes ikke).

## Hvorfor

Spor (mobilens lodrette slægtsspor, variant C i `mobile/src/app/(tabs)/tree.tsx`) bruges mest til at følge en linje
gennem tiden, ofte for at se, hvordan man selv er i familie med en forfader. Tre ting står i vejen i dag:

- Ned lander på det første barn i bogen. Har det barn ingen børn, slutter sporet dér: fra stamfaderen dør sporet efter
  ét slægtled i 4 af 6 linjer (holstenske: 1 mod 15 slægtled med regel nedenfor).
- Badgen »N spring til dig« tæller stryg, også sidelæns gennem en søskendeflok, ikke slægtled.
- Den røde streg går vandret gennem søskendekortene i stedet for fra forælder til barn.

## Mål

1. **Ned følger linjen.** Barnet, sporet går ned til, er det barn, der fører slægten videre:
   kun børn med egne børn; sønner før døtre; længst efterkommerkæde; lighed → først i bogen. Ingen børn fører videre →
   første barn i bogen. Ingen linjefilter, så sporet fortsætter ind i en ny linje, hvor den begynder
   (projektejeren 29/11: søn går forud; ja til at fortsætte ind i ny linje).
2. **Badgen tæller slægtled:** »▼ 4 slægtled · 1 til siden« (forælder→barn-kanter op til nærmeste fælles ane og ned til
   mig; antal sidelæns stryg vises separat). Tallet er afstanden i familien fra personen i fokus, så det kan stige ét
   skridt undervejs: lander ned på en søskende til ens forfader (fx en bror), er der 2 slægtled fra ham mod 1 fra faren.
   »· 1 til siden« viser, hvorfor. »★ Du er her« uændret.
3. **Rød streg som faldlinje:** lodret langs sporet; hvor vejen til mig går gennem et andet barn end sporets, går
   stregen fra forælderen ned i mellemrummet, vandret over rækken og ned i det barn. Ude af skærmen: pil i stregens
   ende. ▾ under barnet, når vejen fortsætter uden for de viste rækker. Søskende-forbindelserne forbliver grå.
4. **Forbogstavscirklen fjernes** på stamtræets kort: mobil Fokus/Kolonner/Spor og web Fokus/Kolonner
   (projektejeren 29/11). Spor-kortets navn må fylde to linjer.

## Ikke-mål

- Ingen prøve-omskifter i den færdige udgave; reglen er fast.
- Ned går ikke mod mig (regel »Mod mig« fravalgt: virker kun i egne aner, falder ellers tilbage til ældste barn og
  overlapper den røde streg).
- Tryk på badgen for at springe til mig: idé, ikke med nu.
- Vej til mig via den anden forælder: Spor følger fortsat kun første forælder (`parentId`); kendt begrænsning.
- Web har ingen Spor-visning; punkt 1–3 er kun mobil.
- Fokuspersonens regler i stamtræet (særskilt brainstorm).

## Tilgange (vurderet på telefonen 29/11)

| Ned går til | Fordel | Ulempe |
|---|---|---|
| Ældste barn (i dag) | Forudsigelig | Sporet dør tidligt |
| **Barnet der fører linjen (valgt)** | Følger slægten; ens for alle brugere; virker uden »mig« | Lander midt i en flok; reglen skal forklares |
| Mod mig | Ingen sidelæns stryg i egne aner | Kun i egne aner; ellers som ældste; dobbelt med stregen |

## Afgjort i prøven (bygges som i `lokal/spor-proeve`)

- Én fælles regel (`nedBarn`/`sporHale` i `mobile/src/data/selectors.ts`) bruges af `buildSnapPath`, storens
  `moveSnapSib` og `planToMe`, så stryg, badge og streg ikke divergerer. `planToMe` regner sidelæns stryg fra det
  faktiske landingsbarn og kan gå begge veje.
- Efterkommerdybden er cyklus-sikker og memoiseret pr. model; kun fuldstændige resultater gemmes.
- Stregen beregnes ud fra forælder→barn-kanterne (`sporRute`), ikke gestusplanen.
- Op→ned vender tilbage til barnet, man kom fra (uændret: `moveSnapGen` flytter kun inden for `snapPath`).

## Til den, der bygger

- Fjern omskifteren og `sporNed`-tilstanden; `NED_STANDARD` bliver linje-reglen.
- Tests for reglen (søn før datter, barnløs søn tæller ikke, lighed → bogen, cyklus), slægtled/side og `sporRute`.
- Web: kør e2e lokalt før merge (CLAUDE.md); »mobil:«-linje: følger med her.
- Mål på de rigtige data, hvor ofte reglen vælger et andet barn end i dag, og skriv tallet i PR'en.
