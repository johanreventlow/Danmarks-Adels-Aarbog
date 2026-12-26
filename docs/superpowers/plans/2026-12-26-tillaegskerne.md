# Den fælles tillægskerne: byggeplan

> **Til den, der bygger:** brug `superpowers:subagent-driven-development` eller `superpowers:executing-plans`, én opgave ad gangen.
> Trinene har afkrydsningsfelter. Byg i egen worktree. Ingen push til main, ingen prod-DDL og ingen import uden projektejerens særskilte ja.

**Goal:** Et tillæg kan tilføje nye påstande til personer og familier, databasen allerede kender, i ét stykke, uden at ændre en
konklusion eller en eksisterende påstand, og det kan fortrydes igen. Præsenslisterne (#883) og 7b's L2/L3 bruger den samme kerne.

**Architecture:** Kernen er en importart, som en valgfri nøgle i profilen slår til. Alt, et tillæg skriver offentligt, går gennem én ny
operation, `tillaeg`, med navngivne trin (person, accept, faktum, vielse). Udgivelsen er én databasetransaktion: først alle låse, så
kontrolsummen af det, databasen havde, så skrivning, aktivering, optælling og commit. Fælles importfunktioner får kun enkeltlinjede
kroge til kernens egne funktioner, så #901's rettelser stadig passer.

**Tech Stack:** PostgreSQL/PLpgSQL (`schema.sql`, `db-migrations.sql`, `db-rls.sql`, `db-verify.sql`), R (`apply_reimport.R`),
Python (`build_import_manifest.py`, `run_import_chain.py`), tests i `tests/sql/`.

**Spec:** `docs/superpowers/specs/2026-12-24-praesenslister-kendte-personer-design.md` (T1-T8) og
`docs/superpowers/specs/2026-12-26-7b-l2-l3-tillaeg-design.md` (de ni krav). Rammen er Del B i
`docs/superpowers/plans/2026-12-25-praesenslister-tillaeg.md`: B3, B5, B2 og B6. Sletning af bogtekst er B1 (gren
`feat/883-bogtekst-database`, PR #943).

## Roadmapkobling

| | |
|---|---|
| Roadmapmål | 7b (L2/L3) er det aktive mål; 7a (#883, præsenslisterne) er det næste. Kernen er fælles forudsætning for begge |
| Værdikædeled | Godkendt afgørelse → publicering → fortrydelse |
| Leverancetype | Generel evne (ikke bundet til en udgave). Ingen ny permanent overflade med udgavens navn |
| Redaktionel værdi | Redaktøren godkender ét ark og får alt eller intet; egne rettelser bliver aldrig overskrevet |
| Læserrettet værdi | Flere oplysninger med kilde på personer, der allerede er på siden. Ses først med 7b's og #883's egne importer |
| Færdigbevis | Opgave 12: opdigtet tillæg gennem hele vejen og tilbage, med to forbindelser, som gæst og som medlem |
| Erstatter | De frosne indlæsere (`load_daa.R`, `post_load_fixup.R`) og håndskrevne prod-ceremonier til nye oplysninger på kendte personer |
| Review-budget | Planen: én runde (Opus). Pr. PR: én runde (Opus, high). Hele grenen før prod: én Fable og én Codex. Overskridelse noteres i `docs/decisions.md` |
| Modenhed efter planen | »integreret ende-til-ende« lokalt. »Produktionsverificeret« kræver den første rigtige import (7b eller #883) |

## Global Constraints

- Kernen ændrer aldrig en eksisterende konklusion, påstand, relation, familie eller person. Nyt faktum må få sin egen konklusion.
- Vielser og skilsmisser fra et tillæg: kun dato og sted. `assertion.vaerdi_tekst` og `assertion.objekt_id` er altid NULL; en `date_raw`,
  der ikke er en ren dato, afvises. Gælder også i tests, fejltekster og kvitteringer.
- Nulevende: synligheden ændres ikke, bopæl er aldrig et tilladt prædikat, og væksten for gæster er nul. Fejltekster nævner postnøgle
  eller id, aldrig navn eller værdi.
- Egne hændelser bærer kun id'er, tegnpositioner, regelnavn og kontrolsummer, aldrig bogens ord.
- Repoet er offentligt: kun opdigtede personer, datoer og tekster i prøver og eksempler.
- Hver opgave ændrer `schema.sql`, blokken i `db-migrations.sql` og faste kontrolsummer i `db-verify.sql` i samme commit.
- Henvis til kode ved funktions- eller bloknavn, aldrig linjenummer.
- Nye tabeller: triggeren `trg_creation_import` og TRUNCATE-vagten (dog ikke klassen `midlertidig`, som følger `bogtekst_tilladelse`),
  `private.creation_import_tabelklasse()`, `private.person_purge_undtagelser()` og B1's `private.bogtekst_steder()`.
  Nye tekst- og JSON-kolonner: også `bogtekst_steder()` (prøven `register_daekker_katalog`).
- Nye offentlige `red_*`-funktioner: de tre lister (allow-listen i `db-rls.sql`, listerne i `db-verify.sql`, rettighedsblokken i
  `db-migrations.sql`). En offentlig funktion med et andet navn skal på `c1`-listen; kernen laver ingen.
- Al DDL i prod: frisk sikkerhedskopi (`kraev-frisk`), generalprøve på kopi, navngiven blok, `get_advisors` bagefter, derefter merge.
- Hver ny prøvefil kører i `.github/workflows/ci.yml`; ellers skal den stå i `tests/ikke-i-ci.txt` med grund.
- Commits på dansk (`feat(import): …`), én pr. opgave, ingen attribution.

## Review Focus

De fem fejl, prøverne lettest ville overse:

1. **En lås, der tages for sent.** De genbrugte funktioner (`decide_interpretation_core`, `lock_family_rows`, `lock_identity_people`,
   `decide_source_persona_identity`) låser selv rækker og venter. Mangler én række i forlåsningen, er alt grønt med én forbindelse.
   Prøven er opgave 1's inventar og opgave 11's matrix, ikke enhedsprøverne.
2. **Visningen skifter, uden at en konklusion er ændret.** `person_visnings_fakt` foretrækker en adelstitel, og en ny titel kan derfor
   ændre det, læseren ser øverst. Kontrolsummen udelader cachen og fanger det ikke; opgave 5's `red_tillaeg_afslut` skal.
3. **Tomt tæller som grønt.** `import_daekning` ser kun importens egne poster og er tom for et tillæg på grundlagets kilde. Nul forslag, en
   tom målmængde og en optælling, der aldrig skiftede rolle, skal være fejl.
4. **#901 og kernen overskriver hinanden.** Udkastet erstatter CHECK-listen på `creation_import_disposition.art` og tilføjer ord bagest i
   de samme lister. Den, der kommer sidst, kan fjerne den andens ord uden fejl.
5. **Fri tekst ad en bagdør.** Andet end en ren dato i `date_raw`, citatets tekst, hændelsens payload eller en fejltekst.

## Sådan bygges den

### Låseformen (krav 1)

**Valg: alt låses på forhånd i ét kald, før kontrolsummen regnes.** `public.red_tillaeg_laas` er første kald i transaktionen, efter at
runneren som i dag har taget `daa-reimport:<kilde>:<profil>`, P3 (kontrakten, delt) og P4 (skriverlåsen). B1's personsletning bruger samme orden.
P-numrene er dem i blokken »GLOBAL LÅSEORDEN FOR IMPORTENS WRITERE OG OVERGANGE« i `schema.sql`:

| Trin | Lås | Ventetid |
|---|---|---|
| P1 | `creation_import`: tillægget `FOR UPDATE`, grundlaget `FOR SHARE`, i id-orden | `lock_timeout` 5 s |
| P1a | fortryd/slet-låsen `daa-fortryd-slet`, **eksklusiv** fra begyndelsen | 5 s |
| P1b, P2 | `private.steder_struktur_laas()`, `samme_som_mutation` | 5 s |
| P7 | `LOCK TABLE public.change_set IN ACCESS EXCLUSIVE MODE` | 5 s |
| P8 | `pg_try_advisory_xact_lock_shared('daa-identity-candidates:<kilde>')` | ingen |
| P9, P11, P12 | personas og identiteter, fortolkninger, personer (hele samme person-gruppen), familier, medlemmer | `NOWAIT` |
| derefter | målets fakta, påstande, konklusioner, citationer og relationer, til sidst godser og organisationer | `NOWAIT` |

Rækker låses i id-orden pr. tabel. Er én optaget, eller varer en ventetid på P1-P7 over 5 s,
stopper kaldet med `TILLAEG_LAAS_OPTAGET`, og intet er skrevet. Programmet sætter `lock_timeout` til 5 s, før det tager sine egne tre låse. Efter P7 sættes
`lock_timeout` til 300 ms resten af transaktionen. Det er sikkerhedsnettet: en glemt lås giver et hurtigt, pænt stop i stedet for en
baglås, fordi databasens baglåstjek først kører efter 1 s.

Hvorfor ikke mindre:

- **P1a delt er ikke nok.** `red_saet_estate`, `red_flyt_estate_relation`, `red_tilfoej_embede`, `red_ret_embede` og
  `red_ret_ejerforhold` låser en række, før de åbner `change_set` (7b's K12d). Delt mod delt standser dem ikke. En delt lås må heller ikke
  hæves til eksklusiv undervejs: to transaktioner, der begge gør det, låser hinanden.
- **P1a eksklusiv er heller ikke nok.** `red_ret_paastand`, `red_ret_ocr_paastand`, `red_ret_ocr_felt`,
  `red_reverse_placement_membership` og `red_slet_medierelation_uden_evidens` gør det samme helt uden P1a. Dem fanger `NOWAIT`.
- **Fravalgt:** at give de fem funktioner P1a. Det er den rigtige retning for #397 R37B-6, men det ændrer fem redaktørfunktioner i prod og
  dækker ikke den næste, nogen skriver. Kernen må ikke afhænge af det.

Hvad redaktøren mærker: en rettelse, der gemmes under udgivelsen, venter. Varer det over databasens grænse for redaktørkald (8 s), får
redaktøren en fejl og gemmer igen. Intet går tabt i stilhed. Derfor udgives der, når ingen redigerer.

### Forløbet

```
Forbered (egne transaktioner, kun private rækker; springes over, når tillægget ikke har ny bogtekst)
Udgiv (én transaktion):
  red_tillaeg_laas ─► batch U1: godkendelse, person, accept, faktum, vielse ─► finalize ─► red_import_skrevet
                   ─► batch U2: import_activate ─► finalize ─► optælling (gæst, medlem) ─► red_tillaeg_afslut ─► COMMIT
```

Godkendelsen skrives i U1, altså i samme transaktion som resten. Stopper kontrolsummen, rulles alt tilbage, og importen står præcis
som før. Den vej, 7b-specen beskriver (fortryd fra `delvist skrevet`, genåbn, ny kørsel), er derfor ikke nødvendig: et nyt ark er nok.

### Hvad en godkendelse bindes til (7b's PR 1b venter på dette)

1. `ark_sha256`: SHA-256 af det godkendte ark, byte for byte.
2. `tilstand_sha256`: `samlet` fra `public.red_tillaeg_status(p_import_id, p_maal)`, udregnet på den kopi, arket er lavet af.
3. `p_maal`: de personer, familier, godser, organisationer og fortolkninger, arket rører. Id'erne indgår i `tilstand_sha256`.

De tre står i manifestets `tillaeg:godkendelse`-element og i kaldet til `red_tillaeg_laas`; er de ikke ens, stopper udgivelsen.

### Skabelon for den nye operation

#901's `samme_som` i `docs/evidensbaseret-genimport/ny-udgave/udkast-klassisk.sql` (afsnit D8) er forbilledet. Registreringen sker én gang,
i opgave 4, for operationen `tillaeg`. Senere trin (også 7b's) registreres kun i `private.tillaeg_trin`.

- [ ] `private.ensure_reimport_operations(ARRAY['tillaeg'])`
- [ ] `private.validate_reimport_authorization_payload`, `public.red_reimport_batch_result`, `public.red_finalize_reimport`: tælling,
      navneliste, antal nøgler, sum og elementpræfiks. **Nye ord sættes ind før listens sidste ord, og det nye tal forrest i tallisten**, så
      udkastets ankertekster (`,26,27,28)`, `'import_hide','import_reverse')`, `+v_import_reverses)`) står uændret
- [ ] `apply_reimport_helpers.R`: tilladt sæt af tællinger, klassens nøgleform, gren i dispatch og gateway
- [ ] `build_import_manifest.py` (byggere, klasser, `PAYLOAD_ID_FELT`) og `run_import_chain.py` (`KAEDE_KLASSER`)
- [ ] `db-rls.sql`'s allow-liste, `db-verify.sql`'s lister og en ny kontrolsum pr. ændret funktion, `db-migrations.sql`'s rettighedsblok
- [ ] B1's `private.bogtekst_faste_ord()`: operationen `tillaeg` og de nye regelnavne. Id'er, positioner og regelnavn beholder navne, der allerede
      står i `bogtekst_behold_noegler()`. `trin`, `udfald`, `grund` og `formaal` må gerne blive dækket:
      intet læser dem bagefter. Fortrydelsen læser skrivelisten, ikke hændelsens payload

## De ni krav

| Krav (7b-specen, afsnit 10) | Hvor | Prøve |
|---|---|---|
| 1 Alle låse før sammenligningen | Opgave 1, 5, 11 | `laase_inventar`; `to_forbindelser` (14 celler) |
| 2 Kontrolsum efter låsene, også familier, godser og organisationer | Opgave 5 | `tilstand_aendret_stopper`, `tilstand_alle_arter` |
| 3 Grundlaget er navngivet, udgivet og dets frist registreret lukket | Opgave 4 | `art_grundlag` |
| 4 Forslag fra grundlaget kan accepteres; accepterede genbruges | Opgave 7 | `accept_grundlag`, `accept_genbrug` |
| 5 Mærket kilde kun ved ny bogtekst | Opgave 4 | `art_bogtekst` |
| 6 Dækning i databasen med egen gren | Opgave 7 | `daekning_glemt_forslag`, `daekning_tomt` |
| 7 Godkendelsen kan pege på grundlagets batches | Opgave 7 | `godkendelse_grundlag` |
| 8 Fristen ser kun tillæggets egne rækker og personer | Opgave 10 | `frist_egne_raekker` |
| 9 Ventegrænse, tidsgrænse og status ved afbrudt forbindelse | Opgave 5, 11 | `laas_optaget`, `forbindelse_afbrudt` |

Kommentarer til kravene:

- **Krav 1 som skrevet er nødvendigt, men ikke tilstrækkeligt**; se de fem funktioner uden P1a ovenfor.
- **Krav 7:** ingen gren i `red_apply_reimport_import_godkendelse`, som #901 ændrer syv steder, og hvis payload bærer hele manifester
  (bogtekst). Kernen har sit eget trin, der skriver den samme tabel. CHECK om mindst én batch er uændret, som krævet.
- **Krav 8 er allerede opfyldt** for tillæg uden nye personer: `import_vindue_vurder` ser kun importens egne rækker, når
  `import_personer` er tom. Planen tilføjer en prøve, ingen kode. B9 skal tage det op igen.
- **Krav 3 har en rest i prod:** fristen for 7b's import skal registreres lukket med `red_luk_import_vindue`. Det er en lille
  prod-skrivning med eget ja, og den kan ikke gøres om. Den hører til 7b.

## Rækkefølge

| Opgave | Indhold | Afhænger af | Prod-blok |
|---|---|---|---|
| 1 | Låse- og triggerinventar | intet | ingen |
| 2 | Ren dato og udsnit | intet | `tillaeg-binding` |
| 3 | Bindinger, der kan blive gældende | 2 | `tillaeg-binding` |
| 4 | Importarten og operationen `tillaeg` (B3) | B1, #901's DDL | `tillaeg-kerne` |
| 5 | Lås, kontrolsum og bevis for udgivelsen (B2) | 1, 4 | `tillaeg-kerne` |
| 6 | Trinnet `person`: bindingen `kendt_person` (B3) | 5 | `tillaeg-kerne` |
| 7 | Trinnene `godkendelse` og `accept`, og dækning | 6 | `tillaeg-kerne` |
| 8 | Trinnet `faktum` (B5) | 3, 7 | `tillaeg-kerne` |
| 9 | Trinnet `vielse` (B5) | 3, 7 | `tillaeg-kerne` |
| 10 | Fortrydelse (B6) | 8, 9 | ingen ny |
| 11 | Programmet og prøven med to forbindelser (B2) | 8, 9, 10 | ingen |
| 12 | Hele vejen, opgradering og prod-værktøj | alle | begge |

Del B har B2 efter B5. Her kommer databasedelen af B2 (opgave 5) først, fordi skriverne kun må køre med dens bevis.

**Før #901 er i main:** kun opgave 1 og 2. De rører hverken dens 21 funktioner eller dens Python- og R-filer. Opgave 3 kan skrives, men
`validate_interpretation_promotion_items` er blandt de 21, så den bygges oven på.

**»#901 er i main« er ikke nok.** #901 ændrer ikke `schema.sql`; de 21 rettelser ligger i `udkast-klassisk.sql`, som ikke må køres i prod.
Opgave 4-12 skal bygges på det `schema.sql`, hvor rettelserne er flyttet ind. Prod-rækkefølgen er B1, Bardenfleths DDL, `tillaeg-binding`, `tillaeg-kerne` (åbent valg 1).

**7b leverer selv:** forundersøgelse, forslag og ark; regler for floruit, dåb, begravelse, tilnavn og dekoration; delte værdier og dato
med sted for personfakta (`vaerdi_tekst`-siden); relationsskriveren for godser og embeder som et nyt trin (`relation`); opslag af steder;
registrering af grundlagets frist; egne prøver efter spec 11.3. Kernen leverer reglerne og skriveren for `event.marriage` og `event.divorce`,
så 7b føjer ikke sine egne til.

**#883 leverer selv** (B4): se »Hvad kernen kræver af B4« sidst i planen.

---

### Opgave 1: Låse- og triggerinventar

**Rammer i prod:** intet (kun test). **Tilbage:** fjern filerne.

**Filer:** opret `tests/sql/tillaeg-laase-inventar.py`, `tests/sql/tillaeg-laase-inventar.tsv`; ret `.github/workflows/ci.yml` (jobbet python).

**Interfaces:** `python3 tests/sql/tillaeg-laase-inventar.py [--skriv]`, exit 0/1. Læser `schema.sql` efter samme metode som
`tests/sql/person-purge-lock-inventory.py`. Kolonner: funktion, P1a (ingen/delt/eksklusiv), rækkelåse før `begin_change_set`, låse efter
`begin_change_set`, låse via triggere, klasse. Klasser: `K1` kun `change_set`; `K2` række først, med P1a; `K3` række først, uden P1a;
`K4` P1a eksklusiv; `K5` P2 først.

- [ ] Skriv prøven `laase_inventar` med påstandene: (a) enhver offentlig funktion, der når `begin_change_set`, har en linje; (b) ingen
      funktion tager P1, P1a, P1b, P2 eller P4 **efter** `begin_change_set`, heller ikke gennem en trigger eller en kaldt funktion; (c) K3
      er præcis de fem navngivne funktioner; (d) listen er lig den gemte fil.
- [ ] Skriv den negative prøve `laase_inventar_fanger`: en opdigtet funktion, der tager P1a efter `begin_change_set`, giver exit 1.
- [ ] Kør. Forventet før facit findes: `FEJL laase_inventar: 0 linjer i facit`. Gennemgå listen i hånden, og skriv facit med `--skriv`.
- [ ] Kør igen. Forventet: `OK laase_inventar: <n> funktioner, K3=5, 0 sene advisory-låse`.
- [ ] Slår (b) fejl for en rigtig funktion, så **stop og tag den op**: låseformen ovenfor hviler på den.
- [ ] Commit: `test(import): inventar over redaktørfunktionernes låse`.

### Opgave 2: Ren dato og udsnit

**Rammer i prod:** to nye, private funktioner uden kaldere. **Tilbage:** `DROP FUNCTION` i fortryd-filen.

**Filer:** ret `schema.sql`, `db-migrations.sql` (ny blok `tillaeg-binding`); opret `tests/sql/import-kontrol/tillaeg-ren-dato.json`,
`tests/sql/test-tillaeg-kerne.sql`, `.claude/skills/daa-extract/scripts/tillaeg_dato.py`, `test_tillaeg_dato.py`.

**Interfaces:**
- `private.tillaeg_ren_dato(p_tekst text) RETURNS boolean IMMUTABLE`; NULL og tom tekst giver `false`.
- `private.tillaeg_udsnit(p_raw text, p_fra integer, p_til integer) RETURNS text IMMUTABLE`: nulbaseret, `p_til` ikke med, som
  `char_from`/`char_to` ellers i importen; `TILLAEG_UDSNIT_UGYLDIG` uden for teksten, ved tomt udsnit og når udsnittet deler et ord eller tal.
- `tillaeg_dato.er_ren_dato(tekst: str | None) -> bool`, samme svar som SQL.

Grammatikken er algoritmen og fastlægges her. Hele teksten skal passe, uden forskel på store og små bogstaver, højst 60 tegn og ingen linjeskift:

```
udtryk := [ca.|o.|omkr.|før|efter] dato | mellem dato og dato
dato   := dag måned år | dag/tal år | måned år | år
dag    := 1-31 med eller uden punktum      måned := månedsnavn eller forkortelsen fra fact_create_har_sted
tal    := 1-12                             år    := tre eller fire cifre, evt. fulgt af ?
```

`private.fact_create_har_sted` genbruges ikke: den tillader mærker som »falden« og »født« foran datoen og giver `false` (intet sted) for
nogle tekster, der ikke er datoer. Den ændres heller ikke.

- [ ] Skriv fixturet: mindst 20 godkendte (»4. maj 1712«, »ca. 1712«, »mellem 1712 og 1714«, »4/5 1712«) og mindst 30 afviste: NULL, tom,
      »f. 4. maj 1712«, »4. maj 1712 Lilleby«, »1712 (Lilleby)«, »4. maj 1712, opløst«, »32. maj 1712«, »4/13 1712«, »0. maj 1712«, linjeskift,
      hårdt mellemrum, romertal, to datoer uden »mellem«.
- [ ] Skriv prøverne `ren_dato` (SQL mod fixturet, også at antallet ikke er nul) og `test_samme_svar_som_fixturet` (Python).
- [ ] Skriv prøven `udsnit`: »g. 4. maj 1712 i Lilleby« med datoens positioner giver »4. maj 1712«; et udsnit, der stopper midt i »1712«, afvises.
- [ ] Kør `psql -d <lokal> -v ON_ERROR_STOP=1 -v gruppe=ren_dato -f tests/sql/test-tillaeg-kerne.sql`. Før koden: `function
      private.tillaeg_ren_dato(text) does not exist`. Efter: `OK tillaeg-kerne: ren_dato`.
- [ ] Commit: `feat(import): ren dato og udsnit til tillæg`.

### Opgave 3: Bindinger, der kan blive gældende

En binding er forbindelsen fra bogens ord til påstanden. I dag kan kun navn, tilnavn, titel, fødsel og død bindes, og kun når hele værdien
er ens. Erhverv, vielse og enhver dato klippet ud af en længere tekst bliver enten afvist eller aldrig »gældende«.

**Rammer i prod:** blokken `tillaeg-binding`. Ændrer funktioner, som læserne bruger (`public_person_facts` gennem `binding_value_matches`),
derfor sin egen blok og måling. **Tilbage:** de gamle funktionskroppe og den gamle CHECK, så længe ingen række bruger de nye former.

**Filer:** ret `schema.sql`, `db-migrations.sql`, `db-verify.sql`; opret `tests/sql/test-tillaeg-binding.sql`.

**Interfaces:**
- `interpretation_promotion_rule_mode_check`: faktatypen `erhverv` tilføjes `text_assertion`; ny `rule_mode='family_event'`
  (`interpretation_kind='event'`, `target_type='assertion'`, faktatype `vielse` eller `skilsmisse`, `value_kind='date_span'`).
- Kontrollen af, at reglens `value_kind` er prædikatets (`validate_interpretation_promotion_rule_predicate` og
  `add_interpretation_promotion_rule_version`), får præcis én undtagelse: prædikat `event` med regel `date_span`.
- `private.binding_value_matches(...)`: ny gren `date_span`: `vaerdi_tekst` er NULL, og `date_raw` er NULL eller står som hele ord i
  værdiens `raw`. Samme signatur.
- `private.family_event_binding_ok(p_promotion_id uuid) RETURNS boolean STABLE`: accepteret, gældende version; faktum på en familie; rigtig
  faktatype; bogpostens person (gruppen) er partner i familien; `vaerdi_tekst` og `objekt_id` er NULL.
- `private.assertion_binding_current(uuid)`: én krog, `OR private.family_event_binding_ok(p_promotion_id)`.
- `private.validate_interpretation_promotion_items(jsonb,boolean)`: `date_span` på en familie afvises med
  `EVIDENCE_PROMOTION_FAMILY_EVENT_WRITER`, så kun kernens skriver laver den.
- Regelrækker: `person.occupation` → `erhverv` (tekst), `event.marriage` → `vielse`, `event.divorce` → `skilsmisse`.

`public_person_facts` har sin egen kopi af bindingstjekket, men læser kun fakta på personer. Krogen skal derfor ikke derind; vielser vises med
kildens udgave og side, uden link til bogposten.

7b føjer regelrækker til for sine personfakta og udvider listen af faktatyper. En dato med sted på en person kan ikke bruge `date_span`, som
kræver tom `vaerdi_tekst`. Den gren i `binding_value_matches` bygger 7b (PR 2). 7b ændrer ikke `date_span` og `family_event_binding_ok`.

- [ ] Skriv `binding_familie`: ny vielse er gældende; den ophører, når fortolkningen får en ny version, `date_raw` ændres,
      `vaerdi_tekst` sættes, faktaets type skifter, eller partneren fjernes. Ét tilfælde ad gangen.
- [ ] Skriv `binding_erhverv` og `binding_uaendret`: alle bindinger i fixturen fra `tests/sql/test-binding-gaeldende.sql` har samme svar som før.
- [ ] Skriv `laesere_uaendret`: `public_person_facts` mod `tests/sql/fixtures/public_person_facts_reference.sql`, som gæst og medlem;
      `text_revision_binding_set` og B1's `bogtekst_gyldige_udgivelser` giver samme svar og afviser ikke de nye former.
- [ ] Skriv `binding_kun_skriver`: `red_promote_interpretations_batch` med en vielse giver `EVIDENCE_PROMOTION_FAMILY_EVENT_WRITER`.
- [ ] Kør `psql … -f tests/sql/test-tillaeg-binding.sql`. Før: brud på `interpretation_promotion_rule_mode_check`. Efter: `OK tillaeg-binding (5)`.
- [ ] Mål `public_person_facts` for 200 personer på kopien før og efter. Mere end 10 % langsommere: stop.
- [ ] Commit: `feat(import): bindinger for erhverv, vielse og skilsmisse`.

### Opgave 4: Importarten og operationen `tillaeg`

**Rammer i prod:** nye private funktioner, én offentlig, og små indskud i syv fælles funktioner. En import uden nøglen er uændret.
**Tilbage:** de gamle kroppe fra fortryd-filen, så længe ingen profil har nøglen.

**Filer:** ret `schema.sql`, `db-migrations.sql`, `db-rls.sql`, `db-verify.sql`, `tests/sql/test-tillaeg-kerne.sql`; opret
`tests/sql/import-kontrol/tillaeg-fixture.sql` (en opdigtet slægt med udgivet grundlagsimport, lukket frist, 6 døde og 4 nulevende personer,
heraf én i to linjer, 3 familier, et gods og en organisation, plus en mærket kilde).

**Interfaces:**
- Profilnøgle `tillaeg` i `writer_config`: `{"grundlag": <import_key>|null, "bogtekst": "ny"|"ingen", "praedikater": [..]}`. Mangler nøglen,
  gælder dagens regler. `private.tillaeg_config_ok(p_config jsonb) RETURNS boolean`; prædikaterne skal stå på en lukket liste
  (`private.tillaeg_praedikater()`), hvor bopæl og `relation.parent` ikke findes. `validate_reimport_writer_config` får én krog.
- `private.import_tillaeg_config(p_import_id uuid) RETURNS jsonb STABLE`: NULL for andre importer. Alle importens profiler skal have
  samme nøgle, ellers `TILLAEG_PROFIL_BLANDET`.
- `private.tillaeg_forudsaetning(p_import_id uuid) RETURNS void`: `TILLAEG_GRUNDLAG_UKENDT`, `TILLAEG_GRUNDLAG_KILDE` (anden kilde),
  `TILLAEG_GRUNDLAG_IKKE_UDGIVET`, `TILLAEG_GRUNDLAG_FRIST_AABEN` (`vindue_lukket_at IS NULL`), `TILLAEG_KILDE_IKKE_MAERKET` (`bogtekst='ny'`
  uden række i `private.bogtekst_sletbar`), `TILLAEG_BOGTEKST_GRUNDLAG` (`ingen` uden grundlag).
- `public.red_apply_reimport_tillaeg(p_batch_id uuid, p_element_id text, p_payload jsonb) RETURNS jsonb`; element `tillaeg:<trin>:<nøgle>`.
  Kun til redaktørrollen. Fælles kontrol: åben batch, elementets payload er den autoriserede, importen er et tillæg, genafspilning giver
  den gemte kvittering. Hændelsen bærer `{trin, authorized_payload_sha256, result_receipt}` og aldrig payloaden.
- `private.tillaeg_trin() RETURNS TABLE(trin text, nr integer, funktion regprocedure)`: dispatchtabellen. Hver trinfunktion er
  `(p_import private.creation_import, p_batch private.reimport_batch, p_noegle text, p_payload jsonb) RETURNS jsonb` (kvitteringen).
  7b tilføjer `relation` her. Ukendt trin: `TILLAEG_TRIN_UKENDT`.
- Begge veje er lukket: i et tillæg er kun `tillaeg`, `import_activate`, `import_hide`, `import_reverse` og, ved `bogtekst='ny'`, de
  private forberedende operationer tilladt (`TILLAEG_OPERATION_FORBUDT`); i alle andre importer afvises `tillaeg` (`TILLAEG_IKKE_TILLAEG`).
  Kontrollen ligger i `validate_reimport_authorization_payload`'s kalder for importer (`red_authorize_import_reimport`), som ikke er
  blandt de 21, og igen i `red_apply_reimport_tillaeg`.

- [ ] Skriv `art_config`: hver ugyldig form afvises (ekstra nøgle, ukendt prædikat, bopæl, tom liste, dubletter); en profil uden nøglen har
      samme `profile_sha256` som før.
- [ ] Skriv `art_grundlag`: hver af fejlkoderne ovenfor, med grundlag i hver status og med åben frist.
- [ ] Skriv `art_bogtekst`: `ny` uden mærke afvises; `ny` med mærke går; `ingen` afviser INSERT i `source_record_occurrence`,
      `source_observation`, `source_observation_text`, `source_mention` og `source_persona` (`TILLAEG_NY_BOGTEKST`), fanget på skrivelisten.
- [ ] Skriv `art_spaerrer`: alle andre skrivere i et tillæg og `tillaeg` i en almindelig import. Listen læses af
      `reimport_event_operation_check`, så en ny operation uden stillingtagen gør prøven rød.
- [ ] Skriv `haendelse_uden_bogtekst`: en opdigtet tekst i payloaden findes ikke i `reimport_event`, og B1's prøver `register_daekker_katalog`
      og `register_faste_ord` er grønne.
- [ ] Følg skabelonen for operationen. Kør `-v gruppe=art`. Før: `REIMPORT_WRITER_CONFIG`-fejl på nøglen. Efter: `OK tillaeg-kerne: art (5)`.
- [ ] Kør de eksisterende importtests og, hvis #901's DDL ikke er flyttet endnu, `python3 tools/ny-udgave/proev_udkast.py --fuld`.
      Forventet: grøn, ingen `UDKAST_RETTELSE_PASSER_IKKE`.
- [ ] Commit: `feat(import): importarten tillæg`.

### Opgave 5: Lås, kontrolsum og bevis for udgivelsen

**Rammer i prod:** én ny tabel (tom mellem udgivelser), to nye, valgfri kolonner på `creation_import_godkendelse`, en trigger på
`creation_import` og tre offentlige funktioner. **Tilbage:** fjern triggeren først, derefter resten; kræver, at intet tillæg er udgivet.

**Filer:** ret de fire SQL-filer og `tests/sql/test-tillaeg-kerne.sql`.

**Interfaces:**
- `p_maal jsonb`: `{"personer":[..],"familier":[..],"godser":[..],"organisationer":[..],"fortolkninger":[uuid..]}`; sorteret, uden
  gentagelser, højst 5.000 pr. art og ikke tomt (`TILLAEG_MAAL_UGYLDIG`). Serveren udvider selv med samme person-grupper, medlemmer og
  underliggende rækker; listen må ikke kunne gøre målet mindre end det, trinene rører.
- `private.tillaeg_tilstand(p_maal jsonb, p_uden_import uuid) RETURNS jsonb STABLE`: `{"offentlig":<sha>,"forslag":<sha>,"samlet":<sha>}`.
  *Offentlig* dækker person uden cachekolonner, fakta, påstande, citationer, konklusioner, relationer, familier, medlemmer, familiefakta, godser
  og organisationer. *Forslag* dækker gældende version, status og værdiens kontrolsum for fortolkningerne og deres personas identitet.
  Afledte værdier er ikke med: alle `cache`-kolonner i `private.creation_import_projektion()` (visning, floruit, ejerperiode) og tabeller, hvor
  `private.creation_import_afledt_tabel` er sand. Triggerne genberegner dem også for kendte personer og ægtefæller.
  Tidszone og talformat låst som i `private.creation_import_after_sha`. `p_uden_import` udelader rækker, importen selv har indsat.
- `public.red_tillaeg_status(p_import_id uuid, p_maal jsonb DEFAULT NULL) RETURNS jsonb`: læsende; `{status, koersel, ark_sha256, publiceret_at,
  tilstand}`. Bruges af arket og af programmet efter en afbrudt forbindelse.
- `public.red_tillaeg_laas(p_import_id uuid, p_formaal text, p_maal jsonb, p_ark_sha256 text, p_tilstand_sha256 text) RETURNS jsonb`;
  formål `udgiv` eller `fortryd` (målet udledes da af importens egne rækker, og de tre sidste er NULL). Låser som i afsnittet
  »Låseformen«, prøver forudsætningerne igen og derefter kontrolsummen. Fejl: `TILLAEG_LAAS_OPTAGET`, `TILLAEG_GRUNDLAG_AENDRET` (med hvilken
  del og hvilke id'er, aldrig værdier), `TILLAEG_PERSON_I_ANDEN_IMPORT` (en målperson hører til en import med åben frist).
- `private.tillaeg_udgivelse(import_id uuid PRIMARY KEY, xid xid8, formaal text, maal jsonb, ark_sha256 text, tilstand jsonb, visning jsonb)`:
  beviset (`visning` er kontrolsummer pr. person og felt, aldrig værdier). Klasse `midlertidig`, mønster `private.bogtekst_tilladelse`. Udskudt vagt: findes rækken ved COMMIT, stopper den med
  `TILLAEG_UDGIVELSE_UFULDSTAENDIG`.
- `private.tillaeg_bevis(p_import_id uuid, p_formaal text) RETURNS private.tillaeg_udgivelse`: `TILLAEG_UDEN_LAAS`, når rækken mangler eller er
  fra en anden transaktion. Alle trin i opgave 6-9 kalder den først.
- Trigger `trg_tillaeg_status` på `creation_import`: et tillæg kan kun skifte til `skrevet`, `publiceret`, `skjult igen` eller `fortrudt` med
  et bevis fra denne transaktion (`TILLAEG_UDEN_LAAS`). Derfor rører kernen hverken `import_activate`, `import_hide` eller `import_reverse`.
- `public.red_tillaeg_afslut(p_import_id uuid) RETURNS jsonb`: status er `publiceret` (udgiv) eller `fortrudt` (fortryd), aldrig andet
  (`TILLAEG_IKKE_FAERDIG`). Den offentlige tilstand uden egne rækker er uændret (`TILLAEG_GRUNDLAG_ROERT`). Egne konklusioner står kun på egne fakta
  (`TILLAEG_KONKLUSION_FREMMED`; ellers ville `p_uden_import` skjule en ny konklusion på et gammelt faktum). Viste værdier (navn, titel,
  fødsel, død) er som i `visning`: ved udgivelse må kun tomme felter være udfyldt, ved fortrydelse kun felter, tillægget selv
  udfyldte, være ændret (`TILLAEG_VISNING_AENDRET`). Undtagelse: titler godkendt på hvert
  sit kort (åbent valg 3). Ingen egen vielse eller skilsmisse har tekst eller objekt (`TILLAEG_VIELSE_TEKST`). Ingen ny række har typen bopæl. Fjerner beviset.
- UPDATE og DELETE på fremmede rækker afvises allerede af `private.creation_import_kontroller` ved hver finalize (`IMPORT_KONTROL_FREMMED_RAEKKE`,
  `IMPORT_KONTROL_FREMMED_SLETNING`), som netop undtager de samme afledte værdier. Kernen føjer intet til den; kontrolsummen dækker resten.
- `creation_import_godkendelse.ark_sha256` og `.tilstand_sha256`, begge `text NULL` med SHA-256-CHECK.

- [ ] Skriv `tilstand_alle_arter`: én ændring ad gangen i hver af de ti rækketyper ændrer `offentlig`; en ny version af en fortolkning
      ændrer kun `forslag`; en ændring i visningscachen eller på en person uden for målet ændrer intet. Samme svar i to tidszoner.
- [ ] Skriv `tilstand_aendret_stopper`: en rettelse efter arket giver `TILLAEG_GRUNDLAG_AENDRET`, og alle tabeller er uændrede bagefter.
- [ ] Skriv `laas_optaget`: en anden forbindelse holder en person, et medlem, en konklusion, et gods og en fortolkning, én ad gangen; hver giver
      `TILLAEG_LAAS_OPTAGET` på under 1 s. `laas_udledt`: et alias og et familiefaktum, der ikke står i `p_maal`, er også låst.
- [ ] Skriv `bevis_kraeves`: `red_import_skrevet`, aktivering og skjul uden bevis; COMMIT uden afslutning; bevis fra en anden transaktion.
- [ ] Skriv `afledt_er_ikke_aendring`: en kendt person, der er medlem af to linjer, får et faktum, og et par får en vielse;
      `slaegtsnavn_karantaene` og floruit genberegnes, og `red_tillaeg_afslut` er grøn.
- [ ] Skriv `afslut_fanger`: en direkte UPDATE af en konklusion, en ny konklusion på et gammelt faktum, en ny
      adelstitel, der overtager visningen uden kort, og en vielse med tekst giver hver sin kode.
- [ ] Kør `-v gruppe=udgivelse`. Før: `red_tillaeg_laas … does not exist`. Efter: `OK tillaeg-kerne: udgivelse (7)`.
- [ ] Commit: `feat(import): lås, kontrolsum og bevis for udgivelse i ét stykke`.

### Opgave 6: Trinnet `person` (bindingen `kendt_person`)

Bruges, når bogposten er ny, altså af listerne. For 7b er personas allerede bundet af grundlaget.

**Rammer i prod:** en ny regel i `check_import_regel` gennem én krog. **Tilbage:** krogen fjernes; ingen import har brugt reglen.

**Filer:** ret de fire SQL-filer, `tests/sql/import-kontrol/tillaeg-fixture.sql` og `tests/sql/test-tillaeg-kerne.sql`.

**Interfaces:**
- Element `tillaeg:person:<persona_key>`, payload `{"person_id": bigint}`. Kvittering `{person_id, identitet: "oprettet"|"findes"}`.
- `private.check_tillaeg_regel(p_source_persona_id uuid, p_person_id bigint, p_expected_version integer, p_evidence jsonb) RETURNS void`; regel
  `tillaeg-kendt-person-v1`. Skrivningen sker med `private.decide_source_persona_identity(…, 'import_regel')`.
- `private.tillaeg_person_ok(p_import_id uuid, p_person_id bigint) RETURNS void`: findes og er ikke kladde (`TILLAEG_PERSON_UKENDT`), er gruppens
  kanoniske række (`TILLAEG_PERSON_ALIAS`), står i beviset (`TILLAEG_UDEN_FOR_MAAL`). **Med grundlag:** oprettet af grundlaget og `levende=false`
  i skriveøjeblikket (`TILLAEG_PERSON_FREMMED`, `TILLAEG_PERSON_IKKE_AFDOED`). **Uden grundlag:** må være levende eller privat; `levende` og
  `privat` læses, men skrives aldrig, og der kræves intet dødsbevis. Alle senere trin kalder den.

- [ ] Skriv `kendt_person`: hver fejlkode; en levende person kan bindes uden grundlag og ikke med; to personas i samme liste til samme
      person afvises (`TILLAEG_PERSON_DOBBELT`); en persona fra en anden import afvises; et tidligere »ikke samme person« respekteres.
- [ ] Skriv `kendt_person_synlighed`: `staged`, `levende`, `privat` og alle visningsfelter er uændrede; fejlteksten indeholder ikke navnet.
- [ ] Kør `-v gruppe=person`. Før: `TILLAEG_TRIN_UKENDT`. Efter: `OK tillaeg-kerne: person (2)`, og de eksisterende identitetsprøver er grønne.
- [ ] Commit: `feat(import): binding til kendt person`.

### Opgave 7: Trinnene `godkendelse` og `accept`, og dækning

**Rammer i prod:** ordet `forslag` i CHECK på `creation_import_disposition.art` og én krog i `import_daekning`. **Tilbage:** begge dele, så
længe ingen række har `art='forslag'`.

**Filer:** ret de fire SQL-filer og `tests/sql/test-tillaeg-kerne.sql`.

**Interfaces:**
- `tillaeg:godkendelse:<import_key>`, altid første element (`TILLAEG_GODKENDELSE_FOERST`). Payload `{ark_sha256, tilstand_sha256,
  afgoerelse_sha256, antal: {<prædikat>: n}, vielser_i_kilden: n|null, dispositioner: [{noegle, praedikat, grund}]}`. Skriver én række i
  `creation_import_godkendelse`: `s3_pakke_sha256` og `s3_batch_ids` hentes af serveren fra grundlagets godkendelse, eller ved ny bogtekst fra
  tillæggets egne afsluttede forslagsbatches (pakkens sum er da `reimport_canonical_json_sha256` af de sorterede manifestsummer). De to første
  summer skal være bevisets (`TILLAEG_GODKENDELSE_AFVIGER`).
- Dispositioner i `creation_import_disposition`: `art='forslag'`, nøgle `private.import_vielse_noegle(id)` (nøgle og værdiens sum, ingen tekst).
  Lukket grundliste i `private.tillaeg_grunde()`: `findes_i_forvejen`, `samme_som_andet_forslag`, `bliver_i_biografien`,
  `person_findes_i_forvejen`, `person_ukendt`, `ingen_familie_med_begge`, `ingen_dato_eller_sted`, `om_en_anden`,
  `indtastet_i_redaktionen`, `ikke_et_gods`, `afvist`.
- `tillaeg:accept:<interpretation_key>`, payload `{version, value_sha256}`: forslaget hører til godkendelsens batches (`TILLAEG_FORSLAG_FREMMED`),
  prædikatet er i profilen, versionen er gældende (`TILLAEG_FORSLAG_AENDRET`). `proposed` accepteres med `private.decide_interpretation_core` og
  reglen `tillaeg-accept-v1`; `accepted` skriver intet og kvitterer `genbrugt`; andet er `TILLAEG_FORSLAG_AFGJORT`.
- `private.tillaeg_daekning(p_import_id uuid) RETURNS TABLE(record_key text, art text, antal integer, daekket integer, hul integer)`: univers er
  alle gældende forslag i godkendelsens batches med profilens prædikater. Dækket er en gældende binding skrevet af denne import **eller** en
  disposition, ikke begge. Et tomt univers og et antal, der afviger fra `antal` eller `vielser_i_kilden`, er et hul.
- `private.import_daekning`: CTE'en `imp` udelader tillæg, og `tillaeg_daekning` lægges til med `UNION ALL`. `red_import_skrevet` er uændret.

- [ ] Skriv `godkendelse_grundlag` og `godkendelse_egne`: batchlisten er serverens; en batchliste, manifesttekst eller ukendt nøgle i payloaden afvises.
- [ ] Skriv `accept_grundlag`, `accept_genbrug`: grundlagets forslag kan accepteres af tillægget, men stadig ikke af en almindelig import
      (`INTERPRETATION_ACCEPT_FREMMED`); et allerede accepteret giver ingen ny version.
- [ ] Skriv `daekning_glemt_forslag` (`IMPORT_SKREVET_DAEKNING_MANGLER`), `daekning_tomt`, `daekning_dobbelt`, `daekning_antal` og
      `daekning_almindelig_import_uaendret` (samme rækker som før på den eksisterende fixtur).
- [ ] Skriv `art_liste_samlet`: CHECK'en har `forslag`, `vielse_konfidens` og `samme_person`. Samme påstand ind i verify-enheden, så den, der
      kommer sidst, opdager et tab.
- [ ] Kør `-v gruppe=godkendelse`. Før: `TILLAEG_TRIN_UKENDT`. Efter: `OK tillaeg-kerne: godkendelse (9)`.
- [ ] Commit: `feat(import): godkendelse, accept og dækning for tillæg`.

### Opgave 8: Trinnet `faktum`

**Rammer i prod:** en ny privat funktion og en linje i `tillaeg_trin()`. **Tilbage:** fjern linjen.

**Filer:** ret `schema.sql`, `db-migrations.sql`, `db-verify.sql`, `tests/sql/test-tillaeg-kerne.sql`; B1's fixtur `tests/sql/fixtures/bogtekst.sql`.

**Interfaces:**
- `tillaeg:faktum:<interpretation_key>`, payload `{person_id, rule, udfald: "nyt"|"paastand", fact_id: bigint|null, char_from, char_to,
  date_min, date_max, date_qualifier, date_certainty, date_regel, maa_aendre_visning: boolean}`. Datofelterne er NULL for tekstfakta. Serveren klipper selv værdien ud
  af fortolkningen med `tillaeg_udsnit`; payloaden må ikke bære den.
- `nyt`: faktum, påstand (`uforanderlig=true`), citation og egen konklusion (`afklaret`). For typer med én værdi må der ikke findes et faktum af
  typen i hele samme person-gruppen, heller ikke tilbagetrukket (`TILLAEG_FAKTUM_FINDES`). `private.tillaeg_fakta_flere()` er listen over typer,
  der må have flere; kernen: `titel`, `erhverv`. 7b føjer til.
- `paastand`: påstand og citation på det udpegede faktum, **ingen** konklusion. Faktaet har personens gruppe, rigtig type og én afklaret
  konklusion (`TILLAEG_FAKTUM_MAAL`).
- Citation: profilens `citation_label_template` og bogens sidetal; `citat_tekst` er udgave og side, aldrig bogens ord.
- Bindingen skrives gennem `validate_interpretation_promotion_items` og skal være gældende bagefter (`TILLAEG_BINDING`).
- Kvittering `{udfald, fact_id, assertion_id, promotion_id, conclusion_id|null}`.
- Datoer: `date_raw` skal være en ren dato efter opgave 2. Dato med sted er 7b's udvidelse og afvises her (`TILLAEG_DATO_UGYLDIG`).

- [ ] Skriv `faktum_nyt`, `faktum_paastand` (konklusionen er byte for byte den samme), `faktum_findes` (på et alias og tilbagetrukket),
      `faktum_flere` (to erhverv på én person; samme forslag to gange er ét), `faktum_dato`.
- [ ] Skriv `faktum_visning`: en ny adelstitel med `maa_aendre_visning` ændrer visningen og går igennem; efter fortrydelse er den gamle tilbage.
- [ ] Skriv `faktum_levende_skiftet`: `levende` sættes til ukendt efter arket; med grundlag stopper det ved kontrolsummen eller i trinnet.
- [ ] Skriv `faktum_uden_ord`: bogens ord findes i påstanden og intet andet nyt sted (hændelse, citat, fejltekst). Kør B1's `ingen_steder`,
      `kun_planen` og `de_andre` med den nye skriver i fixturen, og at et dækket forslag gør bindingen ikke-gældende.
- [ ] Kør `-v gruppe=faktum`. Efter: `OK tillaeg-kerne: faktum (8)`.
- [ ] Commit: `feat(import): tillæg skriver fakta på kendte personer`.

### Opgave 9: Trinnet `vielse`

Kun dato og sted. Det afviger fra 7b-specens afsnit 6.3, hvor bindingen sammenligner objektets tekst; her sammenlignes kun datoudsnittet.

**Rammer i prod:** som opgave 8. **Tilbage:** fjern linjen i `tillaeg_trin()`.

**Filer:** som opgave 8, desuden `tests/sql/test-vielse-synlighed.sql` (kør uændret).

**Interfaces:**
- `tillaeg:vielse:<interpretation_key>`, payload `{family_id, bevis: {"art":"persona","persona_id":uuid} | {"art":"familiebinding",
  "promotion_id":uuid}, dato: {char_from, char_to, date_min, date_max, date_qualifier, date_certainty, date_regel}|null, sted_id: bigint|null}`.
  Faktatypen følger prædikatet (`event.marriage`, `event.divorce`). Ingen anden nøgle er tilladt.
- Serveren finder selv parterne: bogpostens person gennem dens identitet og ægtefællen gennem den anden persona eller grundlagets gældende
  familiebinding. Begge består `tillaeg_person_ok`; netop én familie har dem som partnere, og det er `family_id` (`TILLAEG_VIELSE_FAMILIE`).
- Findes der et faktum af typen på familien i nogen tilstand, afvises det (`TILLAEG_FAKTUM_FINDES`); en ny påstand på en eksisterende vielse
  er altid et kort i arket.
- Mindst dato eller sted (`TILLAEG_VIELSE_TOM`). `tillaeg_ren_dato(date_raw)` er sand (`TILLAEG_VIELSE_DATO_UGYLDIG`). Steder skrives kun som
  `fact.sted_id` til et sted, der findes (`TILLAEG_STED_UKENDT`); teksten om stedet skrives ingen steder.
- Skriver faktum på familien, påstand med `vaerdi_tekst` og `objekt_id` NULL, citation, konklusion og bindingen direkte (som `family_marriage`),
  og kræver `family_event_binding_ok`.

- [ ] Skriv `vielse_ny`, `vielse_skilsmisse`, `vielse_kun_sted`, `vielse_findes`, `vielse_familie` (ingen familie; to familier; kun den ene bundet;
      ægtefællen levende med grundlag).
- [ ] Skriv `vielse_kun_dato_og_sted`: hvert afvist eksempel fra opgave 2 giver `TILLAEG_VIELSE_DATO_UGYLDIG`; `vaerdi_tekst`, `objekt_id`,
      `tekst` og `sted` som ekstra nøgler afvises; fejlteksten gentager ikke inputtet.
- [ ] Skriv `vielse_synlighed`: et par med en levende part kan ikke ses af en gæst; et par af døde kan (`family_par_offentligt` uændret).
- [ ] Kør `-v gruppe=vielse`. Efter: `OK tillaeg-kerne: vielse (7)`.
- [ ] Commit: `feat(import): tillæg skriver dato og sted for vielser`.

### Opgave 10: Fortrydelse

**Rammer i prod:** ingen ny DDL ud over evt. rækkefølgen i `import_fortryd_raekkefoelge()` (ingen ny tabel, der skal slettes fra). **Tilbage:** intet.

**Filer:** ret `tests/sql/test-tillaeg-kerne.sql`; kun ved fund også `schema.sql`.

**Interfaces:** ingen nye. Forløbet i én transaktion: `red_tillaeg_laas(id,'fortryd',NULL,NULL,NULL)` → overgang `import_hide` → finalize →
overgang `import_reverse` → finalize → optælling → `red_tillaeg_afslut`. Skjul alene kan ikke gemmes, for `red_tillaeg_afslut` kræver
`fortrudt`. Fortrydelsens forventning kan først regnes, når importen er skjult (`import_fortryd_beregn` melder ellers en statusafvigelse).
Programmet laver den derfor i en prøvekørsel, der rulles tilbage, og den endelige autorisation bindes til det tal og til sættets kontrolsum.

- [ ] Skriv `fortryd_rundtur`: snapshot før tillægget og efter fortrydelsen er ens (`tests/sql/import-kontrol/sammenlign.sql`), bortset fra
      klasserne skelet og audit. Grundlagets forslag er igen forslag; dem, der var accepteret før, er det stadig.
- [ ] Skriv `fortryd_redaktoer_valgte`: vælger redaktøren tillæggets påstand, spærrer en indgående henvisning; efter valget er flyttet, går det.
- [ ] Skriv `fortryd_raekkefoelge`: to tillæg på samme person fortrydes kun i omvendt rækkefølge, når det andet bygger på det første.
- [ ] Skriv `fortryd_skjul_alene` (COMMIT afvises), `fortryd_kun_forberedt` (et tillæg, der aldrig blev udgivet).
- [ ] Skriv `frist_egne_raekker`: redaktørens arbejde på et andet faktum hos samme person lukker ikke fristen; arbejde på tillæggets faktum gør.
- [ ] Skriv `grundlag_skjul_genudgiv`: grundlaget kan skjules og udgives igen med tillægget oven på; tillæggets oplysninger følger med.
- [ ] Kør `-v gruppe=fortryd`. Efter: `OK tillaeg-kerne: fortryd (7)`. Fejler en prøve, så ret i kernen, ikke i `import_reverse`.
- [ ] Commit: `test(import): tillæg kan fortrydes som ét stykke`.

### Opgave 11: Programmet og prøven med to forbindelser

**Rammer i prod:** kode, der kun kører ved en import. **Tilbage:** git revert.

**Filer:** ret `apply_reimport.R`, `apply_reimport_helpers.R`, `build_import_manifest.py`, `run_import_chain.py` og deres tests i
`.claude/skills/daa-extract/scripts/`; opret samme sted `tillaeg_taelling.sql`; opret `tests/sql/test-tillaeg-to-sessioner.sh`; ret `ci.yml`.

**Interfaces:**
- `apply_reimport.R --tillaeg <pakke.json> --pakke-sha256 <sha> --dry-run|--apply [--fortryd] --forventet-maal <fil> [--lokal-kopi]`. Pakken er
  `{import_id, formaal, maal, ark_sha256, tilstand_sha256, manifester:[{sti, sha256, preview_sha256, autorisation}], forventet_vaekst}`, i rækkefølge.
- `execute_tillaeg(con, pakke, mode, gateway) -> list(status, taelling)`: én forbindelse, én transaktion. `execute_reimport` deles op, så
  begge bruger samme kerne pr. manifest; vejen for ét manifest er uændret.
- `tillaeg_taelling.sql`: som `anon` og som medlem (`SET LOCAL ROLE` og medlemmets claims) tælles personer, fakta, påstande, konklusioner,
  citationer, familier, medlemsrækker, billeder og rækkerne fra `public_person_facts`, `public_family_sources`, `public_person_kreds` og
  `public_slaegt_familier`, delt i nulevende og andre. Før skrivningen og før COMMIT. Væksten er præcis `forventet_vaekst`, og nul for
  nulevende hos gæsten (`TILLAEG_VAEKST`). Første kontrol er, at `current_user` faktisk skiftede.
- Tid: programmet måler fra `red_tillaeg_laas` til lige før COMMIT og ruller tilbage over 60 s (`TILLAEG_TIDSGRAENSE`);
  `statement_timeout` og `idle_in_transaction_session_timeout` sættes til 60 s, så serveren slipper låsene, hvis programmet dør. Mål på
  kopi: højst 30 s.
- Afbrudt forbindelse: læs `red_tillaeg_status` på en ny forbindelse. `publiceret` (eller `fortrudt`) med samme `ark_sha256` er udført; ellers
  er intet skrevet, og samme pakke kan køres igen. Svarer basen ikke: stop uden nyt forsøg.

`test-tillaeg-to-sessioner.sh <præfiks>` følger `tests/sql/test-import-fortryd-to-sessioner.sh`: egne baser, flagfiler, rigtige kald på begge
sider, og udgivelsen kører gennem `apply_reimport.R`. Hver klasse fra opgave 1 prøves to gange: redaktøren kom **først** og holder sine låse, og
redaktøren kommer **under** udgivelsen, efter `red_tillaeg_laas`:

| Klasse | Rigtigt kald | Redaktøren først | Under udgivelsen |
|---|---|---|---|
| K1 | `red_set_konklusion` på et faktum i målet | udgivelsen venter på P7; efter redaktørens commit `TILLAEG_GRUNDLAG_AENDRET` | redaktøren venter mindst 1 s og lykkes |
| K2 | `red_saet_estate`, et gods i målet | udgivelsen venter på P1a, så `TILLAEG_GRUNDLAG_AENDRET` | venter og lykkes |
| K2 i vinduet | samme kald, standset mellem rækkelåsen og `change_set` | udgivelsen venter på P1a; når redaktøren slippes, som ovenfor | (samme som K2) |
| K3 | `red_ret_paastand`, en påstand i målet | udgivelsen venter på P7, så `TILLAEG_GRUNDLAG_AENDRET` | venter og lykkes eller får sin egen »ændret siden«-fejl |
| K3 i vinduet | samme kald, standset mellem rækkelåsen og `change_set` | straks `TILLAEG_LAAS_OPTAGET`; redaktøren slippes og lykkes | (samme som K3) |
| K4 | `red_fortryd_change_set` på et sæt i målet | udgivelsen venter, så `TILLAEG_GRUNDLAG_AENDRET` | venter og lykkes |
| K5 | `red_samme_som` på en målperson | udgivelsen venter på P2, så `TILLAEG_GRUNDLAG_AENDRET` | venter og lykkes |
| Sletning | `red_slet_person_helt` på en målperson | udgivelsen venter, så personen er ukendt | venter; plansummen er ændret, så sletningen stopper |

- [ ] Byg først standsepunktet. Vinduet mellem en rækkelås og `begin_change_set` varer normalt under et millisekund, så uden det rammer prøven
      aldrig K12d. Kun i testbasen: `begin_change_set` omdøbes og får en indpakning, der venter på en test-advisory-lås, når sessionen har sat
      `app.test_stop_foer_change_set`. Prøven kræver, at redaktøren faktisk står og venter dér (`pg_stat_activity`), før udgivelsen startes.
- [ ] Skriv `to_forbindelser` med de 14 celler (6 × først, 2 × i vinduet, 6 × under). I hver: ingen 40P01 i nogen session, ventetiden er målt i `pg_stat_activity`, redaktørens værdi
      står i basen bagefter, og udgivelsen er enten hel eller helt væk. En redaktør uden for målet i K1 lader udgivelsen lykkes.
- [ ] Skriv modprøven `delt_laas_er_ikke_nok`: med P1a delt og uden `NOWAIT` (en testkopi af funktionen) giver begge
      vinduesceller 40P01. Uden den ved vi
      ikke, at prøven kan fejle.
- [ ] Skriv `forbindelse_afbrudt`: `pg_terminate_backend` før U1, mellem U1 og U2, før COMMIT og lige efter COMMIT; status læses rigtigt i alle fire.
- [ ] Skriv `tidsgraense`, `vaekst_nulevende` (en skjult fejl i en læseregel giver `TILLAEG_VAEKST`) og `ét_manifest_uaendret` (eksisterende R-suite).
- [ ] Skriv `test_tillaeg_manifest` i Python: element- og trinrækkefølge, ingen bogtekst uden for forslagene, samme bytes ved to kørsler.
- [ ] Kør `Rscript run-tests.R`, Python-suiten og `bash tests/sql/test-tillaeg-to-sessioner.sh lokal_tillaeg`. Forventet:
      `OK to_forbindelser: 14/14, 0 x 40P01`.
- [ ] Commit: `feat(import): programmet udgiver og fortryder et tillæg i én transaktion`.

### Opgave 12: Hele vejen, opgradering og prod-værktøj

**Rammer i prod:** selve DDL'en, efter særskilt ja: blokkene `tillaeg-binding` og `tillaeg-kerne`, hver i én transaktion. Ingen import.
**Tilbage:** `koer-blok.zsh fortryd-ddl`, som afviser, når et tillæg er skrevet eller en regel er brugt. Fortrydelses-DDL'en lægger de
gamle funktionskroppe tilbage og kører derefter de tidligere rettigheder.

**Filer:** opret `tests/sql/test-tillaeg-ende-til-ende.sh`, `tests/sql/test-tillaeg-upgrade.sh`, `tools/tillaeg-kerne-ddl/` (`koer-blok.zsh`,
`foer.sql`, `gaest.sql`, efter `tools/vielse-synlighed-ddl/`), `docs/runbooks/2026-12-26-tillaegskerne-ddl.md` og dens fortryd-fil; ret
`db-verify.sql` (enheden `tillaeg-kerne`), `ci.yml`, `docs/decisions.md`, `docs/changelog.md`,
`docs/evidensbaseret-genimport/status.md` og `teknisk-maalarkitektur.md`, `docs/database-current-state.md`; efter prod
`docs/database-historik.md` med næste ledige §.

**Interfaces:** `koer-blok.zsh [--backup | --generalproeve <dump> | --foer | --jeg-mener-det | --efter | fortryd-ddl [--jeg-mener-det]]`.
Generalprøven kræver lokal socket og ryddede `PG*`-variabler.

- [ ] Skriv `ende_til_ende` med to opdigtede tillæg i samme base: ét uden ny bogtekst oven på en grundlagsimport (som 7b) og ét med ny
      bogtekst, mærket kilde og nulevende (som en liste). Forbered, ark, udgiv, læs som gæst og medlem, slet en omtalt persons bogtekst
      (B1), fortryd det andet. Hele rækketællingen før og efter er lig pakken.
- [ ] Skriv `test-tillaeg-upgrade.sh`: byg fra prods SQL (commit'en for seneste §), kør kun de to blokke to gange, derefter `db-rls.sql` og
      verify; kataloget er lig det friske `schema.sql`. Prøv også, at `tillaeg-kerne` uden `tillaeg-binding` stopper med en forståelig fejl.
- [ ] Skriv verify-enheden: triggere, klasser, rettigheder (kun `authenticated` på de fire `red_`-funktioner, intet til `anon`),
      art-listen, nul rækker i `tillaeg_udgivelse`, og for hvert udgivet tillæg: ingen egne vielser med tekst.
- [ ] Mål på en kopi, som projektejeren giver adgang til: blokkenes låsetid (højst 1 s for læsere) og udgivelsens varighed (højst 30 s) med et
      opdigtet tillæg på størrelse med 7b's.
- [ ] Kør alle CI-jobs lokalt: `python3 tools/ci-lokalt/ci_lokalt.py`. Forventet: alle grønne, og de nye skridt findes i loggen, ikke »springer over«.
- [ ] Commit: `test(import): tillægskernen ende til ende` og `chore(db): prod-værktøj til tillægskernen`. Åbn PR som draft med
      **[MERGE IKKE – prod-DDL først]** og »mobil: ikke relevant, fordi kernen ikke ændrer visningen«.
- [ ] I prod, kun efter ja: `--foer`, `--jeg-mener-det`, `--efter`, `get_advisors` (ingen nye fund), så merge.

---

## Hvad kernen kræver af B4 (forslag fra listen)

Kernen læser ikke selve listen. B4 skal levere:

1. Private forslagsbatches gennem de eksisterende operationer, på en mærket kilde og med eksportens `udelad.json` efterprøvet.
2. For hver oplysning én fortolkning med prædikat fra profilens liste, en støttende klausul med bogens sidetal og en persona med omtale.
   Kernen giver ellers `TILLAEG_FORSLAG_FREMMED` eller mangler siden til kildehenvisningen.
3. Hændelser som objekt med `raw`, hvor dato og sted står i ét stykke, og positioner i netop den tekst.
4. En persona for ægtefællen, hvis vielsen skal med; ellers dispositionen `ingen_familie_med_begge`.
5. Antal pr. prædikat og antal vielser talt af eksporten selv, ikke af forslagene. `aegteskab_markoerer` overser i dag 19 af 187 vielser i den
   sammenligning, Del B nævner; med den alene ville et manglende forslag ligne et færdigt tillæg.
6. Ingen bopæl, ingen `relation.parent` og ingen udeladt person, heller ikke i den støttende klausul.
7. Et ark, der for hver oplysning har valgt udfald, målets id og for ét faktum med flere mulige et svar fra et menneske.

## Åbne valg for projektejeren

1. **Hvem går først i prod: Bardenfleth eller kernen?** *Anbefaling: Bardenfleth først, som aftalt 25/12.* De to retter i de samme syv
   funktioner. Går Bardenfleth først, bygges kernen oven på færdig kode. Omvendt kan det lade sig gøre, men Bardenfleths udkast skal så prøves
   helt forfra oven på kernen. Konsekvens af anbefalingen: 7b's flere oplysninger og præsenslisterne venter på den.
2. **Må præsenslisterne tilføje skilsmisser, eller kun gøre opmærksom på dem?** *Anbefaling: kun opmærksom på dem, som specen siger (T4).*
   Kernen kan teknisk begge dele, og 7b bruger det for døde. For listerne sættes `event.divorce` ikke i profilen; redaktøren kan selv
   indtaste en. Konsekvens: nogle skilsmisser i listerne kommer ikke automatisk med.
3. **Hvad skal der ske, når et tillæg ville ændre den titel, læseren ser øverst?** Det kan ske, når en liste giver en person en adelstitel, som
   siden ikke kender i dag. *Anbefaling: et kort i arket.* Redaktøren siger ja eller nej til hver enkelt, og kun de godkendte må ændre
   visningen (`maa_aendre_visning` i trinnet `faktum`, opgave 8). Uden valget stopper hele udgivelsen (`TILLAEG_VISNING_AENDRET`), indtil titlen er
   taget ud. Konsekvens af anbefalingen: lidt flere kort, men ingen titel skifter, uden at nogen har set det.
4. **Hvornår må en udgivelse køre?** *Anbefaling: når ingen redigerer, og højst 60 sekunder.* Gemmer en redaktør imens, venter siden, og efter
   ca. 8 sekunder kan der komme en fejl; så skal der trykkes gem igen. Alternativet er, at udgivelsen kan give op oftere og skal startes igen.

## Det har jeg ikke efterprøvet

- Ingen prøve er kørt, og ingen database er brugt. Alt er læst i koden på main, `bardenfleth` og `b1`.
- Optællingen af redaktørfunktionernes låse er lavet med mønstersøgning i `schema.sql`. Triggernes egne låse og opdateringer af andre rækker er
  kun delvist kortlagt. Opgave 1 skal afgøre det, før opgave 5 bygges.
- At flere autorisationer, batches og `app.change_set_id` kan leve i samme transaktion gennem R-programmet. Prøverne i
  `praesenslister-forundersoegelse/proever/` viser det i ren SQL, uden påstande på kendte personer og med P1a delt.
- At `import_activate` kan køre for en import helt uden nye personer. Koden har ingen fejl for det, men ingen prøve viser det.
- At fortrydelsens forventning er den samme i prøvekørslen og i den endelige kørsel (den må ikke indeholde tidspunkter eller nye id'er).
- At en delt lås på grundlaget og `NOWAIT` på målet er nok for alle fremmednøgler, som INSERT selv låser (fx `source`).
- Datogrammatikken mod bøgernes virkelige datoformer. Den er snævrere end `fact_create_har_sted` (ingen parenteser, ingen tankestreg). Det, der
  ikke passer, bliver kort, så følgen er flere kort og ikke forkerte datoer. 7b's lokale værktøjer kan tælle hvor mange.
- Varigheden på en base i prods størrelse, og om `idle_in_transaction_session_timeout` virker gennem Supabase' pooler.
- At #901's ankertekster passer efter kernens indskud. Reglen i skabelonen er udledt af teksten; `proev_udkast.py --fuld` skal vise det.
- At B1's dækning lader `char_from`/`char_to` stå i gemte autorisationer. Nøglerne står på listen `bogtekst_behold_noegler`, men det er ikke prøvet
  med kernens payload. Nøglerne `date_min` og `date_max` står der ikke og bliver dækket, som ønsket.
- Hvor mange af 7b's 137 personer der har en ægtefællepersona eller gældende familiebinding, så `vielse` kan bruges.
