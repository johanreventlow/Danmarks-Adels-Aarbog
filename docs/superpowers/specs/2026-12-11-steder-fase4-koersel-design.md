# Steder fase 4: kørsel af de godkendte stedafgørelser (#602)

Status: udkast 11/12, rettet efter Codex-designreview runde 1 (7 fund). Bygger på `2026-12-10-steder-navneform-design.md` (afsnittet »Fase 4«), hvis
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

## Input og output (privat, hash-bundet)

Input ligger i `~/.private/steder-proeveark/` og `~/.private/steder-fase4/`, aldrig i repoet:

1. `afgoerelser-20261210-v2.json`: de 328 godkendte afgørelser (PE 10/12, hash-bundet ved godkendelsen);
2. `ud/samlet.json`: forslagenes detaljer pr. faktum;
3. `afvigelser-20261211.json` (ny): projektejerens fire svar 11/12 som data:
   `detalje_ret {548, 726}`, `sammenlaeg {334 → 332}`, `nye_foraeldre [Surrey|region|246, Krain|region|∅, Møgeltønder|by|∅]`;
4. `foer.json`: read-only udtræk fra prod lige før generering (se »Før-billedet«).

Generator, runbook og fortryd afviser enhver ud-sti, der ikke ligger under `~/.private/`, eller som ligger inde i et
git-checkout. Mapper oprettes med 0700 og filer med 0600; det gælder plan, SQL, logs og backup. Filerne parrer
faktum-id'er med bogens ordlyd og må aldrig ind i repoet, en PR eller en model-pakke. CI bruger kun fiktive data.

## Generator (repo: `tools/steder-fase4/`)

`generer.py <afgørelser> <samlet> <afvigelser> <foer.json> <ud-mappe>` skriver `plan.json` og `datablok.sql` med hver
sin `.sha256`, og overskriver aldrig:

- **`plan.json`** rummer, i kørselsrækkefølge:
  - én række pr. afgørelse for **alle 328**, også de bevidste no-ops (fx `behold` uden ændring), med afgørelsens id,
    de anvendte regler og dens kald;
  - én række pr. writer-kald med eksplicitte id'er for eksisterende steder og stabile nøgler for nye
    (`ny:<normaliseret navn>|<type>|<opløst forælder>`);
  - pr. kald det forventede udfald: om det åbner et ændringssæt, og hvilken returværdi der ventes (nyt/genbrugt id,
    navneform-id, `flyttet`, slettede kilder).
- **`datablok.sql`** er kaldene som SQL efter kort spor 2's mønster (`tools/kort-wikidata/runbook.py`):
  - ingen BEGIN/COMMIT, og en vagt mod kørsel uden transaktion (`STEDER_FASE4_IKKE_EN_TRANSAKTION`);
  - `SET LOCAL lock_timeout`/`statement_timeout` og redaktørens uid via `request.jwt.claim.sub`;
  - `app.change_set_id` nulstillet og bevist tomt **før hvert muterende kald**, så hvert kald får sit eget sæt. Sættene
    registreres pr. afgørelse i rækkefølge i en midlertidig tabel;
  - sidste linje `STEDER_FASE4_BEVIS` med shaerne for alle fire input og planen samt de forventede tal.

### Faste opløsningsregler

1. **Nye steder:** samme normaliserede navn + type + **opløst forælder** = ét sted. Samme navn og forælder med anden
   type stopper generatoren.
   **1b.** Et nyt sted bindes til et eksisterende sted, der i samme kørsel omdøbes, kun når hele nøglen
   (normaliseret navn, type og opløst forælder) er ens efter omdøbningen. Omdøbningen kører før stedets børn.
2. **Forælder kun ved navn:** slås op blandt nye nøgler og derefter blandt eksisterende ikke-relative steder. Præcis
   én kandidat, ellers stopper generatoren. Afhængighederne mellem nye steder skal være acykliske; en cyklus stopper.
3. **Sammenlægningskæder** følges til endemålet ved opslag (en forælder eller et `til_id`). Selve kaldene kører
   dybeste kilde først, så hver kilde beholder sin egen navneform og detalje.
4. **`behold` med andet `rent_navn`** er en omdøbning.
   **4b.** `p_opslag = false` for sammenlægninger, hvis kildenavn er prosa eller rummer flere steder (#846, #84, #69,
   #839 og alle med en »flere steder«-opgave).
5. **Omdøbning med detalje** (6 steder, fx #76 »muret gravhvælving i Achim Kirke« → Achim Kirke):
   - `red_ret_sted` kører først; det gamle navn bliver navneform;
   - derefter `red_flyt_fakta_sted(stedets fakta, samme sted, gammelt navn, detalje)`, der kobler fakta til den
     navneform og sætter detaljen. Kaldet returnerer `flyttet = 0`, fordi stedet er det samme; det er forventet;
   - kontrollen er planens navneform-id og de konkrete koblinger, ikke `flyttet`.
6. **`pr_faktum`:**
   - stedet gøres til `relativ_henvisning` med `red_ret_sted`. Generatoren afviser på forhånd, hvis stedet har børn
     eller navneformer, for dem afviser writeren også;
   - hvert afklaret faktum flyttes til sit mål (endemålet efter regel 3);
   - har faktummet en detalje (#60), bruges navneformen fra den sammenlægning, der har samme mål og detalje. Det
     gælder kun, hvis navneformen også står i faktummets **egen** ordlyd (regel 7);
   - writeren sletter det relative sted, når intet længere peger på det. Planen angiver, hvilke steder der slettes,
     og uafklarede fakta bliver stående.
7. **Detaljen skal stå i hvert modtagende fakts egen ordlyd.** Det vil sige det navn, faktummets sted havde i
   før-billedet. Databasen tjekker kun detaljen mod navneformen (G5). Generatoren tjekker desuden, at både
   navneformen og detaljen står i hvert enkelt fakts ordlyd. Så kan en detalje ikke vandre fra ét faktum til et andet.
8. `tjek_idnavn.py` (id'er passer til navne) kører før generering.

## Godkendelse

Projektejeren godkender planen **én gang**, og godkendelsen er bundet til sha256 for:
- alle fire input;
- `plan.json`;
- den `datablok.sql`, der blev kørt i generalprøven.

Prod-scriptet tjekker de godkendte shaer, før det forbinder. En genereret fil med en ny sha kræver ny godkendelse,
også hvis dens `.sha256` passer.

## Kørsel: én transaktion

Hele datablokken kører i **én** transaktion (`READ COMMITTED`), ikke én pr. klynge som i fase 3-specen. Prøven tog
ca. 2 s, langt under redaktørens grænser, og alt-eller-intet gør genkørsel triviel: fejler noget, er intet skrevet,
og den rettede fil køres forfra. Hvert muterende kald får sit eget ændringssæt (operation `steder`).

### Låse

Blokken tager låsene i samme rækkefølge som alle stedwritere:

1. `daa-fortryd-slet`, delt;
2. strukturlåsen `private.steder_struktur_laas()`;
3. berørte godser, steder og fakta, hver mængde i stigende id-orden.

Writerne tager derefter de samme låse igen i samme transaktion. Det er tilladt (advisory-låse er re-entrante, og
rækkelåsene er allerede holdt), så der opstår ingen ny rækkefølge og intet dødvande med fortryd eller personsletning.

### Før-billedet

Under låsene sammenlignes `foer.json` række for række med prod for alt, en afgørelse kan rykke ved:

- for hvert berørt sted: navn, type, forælder, koordinat og QID, børn (`parent_id`), godser (`sted_id`/`godssted_id`)
  og mængden af faktum-id'er;
- navneformer og deres koblinger på berørte steder: tekst, detalje og `opslag`;
- synligheden af hvert berørt faktum: resultatet af `public.entitet_offentlig` for faktummets subjekt.

Afviger én række, stopper blokken med `STEDER_FASE4_FOERBILLEDE`, før noget er skrevet.

### Facit fra generalprøven

Generalprøven kører den godkendte blok på en kopi af prod, der har samme før-billede. Ud af kørslen kommer facitfilen
`facit.json`. Den holder for hvert kald en liste over ændringshændelser (`change_event`): tabel, operation og
primærnøgle, i rækkefølge. Facit bindes til godkendelsen sammen med planen. I prod sammenlignes hvert kalds hændelser
med facit **præcis**. En afvigelse ruller alt tilbage med `STEDER_FASE4_EFTER`. Kaldene skriver domænerækker i
`place`, `place_navneform`, `fact`, `fact_stedform` og `estate` og revisionsrækker i `change_set`/`change_event`.

### Efterkontrol, før COMMIT

- `SET CONSTRAINTS ALL IMMEDIATE`, så udsatte vagter fyrer før beviset;
- eftertilstanden svarer til planen:
  - navn, type og forælder for hvert beholdt sted, og de slettede steder findes ikke;
  - `fact.sted_id` for hvert berørt faktum;
  - hver navneforms ejer, tekst, detalje og `opslag`;
  - præcis mængden af `(fact_id, detalje)` i `fact_steddetalje`.
- **GDPR, privilegeret:** sammenlign mængden af `(fact_id, detalje)` med `public.entitet_offentlig`. Den mængde, der er
  offentlig, skal være præcis planens offentlige forventning. Under låsen må ingen familie- eller samme-person-række,
  som synligheden afhænger af, ændres; det sikres med før-billedet;
- **GDPR, som anon:** `SET LOCAL ROLE anon` og læs viewet. Resultatet skal være præcis den offentlige forventning,
  hverken mere eller mindre.

Først når alt dette er grønt, skrives beviset. Prod-scriptet kræver både beviset og en vellykket COMMIT.

## Fortryd

- **Én afgørelse:** dens sæt fortrydes sammen i omvendt rækkefølge, fordi et senere kald kan afhænge af et tidligere
  (regel 5). Det sker med `red_fortryd_change_set(<sæt>, false)`.
- **Hele kørslen:** runbookens fortryd-SQL bruger kvitteringen fra kørslen. Kvitteringen indeholder:
  - de præcise sæt-id'er i kørselsrækkefølge;
  - et sammendrag (digest) af hvert sæts hændelser (tabel, operation, primærnøgle og sha af før/efter);
  - aktør og transaktionstid, som støttebevis.

  Under fortrydelsens låse genberegnes sammendragene og sammenlignes med kvitteringen. Har en personsletning fjernet
  hændelser fra et sæt, stopper fortrydelsen.

  Fortrydelsen kører `p_force = false` i omvendt rækkefølge i én transaktion. Før COMMIT sammenligner den de
  genskabte domænerækker med `foer.json`. Den øves på en kopi af prod.
- **Nødudgang:** backup (`pg_dump -Fc`) lige før kørslen.

## Rækkefølge

1. generator, runbook og test i én PR (ingen DDL). CI kører python-testene og SQL-testen af en genereret blok på
   fiktive data;
2. frisk `foer.json` → generering → generalprøve på en ny kopi af prod:
   - blokken og efterkontrollen;
   - anon-REST mod viewet;
   - fortryd af hele kørslen;
   - facit skrives;
3. projektejeren godkender plan + blok + facit (shaer);
4. prod efter ja via brugerens shell: sha-tjek → backup → blok. Derefter §94 og changelog.

Ligger der mere end et døgn mellem `foer.json` og prod, eller er en stedwriter brugt i mellemtiden, laves trin 2 om.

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
  - positiv kørsel og efterkontrol, inkl. facit-sammenligning;
  - en detalje, der kun står i et andet fakts ordlyd, afvises af generatoren (regel 7);
  - et skjult faktum med detalje: privilegeret kontrol og anon-kontrol giver begge præcis den offentlige mængde;
  - `STEDER_FASE4_FOERBILLEDE` ved et faktum, der er flyttet efter genereringen;
  - `STEDER_FASE4_IKKE_EN_TRANSAKTION`;
  - fortryd af hele kørslen giver før-tilstanden tilbage, og afviser, når et sæts sammendrag ikke passer;
  - en ud-sti uden for `~/.private` (her: testens egen private rod) afvises.
