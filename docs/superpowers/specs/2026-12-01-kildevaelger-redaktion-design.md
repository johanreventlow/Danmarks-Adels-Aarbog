# Kildevælger i Redaktion: rettelser bindes til bog og side (#389)

Status: udkast til godkendelse (1/12-2026). Mobil følger i #551.

## Hvorfor

En redaktør kan i dag kun skrive kilden som fritekst. Skrivefunktionerne gemmer den i `citation.citat_tekst` med
`source_id = NULL`, så en redaktionel rettelse har ingen kobling til bogen. Det strider mod invariant 1 (påstande er
kildebundne), og projektejeren har slået fast, at kildebinding er redaktørens arbejde (#389, 18/11).

Konsekvenser i dag:
- Læseren viser »Kilde ikke registreret« under »Andre udsagn« for en redaktionel påstand.
- Udgavevisningen (`packages/core/src/editionFacts.ts`, `erEgen`) gætter en rettelses udgave ud fra, om fritekst
  nævner »DAA 1939« eller »DAA 2018-20«. Med `source_id` bliver det et opslag i stedet for et gæt.

## Mål

1. Redaktøren kan ved ret, tilføj og opret oplysning (samt fakta-felter og »forældre ukendt«) vælge en kilde fra
   `source` og skrive den **trykte** side. Påstandens citation får `source_id` og `side` (PDF-siden).
2. Omregningen trykt side → PDF-side ligger i databasen og gælder for alle klienter (web nu, mobil i #551).
3. En trykt side, der ikke kan omregnes, afvises med en forståelig besked. Den gemmes aldrig lydløst.
4. Redaktøren ser den gemte kilde som »DAA 1939, s. 55«, ikke som PDF-siden.

## Ikke-mål

- **Eksisterende fritekst-kilder kobles ikke nu** (projektejerens valg A, 1/12). Prod har 681 citationer uden
  `source_id`: 199 billed-kreditlinjer (»DAA 2018-20, s. 54«), 314 navne/fødenavne/titler fra titel≠navn-opdelingen
  (»Udskilt af navnet i bogen …«) og omkring 30 redaktørrettelser (listen i #389's kommentar 18/11). Koblingen bliver
  et senere, målt script, der genbruger den nye omregning.
- **Mobil** (projektejerens valg B, 1/12): #551.
- **Medier**: billedfakta (kreditlinje, teknik, licens …) og `red_set_media_rettigheder` beholder fritekst. Deres
  kilde beskriver billedets proveniens, ikke en bogpåstand. *(Min afgrænsning: kan tages med senere.)*
- **Medlemsforslag** (`red_suggest`): forslagskøen har ingen anvendelse endnu (#128), så den røres ikke.
- **Postnummer** (»nr. 5«): `citation` har ingen postkolonne. Redaktøren kan skrive det i fritekst-feltet.
- Ingen ændring af læserfladen ud over det, en bundet kilde allerede giver.

## Anti-mål

- En rettelse må aldrig blive bundet til en forkert bog eller side uden at redaktøren har valgt den. Derfor er der
  ingen forvalgt kilde og intet gæt ud fra fritekst.
- En side, der gemmes forkert (fx en trykt side gemt som PDF-side), er værre end ingen side. Derfor sker omregningen
  ét sted, i databasen, og fejler højlydt.
- At gem bliver til to skridt (påstand først, kilde bagefter), så en afbrudt gem efterlader en rettelse uden kilde.

## Tilgange (projektejeren valgte 1, 1/12)

1. **Skrivefunktionerne får kilde og trykt side direkte (valgt).** Én fælles hjælper i databasen tjekker kilden og
   omregner siden. Gem er én skrivning i ét ændringssæt, så »Fortryd« virker som i dag. Pris: signaturændring på fire
   `red_*`-funktioner, prod-DDL før web-merge, opgraderingstest.
2. Omregning i browseren via en ny klientkaldbar opslagsfunktion. Fravalgt: reglen kan omgås ved at sende en forkert
   PDF-side, funktionen skal på klientlisten (c1) med begrundelse, og mobilen skal huske kaldet.
3. Særskilt `red_bind_kilde` efter gem. Fravalgt: to ændringssæt pr. rettelse, så »Fortryd« kun fortryder halvdelen,
   og en afbrudt gem giver en rettelse uden kilde.

## Design

### Database

**Ny hjælper `private.source_pdf_side(p_source_id bigint, p_trykt text) RETURNS text`** (STABLE, kun til
SECURITY DEFINER-writerne; ingen klient-EXECUTE). Den er den omvendte af `public.source_trykt_side`:
- Input: `^[0-9]{1,9}(-[0-9]{1,9})?$` (én side eller et interval). Andet → fejl.
- Kilde uden `sidekort` → input returneres uændret (siderne er allerede trykte sider).
- Kilde med `sidekort` → hver ende omregnes: find det segment, hvor
  `trykt_fra <= t <= trykt_fra + (pdf_til - pdf_fra)`, og giv `pdf_fra + (t - trykt_fra)`.
  - Ingen segmenter rammer → fejl »side uden for bogens sidekort«.
  - **Flere segmenter rammer** (samme trykte side to steder, fx romertal og arabertal begge fra 1) → fejl
    »siden er flertydig i bogens sidekort«. Gættes aldrig.
- Ombytning: `source_trykt_side(id, source_pdf_side(id, t)) = t` for alle gyldige `t` (testes).
- Prod 1/12: kun DAA 1939 (source 3) har sidekort, fire segmenter, der dækker trykte s. 1–92 uden overlap. Testes med
  issuets tilfælde: 55 → PDF 544, 90 → PDF 596, 93 → afvist (uden for sidekortet). Testens sidekort er opdigtet i
  samme form og har desuden et flertydigt segment.

**Ny hjælper `private.red_kildecitation(p_source_id bigint, p_side_trykt text, p_kilde_fritekst text)`** returnerer
`(source_id, side, citat_tekst, kvalitet)` til citationens INSERT og kaster ved fejl. Kaldes **før**
`begin_change_set`, så en afvist side ikke åbner et ændringssæt (samme mønster som `private.kraev_gyldig_datering`).
- `p_source_id` NULL og `p_side_trykt` sat → fejl (side uden kilde).
- `p_source_id` sat og ikke i `source` → fejl.
- `side` = `source_pdf_side(...)` eller NULL.
- `citat_tekst` = fritekst, hvis sat; ellers NULL, når kilden er bundet; ellers `'(kilde mangler)'` som i dag.
- `kvalitet` = `'primær'`, når kilden er bundet (samme regel som `red_tilfoej_foraeldre_paastand`); ellers som i dag (NULL).
- Fejlkoder: `22023` med beskeder på dansk, der nævner kilden og den indtastede side.

**Signaturændring** på `red_upsert_fakta`, `red_tilfoej_oplysning`, `red_opret_fakta`, `red_edit_oplysning`: to nye
parametre sidst, `p_source_id bigint DEFAULT NULL, p_side_trykt text DEFAULT NULL`. Alle eksisterende kald (også
`red_set_media_rettigheder`, der kalder `red_upsert_fakta` med navngivne argumenter) virker uændret.
- Den gamle signatur droppes i samme blok (ellers to overloads, og PostgREST kan ikke vælge).
- ACL følger de tre lister (`db-rls.sql`, `db-verify.sql`, `db-migrations.sql`'s ACL-blok) og red_*-vagten.
- `red_tilfoej_foraeldre_paastand` har allerede `p_source_id`/`p_side` (PDF-side). Den røres ikke i denne leverance.
  Ingen skærm sender en kilde til den i dag. *(Min afgrænsning.)*

**Prod:** ny navngivet blok sidst i `db-migrations.sql` (DROP gamle signaturer + CREATE nye + hjælpere + ACL), deployet
**før** web-merge. Gammel web sender kun `p_kilde_fritekst`, hvilket stadig virker mod de nye signaturer. Derfor er
rækkefølgen DDL → merge sikker, og der er ingen nedetid. Ingen data ændres.

### Web (Redaktion)

**Fælles komponent `KildeFelt`** (erstatter fritekst-inputtet de fem steder i personredigeringen: tilføj oplysning,
ny oplysning, rediger oplysning, fakta-felter (`onGemFakta`), »forældre ukendt«):

```
Kilde  [ Vælg bog ▾ ]  s. [ 55 ]
       [ Fritekst/note (fx »nr. 5« eller kilde uden for listen) ................ ]
```

- Bogvælgeren bruger `fetchSources()` (`web/src/data/redaktionRead.ts:707`), nyeste først. Ingen forvalgt bog.
- Sidefeltet er kun aktivt, når en bog er valgt. Det tager den trykte side.
- **Ret oplysning** forudfylder bog og side fra den rettede påstands citation (vist som trykt side via
  `side_trykt`). Ellers ville en rettelse af en importeret DAA 1939-påstand tabe sin kilde, som den gør i dag.
- Fejl fra databasen (side uden for sidekortet, flertydig side) vises ved feltet. Gem lykkes ikke.
- Efter gem vises kilden som »DAA 1939, s. 55« (`side_trykt`, som Redaktion viser siden #391).

`redaktionWrite.ts`: `kildeSourceId` og `kildeSideTrykt` på ændringen → `p_source_id`/`p_side_trykt`, ved siden af
`p_kilde_fritekst`. Paritetstesten (`packages/core/src/__tests__/paritet.test.ts`) skal kende de nye parametre;
mobilen sender dem ikke endnu (#551).

### Læserfladen

Ingen kodeændring. En bundet citation får `source_label`/`side`, som `factSource` allerede viser, og `erEgen` matcher
på `source_id`. Det testes med en fixture.

## Test og færdigbevis

- SQL: `source_pdf_side` (ingen sidekort, i sidekortet, interval, uden for, flertydig, ugyldigt input, ombytning med
  `source_trykt_side`); hver writer med bundet kilde (citation har `source_id`, PDF-side og `kvalitet='primær'`), med
  fritekst alene (uændret adfærd) og med afvist side (intet ændringssæt åbnet); »Fortryd« fjerner citation og påstand.
- Opgraderingstest fra prods commit: de gamle signaturer er væk, de nye har samme ACL, gamle navngivne kald virker.
- Web: `KildeFelt` (valg, forudfyldning ved ret, fejlvisning), `redaktionWrite` (argumenter), e2e lokalt.
- Prod efter DDL: `get_advisors`; et prøvekald i en transaktion, der rulles tilbage. Første rigtige brug er
  projektejerens.
- Færdig, når en redaktør kan rette en oplysning, vælge DAA 1939 og s. 55, og læseren derefter viser påstanden
  under DAA 1939 med »DAA 1939, s. 55« i »Andre udsagn«.

## Overladt til den, der bygger

- Komponentens præcise udseende inden for Redaktions eksisterende stil.
- Navngivning af blokken og fejlbeskedernes ordlyd, inden for reglerne ovenfor.
- Om `KildeFelt` husker sidste valgte bog i sessionen (bekvemmelighed; ikke forvalgt ved første åbning).
