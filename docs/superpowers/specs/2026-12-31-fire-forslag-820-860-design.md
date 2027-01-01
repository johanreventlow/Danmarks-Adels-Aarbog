# Fire forslag til #820 og #860: databasetyper, nye udgaver, nye slags oplysninger og besked om fejl

**Status:** R38-34 er besluttet 2027-01-01 og bygget, men slået fra, til projektet er ude af POC'en (`docs/decisions.md`). R39-22 er
godkendt og bygget 2027-01-01. Samme dag blev R39-27 lukket som forældet og R39-33 bevidst udskudt.

| Punkt | Anbefaling | Størrelse | Database |
|---|---|---|---|
| R39-22 / R38-38 | Byg: typer, der laves af skemaet og kontrolleres i CI | M, to PR'er | nej |
| R39-27 | Luk punktet: det er løst med `tools/ny-udgave/` | ingen kode | nej |
| R39-33 | Byg ikke nu: der findes allerede et sikkerhedsnet | ingen kode | nej |
| R38-34 | Bygget, slået fra: besked på mail via en lille funktion på hjemmesiden | S | nej |

Forslagene følger evidenskæden og ændrer ikke roadmapet. R39-27 og R39-33 hører til leddet import, R39-22 og R38-34 til publiceringen.

## 1. R39-22 og R38-38: typer for databasens felter

**Problemet.** Omdøbes et felt i databasen, siger bygningen intet. Felttesten fra #955 finder de fleste omdøbte felter, men ikke forespørgsler, hvor
tabellens navn ligger i en variabel, og den ser ikke, om et felt er tal eller tekst.

**Målt med en prototype** (31/12, ikke gemt): skemaet blev lagt i en tom, lokal database, og typerne blev skrevet ud fra databasens katalog på under et sekund.
Sat på begge klienter gav de 86 typefejl på web og 52 på mobil. Ingen af dem, jeg har læst, er en fejl, som læseren mærker:

| Årsag | web | mobil |
|---|---|---|
| Id'er erklæret som »tal eller tekst«, hvor databasen har tal | 43 | 24 |
| Fælles hentefunktioner med en egen, løsere type for et opslag | 21 | 15 |
| `side_trykt`, som er en funktion i databasen og manglede i prototypen | 8 | 2 |
| Andet | 14 | 11 |

Rækkerne er sorteret efter fejlteksten og er derfor omtrentlige. Med et omdøbt felt i typerne kom der nye fejl i begge apps, også i filer med opslag gennem
fælles hentefunktioner.

**Forslag**

1. Et lille script skriver `packages/core/src/databaseTyper.ts` ud fra en tom database med `schema.sql`. Filen gemmes i repoet.
2. Et PostgreSQL-job i CI laver filen igen og bliver rødt, hvis den er forskellig fra den gemte. Det er samme mønster som `check_interpretation_predicates.py`.
3. PR 1 retter id-typerne og hentefunktionerne uden at ændre, hvad appene gør. PR 2 sætter typerne på de to klienter.

**Fravalgt**

- **Supabases eget værktøj mod den rigtige database:** det læser prod, og CI skal ikke have adgang dertil.
- **Supabases eget værktøj lokalt:** det ser ud til at kræve Docker. Et eget script er omkring 50 linjer og bruger den database, CI allerede starter.
- **Et CI-trin mod en rigtig PostgREST** (nævnt i reviewet): tages op igen, hvis typerne viser sig ikke at være nok.

**Risici:** Scriptet skal kende beregnede felter som `side_trykt`. PR 1 rører mange datafiler og bør vente på #1015.

**Færdigbevis:** et omdøbt felt i `schema.sql` gør typetjekket rødt på både web og mobil.

**Bygget 2027-01-01 i én PR,** fordi rettelserne blev små. Det afviger fra forslaget på tre punkter: id'er i et filter får kun en anden type, ikke en anden værdi (`dbId`, `dbIder`),
indholdet af JSON-felter kontrolleres ikke, og argumenter til funktioner, hvis navn først vælges ved kørsel, kontrolleres kun på navnet. Opslag med `as never` ser typerne ikke; dem
dækker felttesten fra #955.

## 2. R39-27: en ny udgave kræver ny kode i importen

**Punktet er forældet.** Reviewet pegede på tre særskilte forespørgsler i `export_model_eligibility.R`. Nye bøger går ikke længere den vej. DAA 1948 (Bardenfleth) og
1929 (Ahlefeldt) kom ind gennem `tools/ny-udgave/` med en opsætningsfil og en liste over tilladte poster for hver bog. Det gamle script kaldes nu kun fra
`tools/7b-importstart/importstart.py`.

**Forslag:** Kryds R39-27 af med den begrundelse. Lad det gamle script stå, så 7b og 1939-programmerne stadig kan køre.

**Forbehold:** En bog med en ny opbygning eller nye overskrifter kan stadig kræve kode, der læser teksten. Det er forventet og ikke en fejl.

## 3. R39-33: en ny slags oplysning kræver ændringer mange steder

**Hvor det står i dag.** PR #1018 er et friskt eksempel med fire nye slags (floruit, dåb, begravelse og udmærkelser). Den rører ikke `run_import_chain.py`.
Slagsen er data to steder: reglerne i databasen og `interpretation-predicates.json`, og CI bliver rød, hvis de to er uenige. Resten er små ændringer i
tillægspakken. Kun en ny *form* for værdi, fx tekst med dato, kræver ny logik.

**Forslag:** Byg ikke en generel motor, og del ikke `run_import_chain.py` nu.

- Filen er på 2.868 linjer, men 1.074 af dem er én klasse (`_Rygrad`), som kortarket også bruger. En deling giver ingen nye muligheder og ændrer
  filernes kontrolsummer, så påbegyndte importer skal gøres færdige fra deres egen mappe.
- Tag delingen op igen, næste gang `_Rygrad` alligevel skal ændres væsentligt, og når ingen import er i gang.

R39-33 er krydset af som »bevidst udskudt« med den betingelse.

## 4. R38-34: besked, når siden fejler hos en læser

**Problemet.** Ser en læser fejlskærmen, ligger fejlen kun i læserens egen browser. Redaktionen hører kun om det, hvis nogen skriver.

**Løsningen:** Hjemmesiden får en lille funktion, `/api/fejl`. Fejlskærmene på web og mobil sender én kort melding dertil, og funktionen sender den videre til
Sentry, som skriver en mail.

- **Det, der sendes:** fejlens type (fx `TypeError`), hvilken slags side det var, web eller mobil og stederne i koden. Aldrig fejlens tekst, adressen,
  navne, id'er eller hvem læseren er. På web viser filnavnet, hvilken udgave siden var; appens udgave sendes ikke.
- **Læserens IP-adresse når ikke Sentry,** fordi funktionen sender meldingen, ikke browseren. Funktionen gemmer den heller ikke selv.
- **Mod misbrug:** faste felter med faste værdier, en grænse for størrelsen og højst én melding af samme slags og fem i alt pr. besøg. Fyldes kvoten, går kun fejlmeldinger tabt.
- **Pris og sted:** Sentrys gratis plan har [én bruger, mail og 5.000 fejl om måneden](https://sentry.io/pricing.md). Data kan ligge i
  [Frankfurt, også på den gratis plan](https://sentry.io/changelog/data-storage-location-in-germany-is-generally-available/), men
  [stedet kan ikke ændres bagefter](https://docs.sentry.io/organization/data-storage-location/).

**Andre muligheder**

| Mulighed | Fordel | Hvorfor ikke |
|---|---|---|
| Kun Vercels egen log | Ingen ny leverandør | Loggen gemmes [en time på Hobby og et døgn på Pro](https://vercel.com/docs/observability/runtime-logs), og der kommer ingen mail |
| En tabel i databasen, vist i Redaktionens overblik | Alt bliver hos os | Kræver en databaseændring og en ny åben funktion for gæster, og nogen skal selv kigge efter |
| Sentrys eget program i siden | Flere detaljer | Større side, browseren kontakter Sentry direkte, og fejlteksten kan rumme navne |

**Sådan slås det til** (først efter POC'en, og når juristen har set det):

1. Opret en konto hos Sentry, og vælg EU som sted. Det kan ikke ændres bagefter. Opret et projekt, og slå mail til ved nye fejl.
2. Læg projektets adresse (DSN) ind i Vercel som `SENTRY_DSN`. Den skal rumme `.ingest.de.sentry.io`; ellers sender funktionen intet.
3. Læg `VITE_FEJLMELDING_URL` ind i Vercel med værdien `/api/fejl`, og byg siden igen.
4. Appen: læg `EXPO_PUBLIC_FEJLMELDING_URL` med hele adressen til `/api/fejl` i `mobile/.env`, og byg til telefonen.
5. Nævn Sentry i privatlivsteksten (#444) og på listen over databehandlere.

Mangler trin 2 eller 3, sendes intet. Fjernes `SENTRY_DSN`, er det slået fra igen.

**Færdigbevis:** tests viser, at hverken navn, id eller fejltekst sendes med, og at intet sendes uden adresserne. Når det slås til, skal en fremkaldt fejl på en
prøveudgave give én mail; det er ikke prøvet mod Sentry endnu.
