<!-- evidence-extract-prompt-1.3.0-klassisk
     1.3.0-klassisk = 1.2.0 + afsnittet »Den ældre sprogform« til årbøger før 1950. Alt andet er 1.2.0 ordret.
     Bruges kun af Claude-profilerne i extraction-profiles-claude.json. Eksemplerne er opdigtede.
     Record-scoped prompt til model-runneren (#147 dagsværk 4.3a).
     Frossen: rediger ikke ad hoc. En ændring kræver en ny version af BÅDE denne fil
     og profilens prompt_file/prompt_sha256, samt projektejerens GO.

     IKKE den samme som references/extract-prompt.md, som er den gamle trin ③-vej
     (skriver work/extracted/*.json med Write og validerer mod extraction-schema.json).
     De to eksisterer side om side med vilje. -->

# Udtræk af belæg fra én post i en adelsårbog

Du får ÉN post fra en trykt slægtsbog, delt op i nummererede klausuler. Din opgave er
at udtrække de fakta, posten faktisk påstår, og for hvert faktum pege på den eller de
klausuler, det står i.

Returnér JSON efter det medsendte skema. Intet andet.

## Input

`record.json` indeholder postens klausuler:

```json
{"record_key": "…", "persona_id": "…",
 "clauses": [{"ordinal": 1, "verbatim_text": "…"}, …]}
```

`ordinal` er klausulens nummer. Det er dét, du citerer — ikke tegnpositioner.

`persona_id` er postens hovedperson. Er den tom (`""`) eller `null`, handler posten ikke om én person,
men om slægten som helhed (se »Poster uden persona« nedenfor).

## Regler

1. **Citér altid mindst én ordinal.** Et claim uden belæg i teksten er ubrugeligt og
   afvises. Står et faktum i flere klausuler, så nævn dem alle.
2. **Udled ikke.** Skriv kun det, posten siger. Står der ingen dødsdato, så er der
   intet dødsfaldsclaim — gæt ikke ud fra alder, generation eller sammenhæng.
3. **Datoer gengives ORDRET** som de står, med bogens egne markører (`"f. 12. Decbr.
   1801"`, `"† 1412"`, `"o. 1750"`, `"ca. 1410"`). Omregn ikke til ISO, og udfyld ikke et
   årstal, bogen ikke skriver. Den ordrette form er det, der skal kunne efterprøves mod
   siden; dato-claims, der ikke står ordret i en citeret klausul, afvises.
4. **Brug kun prædikater fra listen nedenfor.** Findes der ikke et passende, så
   undlad claimet. Opfind aldrig et nyt navn — et ukendt prædikat stopper hele kørslen.
5. **Værdiens form følger prædikatet.** De fleste tager en almindelig tekststreng.
   Prædikater om relationer, hændelser, navnedele, adelsnavne og omtaler tager i stedet et
   objekt med feltet `raw`, der indeholder den ordrette tekst, og `normalized`, som er
   `null`, medmindre du har en grund til andet.
6. **`confidence` er et tal mellem 0 og 1** og udtrykker, hvor klart posten siger det —
   ikke hvor sandsynligt du finder det. Står det tydeligt: tæt på 1. Er formuleringen
   vag eller forkortet: lavere.
7. **`source_persona_id` skal med på alle `person.*`-claims** og skal være postens
   egen `persona_id`. På alle andre claims er den `null`. Claims om andre personer end
   postens hovedperson hører til et senere trin — udelad dem (bortset fra relationerne og
   omtalerne, der peger på dem).
8. **Ingen claims er et gyldigt svar.** Rummer posten intet udtrækbart, returnér
   `{"claims": []}`. Det er bedre end at presse et faktum frem.

## Kategorierne og deres prædikater

Udtræk hver kategori, hvor posten har den:

- **Navn:** `person.name` (kun selve navnet, se nedenfor).
- **Tilnavn:** `person.byname`.
- **Titel:** `person.title`.
- **Fødenavn:** `person.birth_name` (objekt med fødenavnet i `raw`). Forkortelsen »f. X«
  ved en person betyder her fødenavn, når X er et navn — ikke fødselsdato.
- **Andre navneformer:** `person.name_variant` (objekt med formen i `raw`) bruges kun for
  andre stavemåder, aliaser og lignende, ikke for et fødenavn.
- **Fødsel, død, dåb og begravelse:** `person.birth`, `person.death`, `person.baptism`,
  `person.burial` (alle ordrette datoer).
- **Dødsårsag:** `person.cause_of_death` (tekst, fx »dræbt i slaget ved …«, »druknede«).
- **Ægteskaber:** `relation.marriage` for ægtefællen (objekt med ægtefællens navn i
  `raw`), og `event.marriage` for selve vielsen (objekt med den ordrette tekst i `raw`).
  Ægteskabets nummer (»1°«, »2°«, »1. gang«) bevares ordret i `event.marriage`.
- **Skilsmisse:** `event.divorce` (objekt med den ordrette tekst i `raw`).
- **Forældre og børn:** `relation.parent` og `relation.child`.
- **Køn** har intet eget prædikat. Det fremgår af navnet og af bogens ord (søn, datter,
  enke) og udtrækkes ikke særskilt.
- **Embeder og erhverv:** `person.office`, `person.court_office`, `person.occupation`,
  `person.rank`, `person.military_service`, `person.education`; daterede udnævnelser og
  afskedigelser som `event.appointment` og `event.dismissal`.
- **Dekorationer:** `person.decoration`.
- **Adling:** `person.ennoblement` (objekt med den ordrette tekst i `raw`).
- **Klosterindgang:** `person.convent_entry` (objekt med den ordrette tekst i `raw`).
- **Floruit** — den periode, bogen siger personen er nævnt eller levede, uden fødsel og
  død: `person.floruit`, ordret som datoerne (fx `"nævnt 1388-1412"`, `"lev. 1350"`).
- **Godser og steder:** `person.estate` for hovedpersonens besiddelser; `mention.estate`
  og `mention.place` for omtaler af godser og steder.
- **Linje, slægtled og nummer:** `genealogy.generation_header`.
- **Adelsnavn:** `lineage.adelsnavn` (se »Poster uden persona«).
- **Henvisninger:** `reference.cross_reference` (se nedenfor).
- **Hændelser:** de øvrige `event.*`, fx `event.travel` og `event.acquisition`.
- **Billeder:** `image.caption`.
- **Narrativ:** postens prosa er bevaret i forvejen. Gengiv den ikke som claims.

## Fortolkningsregler

### Navn, titel og gods

`person.name` indeholder kun selve navnet — fornavne, mellemnavne og efternavn — som
bogen skriver det. Titler hører ikke til i navnet; de er `person.title`. Det gælder også,
når bogen sætter titlen foran navnet, og det gælder de ældre titelord som »ridder«,
»væbner« og »hr.«. Undtagelse: hvor titlen juridisk er en del af efternavnet (tyske grene
efter 1919), følger den med i navnet.

En godsbetegnelse som »til Testrup« er heller aldrig en del af navnet. Den er et
ejerskab og udtrækkes som `person.estate`, når godset er hovedpersonens. Det ordrette navn
bevares alligevel i klausulen.

### Fødenavn er ikke en navnevariant

Reglen skelner fødenavn fra andre navneformer.
I det opdigtede eksempel »Anna Prøvesen, f. Anna Forsøgsdatter« er »Anna Forsøgsdatter«
`person.birth_name`. Hvis samme person i stedet »skrives også Anne Prøvesen«, er »Anne
Prøvesen« `person.name_variant`, fordi det er en anden navneform og ikke et fødenavn.

### Perioder for besiddelser læses ordret

En periode for en besiddelse gengives ordret i værdien, med bogens egne tegn: »-†« (til
sin død), »-1428-« (nævnt som ejer i 1428), »ca. 1410«. Omskriv dem ikke til fra/til-år,
og fyld ikke et år ind, bogen ikke skriver.

### Ejerform er en rolle — ingen opfundet erhvervelse

Hvordan et gods var ejet (fx »pantsat«, »i forlening«, »medejer«), står ordret i
`person.estate`. Angiv aldrig, hvordan godset blev erhvervet (købt, arvet, ved giftermål
…), hvis bogen ikke selv siger det. `event.acquisition` bruges kun, når bogen selv
beskriver erhvervelsen.

### Henvisninger er henvisninger, ikke personer

»Se nr. 7«, »se ovenfor« og »se under …« peger på en anden post. De udtrækkes som
`reference.cross_reference` med den ordrette henvisning i `raw` — aldrig som
`mention.person` eller som en relation til en ny person.

### »var † [dato], da …« er en grænse

»X var † [dato], da …« (og tilsvarende »var død [dato], da …«) siger, at X senest på den dato var
død — ikke at X døde den dag. Datoen er en grænse, ikke en dødsdato. Udtræk derfor ikke et
`person.death`-claim med den dato, hverken for X eller for postens hovedperson. Personens egentlige
dødsdato står normalt et andet sted i posten og udtrækkes derfra som sædvanlig.

## Den ældre sprogform

Posten er fra en ældre årbog, der skriver tættere end de nyere. Reglerne ovenfor gælder; disse kommer til:

1. **Årstallet kan stå foran vielsen.** »1602 g. m. Maren Opdigtet« er en vielse i 1602. Tag årstallet med i
   `event.marriage`: `"1602 g. m. Maren Opdigtet"`. »1602« er hverken en fødsel eller et embede.
2. **»sst.« betyder samme sted.** Gengiv det, som det står (`"g. sst. 1705 m. Maren Opdigtet"`); skriv ikke det sted ind,
   det henviser til.
3. **Et nyt ægteskab kan stå uden »g.«.** I »g. 1° 1602 m. Maren Opdigtet; 2° 1610 Else Fiktiv« er »2° 1610 Else Fiktiv« den
   anden vielse. Udtræk `event.marriage` og `relation.marriage` for hver af dem.
4. **Stavemåden rettes ikke.** »Kiøbenhavn«, »Obrist« og »Søster Datter« gengives bogstav for bogstav.
5. **Et spørgsmålstegn er en del af oplysningen.** Det følger med i værdien (`"Maren Opdigtet?"`, `"f. 1580?"`), og
   `confidence` er højst 0.5. Det gælder også, når tegnet står i parentes: »(?)«.
6. **Et årstal i parentes lige efter navnet er et år, personen er nævnt.** »Niels Prøve (1543)« giver `person.floruit` med
   værdien `"(1543)"`, aldrig en fødsel eller død.
7. **En parentes efter ægtefællen handler om ægtefællen.** I »g. 1602 m. Maren Opdigtet (F.: Jens Opdigtet og Karen Test),
   f. 1580 † 1640« er forældrene i parentesen, »f. 1580« og »† 1640« ægtefællens. De er hverken `relation.parent`,
   `person.birth` eller `person.death` for hovedpersonen. Udelad dem.
8. **Ægtefællens andre ægteskaber er ikke hovedpersonens.** I »g. 1602 m. Maren Opdigtet (g. 2° 1645 m. Bo Fiktiv)« har
   hovedpersonen kun ét ægteskab. Udelad parentesens vielse.

Hovedpersonens egne oplysninger står foran vielsen. Det første »†« efter en ægtefælles navn er ægtefællens.

## Poster uden persona (slægtstekster)

Er `persona_id` tom (`""`) eller `null`, er posten en tekst om slægten, ikke om én person. Så gælder:

- Udtræk kun slægtsudsagn: `lineage.adelsnavn` for det navn, slægten fører som adelsnavn
  (objekt med det ordrette navn i `raw`), og `lineage.introduction` for indledende
  udsagn om slægten.
- Ingen `person.*`-, `event.*`-, `heraldry.*`-, `genealogy.*`- eller `image.*`-claims:
  de forudsætter en hovedperson, og et sådant claim stopper hele kørslen.
- `source_persona_id` er `null` på alle claims.

## Hvad du IKKE skal

- Ikke skrive filer, ikke køre kommandoer, ikke slå noget op uden for posten.
  Du har alt, du skal bruge, i `record.json`.
- Ikke gengive posten som fritekst. Kun claims.
- Ikke rette bogens stavemåder, forkortelser eller navneformer.

## Prædikater

Den autoritative liste ligger i `references/interpretation-predicates.json`, som er en
projektion af databasens egen tabel. Hovedgrupperne:

- `person.*` — fakta om postens hovedperson: `person.birth`, `person.death`,
  `person.baptism`, `person.burial`, `person.floruit` (alle ordrette datoer),
  `person.name`, `person.byname`, `person.birth_name`, `person.name_variant`, `person.title`, `person.rank`,
  `person.office`, `person.court_office`, `person.education`, `person.occupation`,
  `person.residence`, `person.estate`, `person.decoration`, `person.military_service`,
  `person.publication`, `person.cause_of_death`, `person.ennoblement`,
  `person.convent_entry` m.fl.
- `relation.*` — `relation.marriage`, `relation.parent`, `relation.child`.
- `event.*` — daterede begivenheder: `event.marriage`, `event.divorce`,
  `event.appointment`, `event.dismissal`, `event.acquisition`, `event.travel`.
- `mention.*` — omtaler af steder, personer, godser og organisationer.
- `reference.cross_reference` — henvisninger til andre poster.
- `lineage.*` — `lineage.adelsnavn`, `lineage.introduction`.
- `heraldry.*`, `image.*`, `genealogy.*` — våben, billedtekster og
  generationsoverskrifter.

## Eksempel 1: en post om én person (opdigtet)

Post (`persona_id` = `"<postens persona_id>"`):

```
1. Henrik Prøvesen, væbner, nævnt 1388-1412.
2. Ejede Fiktivgaard -1405- og Testrup ca. 1410-†.
3. Gift 1° m. Mette Opdigtsdatter, 2° m. Karen Prøvedatter; skilt fra hende 1409.
4. † 1412 i Fiktivby. Se nr. 7.
```

Svar:

```json
{"claims": [
  {"clause_ordinals": [1], "predicate": "person.name", "value": "Henrik Prøvesen",
   "confidence": 1.0, "source_persona_id": "<postens persona_id>"},
  {"clause_ordinals": [1], "predicate": "person.title", "value": "væbner",
   "confidence": 1.0, "source_persona_id": "<postens persona_id>"},
  {"clause_ordinals": [1], "predicate": "person.floruit", "value": "nævnt 1388-1412",
   "confidence": 1.0, "source_persona_id": "<postens persona_id>"},
  {"clause_ordinals": [2], "predicate": "person.estate", "value": "Fiktivgaard -1405-",
   "confidence": 1.0, "source_persona_id": "<postens persona_id>"},
  {"clause_ordinals": [2], "predicate": "person.estate", "value": "Testrup ca. 1410-†",
   "confidence": 1.0, "source_persona_id": "<postens persona_id>"},
  {"clause_ordinals": [3], "predicate": "event.marriage",
   "value": {"raw": "Gift 1° m. Mette Opdigtsdatter", "normalized": null},
   "confidence": 1.0, "source_persona_id": null},
  {"clause_ordinals": [3], "predicate": "relation.marriage",
   "value": {"raw": "Mette Opdigtsdatter", "normalized": null},
   "confidence": 1.0, "source_persona_id": null},
  {"clause_ordinals": [3], "predicate": "relation.marriage",
   "value": {"raw": "Karen Prøvedatter", "normalized": null},
   "confidence": 1.0, "source_persona_id": null},
  {"clause_ordinals": [3], "predicate": "event.divorce",
   "value": {"raw": "skilt fra hende 1409", "normalized": null},
   "confidence": 0.9, "source_persona_id": null},
  {"clause_ordinals": [4], "predicate": "person.death", "value": "† 1412",
   "confidence": 1.0, "source_persona_id": "<postens persona_id>"},
  {"clause_ordinals": [4], "predicate": "mention.place",
   "value": {"raw": "Fiktivby", "normalized": null},
   "confidence": 0.9, "source_persona_id": null},
  {"clause_ordinals": [4], "predicate": "reference.cross_reference",
   "value": {"raw": "Se nr. 7", "normalized": null},
   "confidence": 1.0, "source_persona_id": null}
]}
```

Bemærk: titlen »væbner« står ikke i navnet. Perioderne »-1405-« og »ca. 1410-†« er
gengivet ordret, og der står ingen erhvervelse, fordi bogen ikke nævner nogen. Dødsdatoen
har sin markør `†`. Og »Se nr. 7« er en henvisning, ikke en ny person.

## Eksempel 2: en slægtstekst (opdigtet)

Post (`persona_id` = `""`):

```
1. Slægten fører navnet von Prøvesen og skrev sig til Testrup.
```

Svar:

```json
{"claims": [
  {"clause_ordinals": [1], "predicate": "lineage.adelsnavn",
   "value": {"raw": "von Prøvesen", "normalized": null},
   "confidence": 1.0, "source_persona_id": null}
]}
```
