# Sletning af bogens tekst fra en præsensliste: byggeplan (B1)

> **For agentic workers:** REQUIRED SUB-SKILL: `superpowers:subagent-driven-development` eller `superpowers:executing-plans`. Trin har afkrydsningsfelter.

**Mål:** Når en person slettes helt, dækkes bogens tekst om personen fra en præsensliste alle steder i databasen, og den kommer ikke ind igen.
**Design:** [sletning-af-bogtekst-design.md](../specs/2026-12-25-sletning-af-bogtekst-design.md). Læs det først; afsnitsnumre nedenfor henviser til det. **Sag:** #883, opgave B1 i [tillægsplanen](2026-12-25-praesenslister-tillaeg.md).
**Arkitektur:** Ét register siger for hver tekst- og JSON-kolonne, om den dækkes. En planfunktion finder rækker og tegnpositioner, én funktion udfører dækningen, og de eksisterende værn slipper kun en ændring igennem,
der er en ren dækning. Personsletningen kalder planen i forhåndsvisningen og udførelsen til sidst i samme transaktion.
**Teknik:** PL/pgSQL, bash-testkørsler mod lokale engangsbaser, Python 3 stdlib + pytest, React/vitest.

## Hvornår

| Del | Opgaver | Må begynde | PR |
|---|---|---|---|
| Lokalt | 1-2 | Nu | Kun værktøjer; Claude må flette ved grøn CI og gennemgang uden åbne fund |
| Database | 3-10 | Når 7b's første import er kørt i prod (`docs/database-historik.md`) | **[MERGE IKKE – prod-DDL først]**; kladde til projektejeren |
| Web | 11 | Efter opgave 8 | I samme PR som databasen; virker også mod en base uden ændringen |
| Prod | 12 | Projektejerens særskilte ja | – |

## Fælles krav

- Kun opdigtede personer i tests. Ingen navne, datoer eller steder fra listerne i kode, commits, PR'er eller udskrift. Udskrift er antal, id'er, tabelnavne og fejlkoder.
- Dækningstegnet er `█` (U+2588). Dækket tekst har samme antal tegn; hvert tegn i det dækkede stykke erstattes, også mellemrum.
- DELETE og TRUNCATE på bogens lag er uændret forbudt. `private.person_purge_tilladte_tabeller()` og `private.person_purge_tilladt(text,jsonb)` ændres ikke.
- Kun kilder i `private.bogtekst_sletbar` berøres. Er kilden ikke mærket, er alt som før, og 7b's tests og testvektorer er uændrede.
- `public.red_slet_person_helt(bigint,text)` og `public.red_slet_person_helt_preview(bigint)` beholder deres signaturer.
- Nye funktioner: `SECURITY DEFINER SET search_path=pg_catalog,public,private`, `REVOKE ALL … FROM PUBLIC,anon,authenticated,service_role`. Kun de nye `red_*` får `GRANT EXECUTE … TO authenticated`.
- Nye tabeller klassificeres i `private.creation_import_tabelklasse()`, får `trg_creation_import` og `trg_creation_import_truncate` og står i `private.person_purge_undtagelser()`.
- Steder i koden findes ved **funktions- og bloknavn**, aldrig linjenummer: 7b og PR 901 flytter linjerne.
- **Positioner** er nulbaserede, til er eksklusiv, og de er altid relative til den kolonne, der dækkes (`char_from` i databasen er derimod positioner i hele gengivelsen og skal regnes om).
- Hver opgave retter selv de faste kontrolsummer og mønstre i `db-verify.sql`, den bryder (`reject_evidence_mutation`, `person_purge_undtagelser`, `creation_import_tabelklasse`, `red_slet_person_helt`, `person_purge_preview_fra_plan`, `PURGE_LOCK_ORDER` m.fl.), så alle suiter er grønne efter hver opgave.
- Fejlkoder: `BOGTEKST_DAEKKET`, `BOGTEKST_IKKE_SLETBAR`, `BOGTEKST_IKKE_REN_DAEKNING`, `BOGTEKST_PREVIEW_AENDRET`, `BOGTEKST_BUNDET`, `BOGTEKST_IMPORT_AABEN`, `BOGTEKST_REST`, `BOGTEKST_FUND_UKENDT`.

## Særligt at holde øje med

1. **Samme person i flere lister** (op til seks): alle mærkede lister dækkes i ét kald (opgave 7).
2. **Sammensatte tegn og linjeskift** i teksten (`é` som to tegn, æ/ø/å, `\n`): længden er den samme, og naboens stykke rykkes ikke (opgave 4).
3. **To slettede i samme post,** en ad gangen: den anden sletning møder en post, der allerede er delvist dækket, og går igennem (opgave 7).
4. **Den slettede har samme fornavn som en, der bliver:** kun det rigtige stykke dækkes, og den anden kommer på kontrollisten, ikke under sorte felter (opgave 7).
5. **Afbrudt sletning** (tidsgrænse, baglås): intet er dækket, og ingen tilladelse er tilbage (opgave 8 og 9).

## Filer

| Fil | Ansvar |
|---|---|
| `.claude/skills/daa-presens/scripts/presens_udelad.py` (ny) | Læser `udelad.json` og fjerner poster, personer og stykker fra en eksport |
| `.claude/skills/daa-presens/scripts/presens_spor.py` (ny) | Viser, hvilke lokale filer der bærer en slettet persons spor |
| `schema.sql` | Alle databaseobjekter (source of truth) |
| `db-migrations.sql` | Én ny blok sidst: `-- BEGIN bogtekst-sletning` … `-- END bogtekst-sletning` |
| `db-rls.sql`, `db-verify.sql` | Allow-liste for de to `red_*`; verify-enheden `bogtekst-sletning` |
| `tests/sql/fixtures/bogtekst.sql` (ny) | Den opdigtede liste, bygget gennem de rigtige skrivere |
| `tests/sql/test-bogtekst.sh` + `test-bogtekst.sql` (nye) | Grupper efter mønsteret i `test-person-purge.sh` og `test-import-fortryd.sql` (`-v gruppe=…`) |
| `tests/sql/test-bogtekst-samtidig.sh`, `test-bogtekst-upgrade.sh` (nye) | To sessioner; opgradering fra prods commit |
| `web/src/data/personPurge.ts`, `web/src/components/SletHeltDialog.tsx` | Forhåndsvisningens nye del |

---

## Lokale opgaver (må begynde nu)

### Opgave 1: »Udelad« i eksport og planlægger

Eksporten bestemmer, hvem der er med; `poster.json` ændres ikke.

**Filer:** ny `presens_udelad.py` + `test_presens_udelad.py`; ændrer `presens_eksport.py`, `presens_basis.py`, `presens_tillaeg.py`, `presens_tillaeg_ark.py`, `SKILL.md`.

**Giver:**
- `udelad.json`, format `daa-presens-udelad/1`: `{format, udgave, tekst_sha256, poster: [record_key], personer: [noegle], stykker: {record_key: [[fra, til]]}, daekkede: {record_key: [[fra, til]]}}`. Positioner er i eksportens tekst (efter `[bopæl udeladt]`), til er eksklusiv.
- `udelad(ud: dict, valg: dict) -> dict` i `presens_udelad.py`, kaldt i `presens_eksport.main` med `--udelad` **efter** `eksport()` og dens `_kontrol`. `stykker` bliver til `[udeladt]`; `daekkede` bliver til `█` med samme længde. Resultatet får `udeladt: {poster, personer, valgte, foer_sha256}`,
  hvor `foer_sha256` er `kontrolsum` af eksporten før. Uden `--udelad` er eksporten byte for byte som i dag.
- Rettet efter kodereviewet: det fulde navn, en fuld dato i den post, personen stod i, og et stykke, der kun tager en værdi halvt med, standser altid. Kun det fulde navn kan godkendes, og kun som en navnebrors (`--navnebror`). Alt andet ses efter (`--set-efter`). Står den slettede også i en andens post, standser planen med `UDELADT_ANDEN_NODE`. Reglerne står i skill-filen.
- `find_stykker(ud: dict, noegle: str) -> dict[str, list]`, også som `presens_udelad.py <eksport> --find <noegle>`: finder personens `trykt`-værdier i posten. Står en værdi ikke netop én gang, standser den med `UDELAD_FLERTYDIG`, og stykket sættes i hånden ud fra bogen.
- `presens_tillaeg.laes_noder` kræver, at postlisten er eksportens plus `udeladt.poster`, og fjerner udeladte noder og alle henvisninger til dem (`foraelder`, også den, søskende får gennem overhovedet, `overhoved`, `partner_til`, `vielser[].partner`). `kontrol_bopael` parrer på `record_key` i stedet for med `zip`.
- `svar_sum(eksport) -> str`: `udeladt.foer_sha256`, ellers `kontrolsum(eksport)`. `svar.json` bindes til den i `main` og `laes_svar`, så de andre svar overlever, at en person udelades. Planen får feltet `svar_sum`, så arket kan skrive det i `svar.json`. Planens `eksport_sha256` er `kontrolsum` af netop den eksport, planen er lavet af (efter `udelad`), så `passer_til` er uændret.
- `basis["slettede"]: [{kendt, rolle, udgave}]`, `rolle` ∈ `barn|ægtefælle|forælder` set fra den kendte. Mangler feltet, er det `[]`; formatnavnet er uændret.
- Kortet `TIDLIGERE_SLETTET`, valg `["ny","udelad"]`. `udelad` er som `kobling` intet svar: `laes_svar` giver nøglerne som en tredje værdi `(svar, samme, udelad)`, arket skriver dem i `udelad.json`, eksporten køres igen, og kortet findes ikke længere. `_spoerg` tager `udelad` fra de gyldige svar, som den gør med `kobling`.
  `UDEN_BAAND` får også valget `udelad`. En udeladt person må **aldrig** komme i `fravalgte`, for dér gemmes bogens oplysninger.

- [ ] **Trin 1: Skriv testene** (opdigtet slægt fra de eksisterende tests):

```python
def test_posten_og_dens_relationer_er_vaek():
    ud = udelad(eksport_af(LISTE), {**TOM, "poster": ["2099-01#002"]})
    assert "2099-01#002" not in {p["record_key"] for p in ud["poster"]}
    assert not [r for r in ud["relationer"] if "2099-01#002" in (r["fra"], r["til"])]
    assert "Annine" not in json.dumps(ud, ensure_ascii=False)

def test_omtale_i_andens_post_fjernes_og_posten_bliver():
    ud = udelad(eksport_af(LISTE), {**TOM, "personer": ["2099-01#001/v1"], "stykker": {"2099-01#001": [STYKKE]}})
    assert "[udeladt]" in post(ud, "2099-01#001")["tekst"]
    assert [q["noegle"] for q in post(ud, "2099-01#001")["personer"]] == ["2099-01#001"]

def test_person_hvis_ord_staar_tilbage_standser():      # stykket er for kort
    with pytest.raises(EksportFejl, match="UDELADT_STAAR_STADIG"): ...

@pytest.mark.parametrize("valg,kode", [(UKENDT_NOEGLE, "UDELAD_UKENDT"), (STYKKE_UDENFOR, "UDELAD_STYKKE"),
                                       (PERSON_UDEN_STYKKE, "UDELAD_MANGLER_STYKKE"), (ANDEN_UDGAVE, "UDELAD_UDGAVE")])
def test_ugyldigt_valg_standser(valg, kode): ...

def test_daekkede_stykker_har_samme_laengde(): ...      # også med "é" som to tegn og \n i stykket

def test_flertydigt_stykke_standser(): ...             # fornavnet står to gange i posten → UDELAD_FLERTYDIG

def test_hele_vejen_er_personen_vaek():                 # eksport → plan → ark → næste basis
    for led in (plan, ark_html, naeste_basis(...)):     # hverken nøgle, navn, dato eller bopæl; heller ikke i fravalgte
        assert not spor_af("2099-01#002", led)

def test_andre_svar_overlever_og_bopael_vaernes_stadig(): ...   # udelad den FØRSTE post, så en forskudt parring ville vise sig

def test_ny_i_samme_rolle_giver_kort_og_andre_goer_ikke(): ...
    # basis["slettede"]=[{"kendt": MOR, "rolle": "barn", "udgave": "2098"}]: nyt barn af MOR → kort TIDLIGERE_SLETTET;
    # ny ægtefælle til MOR → intet kort; uden feltet er planen byte for byte som før
```

- [ ] **Trin 2:** `python3 -m pytest .claude/skills/daa-presens/scripts/test_presens_udelad.py -q` fejler med `ModuleNotFoundError`.
- [ ] **Trin 3: Byg.** Stykker lægges på bagfra, så positionerne holder. `UDELADT_STAAR_STADIG` prøver de udeladte personers `trykt` og `vaerdi` mod **hele** den nye eksport, også andre poster, relationer, trykfejl og rettelser. Det er en liste til gennemsyn, ikke kun en afvisning: et fælles fornavn eller årstal hos en anden er lovligt og godkendes med `--set-efter <record_key>`,
  mens det fulde navn altid standser. `efterproev(foer: dict, ud, fil: Path)` er samme prøve som selvstændig kommando til det færdige manifest. `udelad.json` med en anden `tekst_sha256` afvises, for så er positionerne forældede.
- [ ] **Trin 4:** `python3 -m pytest .claude/skills/daa-presens/scripts -q` er grøn, og de eksisterende tests er uændrede.
- [ ] **Trin 5: Commit** `feat(genimport): en slettet person kan holdes ude af næste præsensliste (#883)`.

### Opgave 2: Find sporene på computeren

**Filer:** ny `presens_spor.py` + test; afsnit i `SKILL.md`.

**Giver:** `presens_spor.py <arbejdsmappe> [<basisfil> …] --noegle <record_key> …` → én linje pr. fil: relativ sti og `navn`, `noegle` eller `side`. Læser kun.

- [ ] **Trin 1: Test** i en midlertidig mappe med samme opbygning som `work_praesensliste_*` (`<udgave>/poster.json`, `verificeret.txt`, `abbyy/s*.txt`, `laesning/`, `sider/`, `importklar.json`, `tillaeg.json`, `svar.json`, `kobling.json`, `udelad.json`, `sammenligning*.json`, `tillaeg-ark.html`, `laes/`, `ark.html`) og en basisfil uden for mappen: en fil med navnet, en med nøglen og sidens
  billeder findes; en anden persons fil findes ikke; hverken navn eller tekst står i udskriften; filernes sum er ens før og efter.
- [ ] **Trin 2: Byg.** `side` er alle filer for postens `pdfside`: scannede læsninger kan have stavet navnet anderledes, så navnet alene er ikke nok.
- [ ] **Trin 3: `SKILL.md`:** efter en sletning køres værktøjet, og projektejeren sletter listens mappe, når listen er importeret og dens fortrydelse lukket. Bogen kan læses igen med `udelad.json`. Værktøjet sletter aldrig selv.
- [ ] **Trin 4:** hele skillens tests er grønne. **Commit** `feat(genimport): vis de lokale filer med spor af en slettet person (#883)`.

---

## Databaseopgaver (efter 7b's første import)

**Rettet efter opgave 3** ([fakta og tid](../../evidensbaseret-genimport/praesenslister-forundersoegelse/bogtekst/README.md)): postens tekst ligger to steder i `reimport_event.payload`, `verbatim_text` og `narrative.text`, og begge
dækkes. Registret skal have en handling for alle 451 kolonner i `kolonner.tsv`, også dem, designets afsnit 3 ikke nævner; `reimport_writer_profile.writer_config` og `creation_import.profiles` er `bliver`, fordi en CHECK binder dem til
deres kontrolsum. En dækning afvises også, når personen kun er **nævnt** i en post i en færdig, ikke aktiveret batch: aktiveringen ville skrive teksten ud bagefter.

### Opgave 3: Fakta og tid, før noget bygges

Ingen ændring af skemaet. Giver tre filer i `docs/evidensbaseret-genimport/praesenslister-forundersoegelse/bogtekst/`, som resten bygger på.

- [ ] **Trin 1:** Bekræft adgangskravet, og at disse findes med uændret signatur: `private.reject_evidence_mutation()`, `private.reject_reimport_writer_mutation()`, `private.person_purge_inventar()`, `private.person_purge_kandidatkolonner()`,
  `private.person_purge_laasemaengder(bigint)`, `private.person_purge_preview_fra_plan(bigint,jsonb)`, `private.ensure_reimport_source_evidence(uuid,text,jsonb)`, `public.red_authorize_reimport(…)`, `private.navn_i_log_navne(bigint)`,
  `private.navn_i_log_traef(text,text[])`. Er PR 901 flettet, så læs dens ændringer af de samme funktioner først.
- [ ] **Trin 2:** Byg skabelonbasen som i `test-person-purge.sh`, og skriv af kataloget (ikke af `grep`: triggerne oprettes i løkker):
  - `triggere.tsv`: for hver tabel i designets afsnit 3 alle triggere (`pg_trigger`) med funktion, tidspunkt og hændelse, og gruppen: **de to værn**, **andet værn** (fx `reject_reimport_case_event_mutation`, `validate_source_persona_identity_state`) eller **intet værn** (fx `creation_import_disposition`, `reimport_batch`).
  - `kolonner.tsv`: alle kolonner i `public` og `private` med en teksttype, `json`, `jsonb` eller `bytea`, og arrays af dem, læst direkte i `pg_attribute`. (`person_purge_kandidatkolonner()` tager ikke alle typer.)
  - `laesere.tsv`: alle funktioner i `pg_proc`, hvis `prosrc` nævner `payload`, `authorized_elements`, `verbatim_text`, `decision_evidence` eller `interpretation.value`, med mærke for dem, der *sammenligner* gemt tekst med en anden tekst.
- [ ] **Trin 3: Tidsprøven.** På en engangsbase: en opdigtet liste på 100 poster og 250 personer gennem de rigtige skrivere, hele listen i én godkendelse. Mål en grov dækning af én person med ti berørte poster (rå `UPDATE` med triggerne
  slået fra) oven på en personsletning. **Grænse: 5 sekunder i alt, koldt,** mod rollens 8. Overskrides den, så stop og ret designet: dækningen må da køre som et særskilt andet skridt, der er begyndt, før profilen slettes.
- [ ] **Trin 4: Commit** `docs(genimport): kortlæg steder, triggere og læsere af bogens tekst (#883)`.

### Opgave 4: Registret, mærket og selve dækningen

**Filer:** `schema.sql` (ny sektion efter personsletningen), `tests/sql/test-bogtekst.sh`, `test-bogtekst.sql`, `fixtures/bogtekst.sql`.

**Giver:**

```sql
CREATE TABLE private.bogtekst_sletbar (source_id bigint PRIMARY KEY REFERENCES public.source(id), grund text NOT NULL CHECK (btrim(grund)<>''), oprettet_at timestamptz NOT NULL DEFAULT clock_timestamp());
CREATE TABLE private.bogtekst_tilladelse (xid xid8, backend_pid int, tabel text, pk jsonb, PRIMARY KEY (xid,backend_pid,tabel,pk));
private.bogtekst_steder() RETURNS TABLE(tabel text, kolonne text, handling text, begrundelse text)   -- handling: daek_tekst | daek_json | slettes | bliver
private.bogtekst_behold_noegler() RETURNS TABLE(noegle text, form text)                              -- form: uuid | heltal | fast_ord | postnoegle | dato_tid
private.bogtekst_daek(p_tekst text, p_fra int, p_til int) RETURNS text                                -- nulbaseret, til eksklusiv; NULL,NULL = det hele
private.bogtekst_daek_json(p_v jsonb, p_kun_tekst boolean) RETURNS jsonb                              -- true: kun postens tekst: strenge under verbatim_text og under narrative.text
private.bogtekst_er_daekning(p_gl text, p_ny text) RETURNS boolean
private.bogtekst_er_daekning_json(p_gl jsonb, p_ny jsonb) RETURNS boolean
```

`bogtekst_sletbar` får `reject_evidence_mutation` på UPDATE, DELETE og TRUNCATE og klassen `aldrig`; `bogtekst_tilladelse` får klassen `midlertidig` (forbillede: `private.creation_import_slettetilladelse`).

- [ ] **Trin 1: Fixturen.** Forælder F med hustru K og børnene A og B; A er gift med M og har barnet C. Egne poster for F, A og B; A er nævnt i F's post, M og C kun i A's. Særlige ord, der kun findes ét sted, fx `Zaxaria` (A), `Zmogens` (M), `Zcelia` (C).
  B har samme andet fornavn som A. F, K og B har også egne særlige ord. En overskrift nævner A. To mærkede lister og én umærket stamtavle med samme personer. Teksten har `é` som to tegn og linjeskift. Fixturen går gennem godkendelse, kildetekst, klausuler, fortolkninger, identitet og udgivelse, **og** gennem
  tekstrettelse, genåbning af en relation, rettet ægteskabsnummer, kontrolkørsel og én fortrudt import.
- [ ] **Trin 2: Tests** (gruppe `register` og `daek`):

```sql
-- register_daekker_katalog: ingen række i kolonner.tsv's forespørgsel mangler i bogtekst_steder(), og ingen handling er NULL
-- register_ny_kolonne: ALTER TABLE private.source_mention ADD COLUMN tmp_t text  →  netop {private.source_mention.tmp_t} mangler
ASSERT private.bogtekst_daek(U&'Ab e\0301\000Ac',3,6) = 'Ab ███c';   -- e + accent + linjeskift er tre tegn
ASSERT private.bogtekst_daek('abc',NULL,NULL) = '███';
ASSERT private.bogtekst_er_daekning('abc','a█c');  ASSERT NOT private.bogtekst_er_daekning('abc','abd');
ASSERT NOT private.bogtekst_er_daekning('abc','██');  ASSERT NOT private.bogtekst_er_daekning('a█c','abc');   -- kan ikke afdækkes
ASSERT private.bogtekst_daek_json('{"predicate":"name.full","value":{"text":"Zax","year":1950,"ok":true}}',false)
     = '{"predicate":"name.full","value":{"text":"███","year":null,"ok":null}}';
ASSERT private.bogtekst_daek_json('{"predicate":"Zax er her"}',false) = '{"predicate":"██████████"}';        -- tilladt nøgle, men ikke et fast ord
ASSERT private.bogtekst_daek_json('{"a":1,"verbatim_text":"Zax"}',true) = '{"a":1,"verbatim_text":"███"}';
ASSERT private.bogtekst_daek_json('{"narrative":{"text":"Zax","slags":"bio"},"name":{"text":"Bo"}}',true)
     = '{"narrative":{"text":"███","slags":"bio"},"name":{"text":"Bo"}}';                                    -- aktiveringen skriver narrative.text ud
```

- [ ] **Trin 3:** `bash tests/sql/test-bogtekst.sh bt register daek` fejler med `function private.bogtekst_steder() does not exist`.
- [ ] **Trin 4: Byg.** Registret udfyldes række for række fra `kolonner.tsv`; `slettes` kræver, at personsletningens inventar sletter rækken, `bliver` kræver en begrundelse. Et fast ord er en værdi i en CHECK-liste, `private.interpretation_predicate`
  eller vocab, ikke »ser ud som et ord«. Kontrolsumskolonner er `bliver` (designets afsnit 7).
- [ ] **Trin 5:** Testene er grønne; `bash tests/sql/test-person-purge.sh pp` er grøn (den nye kolonne- og tabelvagt). **Commit** `feat(db): register og dækning af bogens tekst (#883)`.

### Opgave 5: Værnet mod andet end dækning

**Bruger:** opgave 4. **Giver:** `private.bogtekst_kilde(p_tabel text, p_raekke jsonb) RETURNS bigint`; `private.bogtekst_daekning_tilladt(p_tabel text, p_gl jsonb, p_ny jsonb) RETURNS boolean`; triggeren `trg_reimport_authorization_tekst`.

- [ ] **Trin 1: Tests** (gruppe `vaern`), hver på alle tabeller i `triggere.tsv` med en `daek_*`-kolonne og et værn (de to værn eller et andet):
  uden tilladelsesrække afvises · en anden transaktions tilladelse afvises · umærket kilde afvises · ét bogstav ændret til et andet afvises · et dækket tegn ændret tilbage afvises · en kolonne uden for registret ændret samtidig afvises ·
  DELETE og TRUNCATE afvises stadig · ren dækning går igennem. For `reimport_authorization`: statusforbrug og importens ene udfyldning af `import_metadata` går igennem; anden udfyldning og ændring af `authorized_elements` afvises.
- [ ] **Trin 2:** Se dem fejle: den rene dækning med `EVIDENCE_APPEND_ONLY`, ændringen af godkendelsen ved at gå igennem.
- [ ] **Trin 3: Byg.** `reject_evidence_mutation` og `reject_reimport_writer_mutation` får én gren mere: `TG_OP='UPDATE' AND TG_LEVEL='ROW' AND TG_TABLE_SCHEMA='private'` og `bogtekst_daekning_tilladt(…, to_jsonb(OLD), to_jsonb(NEW))` → `RETURN NEW`.
  Andre værn får samme gren. Tabeller uden værn ændres ikke, for de rettes lovligt i dag; dér er det `bogtekst_udfoer` (opgave 8), der selv prøver hver række med `bogtekst_er_daekning*`. For `source_persona_identity` og dens hændelse skal `evidence` være ens, når transaktionen
  slutter (`assert_identity_state_event_consistency`): begge dækkes i samme transaktion, og testen sætter `SET CONSTRAINTS ALL IMMEDIATE` bagefter. Kilden udledes af rækken i `bogtekst_kilde`, ikke af tilladelsen. En ren dækning med tilladelse, der ikke består kontrollen, giver `BOGTEKST_IKKE_REN_DAEKNING`.
- [ ] **Trin 4:** Grøn, også 7b's `test-import-evidens.sql`, `test-import-rygrad.sql` og `test-import-fortryd.sql`. **Commit** `feat(db): bogens tekst kan dækkes, aldrig omskrives (#883)`.

### Opgave 6: En dækket post tager ikke imod teksten igen

**Bruger:** opgave 4-5. **Giver:** `private.bogtekst_post_daekket(p_source_record_id uuid) RETURNS boolean` og indsættelsestriggere, der giver `BOGTEKST_DAEKKET`.

**Grænsen for værnet:** databasen kan kende en dækket posts eller overskrifts tekst igen, men ikke et navn. Et nyt manifest, der nævner personen i et fortolknings-, ægtefælle- eller relationselement for en *anden* post, kan den ikke fange. Det bæres af `udelad` (opgave 1),
som fjerner personen før manifestet og efterprøver **hele** eksporten og det færdige manifest for personens ord. Efter en rigtig sletning kender databasen dem ikke, så en søgning dér kan ikke erstatte prøven. Grænsen gælder også en redaktør, der i en tekstrettelse skriver navnet uden for de sorte felter. Skriv den i runbooken.

| Tabel | Regel ved INSERT |
|---|---|
| `source_record_anchor_event` | Forekomstens tekst skal have de samme sorte felter som posten (samme regel som for en tekstrettelse, så en post, der både er rettet og dækket, kan køres igen fra bogens tekst). **Her og ikke på `source_record_occurrence`:** forekomsten skrives, før den er koblet til sin post |
| `source_observation_text` | En redaktør må stadig rette en delvist dækket post. Den nye tekst skal have de samme sorte felter: lige mange, i samme rækkefølge og med samme længder |
| `source_observation`, `source_mention` | Følger af forælderens tekst: de eksisterende kontroller kræver, at teksten er et udsnit af den. Under en dækket post må der ikke skrives en hel observation uden de sorte felter |
| Overskrifter (forekomst uden post, `private.write_header_evidence`) | Har kilden en dækket overskrift på samme side, skal den nye være lig en, der findes på siden i forvejen, tegn for tegn; ellers afvises den. Værnet sidder på `source_observation`, for en forekomst uden anker kan ikke kendes fra en post. Kendt følge: siden kan ikke få en ny eller rettet overskrift |
| `interpretation_observation` | En helt dækket observation kan ikke være bevis for en **ny fortolkning** (`version=1`), uanset hvilken skriver den kommer fra. Nye versioner af gamle fortolkninger går igennem, for når en redaktør afgør, retter eller genåbner ægtefællens forslag, kopieres beviserne |
| `reimport_authorization` | Et element med en dækket posts `source_record_key` skal have de samme sorte felter i `verbatim_text`. **Nødvendig:** godkendelsen gemmer hele listens tekst og kan kaldes for sig, før nogen kildetekst skrives |
| Alle ovenfor | `█` i en post, der *ikke* er dækket, afvises |

- [ ] **Trin 1: Tests** (gruppe `genkoersel`): (a) import → fortryd → dæk A → genåbn → samme manifest gennem importprogrammets trin, som udsteder en ny godkendelse: `BOGTEKST_DAEKKET`; (b) kun `red_authorize_reimport` med samme manifest, for sig selv: `BOGTEKST_DAEKKET`, og ingen ny
  godkendelsesrække; (c) nyt manifest uden A's post og med F's post i databasens dækkede tekst: importen går igennem, F har sin kilde, og den dækkede klausul har en disposition, men ingen fortolkning; (d) samme som (c), men med en
  relationsfortolkning på den dækkede klausul: afvist; (e) samme som (c), men med overskriften om A på ny: afvist. **Efter hver af dem** køres søgningen fra opgave 8 og finder intet. (f) samme som (c), men med ét ægtefælleelement, der nævner A: går igennem i dag.
  Testen fastholder den kendte grænse med en kommentar, så den ikke forveksles med dækning.
- [ ] **Trin 1b: Tests** (gruppe `redaktion`), efter at A er dækket: redaktøren godkender, afviser, retter og genåbner et forslag om M med bevis i A's post · redaktøren retter en stavefejl i F's post før det sorte felt, så det rykker · posten køres derefter igen fra den lokale tekst · en rettelse, der fjerner, flytter sammen eller forkorter et sort felt, afvises.
- [ ] **Trin 2:** (b) fejler ved at gå igennem. **Trin 3: Byg.** Umærket kilde returnerer straks, så 7b ikke bliver langsommere.
- [ ] **Trin 4:** Grøn, også 7b's suiter. **Commit** `feat(db): en dækket post kan ikke få teksten tilbage (#883)`.

### Opgave 7: Planen: hvad skal dækkes

**Bruger:** opgave 4. **Giver:**

```sql
private.bogtekst_plan(p_personaer uuid[], p_hele_poster uuid[]) RETURNS TABLE(tabel text, pk jsonb, kolonne text, regel text, fra int, til int)   -- regel: hel | stykke | json_hel | json_tekst
private.bogtekst_navne(p_personaer uuid[]) RETURNS text[]            -- fornavne, slægtsnavn, fødenavn og kaldenavn som enkeltord på mindst tre tegn
private.bogtekst_preview(p_personaer uuid[], p_hele_poster uuid[]) RETURNS jsonb
-- {lister:[{source_id, egne_poster, andres_poster}], kontrol:[{source_record_id, source_id, side, grund}], bliver:[{source_id, poster}], aabne_importer:[import_id]}
```

- **Egen post:** personaens `primary`-omtale dækker hele postens egen observation. **Andens post:** omtalens klausul, og klausuler, der er bevis for en fortolkning, hvor personaen er part (`interpretation_party`) eller subjekt. Er der ingen klausul, kun omtalen.
- `kontrol` har grundene `navn_staar_stadig`, `ligner_ikke_bundet` og `omtale_uden_klausul`. `bliver` er umærkede kilder. Intet navn eller tekst i svaret, kun id og side.
- **Navnene** tages fra kildepersonaernes egne navnefortolkninger og, hvis de mangler, fra omtalens tekst, så de også findes for en person uden profil. `navn_i_log_navne` kan ikke bruges: den kræver en profil og søger aldrig fornavne alene, og præsenslister skriver kun fornavne.
- **Hvor der søges:** i planens poster og i posterne for forældre, ægtefæller, søskende og børn er ét fornavn nok (`navn_staar_stadig`). I resten af listerne kræves mindst to af navnene i samme omtale (`ligner_ikke_bundet`), ellers er listen for lang til at blive læst. Hele ord, uden forskel på store og små bogstaver.
- Uden navn at søge på siger `kontrol` det med grunden `intet_navn`, så en tom liste aldrig betyder »ikke undersøgt«.
- JSON-rækker findes på id: en hændelse eller et godkendt element hører med, når det nævner en dækket posts nøgle eller et af de dækkede persona-, omtale-, observations- eller fortolknings-id'er.

- [ ] **Trin 1: Tests** (gruppe `plan`): A i begge lister giver begge · F's post får kun A's stykker · M's og C's ord i A's post er med, deres personaer er ikke afvist · B's post er urørt og står i `kontrol` med `navn_staar_stadig` (fornavnet alene) · en fjern slægtning med samme ene fornavn står der ikke; med to fornavne står hun der · den umærkede stamtavle står i `bliver`
  · overskrift med A's navn er hel · ældre tekstudgaver og klausulsæt er hele · er F's post allerede dækket for B, virker planen for A stadig · en persona uden profil giver samme plan som med.
- [ ] **Trin 2:** Se dem fejle. **Trin 3:** Byg. **Trin 4:** Grøn. **Commit** `feat(db): find de steder, bogens tekst om en person står (#883)`.

### Opgave 8: Udfør dækningen i personsletningen

**Bruger:** opgave 4-7. **Giver:** `private.bogtekst_udfoer(p_plan jsonb) RETURNS jsonb` `{raekker, importer_lukket}`, den eneste funktion, der skriver i `private.bogtekst_tilladelse`; feltet `bogtekst` i `red_slet_person_helt_preview`. Feltet beregnes i `private.person_purge_preview_fra_plan` **før** kontrolsummen, så det, redaktøren bekræfter, er det, der sker.
Har personen ingen kildepersona i en mærket kilde, udelades feltet helt, og summen er som før.

- [ ] **Trin 1: Tests** (gruppe `slet`):
  - `ingen_steder`: A slettes. For hver tabel i `public` og `private` søges `to_jsonb(t)::text` for alle A's særlige ord, også i nøgler. Nul træf i de mærkede lister. Søgningen læser kataloget, **ikke** `bogtekst_steder()`.
  - `kun_planen`: for hver række, der findes bagefter, er værdien præcis planens dækning lagt på værdien før; rækker uden for planen er uændrede; de planrækker, der mangler, står i personsletningens egen plan som slettet. F's, K's og B's særlige ord findes lige så mange gange som før, bortset fra i A's egen post.
  - `aendret_imens`: rettes teksten i F's post, eller udgives en liste, mellem forhåndsvisning og sletning: `PURGE_PREVIEW_AENDRET`.
  - `de_andre`: alle rækker, der ikke er slettet, er ens før og efter, når dækkede tegn regnes for ens. `public_person_facts`, `public_family_sources` og narrativer for F, K, B, M og C er ens som gæst, medlem og redaktør.
  - `vindue`: den udgivne liste har `vindue_lukket_at` og grunden `bogtekst_daekket`. En åben import på kilden (`forberedt` med batcher, `delvist skrevet`, `skrevet`, `skjult igen`) giver blokeringen `bogtekst_import_aaben`, og intet er ændret.
  - `umaerket`: uden mærkede kilder er forhåndsvisningens øvrige felter og resultatet som før ændringen.
  - `afbrudt`: en fejl efter dækningen (testkrog) ruller alt tilbage, og `bogtekst_tilladelse` og `person_purge_manifest` er tomme.
- [ ] **Trin 2:** `ingen_steder` fejler og nævner tabellerne. Gem listen; den skal passe med registret.
- [ ] **Trin 3: Byg** i denne orden:
  - **Nyt låsetrin for mærkede kilder, i importprogrammets orden** (`apply_reimport_helpers.R`: ydre lås, kontrakt, skriverlås, importrække, alt i én transaktion): `daa-reimport:<kilde>:<profil>` → kontraktlåsen (L1) → `daa-reimport-writer:<kilde>:<profil>` (i dag L4) → `creation_import`-rækkerne
    `FOR UPDATE` → fortryd/slet (L1a) og resten som i dag. Ét trin ad gangen for alle kilder (alle ydre låse før den første skriverlås), hver i stigende kilde, profil og id. Rækkefølgen passer også med `red_luk_import_vindue`, der tager importrækken før fortryd/slet. Status for åbne importer læses under låsen, og mængden af importer genberegnes ved L12.
    Ret kommentaren »GLOBAL LÅSEORDEN FOR IMPORTENS WRITERE«: sletningen låser nu også importrækken, og den kendte undtagelse (en import startet direkte i SQL uden importprogrammet) gælder også mod sletningen. For umærkede kilder er ordenen uændret.
  - Berørte poster og kilder føjes til `person_purge_laasemaengder`, så de tages i L4, L5 og L5b.
  - Planen beregnes ved L13, mens identiteten stadig findes. Dens poster og importer skal ligge i de låste mængder, ellers `PURGE_LOCKSET_DRIFT`; der tages aldrig en ny lås her.
  - Den udføres **efter fase 13 og før Forløb 7a**. En række, sletningen selv har fjernet, springes over og er ikke en rest. Til sidst prøves de øvrige rækker igen, ellers `BOGTEKST_REST`.
- [ ] **Trin 4:** Grøn, også `test-person-purge.sh` og `test-person-purge-concurrent.sh`. **Commit** `feat(db): personsletningen dækker bogens tekst (#883)`.

### Opgave 8b: Dæk præcist, let bredt (omlægning 2026-12-26)

**Hvorfor:** reviewet af opgave 7-8 var »ikke klar«. Designets afsnit 3, 5 og 8 er ændret og går forud for opgave 7's linjer om overskrifter, navne, `kontrol` og elementer fundet på id i teksten, og for opgave 8's »udelades feltet helt« (det gælder kun, når der ingen mærkede kilder er).
Udførelsen (opgave 8), låseordenen, genudgivelsen, registret og værnene består.

**Giver:**

```sql
private.bogtekst_plan(p_personaer uuid[], p_hele_poster uuid[], p_fund jsonb) RETURNS TABLE(tabel text, pk jsonb, kolonne text, regel text, fra int, til int)   -- kun id, nøgle, position og valg
private.bogtekst_soegenavne(p_person_id bigint, p_personaer uuid[]) RETURNS jsonb   -- {fornavne, slaegtsnavne, foedselsaar, ikke_soegt}
private.bogtekst_normal(p_tekst text) RETURNS text                                  -- den fælles form; kun til kontrollisten
private.bogtekst_kontrol(p_person_id bigint, p_personaer uuid[], p_plan jsonb) RETURNS jsonb   -- [{grund, source_id, side, source_record_id?, persona_id?, tabel?, pk?, kolonne?, steder:[{fra,til}]?, antal?}]
private.bogtekst_preview_fra_plan(p_person_id bigint, p_personaer uuid[], p_plan jsonb) RETURNS jsonb
private.bogtekst_laasemaengde(p_person_id bigint, p_personaer uuid[], p_hele_poster uuid[], p_fund jsonb) RETURNS jsonb   -- også valgte postes og funds kilder
```

- De gamle signaturer af `bogtekst_plan`, `bogtekst_preview`, `bogtekst_laasemaengde` og `red_slet_kildetekst*` fjernes. `bogtekst_spor` og `bogtekst_tekstmoenster` udgår. `bogtekst_afskrifter` erstattes af opslag på binding, og `bogtekst_log` slår kun op på en rækkes nøgle.
- `p_fund` er `[{tabel, pk, kolonne, fra, til}]`, højst 50; uden `fra` og `til` gælder det hele feltet. Fundet prøves mod kontrollisten regnet uden fund: ellers `BOGTEKST_FUND_UKENDT` (føjes til Fælles krav).
- `person_purge_preview_fra_plan` får bogtekstens plan med ind; den regnes én gang pr. kald, under låsene. Grundene og deres valg er den lukkede liste i designets 3b.
- Udførelsen skriver **én UPDATE pr. tabel**, ikke pr. række, og registret slås op én gang pr. sætning. Værnet prøver stadig hver række. Nøglen på en dækket hændelse kan stadig få ét ekstra `█`: `UNIQUE (narrative_id, noegle)` kræver det.

- [ ] **Trin 1: Røde tests** (gruppe `review`), før noget bygges om. Reviewerens prøver e1-e10 skrives om til fixturen: ubundet i den ene liste · profil uden kildepersona · rettet biografi med ét komma mere · ordret samme sætning hos en fremmed · omtale på ét fornavn i en længere tekst (»Zanna«/»Zsuzanna«, »Bo«/»Boede«/»Nibo«)
  · ét fornavn i en fortrudt import · fødselslinje uden navn i faderens biografi · navnefælle i en overskrift · hver skrivemåde i designets 3b · note hos en søskende, mens en navnefælle findes · kort værdi i et element og i et citat · egen post på 22.000 tegn. Fra designreviewet: rettet post uden binding på det gældende klausulsæt · biografi lig en ældre udgave · søskende med ens linje, hvor personens allerede er fjernet · samme navn to gange i broderens post, hvor kun den ene position vælges · linjenavn med samme ordlyd som en dækket overskrift. Hver skal fejle på `7ff8155c9` af den rigtige grund.
- [ ] **Trin 2: `aldrig_stille`** (designets bevis 11) som selvstændig søgning i kataloget. Rød.
- [ ] **Trin 3: Byg planen om** efter designets 3a: ingen dækning hviler på et teksttræf, og ingen regulære udtryk bygges af bogens tekst.
- [ ] **Trin 4: Byg kontrollisten,** og lad `red_slet_person_helt_preview` altid give feltet, når der er en mærket kilde. Planen regnes én gang og gives videre.
- [ ] **Trin 5: Tid** efter designets bevis 8, målt med reviewerens `skala.sql`. Er den over 5 sekunders CPU: stop og rapportér, hvad der koster.
- [ ] **Trin 6:** Alle grupper, `test-person-purge.sh`, `test-person-purge-concurrent.sh` og 7b's suite grønne. Bevidste fejl: fjern hver binding og hver kontrolregel for sig; en test skal blive rød. **Commit** pr. trin; WIP-commits `f5ac48a20` og `b6ef4f757` afløses.
- [ ] **Trin 7:** Nyt uafhængigt review, før opgave 9 færdiggøres.

### Opgave 8c: Rettelser efter andet review (2026-12-26)

**Hvorfor:** reviewet af 8b fandt, at kontrollisten tav ved almindelige danske skrivemåder, kunne gemme en sikker linje i et antal, og at en afvist forbindelse stadig dækkede en andens tekst. Designets 3a, 3b og bevis 11-12 er rettet og går forud. Ingen nye signaturer og ingen nye grunde.

- [ ] **Trin 1: Røde tests** i `review`: Åge/Aage og ø, ö, æ, ä begge veje · »Z. Malurthøj« og »Z. Z. Malurthøj« · fodnotetal · fødenavn med fornavnet i · egen post i en anden liste med ubundet kildeperson, når fornavnet står mere end fem steder · afvist fortolkning og rettet part i en andens post: teksten uændret og en linje på listen ·
  `primary` på en klausul · navn kun i en ældre udgave af en andens post og af en fjern persons biografi · tekst i forekomsten uden for posten · forekomst med kun foreslået kobling · `decision_basis` · tabulator i en note · søsterens biografi uden kilde. Hver fejler på 8b af den rigtige grund.
- [ ] **Trin 2: Stram `aldrig_stille`** efter designets bevis 12; prøvens egen udregning deler ikke kode med kontrollisten. Rød af de samme grunde.
- [ ] **Trin 3: Ret** `bogtekst_normal`, `bogtekst_find`, `bogtekst_soegenavne`, `bogtekst_noter`, `bogtekst_kontrol` og `bogtekst_omfang`. Kun noter i private rækker fra en fortrudt import er fortsat uden for søgningen (kendt grænse).
- [ ] **Trin 4: Tid** igen efter bevis 8 (500 poster; seks egne poster), som `authenticated`. Alle grupper, personsletningens to suiter og 7b's grønne. Bevidste fejl for hver rettelse. **Commit** pr. trin.

### Opgave 9: Kildeperson uden profil, og en hel post

**Giver** én indgang til begge dele i designets afsnit 5:

```sql
public.red_slet_kildetekst_preview(p_person_id bigint, p_personaer uuid[], p_hele_poster uuid[], p_fund jsonb) RETURNS jsonb   -- bogtekst_preview + sha256
public.red_slet_kildetekst(p_person_id bigint, p_personaer uuid[], p_hele_poster uuid[], p_fund jsonb, p_preview_sha256 text) RETURNS jsonb
public.red_slet_kildetekst_uddrag(p_fund jsonb) RETURNS jsonb   -- læser teksten om højst 50 steder; designets afsnit 5
```

- [ ] **Trin 1: Tests** (gruppe `kildetekst`): kun redaktion · højst 50 i hver liste, ellers `22023` · bundet persona: `BOGTEKST_BUNDET` · umærket kilde: `BOGTEKST_IKKE_SLETBAR` · ændret siden forhåndsvisning: `BOGTEKST_PREVIEW_AENDRET` · person fra den fortrudte
  import dækkes, og `ingen_steder` er grøn · hel post fra kontrollisten dækkes, og postens person beholder profil og oplysninger · bagefter er den væk fra kontrollisten i personsletningens forhåndsvisning.
- [ ] **Trin 2: Tests** (`test-bogtekst-samtidig.sh`, to rigtige sessioner i begge rækkefølger): sletning mod udgivelse, mod `red_luk_import_vindue` og `red_genaabn_import`, mod importprogrammets fulde orden (ydre lås, preflight, begin) på samme liste, mod tekstrettelse i samme post, mod en anden sletning i samme post og mod en ny godkendelse af listen. Ingen `40P01`; taberen får en kendt fejlkode, og `ingen_steder` holder.
- [ ] **Trin 3: Byg** med samme låseorden som personsletningen, også det nye låsetrin, men uden personlåsene. Føj de to til `red_*`-listerne i `db-rls.sql`, `db-verify.sql` og `db-migrations.sql`.
- [ ] **Trin 4:** Grøn. **Commit** `feat(db): dæk teksten om en kildeperson uden profil (#883)`.

### Opgave 10: Læsere, tid, migration og verify

- [ ] **Trin 1: Læserne.** Hver funktion i `laesere.tsv` får en linje i `test-bogtekst.sql` (gruppe `laesere`): kaldt på den dækkede base uden fejl og med samme svar for F, K, B, M og C som før. Kan en ikke kaldes efter en afsluttet import, står grunden i filen. En ny
  læser uden linje gør testen rød. De, der sammenligner gemt tekst med et manifest, prøves med det nye manifest fra opgave 6 (c).
- [ ] **Trin 2: Tiden.** Prøven fra opgave 3 gentages med de rigtige funktioner som rollen `authenticated`: under 5 sekunder.
- [ ] **Trin 3: Migrationsblokken** `bogtekst-sletning` sidst i `db-migrations.sql` med endelige kroppe. `test-bogtekst-upgrade.sh <præfiks> <prods commit>` efter mønsteret i `test-import-fortryd-upgrade.sh`: verify rød før blokken, grøn efter, samme katalog som en
  frisk base, og blokken kan køres to gange.
- [ ] **Trin 4: Verify-enheden** `bogtekst-sletning`: kun `bogtekst_udfoer` skriver i `bogtekst_tilladelse`; ingen funktion skriver i `bogtekst_sletbar`; tilladelsestabellen er tom; UPDATE-grenen findes præcis i de værn, `triggere.tsv` nævner; `bogtekst_steder()` har fast md5; rettigheder.
- [ ] **Trin 5: CI.** De tre testkørsler ind i PostgreSQL-jobbet med personsletningen. Kør derefter `python3 tools/ci-lokalt/ci_lokalt.py`: alle job grønne.
- [ ] **Trin 6: Dokumenter.** CLAUDE.md invariant 1 får undtagelsen; `datamodel-oversigt.md`; runbook `docs/runbooks/bogtekst-sletning-prod.md` med fortryd-DDL (de gamle kroppe), `VACUUM` af de berørte tabeller efter en sletning og mærkning af en kilde.
- [ ] **Trin 7: Commit** pr. trin.

### Opgave 11: Web

**Filer:** `personPurge.ts`, `SletHeltDialog.tsx` og deres tests. **Mobil:** ikke relevant; mobilen har ingen personsletning.

- [ ] **Trin 1: Tests:** uden feltet `bogtekst` er dialogen som i dag · ved kontrollisten står altid, hvad søgningen ikke finder (designets 3b) · fravælges `aeldre_udgave`, siger linjen, at en fortrydelse kan bringe teksten tilbage · med feltet vises »Bogens tekst dækkes i N poster« · `bliver` viser tydeligt »Teksten i … bliver stående« · hver linje på kontrollisten har de valg, designets 3b nævner, med egen bekræftelse (kan ikke fortrydes), og `navn_for_almindeligt` vises med antal og ordene »ikke set efter«,
  hvorefter forhåndsvisningen hentes igen · `bogtekst_import_aaben` siger »Fortryd eller udgiv importen først« · `BOGTEKST_PREVIEW_AENDRET` er »prøv igen«.
- [ ] **Trin 2:** Byg; `PurgePreview.bogtekst` er valgfri. **Trin 3:** `npm run test -w web`, `npm run build -w web` og e2e lokalt. De nye fejlkoder får en linje i `purgeFejl`. **Commit** `feat(web): vis hvad der sker med bogens tekst ved sletning (#883)`.

### Opgave 12: Prod (kun efter projektejerens ja)

- [ ] Uafhængig slutgennemgang af hele grenen. Grøn CI. Varsl de andre sessioner; frisk sikkerhedskopi (`kopi`, `kraev-frisk`); generalprøve på en lokal kopi med lokal socket.
- [ ] Projektejeren siger ja til netop denne DDL. Kun blokken og de tilhørende linjer fra `db-rls.sql` køres; derefter verify og `get_advisors`. Så flettes PR'en, og `docs/database-historik.md` skrives.
- [ ] Ingen kilde mærkes her. Den første præsensliste mærkes i importens egen ceremoni (B10). Stamtavler kræver projektejerens svar i designets afsnit 9 og en egen prøve.

## Hvor designets beviser prøves

| Bevis | Opgave | Bevis | Opgave |
|---|---|---|---|
| 1 Ingen steder | 8 | 6 Samtidighed | 9 |
| 2 De andre | 8 | 7 Næste liste | 1 (lokalt), gentages i B9 |
| 3 Værnet | 5 | 8 Tid | 3 og 10 |
| 4 Genkørsel | 6 | 9 7b uændret | 5, 6 og 10 |
| 5 Læserne | 10 | | |

**Når listerne får deres egne skrivere:** B1 prøves med de skrivere, der findes nu. B4, B5 og B9 lægger tekst nye steder, så hver af dem udvider `fixtures/bogtekst.sql` med sin skriver og kører `ingen_steder`, `kun_planen` og `de_andre`. Uden det må B10 ikke begynde.

**Afhænger af andre opgaver i tillægsplanen:** B3 afviser et tillæg fra en umærket kilde. B7 giver `basis["slettede"]` og de dækkede tegnpositioner pr. post, **kun nøgler, id og tal, ingen tekst**; dækningen lægges på den lokale eksport (`daekkede` i opgave 1).
