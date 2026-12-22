# Rensning af et navn i ændringsloggen før en fuld sletning (#783 trin 2)

Status: udkast 2 til projektejeren, 2026-12-22, efter spec-review (Opus: NO-GO på udkast 1; fundene er indarbejdet her). Bygger på trin 1
(`red_person_navn_i_log`, §106). Eksempelnavne er opdigtede.

## 1. Hvad redaktøren får

To adskilte trin i »Slet helt«:

1. **»Fjern teksten N steder«.** Hvert fund får et flueben; ingen er sat på forhånd, og der er ingen »Vælg alle«. Dialogen spørger først: *»Teksten fjernes for
   altid fra loggen. De ændringer, den hører til, kan ikke fortrydes bagefter.«* Er en af dem sletningen af en anden person, siger den det særskilt.
2. Derefter henter dialogen en ny forhåndsvisning og en ny søgning, og **»Slet helt«** virker som i dag.

Trinene er adskilt, fordi rensningen kan ændre forhåndsvisningen og dermed dens sha256. Redaktøren skal godkende den, han kan se.

Der renses før sletningen, for bagefter kender databasen ikke navnet.

## 2. Hele teksten eller kun navnet (projektejerens valg)

**Anbefaling: hele det valgte felt** erstattes med »[tekst fjernet]« i logposten. I et ændringssæts overskrift (`summary`) fjernes kun navnet.

- Historikken viser i forvejen kun »tekst ændret« for en gammel tekst, der ikke længere står levende, og fortrydelsen er alligevel væk. Resten af teksten har derfor
  næsten ingen værdi for nogen.
- Sammenhængen kan ikke afsløre personen (»enke efter [navn fjernet], sognepræst i Eksempelby«).
- En anden med samme eller næsten samme navn i teksten bliver ikke slettet halvt.
- Prisen: hele den gamle tekst er væk, også det, der handlede om den anden person. Den nuværende tekst røres ikke.

Vælges »kun navnet« i stedet, skal erstatningen ramme navne over linjeskift og i indlejret JSON, kun fjerne det navn, fundet viser, og efterprøve sig selv
med samme søgning før commit.

## 3. Databasen

**`public.red_rens_navn_i_log(p_person_id bigint, p_steder jsonb) RETURNS jsonb`**, kun `redaktion`.

- `p_steder`: 1–200 stk. `{tabel, pk, felt}` fra søgningen; ellers `22023`. Et åbent ændringssæt afvises, som i sletningen.
- Funktionen søger selv igen under låsen med samme navnebygning som trin 1 (en fælles, lukket hjælpefunktion). Er et sted ikke længere et fund, afvises hele
  kaldet (`RENS_STED_AENDRET`).
- Feltet erstattes i `foer` og `efter` i alle logposter om samme række, hvor feltet rummer navnet. `row_pk`, id'er, typer og datoer røres aldrig.
- **`fts`:** i prod har `narrative` en genereret ordliste, som følger med i hver logpost (alle 2263 narrativposter, 22/12). Den rummer navnets ord. Nøglen
  fjernes fra alle poster om en renset narrativ. Den føjes desuden til de kolonner, loggen springer over, så nye poster ikke får den.
- Slutkontrol før commit: samme søgning på de valgte steder skal give 0 fund, ellers rulles alt tilbage.
- Handlingen får sit eget sæt, `operation='rens_navn'`, uden subjekt og uden navn: »Fjernede tekst N steder i ændringsloggen«.

**Steder, der ikke kan renses.** Søgningen returnerer en grund pr. fund, og dialogen viser den i stedet for et flueben:

| Grund | Hvornår | Hvad dialogen siger |
|---|---|---|
| `ret_teksten` | navnet står i den levende række, og den kan rettes (minihistorie, note) | »Ret teksten først« |
| `slet_oplysningen` | redaktionens egen påstand rummer det stadig | »Slet den gamle oplysning først« |
| `bogens_tekst` | en importeret påstand rummer det | »Står i bogens tekst og bliver stående« |
| `publiceringshistorik` | en tekstpublicering af samme narrativ har gemt navnet | »Kan ikke fjernes: den gamle tekst er gemt i publiceringens historik« |

Den sidste er nødvendig: `private.narrative_publication_event.before_state` gemmer hele den gamle biografi, og publiceringens egen »Fortryd« skriver den tilbage. Tabellen er bundet af
sha256-værdier og renses ikke i trin 2.

**Ingen vej tilbage.** `change_set` får kolonnen `renset_at timestamptz`, som sættes på hvert sæt med rensede logposter og på `rens_navn`-sættet. `red_fortryd_change_set` afviser dem med
`FORTRYD_RENSET`, også med `p_force`. Rammes kun overskriften, kan sættet stadig fortrydes. Rensede sæt udelades af `red_slettede_personer`.
Historikken viser »Kan ikke fortrydes: en tekst er fjernet« på web; mobil skjuler knappen og oversætter fejlen.

**Låse.** Fortryd/slet-låsen eksklusivt, derefter sættene i id-orden; `lock_timeout` 5 s. Levende rækker skrives ikke.

## 4. Rettelse til trin 1

854 personer i prod deler fuldt navn med mindst én anden post (288 navne, 22/12; en del er samme person i flere udgaver). Trin 1 viser et fund på det fulde navn uden
forbehold. Deler personen navn med andre, skal fundet også mærkes »kan være en anden person«.

## 5. Hvad trin 2 ikke fjerner

- Det, søgningen ikke finder: fornavne alene, stavevarianter og omskrivninger (»hans enke«).
- Levende tekster om andre (kontrollisten i dialogen) og bogens tekst.
- Tekster uden for loggen: publiceringshistorikken, OCR-rettelsernes originaler (`import_korrektion`, `paastand_korrektion`) og
  `private.creation_import_fortrydelse_raekke`. Dialogen siger det, og planen måler omfanget.
- Sikkerhedskopier. De slettes efter højst 90 dage.

## 6. Prøver (skrives først)

- Efter rensning og sletning findes navnet ikke i `foer`, `efter` eller `summary` for de valgte steder. Der søges på **hvert ord**, og testbasen får `fts` som i prod.
- Et sted uden flueben er uændret. Slutkontrollen ruller tilbage ved et resttræf.
- `FORTRYD_RENSET` med og uden `p_force`; andre sæt kan stadig fortrydes. »Slettede personer« tilbyder ikke et renset sæt.
- De fire grunde, et ændret sted, over 200 steder, et åbent sæt, forkert rolle og ukendt person afvises uden ændringer.
- Et fund i publiceringshistorikken kan ikke renses, og publiceringens fortrydelse virker som før.
- Efter rensning kræver sletningen en ny forhåndsvisning. Et delt fuldt navn mærkes.
- 200 steder på under 8 s i prods størrelse. Fortrydelse og rensning samtidig uden deadlock. Opgradering fra prods kode, to gange.

## 7. Prod

Én ny kolonne uden standardværdi, én ny funktion, en lukket hjælpefunktion og nye kroppe i søgningen, fortrydelsen, historikken, `red_slettede_personer` og loggens
kolonneliste. Ingen data ændres ved udrulningen. Backup, øvelse på en lokal kopi og særskilt ja som ved trin 1.
