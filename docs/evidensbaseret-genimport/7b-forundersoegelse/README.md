# Trin 7b — forundersøgelse: første nye slægt (von Walstorp og von Muggele)

**Dato:** 2026-12-01 · **Grundlag:** decisions 2026-12-01 pkt. 6(a) · **Art:** læse-kun måling; intet er skrevet i
prod. Prod er kun læst med SELECT. Ingen tekst om levende personer er sendt til en model; alle 73 personer i de 68
poster på s. 370-384 er døde (senest † 1671).

Dette dokument samler fem målinger. Detaljer med fil:linje og bevisniveau står i bilagene. Bilagene er
underagenters rapporter, gengivet som de blev afleveret; hvor de er uenige, gælder dette dokument. **Bilag A's
»ingen tør kørsel af `segment.py`« er overhalet af bilag C**, som har lavet kørslen. Den tørre kørsels mellemfiler
lå kun i sessionens midlertidige mappe og er ikke bevaret; spec'ens første måling gentager den med et script i repoet.

| Bilag | Indhold |
|---|---|
| [A — runde-inventar](bilag-a-runder-inventar.md) | De 27 runder, der gav Reventlow sine data. For hver: data, værktøj, generel eller specifik, kæde eller direkte. Datakategori → runde. Forslag til samlet vej |
| [B — opret-benet](bilag-b-opret-ben.md) | Hvad kæden kan oprette i dag, fortrydelse, gab for en ny slægt |
| [C — kildegrundlag](bilag-c-kildegrundlag.md) | Rendition, records og profiler. Tør segmentering af s. 370-384, krydshenvisninger, godser, øvrigt indhold |
| [D — app-klarhed](bilag-d-app-klarhed.md) | DB-læselag, web og mobil med flere slægter |
| Prisgrundlag | [`ny-udgave-erfaringer.md`](../ny-udgave-erfaringer.md), 6b-6e og »Tidsforbrug og ceremonier« |

## 1. Hovedkonklusion

**7b er først og fremmest opret-benet, og opret-benet skal overtage hele `load_daa.R`'s rolle.** Ingen af Reventlows
personer, familier, fakta, embeder, godser eller narrativer er oprettet af evidenskæden. De kom fra den frosne loader,
og kæden har bagefter *bundet* dem til kilden (bilag A, hovedfund 1). En ny slægt har intet at binde til.

Opret-benet er **nyt design på en genbrugelig ramme**, ikke små udvidelser (bilag B §0):

- **Rammen kan genbruges:** batch, autorisation, hashbundne elementer, kvitteringer, identitetskernen og
  placement → medlemskab.
- **Nyt:** operationer for fakta, forælder-barn-familier, slægt/linje/skema, aktivering af en hel batch og en
  egentlig fortrydelse.

Kilde, segmentering, klausuler, fortolkning, identitet og formidling kan genbruges med nye profiler. Appen skal
gøres slægtsbevidst.

## 2. Fund pr. område

### 2.1 Opret-benet (bilag B)

- **Hvad kæden kan oprette i dag:**
  - **»Person med navn«** (`person_create` + navnefuldførelse). Den er kørt én gang på rigtige data: 8
    oversigtspersoner fra 1939 den 2026-08-18, før kontrakt v2. Status' »0 på rigtige data« gælder altså kun
    ægtefællevejen.
  - **En afdød ægtefælle med vielsesfamilie** (`relation_person_create`). Kun bevist på opdigtede data, 0 i prod.
- **Ikke understøttet:** Den generelle `red_apply_reimport_canonical_delta` kaster altid
  `REIMPORT_WRITER_CANONICAL_DELTA_UNSUPPORTED` (`schema.sql:5751-5760`, efterprøvet). Promotion kræver et
  eksisterende mål (`EVIDENCE_PROMOTION_TARGET_NOT_FOUND`).
- **Kun 8 promotionsregler i prod:** navn, tilnavn, titel, fødsel, død, ægteskab, forælder og barn. Modellen kan
  *foreslå* dåb, begravelse, dekoration, embede, erhverv og gods, men de kan ikke promoveres. Floruit, dødsårsag,
  adling og klosterindgang mangler også et prædikat.
- **Ingen funktion opretter** `slaegt`, `lineage` eller `lineage_scheme`. De er kun seedet i migrationer.
- **Fortrydelse af en oprettelse findes ikke rigtigt:**
  - `red_reverse_reimport` efterlader person, eksternt id, persona og placement, og den er aldrig kørt i prod.
  - Oprettelserne har intet `change_set`, så Redaktionens fortryd virker ikke.
  - »Slet helt« er noget andet: den kan ikke fortrydes, og den markerer personaen som »ikke en person«.
- **Rækkefølgen er uafklaret:** `person_create` laver selv personaen og kræver en aktuel record-placement. Resten af
  kæden laver personas før identitet. Spec'en skal vælge ét forløb.
- **1939's 16 `[NY]`** (#160) blev lukket uden oprettelse. Flere er oversigtslinjer, ikke personposter.

### 2.2 Reventlows runder (bilag A)

- Mange senere runder rettede loaderens fejl:
  - titel ud af navnet
  - køn for ingifte og skilsmissedatoer
  - godser fase 1-2b
  - #409
  - henvisningsposter
  - datobindinger

  En importvej, der skriver rigtigt fra start, behøver dem ikke som runder, men deres **regler** skal ind i
  opret-benet.
- **Formidlingsrunderne kan genbruges:**
  - som de er: hændelser (#130) og visningscachen (floruit, titel/dato, fødenavn), som kører automatisk
  - efter generalisering: billeder og linjernes adelsnavn
- **Uden for repoet:** Flere runders runnere ligger i `~/.private` (datobindinger, floruit og hændelsernes input).
  En samlet vej må ikke afhænge af dem.
- **Hårdkodet redaktør-uuid** står i `R/godser-fase1.R:44` m.fl. Den samlede vej skal slå aktøren op.

### 2.3 Kildegrundlag (bilag C)

- **Tekstudgave:** Prods tekstudgave for kilde 1 (`daa-2018-20-pdftotext-r1`, sha `2dd5cf84…` = `work/raw_full.txt`)
  dækker kun s. 93-247. Alle otte 2018-20-profiler er pinnet til den hash og til 591 poster. **Én kilde kan have
  flere renditions** (unik på `(source_id, rendition_key)`), og records `VI-*`, `VII-*`, `VIII-*` er frie. Bilag C
  anbefaler en ny rendition **r2 på kilde 1** (vej A).
- **Tør segmentering:** 68 nummererede poster (VI 43, VII 10, VIII 15) og 73 personer. 5 unummererede personer efter
  VI-43 bliver i dag slugt af VI-43.
- **Segmenteringen kræver en ny udgaveprofil i `segment.py`:**
  - Linjeoverskrifterne står med små bogstaver (`segment.py:37` kræver versaler, efterprøvet).
  - VIII har ingen »Den … linje«-overskrift.
  - Standardstøjreglen sletter en prosalinje i VI-5. Brug `page_header`.
- **Krydshenvisninger:** 19 henvisninger til 12 Reventlow-personer. Alle 12 findes i prod som afdøde.
  - 30 poster har »Gift« (16 »med NN«).
  - Ingifte slægter: Rantzau, Sested, Ahlefeldt m.fl.
- **Godser:** 6 findes i `estate` (bl.a. Belau, Glasau). Ca. 15 mangler (Sønder Urup, Nordskov, Skottebølle, Røgelhede
  …).
- **Tryk-afvigelser i den allerede importerede Reventlow-del:**
  - s. 97 »VI nr. 9« (bør være VI-5)
  - s. 122 »VIII nr. 21« (findes ikke)

  De registreres, men rettes ikke.
- **Øvrigt indhold om slægterne:**
  - indledning s. 21-22
  - heraldik s. 23
  - tysk oversættelse s. 44-48
  - segl s. 54
  - noter s. 385, 388, 400-401

  Der er ingen billedsektion for VI-VIII. De tre billeder i prod (VI,4; VIII,2; VI,39) venter skjult.

### 2.4 App og læselag (bilag D)

- **Klar:**
  - **DB-læselaget:** ingen public-funktion antager slægt 1 eller kilde 1/3.
  - **Nøglelaget** (`lineageContextKey`, `buildLineage`): alt nøgles på (kilde, kode) eller lineage-id, så VI i
    kilde 3 og VI i kilde 1 kolliderer ikke.
- **Ikke klar:**
  - **Web og mobil** behandler alt som én slægt. `SLAEGTER` er hårdkodet (`web/src/data/nav.ts:47`, efterprøvet), og
    `PersonSide` bruger altid `STANDARD_SLAEGT`, så en Walstorp-person ville få »Reventlow« i etiket og brødkrumme.
  - **Forside, register og startkæde** blander slægterne.
  - **`model.slaegtsnavn`** vælger laveste rod-id, altså altid Reventlow.
- **Slægtskabssøgning:** Den er slægtsuafhængig. Uden fælles stamfar svarer den »Aarbogen viser ingen forbindelse«.
  En fælles oprindelse uden kendt stamrække kan i dag hverken modelleres eller vises.
- **Placement-ceremonien:** `placement_ceremoni.sql` er et engangsscript pr. kilde (trin 6d-1). Det kræver, at kilden
  ikke har placements i forvejen (`:201-205`, `PLC_PRE_FASE`), og at kilden har præcis ét stamtavleskema (`:285-287`,
  `PLC_PRE_SCHEME`). Reventlows data i prod berøres ikke, men scriptet kan ikke genbruges som det er på kilde 1 med
  to nye slægter. Placementen af de nye records skal have en slægtsbevidst vej, der lader kilde 1's eksisterende
  placements stå.

### 2.5 Pris (ny-udgave-erfaringer)

- **Typisk delskridt i trin 6:** cirka 1 kalenderdag fra spec til prod, 2 PR'er, 2 dumps og 2 skrivende ceremonier
  (DDL og derefter data), 1-3 reviewrunder.
- **Trin 6 samlet:** 16 dage til sidste prod-ændring, cirka 42 PR'er og 28 ceremonier.
- **Dyrest var ikke koden:**
  - menneskets kort og ark
  - bogens form (overskrifter, nummerering, markørforskelle)
  - reviewbudgettet, som blev overskredet i de fleste delskridt
- **Ceremoniernes faste omkostninger** (dump med ekstern kopi, generalprøve, runbook, færdigbevis) falder ikke, selv
  om datamængden er lille.

## 3. Forslag: én samlet importvej for en ny slægt

> **Forslag til spec'en, ikke en beslutning.** Bygger på bilag A §6, justeret med bilag B-D.

| Trin | Indhold | Genbrug / nyt | Afløser |
|---|---|---|---|
| 0 Slægt og struktur | `slaegt`, rod-`lineage` med slægtsnavn og adelsnavn, linjer, `lineage_scheme` pr. slægt; evt. forbindelse mellem slægter med konfidens | **nyt** (writer-operation) | `post_load_fixup.R`, adelsnavn-runbook |
| 1 Kilderegnskab | ny rendition (r2) + profil, segmenteringsprofil, records, eligibility-ledger | genbrug + profil + lille kode (`segment.py`) | tekstudtræk/segmentering |
| 2 Klausuler | klausulregler, tør kørsel + røgtest | genbrug + profil | — |
| 3 Fortolkning | runnerens forslag for alle kategorier, datoer via `derive_date_info`, titel adskilt fra navn, henvisninger som henvisninger | genbrug + prædikater | modeludtræk (L1) |
| 4 Record-placement | bogens koordinater i de nye skemaer | **generalisering** (slægtsbevidst ceremoni) | `backfill_slaegtled.R` |
| 5 Identitet | personas, standard »ny person«; afstemning mod ingifte og krydshenviste Reventlow-personer | genbrug | — |
| 6 **Opret-benet** | personer, fakta (påstand → konklusion med kildeanker), nye promotionsregler, godser/steder med opslag og redaktørkø, køn og levende pr. person | **nyt (kernen)** | `load_daa.R` + reglerne fra E7, E8, E9, E12, E15, K9 |
| 7 Relationer | ægteskaber, børn, forældre, ægteskabsnumre; familier oprettes | genbrug + **nyt** (familier) | — |
| 8 Medlemskab | slægts- og linjemedlemskab | genbrug | — |
| 9 Narrativ og publicering | narrativ-record oprettet og publiceret; synlighed | genbrug | — |
| 10 Formidling | hændelser, billeder, (geo); cachen kører selv | genbrug/generalisering | — |
| 11 App | slægtsliste fra `slaegt`, slægt på personside, forside, register og startkæde pr. slægt | **nyt** (web; mobil efter paritetsregel) | hårdkodet `SLAEGTER` |
| ⟲ Fortrydelse | én fortrydelse af en hel oprettelse (person, fakta, familier, medlemskaber, narrativer) med `change_set` | **nyt** | restore |

**Spec'ens første skridt (bilag B's anbefaling):** fastlæg forløbet persona → identitet → oprettelse og
fortrydelsesmodellen først. De to afgør formen på resten.

**Hovedsessionens valg (kan rettes):** Walstorp/Muggele-siderne kommer ind som en ny rendition (r2) af kilde 1.
Projektet har reglen »hver trykt udgave er én `source`« (CLAUDE.md, faldgruber), og siderne står i samme trykte bog.

**Hvad den samlede vej ikke afprøver her:** levende personer, samtykke og præsenslister (`/daa-presens`). Walstorp og
Muggele er uddøde, så en fremtidig slægt med nulevende medlemmer kræver et særskilt bevis for de dele (bilag A §7).

## 4. Åbne spørgsmål til projektejeren

Kun spørgsmål, hvis svar ændrer, hvad der bygges. Resten afgøres i spec'en.

1. **Beslutningspostens tre forslag** (decisions 2026-12-01, »Foreslået, afventer projektejeren«) skal bekræftes eller
   rettes:
   - F1: to selvstændige slægter
   - F2: Walstorp/Muggele før 1939's `[NY]`
   - F3: ingen parallelle DB-spor under implementeringen
2. **Omfang af første leverance:** fuld paritet med Reventlow (alle kategorier i §2.2, inkl. embeder, dekorationer og
   godser) i ét forløb, eller først rygraden (personer, navne, datoer, familier, linjer, narrativ) og derefter
   resten som trin i samme vej?
3. **Fælles oprindelse:** bogen fastslår, at de tre slægter har fælles agnatisk oprindelse og samme våben, men at
   stamrækken ikke kan opstilles (s. 21-22). Skal læseren kunne se forbindelsen? Hvis ja, hvor, og hvor tydeligt (fx
   en note på slægtens side, eller i »er vi i familie?«)?
