# L2 og L3 i 7b, PR 1: lokale værktøjer

> **For agentic workers:** REQUIRED SUB-SKILL: `superpowers:subagent-driven-development` eller `superpowers:executing-plans`. Trin har afkrydsningsfelter.

**Mål:** Læs de forslag, bogen allerede har givet, og sig for hvert af dem: kan skrives, er et tvivlsspørgsmål, eller skal ikke skrives, med grund. Så kender vi antallet af kort og nye godser, før databasedelen bygges.
**Design:** [2026-12-26-7b-l2-l3-tillaeg-design.md](../specs/2026-12-26-7b-l2-l3-tillaeg-design.md), især afsnit 4, 5.3, 6.1 og 8. **PR:** nr. 1 i afsnit 11.2.
**Teknik:** Python 3.11 stdlib, pytest, én læsende SQL-fil. **Ingen databaseændring, intet i `schema.sql`, `web/`, `mobile/` eller `packages/`, og ingen skrivning i nogen database ud over testens egen.**

```
udtræk (SQL, læser) → sortering → udsnit → opslag → sammenligning → plan.json + antal
```

## Hvad der er med, og hvad der venter

PR 1 tager kun det, der bygger på tabeller, vi har i dag. **Venter på #883's detaljerede plan:** arket og godkendelsen (hvad den bindes til), kontrolsummen (hvilke rækker den dækker), manifest og payload, skriverne, dækningen i
databasen og alt om låse og frist. PR 1 laver derfor ikke filer, der ligner dem.

**Et fast snit beskytter mod ændringer:** kun opgave 1 kender databasen, og kun opgave 5 kender `plan.json`. Bliver kernen anderledes, ændres et af de to yderled, ikke reglerne imellem.

## Fælles krav

- Repoet er offentligt. Tests bruger kun opdigtede navne, steder og godser (»Prøvegaard«, »Opdigtsen«). Ingen navne, citater eller nøgler fra bogen i kode, tests, commits eller PR.
- Resultatfiler skrives med `write_private_replace` (0600) i en privat mappe uden for repoet (`--mappe`); `check_private_path` afviser en sti inde i et git-træ. Stdout og fejltekster er kun antal, prædikater og koder.
- Bogtekst læses kun af Claude. Codex må se kode og opdigtede data.
- Tvivl bliver et kort. Programmet gætter ikke, og hvert forslag ender i præcis ét udfald.
- Intet slægts- eller udgavenavn i filnavne eller kode. Importens nøgle er et argument.
- Filerne ligger i `.claude/skills/daa-extract/scripts/`, som CI's pytest-trin allerede kører. Et nyt værktøj under `tools/` ville kræve en ændring dér.

**Testkommando** for Python (skift filnavnet; prøvet i denne worktree på en eksisterende testfil):

```bash
uv run --no-project --python 3.11 --with-requirements .claude/skills/daa-extract/requirements-test.txt python -m pytest .claude/skills/daa-extract/scripts/test_faktatillaeg_sorter.py -q -p no:cacheprovider
```

**CI-scriptet** (`ci_lokalt.py`) tager ikke usporede filer med. Kør `git add` på opgavens nye filer først, ellers er kørslen rød af en forkert grund eller grøn uden at have set dem.

## Filer

| Fil (alle nye, undtagen `ci.yml` og `person-fixture.sql`) | Opgave | Ansvar |
|---|---|---|
| `.claude/skills/daa-extract/scripts/faktatillaeg_udtraek.sql` | 1 | Læser forslag og det, databasen har, som ét JSON-dokument |
| `tests/sql/import-kontrol/person-fixture.sql` (**ændres**) | 1 | `pf_post` kan skrive alle arter af forslag og forslag uden persona |
| `tests/sql/import-kontrol/faktatillaeg-opsaet.sql`, `tests/sql/test-faktatillaeg-udtraek.py` | 1 | Opdigtede rækker og test |
| `.github/workflows/ci.yml` | 1 | Fire linjer efter `test-import-udvaelg.py` |
| `.claude/skills/daa-extract/scripts/faktatillaeg_sorter.py` + `test_faktatillaeg_sorter.py` | 2 | Tabellen over prædikater; hvert forslag til L2, L3 eller en grund |
| `.claude/skills/daa-extract/scripts/faktatillaeg_udsnit.py` + `test_faktatillaeg_udsnit.py` | 3 | Rolle, navn, periode, dato og sted som tegnpositioner |
| `.claude/skills/daa-extract/scripts/faktatillaeg_opslag.py` + `test_faktatillaeg_opslag.py` | 4 | Slår gods, organisation og sted op |
| `.claude/skills/daa-extract/scripts/faktatillaeg.py` + `test_faktatillaeg.py` | 5 | Sammenligning, dækning, kommandoen og `plan.json` |

## Formater

Formaterne og listerne ligger fast her, så opgave 1-4 kan bygges samtidig. **Listerne er lukkede:** en værdi uden for dem er en fejl, ikke en ny mulighed. Tegnpositioner er `[fra, til)`, regnet fra 0 i Unicode-tegn, som
`name_from`/`name_to` i `spouse_name`.

### Prædikaterne

Tabellen er data i `faktatillaeg_sorter.py` og står kun dér; opgave 1's SQL får listen »i planen« som variabel. Antallene er fra [målekørslen](7b-l1b/maalekoersel.md) og giver 1.470.

| Prædikat (antal) | `slags` | `leverance` | Dele i udsnittet |
|---|---|---|---|
| `person.title` 30 · `person.byname` 3 · `person.floruit` 31 · `person.decoration` 2 | `titel` · `tilnavn` · `floruit` · `dekoration` | L2 | Ingen: teksten bruges **hel** |
| `person.burial` 8 · `person.baptism` 4 | `begravelse` · `dåb` | L2 | `dato`, `sted` |
| `person.birth` 29 · `person.death` 37 | `fødsel` · `død` | L2, kun når forslaget er **uden binding** (6 i alt); ellers uden for planen | `dato`, `sted` |
| `event.marriage` 49 | `vielse` | L2 | `dato`, `sted`, `aegtefaelle` |
| `person.estate` 50 · `event.acquisition` 12 | `ejerskab` · `erhvervelse` | L3 | `navn`, `sted`, `periode`; `erhvervelse` også `maade` |
| `person.office` 22 · `person.court_office` 19 · `person.rank` 36 · `person.military_service` 20 · `event.appointment` 49 · `event.dismissal` 6 | `embede` · `hofembede` · `grad` · `tjeneste` · `udnaevnelse` · `afsked` | L3 | `rolle`, `navn`, `periode` |
| `person.education` 8 · `person.residence` 7 · `person.occupation` 5 · `event.travel` 4 · `person.name_variant` 4 | `andet` | ingen: `bliver_i_biografien` | |
| `person.ennoblement` 3 · `lineage.adelsnavn` 4 | `andet` | ingen: `indtastet_i_redaktionen` | |
| `person.cause_of_death`, `person.convent_entry`, `event.divorce`, `person.birth_name`, `person.form_of_address`, `person.identity`, `person.name_part`, `person.negation`, `person.uncertainty`, `person.unknown`, `person.publication`: alle 0 | `andet` | ingen: `ikke_bygget`. De tælles, så en ny bog ikke mister dem stille | |
| `person.name` 140 · `relation.child` 44 · `relation.parent` 14 · `relation.marriage` 41 · `mention.place` 374 · `mention.person` 213 · `mention.estate` 87 · `mention.organisation` 34 · `reference.cross_reference` 62 · `lineage.introduction` 18 · `genealogy.generation_header` 1 · `heraldry.blazon` · `heraldry.description` · `image.caption` | `andet` | **uden for planen**, kun talt | |

I planen er dermed 376 forslag plus de 6 om fødsel og død uden binding: **382**.

### `daa-faktatillaeg-udtraek/1` (opgave 1 skriver, opgave 2-5 læser)

```json
{"format": "daa-faktatillaeg-udtraek/1", "import_key": "proeve-l1a", "source_id": -990061, "udeladt_ikke_doed": 0,
 "forslag": [{"noegle": "i-1", "version": 1, "praedikat": "person.estate", "tekst": "Prøvegaard 1700-10", "status": "proposed",
              "person_id": 1, "fra_importen": true, "post": "rk-1", "observationer": ["o-1"], "har_binding": false}],
 "personer": [{"id": 1, "gruppe": [1], "gruppe_doed": true, "kanonisk": true, "staged": false}],
 "fakta": [{"id": 5, "subjekt": ["person", 1], "type": "titel", "konklusion": "afklaret", "sted_id": null,
            "paastande": [{"id": 7, "tekst": "greve", "dato": null, "valgt": true, "kilder": [-990061]}]}],
 "familier": [{"id": 3, "partnere": [{"id": 1, "doed": true, "navn": "Ib Opdigtsen"}, {"id": 2, "doed": true, "navn": "Else Prøvedatter"}]}],
 "forhold": [{"id": 9, "person_id": 1, "maal": ["estate", 4], "rolle": "ejer", "periode": "1700-10", "konklusion": "afklaret", "kilder": [-990061]}],
 "godser": [{"id": 4, "navn": "Prøvegaard", "slags": "gård", "sted": "Opdigt S.", "sammenlagt_i": null}],
 "organisationer": [{"id": 6, "navn": "Prøve Regiment", "slags": "regiment"}],
 "steder": [{"id": 8, "former": ["Prøvekøbing"]}]}
```

Et forholds `konklusion` læses som et faktums (`afklaret`, `omstridt`, `forældet`, `tilbagetrukket` eller `null`). Et udtræk uden feltet afvises (`FAKTATILLAEG_UDTRAEK_UGYLDIGT`) og tages igen; svarene i `udsnit.json` er bundet til forslagets `version` og gælder stadig.

`tekst` er `null`, når programmet ikke må eller behøver læse den: forslag uden for planen, på en person, importen ikke oprettede, uden persona (undtagen `lineage.adelsnavn`), på en person eller gruppe, der ikke er død, og vielser, hvor en partner ikke er død.

**»Død«** i udtrækket (`doed`, `gruppe_doed`) betyder »ikke levende og ikke privat«: `false` er derfor »ikke død eller privat«. `udeladt_ikke_doed` tæller de personer, der er holdt ude af den grund.

**Vielsers tekst** er kun med, når personens gruppe har mindst én registreret partner uden for gruppen, alle sådanne er døde, og de er mindst lige så mange som personens gældende vielsesforslag. Ellers er `tekst` `null`, og opgave 5 afgør
rækken uden tekst, i denne rækkefølge: en partner, der ikke er død → `PARTNER_IKKE_DOED`; ingen familie med to partnere → `ingen_familie_med_begge`; ellers `FLERE_FAMILIER`. Aldrig `skriv`, og teksten savnes ikke som fejl.

### Udsnit (opgave 3)

```json
{"dele": {"navn": [0, 10], "periode": [11, 18]}, "form": null, "aaben": null}
```

- `dele`: kun delnavnene i tabellen for den `slags`. En del, bogen ikke har, udelades.
- `form`: `null` eller `"naevnt"` (»nævnt som«, »var«). Ordet selv er ikke en del.
- `aaben`: `null` eller én af `FLERE_NAVNE`, `EJERFORM`, `FORLENING`, `FLERE_EMBEDER`, `ROLLE_MANGLER`, `FLERE_DATOER`, `REST`. Er den sat, er `dele` tom.

`udsnit.json` er Claudes svar, ét pr. nøgle: til de åbne udsnit og, hvor reglernes udfald skal ændres, til resten. Tre former:

```json
{"i-1": {"version": 1, "hvorfor": "…", "dele": {"navn": [0, 10]}, "form": null, "ejerform": "medejer"},
 "i-2": {"version": 1, "hvorfor": "…", "grund": "samme_som_andet_forslag", "samme_som": "i-1"},
 "i-3": {"version": 2, "hvorfor": "…", "flere": [{"dele": {"navn": [0, 10]}}, {"dele": {"navn": [14, 25]}, "maal": 4}]}}
```

- `version` er forslagets `version`, og `hvorfor` er en ikke-tom begrundelse; begge står på svarets yderste niveau, også ved `flere` og `grund`. Mangler versionen, eller afviger den, stopper kørslen med `FAKTATILLAEG_UDSNIT_FORAELDET`. Planen viser `hvorfor` i rækkens `afgjort`.
- `grund` er `om_en_anden`, `ikke_et_gods`, `intet_embede` (kun embede, hofembede, grad, tjeneste, udnævnelse og afsked), `bliver_i_biografien` eller `samme_som_andet_forslag`. Den sidste, og kun den, har `samme_som`: nøglen på en anden række i samme gruppe,
  der ender som `skriv` eller `findes_i_forvejen` uden kort (ellers `FAKTATILLAEG_UDSNIT_SAMME_SOM`). `ikke_et_gods` kan kun gives til gods (ellers `FAKTATILLAEG_UDSNIT_UGYLDIGT`).
  Målet for `samme_som` skal være i samme familie af slags (ejerskab og erhvervelse; embede, hofembede, grad, tjeneste, udnævnelse og afsked; ellers samme `slags`) og må være en række, sorteringen selv har lukket som `findes_i_forvejen`.
  En grund kan gives til en række, der ellers ville blive skrevet eller være et kort, også til en række, reglerne selv har delt op. En række, der allerede har en grund fra sammenligningen, beholder sin. Et svar til en række, sorteringen har lukket, stopper kørslen
  (`FAKTATILLAEG_UDSNIT_IKKE_AABEN`). En grund lukker heller aldrig en række, hvis tekst er holdt tilbage.
- Et opdelt svar (`dele` eller `flere`) kan også erstatte reglernes egen opdeling. Et ufuldstændigt svar til en delt række er en fejl.
- `laest` (valgfrit) er dele, Claude har læst, men ikke kan klippe ordret ud: `{"periode": "1700", "rolle": "oberst"}` ved »s.å.«/»s.m.«, hvor året står tidligere i bogen, en rolle i ejefald eller flertal, eller `sted` fra bogens overskrift (gods, begravelse,
  dåb, vielse). Kun delnavne for den `slags`, ikke-tom tekst, aldrig samme del i både `dele` og `laest`, og et element under `flere` med `laest` har sin egen `hvorfor`. `floruit` deles ikke op, men må have `laest: {"periode": …}`. Et navn, en rolle og en
  ægtefælle har intet årstal. En rolle i `laest` opfylder kravet om rolle; et godsnavn skal stå i `dele`. Planen sammenligner med den læste værdi, og rækken viser `laest`, så arket kan vise den ved siden af bogens ord.
- `ejerform` (kun gods): `ejer`, `medejer`, `panthaver`, `forpagter` eller `lejer`. Den bliver rollen; uden den er rollen `ejer`. **Siger teksten pant, forlening, leje, forpagtning eller andel** (reglen står som `EJERFORM` eller `FORLENING`, eller ordene findes), **skal hvert sæt have `ejerform`**, ellers `FAKTATILLAEG_UDSNIT_UGYLDIGT`.
- `maal` (gods og embeder, ikke afsked): id'et på et gods eller en organisation i udtrækket, når opslaget ikke selv ramte entydigt. Id'et skal findes; fandt opslaget flere, skal det være et af dem. Et gods må hverken være `ikke_gods` eller sammenlagt, og opslaget må ikke selv have ramt et andet entydigt mål,
  eller have kaldt bogens navn `ikke_gods` (ellers `FAKTATILLAEG_UDSNIT_MAAL`). Modstrid i sted og art prøves også mod det valgte gods.
- `art` (kun gods): `gård`, `byejendom`, `grevskab`, `baroni`, `stamhus`, `landsby` eller `null` (ukendt). Bruges kun, når godset er nyt. **Arten på et nyt gods er `null`, medmindre teksten (grevskab, baroni, stamhus) eller svaret giver den; »gård« gættes aldrig.**
  `landsby` findes endnu ikke i vokabularet `estate_slags` og skal tilføjes eller oversættes, før skriveren bygges.
- I `dele` må en periode eller dato slutte med »)«, når parentesen begynder inde i udsnittet (»1700 (30. maj)«), og et navn må slutte med punktum efter et ordenstal eller en kendt forkortelse (»kong Ib 7.«, »Prøve Dragonreg.«). Opslaget ser bort fra punktummet.
- `flere` er mindst to sæt (kun godser og embeder). Hvert sæt afgøres for sig, men nøglen er stadig én række.
- Et tomt `dele` er kun et svar for begravelse, dåb, fødsel, død og vielse, når teksten ingen tidsangivelse har, eller datoen står i `laest`; ellers er udsnittet stadig åbent. Gods uden `navn` og embede uden `rolle` er også stadig åbne.
- Et opdelt svar til en række, der ikke sammenlignes (sorteringens grund, ikke død, `unresolved`, vielse uden tekst), og et svar til en nøgle uden for planen stopper kørslen.

**Værnene: intet i `udsnit.json` kommer uden om dem.** Rækken bliver stående som kort, når den ellers ville være `GRUPPEMEDLEM_IKKE_DOEDT`, `PARTNER_IKKE_DOED`, `TRUKKET_TILBAGE`, `UDEN_KONKLUSION`, `ANDEN_VAERDI` eller `FLERE_FAKTA`, eller personen er en
kladde eller et alias. Ved en række med åbent udsnit, og ved en grad eller tjeneste uden institution, ses der efter fakta og forhold, der ikke er afklaret. Er reglernes eget udfald et kort (også et, der først opstår mellem forslagene: planen uden svar afgør det), og mangler et sæt i svaret en del, som reglerne har i `dele`, bliver kortet stående (`laest` tæller ikke med; en `grund` kan stadig lukke rækken). Et nyt svar må heller ikke skrive et forhold (eller en
vielse), basen har, på et andet mål (`DELVIS_ENS`). Dobbelt skriv fanges også ved: to ejerformer på samme gods til samme tid, samme år skrevet på to måder, og et valgt `maal`, når personen har forholdet til en anden af opslagets muligheder.

### Opslag (opgave 4)

```json
{"udfald": "et_hit", "ids": [4], "ligner": [], "modstrid": null}
```

- `udfald`: `et_hit`, `flere`, `ingen`, `ikke_gods` (kun gods) eller `relativ` (kun sted).
- **Gå efter `udfald`, aldrig efter antallet af `ids`:** `flere` kan have ét id, `ikke_gods` har ingen, og `ligner` kan være udfyldt ved alle udfald. En `ikke_gods`-række bindes aldrig.
- Et embede uden navn er gyldigt (bogen nævner kun et sted eller intet): opslaget får `navn=None` og slår rollen op.
- `modstrid`: `null`, `"sted"` (begge nævner et sogn eller herred, og de er ikke ens) eller `"art"` (den ene er et grevskab, baroni eller stamhus, og den anden er ikke; en ukendt art i databasen er ingen modstrid).

### `daa-faktatillaeg-plan/1` (opgave 5)

`{"format", "grundlag": {"import_key", "udtraek_sha256", "udsnit_sha256"}, "raekker": […], "nye_godser": […], "nye_organisationer": […], "uden_for_planen": {prædikat: antal}, "navne_uden_binding": antal}`.

En række: `noegle`, `slags`, `leverance` (`L2`, `L3` eller `null`), `udfald`, `kode`, `maal` (`["estate", 4]`, `["family", 3]`, `["person", 1]` eller `null`), `dele`, `laest` (`{}`, når intet er læst), `form`, `findes` (id'et på det faktum eller forhold, der allerede er der, ellers `null`),
`sted_id`, `sted_mangler`, `ejerform` (rollen på et gods, ellers `null`), `valgt_maal` (`true`, når `maal` er Claudes valg), `samme_som` (nøglen, ellers `null`), `afgjort` (svarets `hvorfor`, **kun når svaret er brugt**, ellers `null`), `afvist_af_vaern` og `afvist_begrundelse` (`true` og svarets `hvorfor`, når rækken står, som reglerne eller et værn gav den, trods et svar). `findes` er også sat, når tvillingen kun står i basen.

En nøgle besvaret med `flere` er stadig **én række**. Dens `maal`, `dele`, `laest`, `form`, `findes`, `sted_id` og `ejerform` er `null`, `sted_mangler` er `false`, og den har `delresultater`: en liste i svarets rækkefølge med `udfald`, `kode`, `maal`, `dele`, `laest`,
`form`, `findes`, `sted_id`, `sted_mangler`, `ejerform`, `valgt_maal`, `samme_som`, `afgjort` (sættets egen `hvorfor`, ellers svarets), `afvist_af_vaern` og `afvist_begrundelse`. På selve rækken er `samme_som` `null` og `valgt_maal` `false`; `afgjort` og de to `afvist`-felter samler delresultaternes; er ét delresultat afvist, er rækkens `afgjort` `null`. Rækkens `udfald` og `kode` er det værste delresultats: `kort` før `skriv` før `grund`.

En linje i `nye_godser` har `navn`, `art`, `sted` (`null`, når rækkerne nævner forskellige steder), `ligner`, `noegler` og `delresultater`; i `nye_organisationer` `navn`, `efter_rolle`, `ligner`, `noegler` og `delresultater`. `delresultater` er `{}`, undtagen for en nøgle besvaret med flere sæt: `{"i-1": [1]}` peger på pladsen (fra 0) i rækkens `delresultater`. Gentagelser (`samme_som_andet_forslag`) tæller med i linjen.

| `udfald` | `kode` |
|---|---|
| `skriv` | `NY`, `BEKRAEFTER`, `NYT_GODS`, `NY_ORGANISATION` |
| `kort` | `AABENT_UDSNIT`, `UAFKLARET`, `TRUKKET_TILBAGE`, `UDEN_KONKLUSION`, `ANDEN_VAERDI`, `DELVIS_ENS`, `FLERE_FAKTA`, `TITEL_ELLER_EMBEDE`, `ANDEN_PERIODE`, `AFSKED_ALENE`, `FLERE_FAMILIER`, `AEGTEFAELLE_ANDET_NAVN`, `AEGTEFAELLE_UDEN_NAVN`, `PARTNER_IKKE_DOED`, `GRUPPEMEDLEM_IKKE_DOEDT`, `DATO_MANGLER`, `GODS_FLERE`, `GODS_MODSTRID`, `ORGANISATION_FLERE`, `PERSON_KLADDE_ELLER_ALIAS` |
| `grund` | `findes_i_forvejen`, `samme_som_andet_forslag`, `bliver_i_biografien`, `indtastet_i_redaktionen`, `person_findes_i_forvejen`, `person_ukendt`, `ingen_familie_med_begge`, `ingen_dato_eller_sted`, `om_en_anden`, `ikke_et_gods`, `intet_embede`, `ikke_bygget`, `afvist` |

`intet_embede` står endnu ikke på designets liste til databasen (afsnit 5.3) og skal med, før skriveren bygges.

`ikke_bygget` findes **kun her**, ikke på databasens liste: har en ny bog sådan et forslag, skal kategorien bygges eller afgøres, før bogens tillæg kan udgives. For 7b er tallet 0.

**Regler, koden følger ud over listen i opgave 5** (skærpet efter kontrollen):

- En værdi af kun tegn (»–«, »?«) → `UAFKLARET`.
- `GODS_MODSTRID` på ét mål gør alt, der ville blive skrevet på målet, til samme kort, også på andre personer.
- Skriv på en kladde eller et alias → `PERSON_KLADDE_ELLER_ALIAS`; `tjek_daekning` stopper stadig, hvis et sådant `skriv` slipper igennem.
- Vielse uden navn med et ordenstal i teksten (»2°«, »anden Gang«) → `FLERE_FAMILIER`, også med én familie.
- To kendte steder, der er forskellige → `ANDEN_VAERDI`. Et sted uden opslag giver aldrig et kort.
- Floruit sammenlignes med streg og kors (»1700«, »1700-«, »-1700« og »1700-†« er forskellige), og en begravelse, dåb, fødsel eller død er ikke ens, når kun den ene har streg.
- Blød bindestreg og orddeling ved linjeskift (streg efterfulgt af lille bogstav) fjernes, før der sammenlignes.
- Ved flere fakta vinder ét præcist, afklaret hit fra samme kilde, når det er det eneste præcise.
- Samme rolle og samme periode på et andet mål → `DELVIS_ENS`, mod basen og mellem forslagene, og for alt nyt på det mål.
- Embede med periode og udnævnelse i embedets startår (præcist) → embedet vinder, og udnævnelsen er `samme_som_andet_forslag`. Har embedet kun det samme bare år, vinder den dagfæstede udnævnelse.
- Siger ét forslags `flere` to perioder på samme gods eller embede, er det to ejertider eller embedstider, medmindre perioderne har de samme årstal (så `ANDEN_PERIODE`).
- En grad eller tjeneste uden institution, der har præcis én tvilling med institution i gruppen (i forslagene eller i basen) med samme rolle og samme periode, eller selv ingen periode, er `samme_som_andet_forslag`. Flere tvillinger, eller en tvilling, der selv er et kort, giver stadig kort.
- Nye organisationer, hvis tal er forskellige (»kong Ib 7.« og »kong Ib 4.«, også romertal), er forskellige: de er aldrig kort alene af den grund.
- `ligner` for en ny organisation viser også navne, hvor alle ordene i det ene findes i det andet, med »karakt.« og »virkl.« skrevet ud. Kun visning: det afgør intet.
- Et næsten ens gods mærket `ikke_gods` vises i `ligner`, men afgør intet.
- `tjek_daekning` stopper med `FAKTATILLAEG_DOBBELT_SKRIV`, hvis to `skriv` af gods eller embede har samme gruppe, mål (eller nyt navn), rolle og periode.
- `plan` overskriver en gammel `plan.json` med en ugyldig markering, før den begynder.

Planen er en oversigt over, hvad vi ved. **Den er ikke et manifest og kan ikke skrives i databasen.**

---

## Opgave 1: Udtræk fra databasen

**Model:** `sonnet`, kontrol af SQL'en på `opus` (high). **Parallelt med** 2, 3 og 4. Kun denne opgave rører `ci.yml` og `person-fixture.sql`.

**Genbruges:** rammen fra `udvaelg_fact_create.sql` (`BEGIN READ ONLY`, ét JSON-dokument, `ROLLBACK`), join'ene i `faktaforslag_maal.sql`, `private.import_personer`, `private.assertion_binding_current`, `_samme_som_gruppe` og `place_navneform`.
Forbillede for opsætningen: `tillaeg-opsaet.sql` og `udvaelg-opsaet.sql`.

- [ ] **Udvid `pf_post` i `person-fixture.sql`** (løkken over `interps`). I dag skriver den altid arten `property` og altid en persona, så `event.*`, `mention.*` og `lineage.adelsnavn` ikke kan laves:
  - arten slås op: `(SELECT interpretation_kind FROM private.interpretation_predicate WHERE predicate = v_i->>0)`;
  - et valgfrit fjerde led `"uden_persona"` i `interps` giver `source_persona_id = NULL`: `["lineage.adelsnavn", "af Prøve", null, "uden_persona"]`;
  - værdien skrives som objekt med `raw`, når posten har `form: "objekt"` som i dag, **eller** arten ikke er `property`, for sådan skriver udtrækket hændelser og omtaler;
  - de nuværende kald er uændrede: de bruger kun prædikater af arten `property`.
- [ ] **`faktatillaeg-opsaet.sql`** kører i en kopi af `reimport_legacy_empty_153`, **ikke** af `udvaelg_20g`: `pg_temp`-hjælperne findes kun i den session, der indlæste dem, og `rygrad-fixture.sql` kan ikke indlæses to gange (kilden -990061). I én transaktion:
  `\ir rygrad-fixture.sql`, `\ir hjaelpere.sql`, `\ir person-fixture.sql`, `\ir identitet-fixture.sql`, `\ir fakta-fixture.sql`. Derefter:
  - importen: `pf_scenarie(<nr>, 0, true, <ekstra poster>)` med de prædikater, testen skal bruge, og `fk_personer` for de poster, der skal have en person. En anden import på samme måde. Forslagene skal skrives, mens importens batch er åben, for »fra importen« læses af skrivelisten. Det gør `pf_scenarie`; en direkte indsættelse bagefter gør ikke;
  - en titel, redaktøren accepterer **uden for** importen, med `private.decide_interpretation_core`, som `kn-a` i `udvaelg-opsaet.sql`;
  - offentlige rækker må indsættes direkte: et trukket titelfaktum, et faktum uden konklusion, familier, en vielse, et ejerforhold, et sammenlagt gods, et `ikke_gods`, to organisationer og et sted med to navneformer, hvoraf én har `opslag=false`;
  - `public.faktatillaeg_test(navn, import_key)`, så testen kender nøglerne. Afslut med `COMMIT`.
- [ ] **Testen,** `test-faktatillaeg-udtraek.py`, henter listen over prædikater fra `faktatillaeg_sorter.py`. Indtil opgave 2 er flettet, har testen sin egen korte liste. Den kræver:
  - to kørsler giver samme bytes, alle nøgler i formatet findes, og et forslag fra den anden import er ikke med;
  - `kn-a`: titlen er med én gang, som version 2 og `accepted`, selv om version 2 ikke står på skrivelisten;
  - et `rejected`, et `unresolved` og et `superseded` forslag kommer med deres status. Kun den nyeste version tæller;
  - teksten er den samme, hvad enten værdien er en streng (`person.title`) eller et objekt med `raw` (`person.title` i en post med `form: "objekt"`, og `event.marriage`);
  - `fra_importen` er sand for en person, importen oprettede, og falsk for en, der fandtes. Et forslag uden persona har `person_id: null`;
  - det trukne faktum har `konklusion: "tilbagetrukket"`, og det uden konklusion har `null`;
  - **levende:** en person med `levende` forskellig fra `false` giver ingen tekst, fakta eller forhold, og `udeladt_ikke_doed` stiger med 1. Er et medlem af `samme_som`-gruppen ikke dødt, er `gruppe_doed` falsk, og intet fra gruppen er med. En partner,
    der ikke er død, står med `doed: false` og `navn: null`, og vielsens `tekst` er `null`;
  - **mindst muligt:** søg i hele svaret efter et opdigtet ord fra hver af disse: en omtale, et navneforslag, en person uden for importen og et forhold hos en fremmed. Ingen må findes. `fakta` og `forhold` gælder kun importens personer og deres grupper, og
    familier kun dem, de er partner i;
  - en ukendt importnøgle giver `FAKTATILLAEG_IMPORT_UKENDT`.
- [ ] Kør testen, og se den fejle, fordi SQL-filen mangler.
- [ ] **Skriv `faktatillaeg_udtraek.sql`** med variablerne `import_key` og `i_planen` (prædikater adskilt af komma). Find først nøglerne: skrivelistens id'er → deres `interpretation_key`, i en `MATERIALIZED` liste. Slå derefter den nyeste version op pr. nøgle.
  Viewet `interpretation_current` må ikke læses i sin helhed, for det sorterer alle fortolkninger i databasen.
  `tekst` er værdien selv, når den er en streng, ellers feltet `raw` (samme `CASE` som `value_text` i `faktaforslag_maal.sql`).
- [ ] Føj til `ci.yml` lige efter `test-import-udvaelg.py`:

```bash
# 7b L2/L3: det læsende udtræk til de lokale værktøjer (egen kopi af databasen).
createdb -h localhost -U postgres -T reimport_legacy_empty_153 faktatillaeg
psql -h localhost -U postgres -d faktatillaeg -v ON_ERROR_STOP=1 -f tests/sql/import-kontrol/faktatillaeg-opsaet.sql
PGHOST=localhost PGUSER=postgres PGDATABASE=faktatillaeg python3 tests/sql/test-faktatillaeg-udtraek.py
```

**Accept:** testen er grøn, SQL'en skriver intet, og alle andre tests i CI, der bruger `person-fixture.sql`, er stadig grønne: `test-import-rygrad.sql`, `test-import-fortryd.sql`,
`test-import-vindue-hurtig.sql`, `test-import-rundtur.sh`, de to `test-import-fortryd-to-sessioner*.sh`, `test-import-udvaelg.py` og `test-import-tillaeg.py`.
**Verifikation:** `python3 tools/ci-lokalt/ci_lokalt.py --jobs writer-1939-v50-db,interpretation-proposal-db`. De to jobs kører dem alle. Opgraderingstestene af L1b (`test-import-*-upgrade.sh`) er engangstests, som `tests/ikke-i-ci.txt` har lagt til side; de køres ikke.
**Hvis kernen bliver anderledes:** #883's B7 laver også et udtræk af databasen. Passer det, skiftes SQL-filen ud, og formatet ovenfor beholdes. Opgave 2-5 mærker det ikke.

## Opgave 2: Sortering af forslagene

**Model:** `sonnet`. **Parallelt med** 1, 3 og 4.

`PRAEDIKATER` er tabellen ovenfor som data. `sorter(forslag: list[dict]) -> dict` giver `{"raekker": {nøgle: {"slags", "leverance", "kode"}}, "uden_for_planen": {prædikat: antal}, "navne_uden_binding": antal}`. `kode` er sat, når afgørelsen er truffet her;
ellers er den `null`, og opgave 5 afgør den.

- [ ] **Testen først,** med opdigtede forslag. Reglerne gælder i denne rækkefølge, og den første, der passer, vinder:
  1. et prædikat uden for tabellen stopper med `FAKTATILLAEG_PRAEDIKAT_UKENDT`;
  2. et prædikat uden for planen tælles. Et `person.name` uden binding tælles også i `navne_uden_binding`. Navne er L1b's sag, og PR 1 giver dem intet andet udfald;
  3. fødsel og død med binding tælles som uden for planen. **Enhver anden** kategori med binding får `findes_i_forvejen`;
  4. status `superseded` tælles som uden for planen, `rejected` får `afvist`, og `unresolved` går videre med leverance, så opgave 5 gør den til `UAFKLARET`;
  5. adling og adelsnavn → `indtastet_i_redaktionen`, også når `person_id` er `null`;
  6. ingen person → `person_ukendt`. En person, importen ikke oprettede → `person_findes_i_forvejen`, uanset kategori;
  7. biografiens kategorier → `bliver_i_biografien`, og de ubyggede → `ikke_bygget`;
  8. resten får `slags` og `leverance` fra tabellen og `kode: null`.
- [ ] Prøv, at hvert prædikat i `references/interpretation-predicates.json` står i tabellen præcis én gang, så et nyt prædikat gør testen rød.
- [ ] Se den fejle. Skriv tabellen og funktionen.

**Accept:** hver nøgle ind er enten en række eller talt præcis én gang. En opdigtet liste med tabellens antal, hvor 6 af de 66 fødsler og dødsfald er uden binding, giver 382 rækker og 1.088 uden for planen.
**Verifikation:** testkommandoen med `test_faktatillaeg_sorter.py`.
**Hvis kernen bliver anderledes:** kun navnene på grundene kan ændre sig. De står ét sted som data.

## Opgave 3: Udsnit af bogens ord

**Model:** `sonnet`; kontrol på `opus` (high), for en forkert deling giver et forkert embede. **Parallelt med** 1, 2 og 4.

**Genbruges:** `foreslaa_rolle` i `tools/godser-471/fase2_regler.py`, hentet ved sti som i `fase2.py`. Den er lavet til det, der står i en parentes, så den får **teksten uden navnet**; ellers bliver »Pantegaard« til pant og »Andelsholm« til medeje.
`foreslaa_periode` bruges **ikke**: den sætter en ny periodetekst sammen, og her må perioden kun være bogens egne tegn.

`del_op(slags: str, tekst: str) -> dict` og `tjek_udsnit(slags: str, tekst: str, udsnit: dict) -> None`.

- [ ] **Testen først.** Hver linje er en opdigtet tekst og svaret:
  - **hel tekst:** `titel`, `tilnavn`, `floruit` og `dekoration` giver tom `dele` og `aaben: null`;
  - **ejerskab:** »Prøvegaard 1700-10« → navn, periode. »Prøvegaard ca. 1410-†« → perioden er »ca. 1410-†«. »til Prøvegaard« → navnet er uden »til«. »Prøvegaard, Opdigt S., 1700« → navn, sted, periode. »Prøvegaard og Opdigtsholm 1700« → `FLERE_NAVNE`;
  - **ejerform:** »Prøvegaard i pant 1700«, »medejer af Prøvegaard«, »forpagtede Prøvegaard« og »havde Prøvegaard til leje« → `EJERFORM`. Reglen dækker **selv** de ord, `foreslaa_rolle` ikke kender: »i leje«, »lejet«, »lejer«, »lejede«, »bortforpagtet« og »halvdelen«.
    »Pantegaard 1700« og »Andelsholm 1700« → navn og periode;
  - **sikre former:** »amtmand (-1700-1710-)« → perioden er »-1700-1710-«. Alt andet er åbent, også »virkl.« og »karakt.« foran en rolle: de er en del af rangen;
  - **forlening:** »forlenet med Prøvegaard 1700« og »lensmand på Prøvegaard« → `FORLENING`. Forlening er ikke ejerskab (projektejeren 29/11), men `foreslaa_rolle` svarer »ejer«. Derfor prøves ordene, før den spørges;
  - **erhvervelse:** »købte 1700 Prøvegaard« og »arvede Prøvegaard 1700« → måde (»købte«, »arvede«), periode, navn. »solgte Prøvegaard 1710« → `REST`;
  - **embede, hofembede og grad:** »amtmand i Prøveamt 1700-10« → rolle, navn, periode. »oberst 1700« → rolle, periode. »nævnt som amtmand 1700« → rolle, periode og `form: "naevnt"`. »amtmand og kammerherre 1700« → `FLERE_EMBEDER`;
  - **udnævnelse:** »udnævnt til amtmand i Prøveamt 3. maj 1700« og »blev 1700 oberst« → rolle, navn, periode, uden »udnævnt til« og »blev«;
  - **tjeneste:** »kaptajn ved Prøve Regiment 1700-10« → rolle, navn, periode. »i opdigtet tjeneste 1700« → `ROLLE_MANGLER`;
  - **afsked:** »afsked som oberst 1710« → rolle, periode. »afsked 1710« → `ROLLE_MANGLER`;
  - **dato med sted:** »begr. 3. maj 1700 i Prøvekirke« → dato, sted, hver for sig. »s.st.« bliver delen `sted`; opslaget afgør, at den er relativ;
  - **vielse:** »g. 3. maj 1700 i Prøvekirke m. Else Prøvedatter« → dato, sted, ægtefælle. »Gift 1° m. Else Prøvedatter« → kun ægtefælle. »g. 1700« → kun dato. Halen efter ægtefællens navn (», f. 1680, † 1720, datter af …«) er hendes data; den bruges ikke og giver
    ikke `REST`, og hendes datoer må aldrig blive vielsens. »g. 1700 el. 1701 m. Else Prøvedatter« → `FLERE_DATOER`;
  - alle dele er udsnit af teksten, overlapper ikke og begynder og slutter ikke med mellemrum. Prøv med »æøå« og et kombineret accenttegn foran udsnittet;
  - er der ellers et ord tilbage, reglen ikke kender, er svaret `REST`, aldrig et halvt svar;
  - `tjek_udsnit` afviser positioner uden for teksten, overlap, tom del og et delnavn, tabellen ikke har for den `slags`, med en kode uden tekst.
- [ ] Se den fejle. Skriv reglerne så smalle, at de hellere siger »åben«.

**Accept:** ingen del i `dele` kan indeholde et ord, der ikke står i forslaget; kun `laest` i Claudes svar kan (se Formater), og det vises for sig i rækken. Åbne forslag afgøres af Claude i `udsnit.json`, som går gennem `tjek_udsnit`.
**Verifikation:** testkommandoen med `test_faktatillaeg_udsnit.py`.
**Hvis kernen bliver anderledes:** positionerne følger `spouse_name`, som er i drift. Vil skriveren regne fra bogpostens tekst i stedet, lægges forslagets startposition til i den senere manifestbygger.

## Opgave 4: Opslag af godser, organisationer og steder

**Model:** `sonnet`. **Parallelt med** 1, 2 og 3.

**Genbruges:** `tools/godser-471/forslag.py` ved sti: `parse_navn`, `navn_ens`, `navn_grund`, `fold`, `_naer`, `sted_dele`, `sogne_i_navn` og `IKKE_GODS`. Filen ændres ikke. **`samme_sted` bruges ikke:** den er lavet til at samle stavemåder og siger ja til
»Øster Prøve« og »Vester Prøve« (prøvet). Her er to steder kun ens, når `fold` giver det samme.

Alle tre får **delen fra udsnittet**, aldrig hele forslaget:

- `slaa_gods_op(navn: str, sted: str | None, udtraek: dict) -> dict`
- `slaa_organisation_op(rolle: str, navn: str | None, udtraek: dict) -> dict`
- `slaa_sted_op(sted: str, udtraek: dict) -> dict`

- [ ] **Testen først:**
  - samme navn med andre store bogstaver eller en parentes → `et_hit`; et navn i databasen, der har stedet i en parentes, findes også;
  - et sammenlagt gods giver den overlevende. Kæder prøves ikke: databasen afviser dem (`ESTATE_SAMMENLAGT_KAEDE`);
  - `ikke_gods` → `ikke_gods`. To gårde med samme navn → `flere`, også når bogens sted passer på den ene. Gård og grevskab med samme navn → `flere`;
  - ét hit, hvor bogen siger »Øster Prøve S.« og databasen »Vester Prøve S.« → `modstrid: "sted"`; det samme for Nørre og Sønder. Nævner kun den ene et sted, er det ingen modstrid;
  - bogen skriver »Grevskabet Prøve«, og databasen har kun gården Prøve, eller omvendt → `et_hit` med `modstrid: "art"`. Har databasens gods ingen art, er der ingen modstrid;
  - næsten ens navne → `ingen` og id'et i `ligner`, aldrig `et_hit`;
  - organisation: med `navn` slås kun navnet op, aldrig rollen. Uden `navn` bruges organisationen med rollens navn; findes den ikke → `ingen`. To med samme navn → `flere`;
  - sted: to steder med samme form → `flere`. »s.st.«, »smst.«, »s.m.« og »s.å.« → `relativ`, efter samme mønster som `private.er_relativ_ordlyd`.
- [ ] Se den fejle. Skriv de tre funktioner.

**Accept:** intet opslag vælger mellem to muligheder, og resultatet er det samme, når rækkerne i udtrækket blandes.
**Verifikation:** testkommandoen med `test_faktatillaeg_opslag.py`.
**Hvis kernen bliver anderledes:** uberørt. Reglerne er designets afsnit 8 og 7b's egne; skriveren skal senere kontrollere det valgte id igen.

## Opgave 5: Sammenligning, dækning og kommandoen

**Model:** `sonnet`; kontrol på `opus` (high), for her afgøres dubletterne. **Efter** 1-4.

**Genbruges:** `write_private_replace` og `check_private_path` i `private_io.py`, og `run_import_chain.lokal_kopi_kald` til den eneste databaseforbindelse, som `kort_ark.py` bruger den. Lighedsreglen er en lille kopi af `faktaVaerdierEns` i
`packages/core/src/factEquality.ts` (den kan ikke kaldes fra Python); testen bruger de samme eksempler som `factEquality.test.ts`, så de to ikke glider fra hinanden ubemærket.

**Genbruges ikke:** `bedoem` i `presens_sammenlign.py` og planlæggeren `presens_tillaeg.py` (#883). De sammenligner præsenslister, der følger efter hinanden i tid, så en ny titel er »ændret«, og navne passer på lyd. Her er det samme udgave mod
databasen, hvor en tilbagetrukken oplysning og en manglende konklusion skal ses. #883's B5 skal lave samme sammenligning i databasen, så **reglerne aftales dér**; denne fil er kun forhåndstællingen. Heller ikke `presens_basis.adelstitler`: den kender
hverken »rigsgreve« eller »hertug«.

**Lister i filen:**

- **Én værdi pr. person:** `fødsel`, `død`, `dåb`, `begravelse`, `floruit`. **Én pr. familie:** `vielse`. **Flere:** `titel`, `tilnavn`, `dekoration`, ejerforhold og embeder. `ENKELTVAERDI_TYPER` i `factEquality.ts` bruges ikke, for den mangler floruit og vielse.
- **Adelstitler:** `ADELS_TITLER` i `packages/core/src/adelsTitler.ts` og desuden hertug, hertuginde, fyrste, fyrstinde, prins og prinsesse. Testen læser TS-filen og kræver, at alle dens ord er med.

`laeg_plan(udtraek: dict, udsnit: dict) -> dict` og kommandoen:

```bash
# Læser en lokal kopi. Kræver PGHOST (mappen med den lokale socket, fx /tmp) og PGDATABASE (kopiens navn); et miljø, der peger på Supabase, afvises.
PGHOST=/tmp PGDATABASE=<kopi> python3 .claude/skills/daa-extract/scripts/faktatillaeg.py udtraek --mappe <privat mappe> --import-key <nøgle>   # skriver udtraek.json
python3 .claude/skills/daa-extract/scripts/faktatillaeg.py plan --mappe <privat mappe>   # læser udtraek.json og udsnit.json, hvis den findes; skriver plan.json
```

- [ ] **Testen først,** én opdigtet slægt med mindst ét tilfælde pr. linje:
  - **designets tabel 6.1:** intet af typen → `NY`. Samme oplysning fra samme kilde → `findes_i_forvejen`; fra en anden kilde → `BEKRAEFTER` med id'et i `findes`. Trukket tilbage → `TRUKKET_TILBAGE` og uden konklusion → `UDEN_KONKLUSION`, **også når værdien er den
    samme**. En anden begravelse → `ANDEN_VAERDI`. En anden titel → `NY`. En titel, der er en del af den kendte → `DELVIS_ENS`. To fakta, der kunne passe → `FLERE_FAKTA`. Det gælder også, når oplysningen står på en anden række i `samme_som`-gruppen;
  - **levende:** `gruppe_doed: false` → `GRUPPEMEDLEM_IKKE_DOEDT`. Mangler `tekst` af den grund, er det kortet og ikke en fejl;
  - **dato med sted:** kun delen `dato` sammenlignes med databasens dato. »begr. 3. maj 1700 i Prøvekirke« mod »3/5 1700« → `findes_i_forvejen`; har faktummet intet sted, er `sted_mangler` sand;
  - **fødsel og død bliver aldrig `skriv`:** et dødsforslag uden binding mod redaktørens samme dato → `findes_i_forvejen`, mod en anden dato → `ANDEN_VAERDI`, og uden faktum → `DATO_MANGLER`;
  - **titel eller embede,** sammenlignet på delen `rolle`: titlen »Oberst« mod graden »oberst 1700« → graden skrives, titlen får `samme_som_andet_forslag`. Titlen »greve« mod hofembedet »greve« → omvendt, fordi ordet er en adelstitel. Samme ord på to personer rører
    ikke hinanden. Står graden allerede som titelfaktum i databasen → `TITEL_ELLER_EMBEDE`;
  - **embede og udnævnelse** med samme rolle og navn: har kun den ene en periode, eller er perioderne ens, skrives den med periode, og den anden får `samme_som_andet_forslag`. Har de hver sin → `ANDEN_PERIODE`, medmindre udnævnelsens år præcist er embedets startår: så vinder embedet;
  - **afsked** opretter aldrig et embede. Samme rolle hos personen, og perioden slutter allerede med det år → `samme_som_andet_forslag`; ellers `AFSKED_ALENE`;
  - **gods:** samme gods og rolle med en anden periode → `ANDEN_PERIODE` (to perioder i ét svars `flere` er dog to ejertider); `flere` → `GODS_FLERE`; modstrid → `GODS_MODSTRID`; `ikke_gods` → `ikke_et_gods`; `ingen` → `NYT_GODS` og en linje i `nye_godser` med `ligner`. To forslag til samme ukendte gods → én linje.
    Det samme for organisationer. Rollen er `ejer`; alt andet er allerede et åbent udsnit;
  - **sted:** ét hit → `sted_id`; ellers `null`. Et sted uden opslag er aldrig et kort; er både bogens og basens sted kendt og forskellige → `ANDEN_VAERDI`;
  - **vielse,** i denne rækkefølge: en partner, der ikke er død → `PARTNER_IKKE_DOED`; hverken dato eller sted i teksten → `ingen_dato_eller_sted` (at de er gift, siger familien allerede); ingen familie med to partnere → `ingen_familie_med_begge`. Én familie og samme
    navn → skriv eller sammenlign med vielsen, der er der; **et andet navn end partnerens → `AEGTEFAELLE_ANDET_NAVN`**. Flere familier: kun når præcis én partner har navnet, ellers `FLERE_FAMILIER`. Navne er ens, når navneleddene efter `fold` er de samme, eller det
    enes led alle findes i det andets. Nævner teksten intet navn, og er der én familie, bruges den; har partneren intet navn i databasen → `AEGTEFAELLE_UDEN_NAVN`;
  - **åbent udsnit** → `AABENT_UDSNIT`; `unresolved` → `UAFKLARET`; Claudes `grund` i `udsnit.json` følger med;
  - **dækning:** hver nøgle er præcis én række eller talt uden for planen. Fjern én række i testen, og kræv `FAKTATILLAEG_DAEKNING`. En kode uden for listen stopper;
  - **ingen læk:** `plan` åbner ingen forbindelse. `udtraek` med et falsk `psql`, der fejler med et opdigtet navn i `stderr`, svarer kun `FAKTATILLAEG_PSQL_FEJL`; ugyldig JSON fra `psql` giver `FAKTATILLAEG_UDTRAEK_UGYLDIGT` uden indhold og uden traceback. Hverken
    stdout eller stderr rummer nogen af de opdigtede navne. En sti inde i et git-træ afvises.
- [ ] Se den fejle. Skriv sammenligningen, så dækningen og til sidst kommandoen.
- [ ] Stdout er kun antal: pr. `slags` og udfald, pr. kode, nye godser og organisationer, åbne udsnit pr. kode, uden for planen og navne uden binding.

**Accept:** alle punkter er grønne, og samme udtræk giver samme plan, uanset rækkefølgen i det.
**Verifikation:** testkommandoen med `test_faktatillaeg.py`, derefter `python3 tools/ci-lokalt/ci_lokalt.py --jobs python,writer-1939-v50-db,interpretation-proposal-db`.
**Hvis kernen bliver anderledes:** dette er den mest udsatte opgave. `plan.json` er kun til tal og eftersyn. Den senere manifestbygger oversætter den. Giver B5 andre udfald end 6.1, rettes navnene her; prøvetilfældene gælder stadig, for de er 7b's krav.

## Opgave 6: Tal fra en frisk lokal kopi (ingen kode)

**Udføres af hovedsessionen,** ikke af en subagent. **Efter** 5. Læser kun.

- [ ] Kør `udtraek` og `plan` på en frisk lokal kopi. Notér varigheden; over ét minut undersøges, før noget bygges videre.
- [ ] Kontrollér mod designets afsnit 4: 324 forslag på de 137 + 7 enkelttilfælde + 26 i biografien + 19 på andre personer = 376. **Oveni** kommer de 6 forslag om fødsel og død uden påstand, i alt **382** rækker: 2 på de 137, som ikke må blive til `skriv`, og 4 på andre
  personer. Målingens 49 vielser er 48 på de 137 og 1 udenfor; vielser uden familie er 9 eller 10, færre, hvis nogle af dem heller ikke har dato eller sted.
- [ ] Notér `navne_uden_binding` for sig. De tæller ikke med i de 382 og bliver ikke til noget i L2 eller L3. Er der nogen på en person helt uden navn, er det en fejl i L1b og meldes særskilt.
- [ ] Lad Claude afgøre de åbne udsnit, og kør `plan` igen.
- [ ] Skriv **kun antal** i designets afsnit 13 og PR'en: kort pr. leverance, nye godser og organisationer, steder uden opslag.

**Accept:** højst 25 kort pr. leverance. Er der flere, forbedres reglerne i opgave 3-5, før arket bygges.
**Hvis kernen bliver anderledes:** tallene gælder stadig, for de kommer af bogen og databasen.

---

## Rækkefølge og samtidighed

| Bølge | Opgaver | Filer |
|---|---|---|
| 1 | 1, 2, 3 og 4 samtidig, hver i sin egen worktree (`isolation: "worktree"`, som begynder fra main; planen skal derfor være i main eller med i briefen) | Ingen fil går igen |
| 2 | 5 | Kun egne filer |
| 3 | 6 | Kun designets afsnit 13 |

Agenterne committer ikke; hovedsessionen læser hver ændring, kører testen og laver ét commit pr. opgave. Opgave 1's test skifter til `faktatillaeg_sorter.py`'s liste, når opgave 2 er flettet. Briefs skal nævne: ingen `rm`, ingen adgang til `~/.private`, `.env*`, `tmp/` eller `work_*/`, og ingen database ud over CI-scriptets egen.
Én Codex-runde på hele PR'en (`gpt-6.2-sol`, medium), kun kode og opdigtede data; Opus afvejer fundene.

## Færdig

- [ ] `python` og `writer-1939-v50-db` er grønne lokalt og i CI. `interpretation-proposal-db` er også grøn, for den bruger den ændrede fixture. Antallet af sprungne tests er ikke steget.
- [ ] `git diff --stat origin/main` viser kun filerne i tabellen ovenfor samt dokumenterne.
- [ ] Ingen virkelige navne eller citater i ændringen, og stdout fra opgave 6 er kun tal og koder.
- [ ] PR'en har »mobil: ikke relevant, fordi der kun er lokale værktøjer«. Den kan merges uden at ændre noget for læsere eller redaktører.
