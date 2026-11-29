# Titel ud af navnet — design

**Dato:** 2026-11-28 · **Gren:** `feat/titel-ud-af-navn` · Bygger på #514 (statuslinjen, `docs/decisions.md` 2026-11-27)
og gennemfører det åbne punkt i `decisions.md` 2026-10-03 (»titler er aldrig en del af navnet«; »oprydning af de 138
navne-assertions med titelord er sin egen opgave«).
**Status:** bygget; data kørt i prod 2026-11-29 (ændringssæt 4866, `database-current-state.md` §60); godkendt af projektejeren 2026-11-28.

## Hvorfor
139 personer har en adelstitel inde i navnet (»Magdalena Sibylla rigsgrevinde von Der Nath«, »Traugott Adelbert Ernst
rigsgreve von Baudissin«) og ingen titel-oplysning. Derfor:
- overskriften bærer titlen, mens stamtræet og statuslinjen ikke kender den;
- 72 af de 74 mænd er gift med en født Reventlow-kvinde, men hun får ingen »gift …«-del, fordi statuslinjen hverken kender
  mandens titel eller hans slægtsnavn (den henter kun navne fra Reventlow-linjerne).

## Afgjort af projektejeren (28/11)
1. **Valg B:** titlen bliver en kildebundet titel-oplysning og tages ud af navnet. Ikke en visningsregel.
2. **Ingen undtagelse for tyske grene efter 1919** (`decisions.md` 2026-10-03's forbehold bortfalder): alle behandles ens.
3. **En titel i navnet er personens egen titel** (»Anna grevinde Holck« er hendes egen, også når hun er gift med en greve).
   Titlen følger navnet.
4. **De ingiftes egen del viser slægtsnavnet:** »Rigsgrevinde von Der Nath, gift grevinde af Reventlow« — samme skik som de
   fødtes »Greve af Reventlow«.

## Mål, ikke-mål, anti-mål
- **Mål:** navnet uden titel; titel- og fødenavn-oplysninger for de 139; statuslinjen og stamtræet viser dem; »gift …«-delen
  virker for født Reventlow-kvinder gift med ingifte mænd med titel.
- **Ikke-mål:** titler, der kun står i biografien; kvinders hof-/embedstitler (#424); søgning på titelord.
- **Anti-mål:** aldrig et forkert navn eller en titel, personen ikke havde. Ved tvivl: redaktørlisten, ikke et gæt.
  Påstande overskrives aldrig (invariant 1).

## Data (prod-skrivning, runbook)
Målt 28/11 (kun antal): 140 navne-påstande med titelord (alle importerede, `uforanderlig`), 139 er den valgte; ingen er
bundet i kildelaget (`private.interpretation_promotion`); ingen af personerne har en `fødenavn`-oplysning, og kun én har
en titel-oplysning (en født lensgreve). Titlens plads: 57 før en partikel, 76 før et slægtsnavn, 5 først, 2 sidst, 8 med
komma, 1 med to titelord. 3 levende.

**Regel (kun den valgte navne-påstand, kun entydige):** navnet er `<fornavne> <titel> <slægtsnavn>`, hvor `<titel>` er ét
ord fra den lukkede liste (greve, grevinde, komtesse, comtesse, lensgreve, lensgrevinde, baron, baronesse, friherre,
friherreinde, rigsgreve, rigsgrevinde, rigsfriherre, fürst, fürstin, hertug, hertuginde, prins, prinsesse), og både
`<fornavne>` og `<slægtsnavn>` er ikke-tomme. Så skrives:
- **navn** = `<fornavne> <slægtsnavn>` (ny påstand; den gamle bevares);
- **titel** = titelordet med stort begyndelsesbogstav, bogens stavning (»Comtesse« forbliver »Comtesse«) — kun hvis personen
  ikke har en titel-oplysning; har hun/han samme titel, springes titlen over; en anden titel → redaktørlisten;
- **fødenavn** = `<slægtsnavn>` (fx »von Der Nath«, »Danneskiold-Samsøe«) — kun hvis personen ikke har et fødenavn.

**Redaktørlisten** (id'er i `~/.private/`): titel først eller sidst, komma i navnet, flere titelord; rigsfriherre, fürst, fürstin,
hertug, hertuginde, prins, prinsesse (målt: 4 — de står ikke på `ADELS_TITLER`, så statuslinjen kunne ikke vise dem, og
titlen ville forsvinde fra siden; de beholder titlen i navnet, til listen evt. udvides — *min beslutning*); en eksisterende
titel- eller fødenavn-oplysning, der ikke er samme afklarede værdi (uanset konklusionens status — `red_upsert_fakta` ville
ellers overskrive konklusionen); og kvinder, hvis eksisterende titel er den feminine form af en ægtefælles titel (målt
27/11: 1 — tjekkes, før reglen om ægteskabstitler forsvinder). Forventet ca. 20. Indtil en redaktør tager dem, står de
som i dag (titlen i navnet). Dertil »til <gods>« i slægtsnavn-delen (udfald `til_gods`, målt 28/11: 22 navne; »til <gods>« er aldrig en del af navnet, og godser hører under godsarbejdet).
Kun den **valgte** navne-påstand behandles; den ene ikke-valgte med titelord røres ikke.

**Skrivevej:** `red_upsert_fakta('person', id, 'navn' | 'titel' | 'fødenavn', værdi, …, kilde_fritekst)` — ny påstand +
afklaret konklusion pr. faktum; kildefriteksten siger, at værdien er udskilt af bogens navn (decisions 2026-10-03 og
2026-11-28). Ét ændringssæt, kan fortrydes. Visningscachen (`visning_navn`, `visning_titel`) følger af triggerne.
Runbook i samme form som `docs/runbooks/2026-11-27-koen-ingifte.sql`: prøve som standard, MCP-kørbar krop, én jsonb-rapport
med kun antal og id'er, lokal test på syntetisk base. Backup før. Kørsel kun efter projektejerens ja.

## Kode
**Fødenavne i modellen:** web og mobil henter afklarede `fødenavn`-oplysninger én gang (som `adelsnavne`/`skilsmisser`:
fact → afklaret conclusion → assertion) til `Model.foedenavne?: Record<string, string>` (person-id → slægtsnavn). Fejl →
`{}` (statuslinjen viser blot mindre; ingen fail-closed-risiko, for et manglende navn fjerner kun en del).

**Statuslinjen (`packages/core/src/statuslinje.ts`):**
- **Navnedel for en person:** linjens adelsnavn (som i dag); ellers, hvis personen har en Reventlow-linje, slægtens navn
  (som i dag for mænd); ellers personens fødenavn fra `model.foedenavne`. Bruges både til den egne del og til mandens navn
  i »gift …«-delen.
- **Den egne del** for en person uden linje: `<titel> <fødenavn>` (»rigsgrevinde von Der Nath«); uden fødenavn kun titlen.
- **Reglen om ægteskabstitler fjernes:** en kvindes titel-oplysning er altid hendes egen (afgørelse 3). Den stod der for at
  fange ægteskabstitler registreret som egne; målt 27/11 fandtes kun ét sådant tilfælde, og efter oprydningen kommer de
  ingiftes titler fra deres navn. Reglen »gift-delen udelades, når den gentager egen del« bevares.
- **Stamtræet:** uændret kode (`traeTitel` = egen titel) — viser nu »Rigsgrevinde« og »Grevinde« for de ingifte.

**Præsenslisten:** ingen kodeændring; den bruger allerede fødenavn og titel-oplysninger (født-klausulen »født rigsgrevinde
von Der Nath« bliver rigtig af sig selv). Født-klausulen gælder kun ingifte kvinder (`koen === 'kvinde'`), så et fødenavn
på en mand vises ikke dér. Fødenavn-oplysningen er kønsneutral (vocab: »slægtsnavn ved fødslen (ingifte)«).
**Visningscachen:** `visning_efternavn`/`visning_fuldt_navn` afledes af personens linje og er tomme/uændrede for ingifte;
`visning_navn` mister titelordet. Søgning på et titelord (»rigsgrevinde«) rammer ikke længere navnet — accepteret.

Eksempler efter oprydning og kode:

| Person | Overskrift | Statuslinje |
|---|---|---|
| Ingift rigsgrevinde, gift greve af Reventlow | Magdalena Sibylla von Der Nath | Rigsgrevinde von Der Nath, gift grevinde af Reventlow |
| Ingift grevinde, gift greve af Reventlow | Anna Holck | Grevinde Holck, gift grevinde af Reventlow |
| Født komtesse, gift rigsgreve von Baudissin | … Reventlow | Komtesse af Reventlow, gift rigsgrevinde von Baudissin |
| Ingift rigsgreve | Traugott Adelbert Ernst von Baudissin | Rigsgreve von Baudissin |

## Hvad rammer prod
- **Data:** op til ca. 125 personer: ny navne-påstand, titel- og fødenavn-oplysning (ét ændringssæt).
- **Skema/RLS:** intet. Én ny klientlæsning (fødenavn-fakta), som anon allerede må (`entitet_offentlig`); levende er skjult.
- **Web + mobil:** statuslinjen; navnene i overskrifter, lister, søgning og træ uden titelord.
- Rækkefølge: koden tåler begge rækkefølger (uden data: som i dag).

## Tilgange (overvejet)
1. **Dataoprydning + fødenavn i modellen (valgt).** Følger datamodellens regel; titel og slægtsnavn bliver kildebundne
   oplysninger; grænsen mellem fornavne og slægtsnavn kendes præcis af titlens plads.
2. **Visningsregel, der læser titlen ud af navnet.** Ingen dataændring, men titlen forbliver i navnet, og slægtsnavnet må
   gættes ud fra strengen (hvor slutter fornavnene?). Fravalgt af projektejeren.
3. **Dataoprydning uden kode.** Giver navnet uden titel, men statuslinjen kan stadig ikke vise slægtsnavnet eller »gift …«
   for de 72 — gevinsten udebliver.

## Overladt til builderen
Navngivning i kernen, testfixtures, hvor fødenavne-hentningen bor (mønster: `web/src/data/adelsnavn.ts`,
`mobile/src/data/skilsmisser.ts`), og om paritetstesten skal udvides for det nye opslag.
