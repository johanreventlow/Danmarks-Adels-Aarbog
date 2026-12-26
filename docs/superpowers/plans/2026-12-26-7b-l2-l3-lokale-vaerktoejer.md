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

| Fil (alle nye, undtagen `ci.yml`) | Opgave | Ansvar |
|---|---|---|
| `.claude/skills/daa-extract/scripts/faktatillaeg_udtraek.sql` | 1 | Læser forslag og det, databasen har, som ét JSON-dokument |
| `tests/sql/import-kontrol/faktatillaeg-opsaet.sql`, `tests/sql/test-faktatillaeg-udtraek.py` | 1 | Opdigtede rækker og test |
| `.github/workflows/ci.yml` | 1 | Fire linjer efter `test-import-udvaelg.py` |
| `.claude/skills/daa-extract/scripts/faktatillaeg_sorter.py` + `test_faktatillaeg_sorter.py` | 2 | Hvert forslag til L2, L3 eller en grund |
| `.claude/skills/daa-extract/scripts/faktatillaeg_udsnit.py` + `test_faktatillaeg_udsnit.py` | 3 | Rolle, navn, periode, dato og sted som tegnpositioner |
| `.claude/skills/daa-extract/scripts/faktatillaeg_opslag.py` + `test_faktatillaeg_opslag.py` | 4 | Slår gods, organisation og sted op |
| `.claude/skills/daa-extract/scripts/faktatillaeg.py` + `test_faktatillaeg.py` | 5 | Sammenligning, dækning, kommandoen og `plan.json` |

## Formater

Formaterne ligger fast her, så opgave 1-4 kan bygges samtidig. Tegnpositioner er `[fra, til)`, regnet fra 0 i Unicode-tegn, som `name_from`/`name_to` i `spouse_name`.

**`daa-faktatillaeg-udtraek/1`** (opgave 1 skriver, opgave 2-5 læser):

```json
{"format": "daa-faktatillaeg-udtraek/1", "import_key": "proeve-l1a", "source_id": -990061, "udeladt_ikke_doed": 0,
 "forslag": [{"noegle": "i-1", "version": 1, "praedikat": "person.estate", "tekst": "Prøvegaard 1700-10", "status": "proposed",
              "person_id": 1, "fra_importen": true, "post": "rk-1", "observationer": ["o-1"], "har_binding": false}],
 "personer": [{"id": 1, "gruppe": [1], "kanonisk": true, "staged": false}],
 "fakta": [{"id": 5, "subjekt": ["person", 1], "type": "titel", "konklusion": "afklaret", "sted_id": null,
            "paastande": [{"id": 7, "tekst": "greve", "dato": null, "valgt": true, "kilder": [-990061]}]}],
 "familier": [{"id": 3, "partnere": [{"id": 1, "doed": true, "navn": "Ib Opdigtsen"}, {"id": 2, "doed": true, "navn": "Else Prøvedatter"}]}],
 "forhold": [{"id": 9, "person_id": 1, "maal": ["estate", 4], "rolle": "ejer", "periode": "1700-10", "kilder": [-990061]}],
 "godser": [{"id": 4, "navn": "Prøvegaard", "slags": "gård", "sted": "Opdigt S.", "sammenlagt_i": null}],
 "organisationer": [{"id": 6, "navn": "Prøve Regiment", "slags": "regiment"}],
 "steder": [{"id": 8, "former": ["Prøvekøbing"]}]}
```

**Udsnit** (opgave 3): `{"dele": {"navn": [0, 10], "periode": [11, 18]}, "rolle_forslag": "ejer", "aaben": null}`. `aaben` er en kode, når teksten ikke kunne deles sikkert.

**Opslag** (opgave 4): `{"udfald": "et_hit" | "flere" | "ingen" | "ikke_gods" | "relativ", "ids": [4], "ligner": [11], "modstrid": null | "sted" | "art"}`.

**`daa-faktatillaeg-plan/1`** (opgave 5): én række pr. forslag: `noegle`, `leverance` (`L2`/`L3`/`ingen`), `udfald` (`skriv`/`kort`/`grund`), `kode`, `maal`, `dele`, `fakta_id` eller `forhold_id`, når noget fandtes. Dertil `nye_godser` og `nye_organisationer`
(forslagenes nøgler samlet pr. navn). Planen er et regneark over, hvad vi ved. **Den er ikke et manifest og kan ikke skrives i databasen.**

---

## Opgave 1: Udtræk fra databasen

**Model:** `sonnet`, kontrol af SQL'en på `opus` (high). **Parallelt med** 2, 3 og 4. Kun denne opgave rører `ci.yml`.

**Genbruges:** rammen fra `udvaelg_fact_create.sql` (`BEGIN READ ONLY`, ét JSON-dokument, `ROLLBACK`), join'ene i `faktaforslag_maal.sql` (forslag, påstand, konklusion, kilder), `private.import_personer`, `private.assertion_binding_current`,
`_samme_som_gruppe`, `place_navneform` og fixturen `udvaelg-opsaet.sql` (importen `kaede`, kilde -990061).

- [ ] **Testen først.** `faktatillaeg-opsaet.sql` lægger opdigtede rækker oven på fixturen og committer: et trukket titelfaktum, et faktum uden konklusion, en vielse, et ejerforhold, et sammenlagt gods, et `ikke_gods`, to organisationer
  og et sted med to navneformer, hvoraf én har `opslag=false`.
  **Forslagene** må ikke indsættes direkte: »fra importen« læses af skrivelisten, som kun importens egen vej fylder. Bygger `kaede` ikke de prædikater, testen skal bruge, laver opsætningen sit eget scenarie med `pf_scenarie` og `interps`, som
  `udvaelg-opsaet.sql` gør. `test-faktatillaeg-udtraek.py` kører SQL'en med `psql` og kræver:
  - to kørsler giver samme bytes, og alle nøgler i formatet findes;
  - forslagene er netop de gældende fra den valgte import; et forslag fra fixturens anden import er ikke med;
  - `fra_importen` er sand for en person, importen oprettede, og falsk for en, der fandtes;
  - det trukne faktum har `konklusion: "tilbagetrukket"`, og det uden konklusion har `null`;
  - en person med `levende` forskellig fra `false` giver ingen forslag, fakta, forhold eller navn, og `udeladt_ikke_doed` stiger med 1. En levende ægtefælle står med `doed: false` og `navn: null`;
  - en ukendt importnøgle giver fejlkoden `FAKTATILLAEG_IMPORT_UKENDT`.
- [ ] Kør testen, og se den fejle, fordi SQL-filen mangler.
- [ ] Skriv `faktatillaeg_udtraek.sql` med variablen `import_key`. Tag forslagenes id'er fra importens skriveliste i en `MATERIALIZED` liste først; et opslag, der læser alle fortolkninger, var årsagen til Ahlefeldts 54 minutter.
- [ ] Føj til `ci.yml` lige efter `test-import-udvaelg.py`: `createdb -T udvaelg_20g faktatillaeg`, opsætningen og testen, med samme værtsnavn og bruger som linjerne ovenfor.

**Accept:** testen er grøn, SQL'en skriver intet, og ingen tekst fra udtrækket står i stdout ved en fejl.
**Verifikation:** `python3 tools/ci-lokalt/ci_lokalt.py --jobs writer-1939-v50-db`
**Hvis kernen bliver anderledes:** #883's B7 laver også et udtræk af databasen. Passer det, skiftes SQL-filen ud, og formatet ovenfor beholdes. Opgave 2-5 mærker det ikke.

## Opgave 2: Sortering af forslagene

**Model:** `sonnet`. **Parallelt med** 1, 3 og 4.

**Genbruges:** `presens_basis.adelstitler` (hvad der er en adelig titel), hentet fra `/daa-presens`' scripts, som `presens_sammenlign.py` henter `private_io` den anden vej.

`sorter(forslag: list[dict]) -> dict[str, dict]` giver pr. nøgle `{"leverance", "slags", "kode"}`.

- [ ] **Testen først,** med opdigtede forslag:
  - hvert prædikat i designets afsnit 4 får den rigtige leverance, og et ukendt prædikat stopper med `FAKTATILLAEG_PRAEDIKAT_UKENDT`;
  - bopæl, uddannelse, erhverv, rejse og navnevariant → `bliver_i_biografien`; adling og adelsnavn → `indtastet_i_redaktionen`; omtaler, L4's kategorier og `relation.*` → uden for planen, men talt;
  - navn, fødsel og død med `har_binding: true` → uden for planen, men talt (skrevet i L1b); uden binding → L2 til sammenligning, så de to dødsforslag i designets 6.2 ikke forsvinder stille;
  - adelsnavn står på en linje og har `person_id: null`; det må ikke ende som en fejl eller på en person;
  - `fra_importen: false` på en person → `person_findes_i_forvejen`, uanset kategori;
  - »greve« som både titel og hofembede på samme person → titlen beholdes, embedet får `samme_som_andet_forslag`; »oberst« som både titel og grad → omvendt; samme ord på to personer rører ikke hinanden.
- [ ] Se den fejle. Skriv tabellen fra prædikat til leverance som data øverst i filen, og derefter funktionen.

**Accept:** hver nøgle ind kommer ud præcis én gang; en opdigtet liste med samme fordeling som designets afsnit 4 giver 376 forslag i planen: 324 til L2 og L3, 7 enkelttilfælde, 26 i biografien og 19 på andre personer.
**Verifikation:** testkommandoen med `test_faktatillaeg_sorter.py`.
**Hvis kernen bliver anderledes:** kun navnene på grundene kan ændre sig. De står ét sted som data.

## Opgave 3: Udsnit af bogens ord

**Model:** `sonnet`; kontrol på `opus` (high), for en forkert deling giver et forkert embede. **Parallelt med** 1, 2 og 4.

**Genbruges:** `foreslaa_rolle` i `tools/godser-471/fase2_regler.py`, hentet ved sti som i `fase2.py`. `foreslaa_periode` bruges **ikke**: den sætter en ny periodetekst sammen, og her må perioden kun være bogens egne tegn.

`del_op(slags: str, tekst: str) -> dict` og `tjek_udsnit(slags: str, tekst: str, udsnit: dict) -> None`.

- [ ] **Testen først:**
  - gods: »Prøvegaard 1700-10« → navn og periode; »Prøvegaard ca. 1410-†« → perioden er »ca. 1410-†«; »Prøvegaard og Opdigtsholm 1700« → åben (`FLERE_NAVNE`); et ord for pant, forpagtning, leje eller medeje → åben (`EJERFORM`);
  - embede: »amtmand i Prøveamt 1700-10« → rolle, navn og periode; »oberst 1700« → rolle og periode uden navn; »nævnt som amtmand 1700« → rollen er »amtmand«, og formen er »nævnt«; to embeder i én sætning → åben (`FLERE_EMBEDER`);
  - dato med sted: »begr. 3. maj 1700 i Prøvekirke« → dato og sted hver for sig; stedet er aldrig en del af datoen; »s.st.« er intet sted;
  - alle dele er udsnit af teksten, overlapper ikke og begynder og slutter ikke med mellemrum. Prøv med »æøå« og et kombineret accenttegn foran udsnittet;
  - bliver der ord tilbage, som reglen ikke kender, er resultatet åbent (`REST`), aldrig et halvt svar;
  - `tjek_udsnit` afviser positioner uden for teksten, overlap, tom del og ukendt delnavn med en kode uden tekst.
- [ ] Se den fejle. Skriv reglerne så smalle, at de hellere siger »åben«.

**Accept:** ingen del kan indeholde et ord, der ikke står i forslaget. Åbne forslag kan afgøres af Claude i en privat fil `udsnit.json` (nøgle → udsnit, med en skreven grund), som går gennem `tjek_udsnit`.
**Verifikation:** testkommandoen med `test_faktatillaeg_udsnit.py`.
**Hvis kernen bliver anderledes:** positionerne følger `spouse_name`, som er i drift. Vil skriveren regne fra bogpostens tekst i stedet, lægges forslagets startposition til i den senere manifestbygger.

## Opgave 4: Opslag af godser, organisationer og steder

**Model:** `sonnet`. **Parallelt med** 1, 2 og 3.

**Genbruges:** `tools/godser-471/forslag.py` ved sti: `parse_navn`, `navn_ens`, `navn_grund`, `fold`, `_naer`, `sted_dele`, `samme_sted`, `IKKE_GODS`. Funktionerne genbruges, som de er; filen ændres ikke.

`slaa_gods_op`, `slaa_organisation_op` og `slaa_sted_op(tekst, udtraek) -> dict`.

- [ ] **Testen først:**
  - samme navn med andre store bogstaver, »til« foran eller en parentes → `et_hit`; et navn i databasen, der har stedet i en parentes, findes også;
  - et sammenlagt gods giver den overlevende, også gennem to led; en ring stopper med `FAKTATILLAEG_SAMMENLAGT_RING`;
  - `ikke_gods` → `ikke_gods`; gods og grevskab med samme navn → `flere`;
  - ét hit, men bogen nævner et andet sogn → `modstrid: "sted"`; nævner kun den ene et sted, er det ingen modstrid;
  - næsten ens navne → `ingen` og id'et i `ligner`, aldrig `et_hit`;
  - organisation med navn → opslag på navnet; uden navn → organisationen med rollens navn; findes den heller ikke → `ingen`;
  - sted: en form med `opslag=false` er ikke med i udtrækket og kan ikke rammes; »s.st.« og »smst.« → `relativ`.
- [ ] Se den fejle. Skriv de tre funktioner.

**Accept:** intet opslag vælger mellem to muligheder, og resultatet er det samme, når rækkerne i udtrækket blandes.
**Verifikation:** testkommandoen med `test_faktatillaeg_opslag.py`.
**Hvis kernen bliver anderledes:** uberørt. Reglerne er designets afsnit 8 og 7b's egne; skriveren skal senere kontrollere det valgte id igen.

## Opgave 5: Sammenligning, dækning og kommandoen

**Model:** `sonnet`; kontrol på `opus` (high), for her afgøres dubletterne. **Efter** 1-4.

**Genbruges:** `private_io.write_private_replace` og `check_private_path`, `lokal_kopi.lokalt_miljoe` og `lokal_kopi_vagt.sql` til den eneste databaseforbindelse. Lighedsreglen er en lille kopi af `faktaVaerdierEns` i `packages/core/src/factEquality.ts`
(den kan ikke kaldes fra Python); testen bruger de samme eksempler som `factEquality.test.ts`, så de to ikke glider fra hinanden ubemærket.

**Genbruges ikke:** `bedoem` i `presens_sammenlign.py` og planlæggeren `presens_tillaeg.py` (#883). De sammenligner præsenslister, der følger efter hinanden i tid, så en ny titel er »ændret«, og navne passer på lyd. Her er det samme udgave mod
databasen, hvor en tilbagetrukken oplysning og en manglende konklusion skal ses. #883's B5 skal lave samme sammenligning i databasen, så **reglerne aftales dér**; denne fil er kun forhåndstællingen.

`laeg_plan(udtraek: dict, udsnit: dict) -> dict` og kommandoen:

```bash
python3 .claude/skills/daa-extract/scripts/faktatillaeg.py udtraek --mappe <privat mappe> --import-key <nøgle>   # læser en lokal kopi, skriver udtraek.json
python3 .claude/skills/daa-extract/scripts/faktatillaeg.py plan --mappe <privat mappe>   # læser udtraek.json og udsnit.json, hvis den findes; skriver plan.json
```

- [ ] **Testen først,** én opdigtet slægt med mindst ét tilfælde pr. række i designets tabel 6.1:
  - intet af typen → `skriv`; samme oplysning fra samme kilde → `findes_i_forvejen`; samme oplysning fra en anden kilde → `skriv` med koden `BEKRAEFTER` og det kendte faktums id;
  - trukket tilbage eller uden konklusion → `kort`, **også når værdien er den samme**;
  - anden begravelse → `kort`; anden titel → `skriv`; en titel, der er en del af den kendte → `kort`; to fakta, der kunne passe → `kort`;
  - det tæller også, når oplysningen står på en anden række i personens `samme_som`-gruppe;
  - graden står allerede som titel → `kort`; samme gods med en anden periode → `kort`; et embede og dets udnævnelse med samme ord i samme observation → én `skriv` og én `samme_som_andet_forslag`;
  - vielse: én familie med to døde partnere → `skriv`; ingen → `ingen_familie_med_begge`; to familier → parret på ægtefællens navn i teksten, ellers `kort`; en partner, der ikke er død → `kort` (`PARTNER_IKKE_DOED`);
  - et åbent udsnit → `kort`; et ukendt gods → `skriv` og en linje i `nye_godser`; to forslag til samme ukendte gods → én linje;
  - **dækning:** forslag ind = rækker ud, hver nøgle præcis én gang. Fjern én række i testen, og kræv `FAKTATILLAEG_DAEKNING`;
  - `plan` åbner ingen forbindelse. `udtraek` afviser et miljø, der peger på Supabase, og en sti, der ikke er privat. Stdout rummer ingen af de opdigtede navne.
- [ ] Se den fejle. Skriv sammenligningen, så dækningen og til sidst kommandoen.
- [ ] Stdout er kun antal: pr. kategori og udfald, pr. kode, nye godser og organisationer, og åbne udsnit pr. grund.

**Accept:** alle punkter er grønne, og samme udtræk giver samme plan, uanset rækkefølgen i det.
**Verifikation:** testkommandoen med `test_faktatillaeg.py`, derefter `python3 tools/ci-lokalt/ci_lokalt.py --jobs python,writer-1939-v50-db`.
**Hvis kernen bliver anderledes:** dette er den mest udsatte opgave. `plan.json` er kun til tal og eftersyn. Den senere manifestbygger oversætter den. Giver B5 andre udfald end 6.1, rettes navnene her; prøvetilfældene gælder stadig, for de er 7b's krav.

## Opgave 6: Tal fra en frisk lokal kopi (ingen kode)

**Udføres af hovedsessionen,** ikke af en subagent. **Efter** 5. Læser kun.

- [ ] Kør `udtraek` og `plan` på en frisk lokal kopi. Notér varigheden; over ét minut undersøges, før noget bygges videre.
- [ ] Kontrollér mod designets afsnit 4: 324 forslag på de 137, 7 enkelttilfælde, 26 i biografien og 19 på andre personer, i alt 376. **Dertil** 6 dødsforslag uden påstand, som tælles for sig: 2 på de 137, der ikke må blive til `skriv`, og 4 på andre personer.
  Målingens 49 vielser er 48 på de 137 og 1 udenfor, og den ene kan ligge i enhver af målingens grupper. Vielser uden familie er derfor 9 eller 10.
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

Agenterne committer ikke; hovedsessionen læser hver ændring, kører testen og laver ét commit pr. opgave. Briefs skal nævne: ingen `rm`, ingen adgang til `~/.private`, `.env*`, `tmp/` eller `work_*/`, og ingen database ud over CI-scriptets egen.
Én Codex-runde på hele PR'en (`gpt-6.2-sol`, medium), kun kode og opdigtede data; Opus afvejer fundene.

## Færdig

- [ ] `python` og `writer-1939-v50-db` er grønne lokalt og i CI. Antallet af sprungne tests er ikke steget.
- [ ] `git diff --stat origin/main` viser kun filerne i tabellen ovenfor samt dokumenterne.
- [ ] Ingen virkelige navne eller citater i ændringen, og stdout fra opgave 6 er kun tal og koder.
- [ ] PR'en har »mobil: ikke relevant, fordi der kun er lokale værktøjer«. Den kan merges uden at ændre noget for læsere eller redaktører.
