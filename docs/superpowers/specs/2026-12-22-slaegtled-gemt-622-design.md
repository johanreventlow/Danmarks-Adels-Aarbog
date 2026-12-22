# Hastighed trin 3: slægtled og bognumre gemmes (R38-25)

Del af #622. Bygger på trin 2 (#831). Status: design, rettet efter uafhængigt review; intet er bygget.

## Problemet

Hver side kalder `public_person_source_coordinates_samlet()`, som regner linje, nummer, slægtled, kuld og sidetal ud for alle personer
forfra. Fejler kaldet, mangler numre og generationer på siden, og klienten prøver igen, så det dyre arbejde gøres to gange.

## Målt

Lokalt på opdigtede data i prods størrelse (2.000 personer, 1.150 placeringer), efter trin 2. CPU-tid pr. kald, median af 7, fordi maskinen
var belastet; forholdene er det, der kan bruges:

| | Regnet forfra | Gemt |
|---|---|---|
| Gæst (1.056 rækker) | 206 ms | 57 ms |
| Redaktør (1.162 rækker) | 121 ms | 12 ms |
| Opslag på 8 personer | – | 0,8 ms |
| Genopbygning uden ændringer | – | 120 ms |

Svaret er ens for gæst og redaktør. Resten af gæstens tid er synlighed pr. person og JSON.

Med ti gange så mange personer (20.000 personer, 11.620 rækker, samme antal placeringer; median af 3):

| | Regnet forfra | Gemt |
|---|---|---|
| Gæst, hele listen | 555 ms | 438 ms |
| Redaktør, hele listen | 240 ms | 121 ms |
| Opslag på 8 personer | – | 0,6 ms |
| Genopbygning uden ændringer | – | 148 ms |

**Tabellen løser altså ikke vækst, så længe hver side henter hele listen:** synlighed pr. person vokser med antallet. Opslaget på en sides egne
personer er uændret. Væksten løses i trin 4, som tabellen er en forudsætning for.

**Slutmåling på den færdige kode** (kun `public_person_source_coordinates()`, gammel og ny side om side i samme base, CPU-tid, median af 9, rolig maskine;
tallene ovenfor er fra prøveudgaven og `_samlet()`):

| | 2.000 personer, før → nu | 20.000 personer, før → nu |
|---|---|---|
| Gæst | 78 → 23 ms | 305 → 238 ms |
| Redaktør | 61 → 7 ms | 136 → 71 ms |
| Genopbygning ved commit | 55 ms | 79 ms |

Prod kan ikke bruges som målestok i millisekunder: samme læsning tog 4,5 til 399 ms med alt i hukommelsen.

## Valget

1. **`private.person_kilde_koordinat`**: de ti felter for **alle** personer, også skjulte, med nøglen (person, kilde). Ingen adgang for klienter.
   **Ingen fremmednøgle** til `person`: den gav deadlock med personsletning og spærrede for fortrydelse af importer.
2. **`private.person_kilde_koordinat_beregn()`**: dagens beregning uden rolle og synlighed. Eneste sted, bogdata regnes ud. Ingen adgang for klienter.
3. **`private.koordinat_foraeldet`**: ét mærke pr. transaktion (`xid8`, nøgle), sat af en trigger på hver tabel, beregningen læser. To
   redaktører venter aldrig på hinanden. Triggerfunktionen er `SECURITY DEFINER` med låst `search_path`.
4. **`private.koordinat_tilstand`**: versionen, tabellen er bygget med. Mangler den, eller passer den ikke, regnes svaret forfra. En tom eller
   aldrig bygget tabel kan derfor ikke give et tomt svar.
5. **Læsning:** `public_person_source_coordinates()` regner forfra, hvis der findes et mærke, eller versionen ikke passer; ellers læser den
   tabellen. Den forbliver `STABLE`, så mærke og tabel ses i samme øjebliksbillede. En skrivning ser sit eget mærke, så databasens egne kontroller
   i samme transaktion altid får det rigtige svar.
6. **Synligheden gemmes aldrig.** Den afgøres ved hver læsning, som i dag. Bliver nogen markeret levende, forsvinder rækken straks.
7. **Genopbygning ved commit:** en udskudt trigger på mærketabellen kører én gang pr. transaktion, uanset antal skrivninger. Den sletter mærkerne,
   den kan se, og beregner derefter (rækkefølgen er afgørende) med `MERGE`, som kun skriver ændrede rækker. Aldrig `TRUNCATE`: en samtidig
   læser ville se en tom tabel. Kun én ad gangen (`pg_try_advisory_xact_lock`), kun under READ COMMITTED.
8. **Kan genopbygningen ikke køre** (optaget, anden isolation eller fejl), gemmes redaktørens rettelse alligevel, og mærket bliver stående. Svaret er
   stadig rigtigt, bare så langsomt som i dag, indtil næste skrivning bygger om.
   Prøvet med en fejl i genopbygningen: rettelsen blev gemt, mærket stod, og læseren fik den nye værdi, mens tabellen havde den gamle.
   PostgreSQL's `statement_timeout` gælder ikke ved selve commit (prøvet), så genopbygningen bliver ikke afbrudt dér. Udløses den i en sætning
   (`SET CONSTRAINTS … IMMEDIATE`), kan den, og derfor fanges `query_canceled` ved navn; `WHEN OTHERS` tager den ikke med.

Funktionernes navne, felter, sortering og adgang er uændrede, så web og mobil ikke skal ændres.

## Tabeller med trigger

`person_external_id`, `person_lineage_membership`, `person_slaegt_membership`, `lineage_scheme_entry`, `lineage_scheme_entry_lineage`, `source`,
`narrative`, og i `private`: `source_persona_placement` og `_decision`, `source_record_placement` og `_decision`, `source_persona_identity`,
`source_record`, `source_record_occurrence`, `source_record_anchor_event`, `narrative_record_publication`. Alle med indsættelse, ændring, sletning og
`TRUNCATE`. En ændring i `narrative` og `source` sætter kun mærket, når et felt, beregningen bruger, faktisk er ændret (`narrative`: id, subjekt,
kilde, privat; `source`: id, sidekort). `UPDATE OF` duer ikke: biografiens skrivefunktion skriver altid `privat`.

## Regler i databasen, der skal følges

- 7b: mærket er `midlertidig` (sættes og slettes i samme transaktion). Koordinattabellens felter er `cache`.
- Personsletning tager genopbygningens lås blokerende og sletter personens rækker. Rækkerne indgår ikke i forhåndsvisningens hash, ellers kunne en
  genopbygning imellem spærre for sletningen.
- `db-verify`: trigger på hver tabel ovenfor, ingen klientadgang, ufiltreret gemt = beregnet, og md5 af beregningen og dens hjælpefunktioner mod
  versionen. Ændres en af dem, skal versionen hæves, og tabellen bygges om.
- Ordret-tjekket af redaktørens gren i `verify_redaktoer_ser_levende` skal passe til den nye krop.
- Mærket fyrer altid (`ENABLE ALWAYS`), også i en session med `session_replication_role=replica`.
- Efter gendannelse af en kopi, eller skrivning med triggerne slået helt fra, tømmes mærkerne, og tabellen bygges om.
- Prod-blokken opretter, bygger og kontrollerer i samme transaktion.

## Fravalgt

- **`pg_cron`:** kræver en udvidelse i prod og oprydning i dens log, og kan ikke prøves i CI.
- **Materialiseret view:** ses ikke af vores katalogvagter og har intet mærke for »forældet«.
- **Synlighed regnet samlet:** en ekstra kopi af reglen, der beskytter nulevende.
- **Gem svaret i Vercels cache:** en skjult person kunne ses, til cachen fornyes.
- **Billigere hash i `membership_current_set()`:** gør genopbygningen hurtigere, men hashen følger basens sortering, som er forskellig lokalt og i prod.
  Tages kun som egen ændring, hvis genopbygningstiden kræver det.

## Til trin 4

Én persons slægtled kan ikke regnes ud uden hele kilden, fordi dublerede numre vurderes pr. kilde. Tabellen er derfor en forudsætning for, at en
side kun henter sine egne personer. Opslaget på en liste af personer med loft designes i trin 4 sammen med adgangen.

## Færdigt, når

- Gemt = beregnet for gæst, medlem og redaktør, også med skjulte, levende og staged personer, efter hver slags skrivning på hver tabel, i samme
  transaktion og efter commit.
- Tom, aldrig bygget eller forkert version giver det rigtige svar.
- Fejl og tidsgrænse i genopbygningen vælter ikke redaktørens rettelse.
- Import, genopbygning og fortrydelse af importen virker, og de eksisterende import- og personsletningstests er grønne.
- Personsletning samtidig med en genopbygning i begge rækkefølger: ingen deadlock, ingen efterladt række.
- En ren biografirettelse sætter intet mærke.
- Presprøve med flere forbindelser: ingen forældede svar uden mærke; modprøven med omvendt rækkefølge fanges.
- Hele listen er mindst tre gange billigere i CPU-tid end efter trin 2 i prods størrelse og ikke dyrere med ti gange så mange personer. Opslag på få
  personer vokser ikke med antallet.
