# Hastighed trin 3: slægtled og bognumre gemmes (R38-25)

Del af #622. Bygger på trin 2 (#831). Status: design til review, intet er bygget.

## Problemet

Hver side kalder `public_person_source_coordinates_samlet()`, som regner linje, nummer, slægtled, kuld og sidetal ud for alle personer
forfra. Fejler kaldet, mangler numre og generationer på siden, og klienten prøver igen, så det dyre arbejde gøres to gange.

## Målt

Lokalt på opdigtede data i prods størrelse (2.000 personer, 1.150 placeringer), median af 5 skiftevise runder:

| Del | Prods regel nu | Med trin 2 |
|---|---|---|
| Hele kaldet | 137 ms | 96 ms |
| – gældende medlemskaber | 37 ms | 36 ms |
| – synlighed pr. person | 53 ms | 18 ms |
| – poster, sider og sidetal | 6 ms | 5 ms |
| Fem samtidige kald, hvert | 227 ms | 165 ms |

Resten er sammenkobling, sortering og JSON. Med gemte bogdata og synlighed ved læsning: **24 ms** og nøjagtig samme svar.

**Prod kan ikke bruges som målestok i millisekunder.** Den samme læsning tog 4,5 til 399 ms med alt i hukommelsen; serveren mangler til tider
regnekraft. Det gør det vigtigere at bruge lidt af den pr. sidevisning, men før/efter bevises lokalt.

## Valget

1. **`private.person_kilde_koordinat`**: de ti felter for alle personer, nøgle (person, kilde). Ingen adgang for klienter. `person_id` har
   `ON DELETE CASCADE`, så en slettet persons række forsvinder med det samme.
2. **`private.koordinat_foraeldet`**: ét mærke pr. transaktion (`xid8`, nøgle), som har rørt en tabel, bogdata afhænger af. Sættes af en
   trigger pr. sætning på hver af tabellerne (`ON CONFLICT DO NOTHING`). Mærket er pr. transaktion, så to samtidige redaktører aldrig venter på
   hinanden. En transaktion må ikke springe mærket over, fordi en andens allerede findes: jobbet kunne slette det uden at have set ændringen.
3. **Læsning:** findes der et mærke, regnes svaret forfra som i dag. Ellers læses den gemte tabel. En skrivning ser sit eget mærke, så
   databasens egne kontroller i samme transaktion (`private.postmarkering_tjek`) får altid det rigtige svar.
4. **Synligheden gemmes aldrig.** Den afgøres ved hver læsning med `entitet_offentlig`, som i dag. Bliver nogen markeret levende, forsvinder
   rækken straks.
5. **Genopbygning:** en funktion sletter de mærker, den kan se, og regner derefter hele tabellen forfra i samme transaktion (ca. 0,1 s). En
   ændring, der gemmes undervejs, har sit eget mærke, som bliver stående til næste gang. Kun én genopbygning ad gangen (advisory-lås, springer over
   hvis optaget). Den køres af `pg_cron` hvert minut og gør intet, når der ingen mærker er. En gang i døgnet bygges alt forfra uanset mærker.
6. **Fejler jobbet, er svaret stadig rigtigt**, bare så langsomt som i dag.

Funktionernes navne, felter, sortering og adgang er uændrede, så web og mobil ikke skal ændres.

## Fravalgt

- **Genberegning i selve skrivningen:** en datafejl ville spærre for redaktøren, og bundter ville regne det samme mange gange.
- **Materialiseret view:** genopbygges helt, ses ikke af vores katalogvagter og har intet mærke for »forældet«.
- **Synlighed regnet samlet** (1,4 ms mod 18): en ekstra kopi af reglen, der beskytter nulevende. Kan genovervejes, hvis tabellen vokser.
- **Gem svaret i Vercels cache:** en skjult person kunne ses, til cachen fornyes.

## Tabeller, der skal have triggeren

`person_external_id`, `person_lineage_membership`, `person_slaegt_membership`, `lineage_scheme_entry`, `lineage_scheme_entry_lineage`, `source`,
`narrative`, og i `private`: `source_persona_placement` og `_decision`, `source_record_placement` og `_decision`, `source_persona_identity`,
`source_record`, `source_record_occurrence`, `source_record_anchor_event`, `narrative_record_publication`. På `narrative` og `source` kun for
indsættelse, sletning og de kolonner, svaret bruger, så en rettet biografi ikke udløser arbejde.

## Regler i databasen, der skal følges

- Begge tabeller klassificeres til 7b (afledte, som `slaegtsnavn_karantaene`), med importtrigger og TRUNCATE-vagt.
- Personsletningens inventar og importfortryds faste lister skal kende `person_id`.
- `db-verify`: enhed, der kræver triggeren på hver tabel ovenfor, ingen klientadgang, og at gemt = beregnet, når der ingen mærker er.
- Ordret-tjekket af redaktørens gren i `verify_redaktoer_ser_levende` skal flyttes med.
- En skrivning, der går uden om triggere (`session_replication_role`, gendannelse), skal efterfølges af genopbygning; den daglige kørsel er bagstopperen.

## Færdigt, når

- Svaret er bevist ens for gæst, medlem og redaktør efter hver slags skrivning, i samme transaktion og efter genopbygning.
- To samtidige forbindelser kan ikke få et forældet svar til at stå.
- Hele kaldet er mindst tre gange hurtigere lokalt, også med ti gange så mange personer.

## Kræver projektejerens ja

`pg_cron` er ikke slået til i prod. Den er en gratis udvidelse på Supabase, men det er en ændring i prod. Uden den skal genopbygningen startes et
andet sted fra.
