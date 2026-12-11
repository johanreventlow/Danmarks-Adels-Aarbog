# Steder fase 4: kørsel af de godkendte stedafgørelser (#602)

Status: udkast 11/12, til designreview. Bygger på `2026-12-10-steder-navneform-design.md` (afsnittet »Fase 4«), hvis
writere er i prod (§93), og som denne spec erstatter for fase 4's vedkommende, hvor de to er uenige.

## Roadmap-kobling

- **Roadmapmål / værdikædeled:** samme som fase 3 (stedidentitet før 7b L2's S9-opslag): de 328 godkendte afgørelser
  gør stedtabellen ren, så S9 slår bogens ordlyd op i `place_navneform` i stedet for i prosa-stednavne.
- **Leverancetype:** engangs-datablok i prod (redaktionelle writere, fortrydelig pr. ændringssæt) + generator og test i
  repoet.
- **Læserværdi:** ét sted pr. kirke/by på kort og i livsrejse, med bogens detalje (fx »Slesvig Domkirke (koret)«).
- **Færdigbevis:** efterkontrollen i dette dokument grøn i prod; anon-REST viser detaljer kun ved offentlige fakta.
- **Erstatter:** manuel omdøbning og sammenlægning sted for sted i redaktionen.

## Grundlag: prøven 11/12

Afgørelserne blev kørt som redaktør mod en frisk kopi af prod (`pg_dump` 11/12, 1802 personer) med en midlertidig
generator (privat). Resultat efter projektejerens svar på afvigelserne:

- 386 writer-kald (60 nye steder + 326 afgørelser; #332/#334 indgår som omdøbning + sammenlægning), alle OK, ca. 2 s i
  én transaktion;
- 53 fakta får en detalje, alle ved offentlige personer (0 ved levende eller private);
- 2 steder bliver tilbage som `relativ_henvisning` (#499, #737), fordi deres fakta er uafklarede.

Fejl i de første prøver, og hvordan de er løst (reglerne nedenfor):

| Fejl | Løsning |
|---|---|
| `PLACE_DUBLET` for et nyt sted, som et eksisterende sted omdøbes til (Rendsborg-Egernførde Kreis, Holsten) | regel 1b |
| Forælder, der ikke findes (Surrey, Krain, Møgeltønder) | PE 11/12: oprettes som nye steder |
| `PLACE_DUBLET` for #332/#334 | PE 11/12: #334 lægges sammen med #332 |
| `PLACE_DETALJE_UDENFOR_ORDLYD` (#548, #726) | PE 11/12: bogens ordlyd, »Reventlowske gravsted« og »Kor« |

## Input (privat, hash-bundet)

Alle i `~/.private/steder-proeveark/` og `~/.private/steder-fase4/`, aldrig i repoet:

1. `afgoerelser-20261210-v2.json`: de 328 godkendte afgørelser (PE 10/12, hash-bundet ved godkendelsen);
2. `ud/samlet.json`: forslagenes detaljer pr. faktum;
3. `afvigelser-20261211.json` (ny): projektejerens fire svar 11/12 som data:
   `detalje_ret {548, 726}`, `sammenlaeg {334 → 332}`, `nye_foraeldre [Surrey|region|246, Krain|region|∅, Møgeltønder|by|∅]`.

Generatoren afviser, hvis en sha256 ikke matcher den værdi, der står i planfilens hoved.

## Generator (repo: `tools/steder-fase4/`)

`generer.py <afgørelser> <samlet> <afvigelser> <før.json> <ud-mappe>` skriver to filer og deres `.sha256`, og
overskriver aldrig:

- **`plan.json`:** den opløste plan. Én række pr. writer-kald i kørselsrækkefølge med eksplicitte id'er for alle
  eksisterende steder og stabile nøgler `ny:<navn>|<type>|<forælder-id eller nøgle>` for nye. Planen har også et
  før-billede pr. berørt sted: navn, type, forælder, og de faktum-id'er, der peger på stedet. Planen viser de faste
  opløsningsregler, der blev brugt, pr. række (projektejeren godkender planen én gang før prod).
- **`datablok.sql`:** writer-kaldene som SQL, efter kort spor 2's mønster (`tools/kort-wikidata/runbook.py`): ingen
  BEGIN/COMMIT, vagt mod at køre uden transaktion (`STEDER_FASE4_IKKE_EN_TRANSAKTION`), `SET LOCAL lock_timeout`/
  `statement_timeout`, redaktørens uid via `request.jwt.claim.sub`, `app.change_set_id` nulstillet og bevist tomt
  før hver afgørelse, og sidste linje `STEDER_FASE4_BEVIS` med input-shaer og forventede tal.

`før.json` er et read-only udtræk fra prod lige før generering (steder, fakta med `sted_id`, eksisterende navneformer).

### Faste opløsningsregler

1. **Nye steder:** samme normaliserede navn + type + forælder = ét sted. `red_opret_sted` returnerer et eksisterende
   sted; anden type med samme navn og forælder stopper.
   **1b.** Et nyt sted, hvis navn og type et eksisterende sted omdøbes til i samme kørsel, er det omdøbte sted (ingen
   oprettelse; omdøbningen kører før dets børn).
2. **Forælder kun ved navn:** slås op blandt nye nøgler, derefter blandt eksisterende ikke-relative steder; præcis én
   kandidat, ellers stop i generatoren.
3. **Sammenlægningskæder** følges til endemålet ved opslag (fx en forælder eller et `til_id`); selve kaldene kører
   dybeste kilde først, så hver kilde beholder sin egen navneform og detalje.
4. **`behold` med andet `rent_navn`** er en omdøbning.
   **4b.** `p_opslag = false` for sammenlægninger, hvis kildenavn er prosa eller rummer flere steder (#846, #84, #69,
   #839 og alle med en »flere steder«-opgave).
5. **Omdøbning med detalje** (6 steder, fx #76 »muret gravhvælving i Achim Kirke« → Achim Kirke): `red_ret_sted`
   (det gamle navn bliver navneform) og derefter `red_flyt_fakta_sted(stedets fakta, samme sted, gammelt navn,
   detalje)`, som sætter detaljen på den navneform, omdøbningen lige har skabt.
6. **`pr_faktum`:** stedet gøres til `relativ_henvisning` (`red_ret_sted`), og hvert afklaret faktum flyttes med
   `red_flyt_fakta_sted` til sit mål (endemålet efter regel 3). Har faktummet en detalje (#60), bruges navneformen
   fra den sammenlægning, der har samme mål og detalje. Writeren sletter det relative sted, når intet længere peger
   på det. Uafklarede fakta bliver stående.
7. **Detaljen skal stå i bogens ordlyd** (G5, håndhævet af databasen). Generatoren tjekker det selv, før den skriver
   filen, så en afvisning sker i generatoren og ikke midt i prod-kørslen.
8. `tjek_idnavn.py` (id'er passer til navne) og en levende-tælling (0 detaljer ved ikke-offentlige fakta i prøven)
   kører før generering.

## Kørsel: én transaktion

Hele datablokken kører i **én** transaktion, ikke én pr. klynge som i fase 3-specen. Prøven tog ca. 2 s, langt under
redaktørens grænser, og alt-eller-intet gør genkørsel triviel: fejler noget, er intet skrevet, og den rettede fil
køres forfra. Hver afgørelse får stadig sit eget ændringssæt (operation `steder`), så den kan fortrydes alene.

### Genkontrol under lås

Før første skrivning tager blokken strukturlåsen (`private.steder_struktur_laas()`) og låser alle berørte steder og
deres fakta. Derefter sammenligner den før-billedet række for række: navn, type, forælder og præcis mængden af
faktum-id'er pr. sted. Afviger én række (et sted er omdøbt, et faktum er flyttet ind eller ud), stopper blokken med
`STEDER_FASE4_FOERBILLEDE`, før noget er skrevet.

### Efterkontrol i samme transaktion

Efter sidste kald, før COMMIT:

- hver afgørelses ændringssæt er ikke tomt og rører kun `place`, `place_navneform`, `fact`, `fact_stedform` og
  `estate`;
- eftertilstanden svarer til planen: navn/type/forælder for hvert beholdt sted, slettede steder findes ikke,
  `fact.sted_id` for hvert flyttet faktum, og præcis de forventede detaljer (antal og tekst) i `fact_steddetalje`;
- ingen detalje ved et faktum, som `anon` ikke kan se (tjekket med `SET LOCAL ROLE anon` mod viewet).

Afviger noget, ruller hele transaktionen tilbage (`STEDER_FASE4_EFTER`).

## Fortryd

- **Én afgørelse:** `red_fortryd_change_set(<sæt>)` som i redaktionen.
- **Hele kørslen:** runbookens fortryd-SQL kalder `red_fortryd_change_set` for kørslens sæt i omvendt rækkefølge, i én
  transaktion. Writerne skriver selv `summary`, så kørslen kan ikke mærke sættene dér. I stedet identificeres de ved
  `operation = 'steder'`, redaktørens `actor_id` og kørslens transaktionstid (`created_at` er ens for alle sæt i
  transaktionen). `STEDER_FASE4_BEVIS` udskriver første og sidste sæt-id og antallet, og fortrydelsen afviser, hvis
  de tre ikke stemmer. Fortrydelsen øves på en kopi af prod.
- **Nødudgang:** backup (`pg_dump -Fc`) lige før kørslen.

## Rækkefølge

1. generator + test i en PR (ingen DDL; CI = python + SQL-testen af en genereret blok på fiktive data);
2. generering mod frisk `før.json` → planen vises og godkendes af projektejeren;
3. generalprøve på en ny kopi af prod: blok, efterkontrol, fortryd af hele kørslen og anon-REST mod viewet;
4. prod efter ja via brugerens shell (backup → sha-tjek → blok), derefter §94 og changelog.

Kørslen kolliderer ikke med 7b: L1b binder ingen steder, og writerne afviser selv steder i et åbent 7b-vindue
(`PLACE_7B_LAAST`).

## Ikke-mål

- De 44 opgaver på #686 (oplysninger i stednavne, der skal flyttes til fakta);
- koordinater og QID (spor 2);
- de 2 uafklarede relative steder (#499, #737);
- redaktørens frie detalje (#695).

## Test

- **Python (`tools/steder-fase4/test_generer.py`)**, fiktive data:
  - regel 1, 1b og 2: dublet, omdøbt-til, entydig og flertydig forælder;
  - regel 3: kæde A→B→C med to detaljer;
  - regel 5 og 6;
  - G5-afvisning;
  - sha-afvisning;
  - filer overskrives aldrig.
- **SQL (`tests/sql/test-steder-fase4.sh`):** en genereret blok mod en base fra `schema.sql` med fiktive steder og
  fakta:
  - positiv kørsel og efterkontrol;
  - `STEDER_FASE4_FOERBILLEDE` ved et faktum, der er flyttet efter genereringen;
  - `STEDER_FASE4_IKKE_EN_TRANSAKTION`;
  - fortryd af hele kørslen giver før-tilstanden tilbage.
