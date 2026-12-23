# Rensning af et navn i ændringsloggen før en fuld sletning (#783 trin 2)

Status: godkendt retning, 2026-12-22 (spec-review runde 2: GO med rettelser, indarbejdet); projektejeren har valgt »hele teksten« (afsnit 2). Skrevet efter spec-review (Opus: NO-GO på udkast 1; fundene er indarbejdet her). Bygger på trin 1
(`red_person_navn_i_log`, §106). Eksempelnavne er opdigtede.

## 1. Hvad redaktøren får

To adskilte trin i »Slet helt«:

1. **»Fjern teksten N steder«.** Hvert fund får et flueben; ingen er sat på forhånd, og der er ingen »Vælg alle«. Dialogen spørger først: *»Teksten fjernes for
   altid fra loggen. De ændringer, den hører til, kan ikke fortrydes bagefter.«* Er en af dem sletningen af en anden person, siger den det særskilt.
2. Derefter henter dialogen en ny forhåndsvisning og en ny søgning, og **»Slet helt«** virker som i dag.

Knappen følger dialogens øvetilstand: i den kaldes databasen ikke. Går svaret tabt, søger dialogen igen og viser, hvad der står nu.

Trinene er adskilt, fordi rensningen kan ændre forhåndsvisningen og dermed dens sha256. Redaktøren skal godkende den, han kan se.

Der renses før sletningen, for bagefter kender databasen ikke navnet.

## 2. Hele teksten fjernes (projektejerens valg, 2026-12-22)

**Hele det valgte felt** erstattes med »[tekst fjernet]« i logposten. I et ændringssæts overskrift (`summary`) fjernes kun navnet.

- Historikken viser i forvejen kun »tekst ændret« for en gammel tekst, der ikke længere står levende, og fortrydelsen er alligevel væk. Resten af teksten har derfor
  næsten ingen værdi for nogen.
- Sammenhængen kan ikke afsløre personen (»enke efter [navn fjernet], sognepræst i Eksempelby«).
- En anden med samme eller næsten samme navn i teksten bliver ikke slettet halvt.
- Prisen: hele den gamle tekst er væk, også det, der handlede om den anden person. Den nuværende tekst røres ikke.

Fravalgt: kun at fjerne navnet fra de valgte felter.

## 3. Databasen

**`public.red_rens_navn_i_log(p_person_id bigint, p_steder text[]) RETURNS jsonb`**, kun `redaktion`.

- `p_steder`: 1–200 nøgler (`sted`), som søgningen har dannet, så store id'er ikke mister cifre i browseren; ellers `22023`. Et åbent ændringssæt afvises, som i sletningen.
- Funktionen søger selv igen under låsen med samme navnebygning som trin 1 (en fælles, lukket hjælpefunktion). Er et sted ikke længere et fund, afvises hele
  kaldet (`RENS_STED_AENDRET`).
- Feltet erstattes i `foer` og `efter` i alle logposter om samme række, hvor feltet rummer navnet. `row_pk`, id'er, typer og datoer røres aldrig.
- **`fts`:** i prod har `narrative` en genereret ordliste, som følger med i hver logpost (alle 2263 narrativposter, 22/12). Den rummer navnets ord. Nøglen
  fjernes fra alle poster om en renset narrativ. Den føjes desuden til de kolonner, loggen springer over, så nye poster ikke får den.
- Slutkontrol før commit: de valgte rækker og felter må ikke længere rumme et navn fra den navneliste, kaldet startede med; ellers rulles alt tilbage.
- Pladsholderen »[tekst fjernet]« er selv to ord. Navnebygningen og søgningen ser bort fra den, så den aldrig bliver et søgenavn.
- `summary`: alle navnets varianter fjernes, længste først, med søgningens ordgrænser og et eventuelt ejefalds-s, og erstattes af »[navn fjernet]«. »Fortrød: …« i et
  andet sæt er sit eget sted.
- Handlingen får sit eget sæt, `operation='rens_navn'`, uden subjekt og uden navn: »Fjernede tekst N steder i ændringsloggen«.

**Steder, der ikke kan renses.** Én regel: står navnet i **samme felt i den levende række**, eller har en tekstpublicering af samme narrativ gemt det, kan stedet ikke
renses. En slettet række og `summary` har ingen levende række. Søgningen returnerer `grund` (null = kan renses); den første, der passer, gælder:

| Grund | Hvornår | Hvad dialogen siger |
|---|---|---|
| `publiceringshistorik` | `narrative`, og navnet står i en publiceringshændelses `before_state`, `after_state` eller i `baseline_state` | »Kan ikke fjernes: teksten er gemt i publiceringens historik« |
| `bogens_tekst` | levende påstand, hvor `uforanderlig` ikke er falsk, eller levende `narrative` | »Står i bogens tekst eller en kildes ord og bliver stående« |
| `slet_oplysningen` | levende påstand med `uforanderlig = false` | »Ret oplysningen, og slet så den gamle« |
| `ret_teksten` | levende række i `story`, `media`, `place`, `place_navneform`, `estate` eller `relation.periode_raw` | »Ret teksten først« |
| `staar_i_databasen` | alle andre levende rækker | »Står stadig i databasen og kan ikke fjernes herfra« |

Fund, der kan renses, vises først, så loftet på 200 ikke skjuler dem. Funktionen, der renser, genfinder stederne uden loftet. Et felt med et objekt eller en liste erstattes aldrig af en
tekst; det får grunden `staar_i_databasen`, også når rækken er slettet.

Den første er nødvendig: `private.narrative_publication_event.before_state` gemmer hele den gamle biografi, og publiceringens egen »Fortryd« skriver den tilbage. Tabellen er bundet af
sha256-værdier og renses ikke i trin 2.

**Ingen vej tilbage.** `change_set` får kolonnen `renset_at timestamptz`, som sættes på hvert sæt, hvor et felt er erstattet, og på `rens_navn`-sættet.
`red_fortryd_change_set` afviser dem med `FORTRYD_RENSET`, også med `p_force`. En ændret overskrift eller en fjernet `fts` alene sætter den ikke.

- **Historikken** (`red_historik`) returnerer `renset`. `fortrydValg` svarer »Kan ikke fortrydes: en tekst er fjernet«, lige efter »allerede fortrudt« og før antallet af linjer, for en ændring, hvor
  begge sider er renset, har ingen linjer.
- **»Slettede personer«** beholder rækken, så de øvrige oplysninger om den slettede stadig kan findes. »Fortryd sletning« svarer »Kan ikke genskabes: en tekst er fjernet fra loggen«.
  Funktionen ændres ikke: en ny kolonne ville ændre returtypen og få en gentagen migration til at fejle.
- **Mobil** skjuler knappen og oversætter fejlen; `hist_for_subjekt` returnerer allerede hele rækken.

**Låse.** Fortryd/slet-låsen eksklusivt, derefter sættene i id-orden; `lock_timeout` 5 s. Levende rækker skrives ikke.

## 4. Rettelse til trin 1

854 personer i prod deler fuldt navn med mindst én anden post (288 navne, 22/12; en del er samme person i flere udgaver). Trin 1 viser et fund på det fulde navn uden
forbehold. Deler personen navn med andre, skal fundet også mærkes »kan være en anden person«.

## 5. Hvad trin 2 ikke fjerner

- Det, søgningen ikke finder: fornavne alene, stavevarianter og omskrivninger (»hans enke«).
- Levende tekster om andre (kontrollisten i dialogen) og bogens tekst.
- Tekster uden for loggen: publiceringshistorikken, OCR-rettelsernes originaler (`paastand_korrektion`) og
  `private.creation_import_fortrydelse_raekke`. Dialogen siger det, og planen måler omfanget.
- `import_korrektion`: den logges, men dens felter er objekter og renses ikke.
- Sikkerhedskopier. De slettes efter højst 90 dage.

## 6. Prøver (skrives først)

- Efter rensning og sletning findes navnet ikke i `foer`, `efter` eller `summary` for de valgte steder. Der søges på **hvert ord**, og testbasen får `fts` som i prod.
- Et sted uden flueben er uændret. Slutkontrollen ruller tilbage ved et resttræf.
- `FORTRYD_RENSET` med og uden `p_force`; andre sæt kan stadig fortrydes. »Slettede personer« viser stadig rækken, og et klik giver beskeden.
- Pladsholderen bliver hverken søgenavn eller fund. Øvetilstanden kalder ikke databasen. En ny narrativpost har ingen `fts`.
- De fem grunde og deres rækkefølge, et ændret sted, over 200 steder, et åbent sæt, forkert rolle og ukendt person afvises uden ændringer.
- Et fund i publiceringshistorikken kan ikke renses, og publiceringens fortrydelse virker som før.
- Efter rensning henter dialogen en ny forhåndsvisning; serveren afviser en gammel, hvis indholdet er ændret. Et delt fuldt navn mærkes, også når det indgår i en andens længere navn.
- `feed_pin.kort_noegle`, `person_external_id.record_key` og `import_korrektion.record_key` renses aldrig: den fulde sletning søger på dem.
- `sted` rummer den seneste logpost med navnet. Er der kommet en ny siden søgningen, afvises valget (`RENS_STED_AENDRET`).
- `navn_renset`: et af personens egne navne er fjernet fra loggen, så der ikke er søgt på det. Dialogen siger det.
- En renset, fortrydelig sletning kan slettes helt fra »Slettede personer«.
- 200 steder på under 8 s i prods størrelse. Fortrydelse og rensning samtidig uden deadlock. Opgradering fra prods kode, to gange.

## 7. Prod

Én ny kolonne uden standardværdi, én ny funktion, en lukket hjælpefunktion og nye kroppe i søgningen, fortrydelsen, historikken og loggens
kolonneliste. Ingen data ændres ved udrulningen. Backup, øvelse på en lokal kopi og særskilt ja som ved trin 1.
