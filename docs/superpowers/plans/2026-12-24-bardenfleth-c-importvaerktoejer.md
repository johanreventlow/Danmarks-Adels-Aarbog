# Bardenfleth C: importværktøjerne til en ældre udgave

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Trin med afkrydsning.

**Goal:** En flok-stamtavle kan køres gennem hele 7b's kæde (S0-S8) på en lokal base med databaseudkastet, først med opdigtede poster.

**Architecture:** Kæden, driveren og formaterne er 7b's. Alt nyt vælges i profildata; uden valget er hvert artefakt byte for byte det samme.
Flokformens læsning ligger i egne moduler, og de fælles filer får kun det sted, hvor formen vælges.

**Tech Stack:** Python 3.11 (standardbibliotek), PostgreSQL 17, R til skriverne.

**Spec:** `docs/superpowers/specs/2026-12-24-ny-udgave-bardenfleth-design.md` (afsnit 4 og kolonnen »Følger med i Python« i afsnit 5).

## Global Constraints

- Arbejdet ligger på en egen gren oven på en kopi af PR #872 (projektejerens ja 2026-12-24). 7b-sessionens gren og import røres ikke, og intet
  merges uden et særskilt ja. Ændres #872, hentes den ind igen.
- Koden nævner hverken slægt eller udgave. Formen hedder `flok`, sprogformen `klassisk`.
- De filer, som faktaudtrækkets manifest binder (`build_claude_manifest.KODEFILER`), ændres først, når udtrækket er kørt. Derefter bygges
  det endelige manifest om; svarene genbruges (`genbind_svar.py`).
- Alle tests bruger opdigtede poster. De 6 poster, der kan handle om nulevende, vises kun som antal og postnøgle.
- 7b's tests skal være grønne uden ændret facit. Nye tal får egne tests.
- Ingen kommando må kunne nå prod: baser oprettes i egne engangsklynger, og arvede `PG*` fjernes.

## Review Focus

1. En post får forkert forælder eller mor, og intet stopper (flok i en anden linje, dublet `4a`/`4b`, barn uden overskrift).
2. En nulevende person når kort, log eller den fælles forslagsfil som tekst.
3. Kortets svar og databasens grundlag er uenige om dødsreglens version, så sha'en aldrig passer.
4. En godkendt »samme person« bliver ikke skrevet, og importen ser alligevel færdig ud.
5. Et profilvalg mangler på én af de profiler, der skal have det, og den gamle regel bruges uden varsel.

---

### Opgave 1: Gren, profiler og validator

**Files:** Modify `scripts/reimport_profile.py`, `scripts/prepare_import_chain.py`; Test `test_reimport_profile.py`

**Produces:** Profilen kan bære det, udkastets `validate_reimport_writer_config` tillader, med samme regler som serveren.

- [ ] Flet kopien af #872 ind på `feat/klassisk-importvaerktoejer`, og kør begge siders tests.
- [ ] `writer_config` får valgfri `doedsregel_version` (kun `2`, kræver `doedsgraense` og `uafklarede_forslag` eller `forslag_ophav`), `kan_leve`,
  `uafklarede_forslag`, `mor_af_overskrift` (kun `true`) og `forslag_ophav` (kun serverens værdi). Hver ugyldig kombination i SQL-testens gruppe
  `profil` har en Python-række med samme udfald.
- [ ] `rendition_kind = "ocr_text"` kræver `kilde_sha256` for den korrekturlæste tekst og sider, og afviser PDF-felterne. `pdf_text_layer` er uændret.
- [ ] Relationsprofilen får valgfri `vielsesform` (`klassisk`).
- [ ] `--fortolkningsprofil` slår også op i `extraction-profiles-claude.json`, hvor 1948-formens klausulregler ligger.

### Opgave 2: S4 for flokformen

**Files:** Create `scripts/flok_s4.py`, `test_flok_s4.py`; Modify `segment.py` (registrering af formen), `prepare_import_chain.build_preview`

**Produces:** `flok_s4.build_preview(*, verificeret, indledning, resultat, source_evidence_manifest, header_profile, structure_profiles) -> dict`
i samme form som `build_creation_preview.build_preview`.

- [ ] Overskrifter: linje, slægtled, flok (som `header_kuld`) og ægteskab, hver med positioner i kildeteksten. Overskrifterne findes på de
  linjenumre, opdeleren selv har brugt; de læses ikke igen med en anden regel.
- [ ] Placering: `entry_code` = bogens linjekode, `printed_number` = trykt nummer eller null (`4a`/`4b` ved dublet), `generation_local`, `kuld_label` = flok,
  `section_path` med ægteskabsoverskriften, når den gælder barnet.
- [ ] Ældre slægtsfølge: linjen `I` med den udpegede sætning som overskrift og ét slægtled pr. post.
- [ ] Kontrol: hver placering skal være enig med opdelerens adresse, og hvert udsnit af kildeteksten skal være postens tekst.

### Opgave 3: Dødsregel 2 og »kan leve«

**Files:** Modify `build_import_manifest.py` (`doedsgrundlag`, `dispositioner_fra_pakke`), `udvaelg_godkendelse.sql`, `udvaelg_person_from_persona.sql`, `run_import_chain.KORT_VALG`, `kort_ark.py`/`.html`

- [ ] `doedsgrundlag_v2(persona_key, aarstal, foedselsaar, bekraeftet_doed, graense)` giver samme JSON som `private.person_from_persona_grundlag_v2`;
  de syv rækker i `tests/fixtures/doedsregel-v2.json` læses af begge.
- [ ] Kortet får svaret `kan_leve` kun med profilvalget. »Nej« er stadig »opret ikke«. Uden valget er arket byte for byte det samme.
- [ ] For de 6 viser kortet kun postnøglen.

### Opgave 4: Forslag med krydstjek og et menneskes læsning

**Files:** Modify `build_import_proposal_manifest.py`, `prepare_import_chain.freeze_s3`

- [ ] Med `uafklarede_forslag` får hver fødsels-, døds- og begravelsesoplysning `uafklaret` true/false fra `livskrydstjek`; mangler svaret, stopper byggeren.
- [ ] S3 kan have to forslagsprofiler for personposter: modellens og håndens. Hver post hører til præcis én; de udelukkede kun til håndens.
- [ ] Konsol og fejl viser aldrig håndens tekst.

### Opgave 5: Vielser, mor pr. barn og konfidens

**Files:** Modify `build_import_manifest.py`, `relation_persona`-tilkoblingen, `udvaelg_familie.sql`, `udvaelg_godkendelse.sql`; fixturer for tvillingerne

- [ ] `aegteskab_markoerer_klassisk` og `book_ordinal_klassisk` med samme facit som SQL-funktionerne; formen kommer fra relationsprofilen.
- [ ] Navnereglen `relation_persona_klassisk` vælges af samme felt; »ukendt« giver et kort, aldrig et gæt.
- [ ] Barnets overskrift (observation og nummer) følger med eksporten, og `barn_ordinal_af_overskrift` har en tvilling i Python med fælles fixture.
- [ ] Dispositionen for en vielses konfidens (`sandsynlig`/`formodet`) kan komme fra afgørelsespakken.

### Opgave 6: Børnehenvisning til en flok og erklærede par

**Files:** Modify `foraeldre_par_eksport.sql`, `foraeldre_par.py`, `run_import_chain._ref_gyldig`, `krydstjek_placering.py`

- [ ] Med flokformen er børnene alle poster i den nævnte flok i næste slægtled i samme linje. Navnesporet er slået fra. `ref` er udkastets form med
  `"form":"flok"` og `count: null`.
- [ ] »?« giver `formodet`. En flok uden forælder, eller med to, er et kort.
- [ ] Den ældre følge erklæres som par i profilen og får `sandsynlig`.
- [ ] Facit: forældrene er de samme som `segment_flok`'s egne.

### Opgave 7: Samme person

**Files:** Modify `build_import_manifest.py`, `run_import_chain.py`, `kort_ark.py`; Create `udvaelg_samme_som.sql`

- [ ] Dispositionen `samme_person` fra afgørelsespakken (`post` eller `person`), kortsvaret »ny række, samme person«, og et trin i driveren lige efter
  medlemskaberne og før dækningen, som kalder `red_apply_reimport_samme_som`.
- [ ] R-skriveren kender operationen. Genkørsel er en genafspilning.
- [ ] En godkendt forbindelse, der ikke er skrevet, stopper kæden (dækningen).

### Opgave 8: Hele kæden med en opdigtet bog

**Files:** Create `tests/sql/test-ny-udgave-kaede.py`; Modify `tools/ny-udgave/proev_udkast.py`

- [ ] En opdigtet flok-stamtavle med linje, ældre følge, dublet, to ægteskaber, en levende, delte ord og en person i to poster går fra korrekturlæst tekst
  til `red_import_skrevet`, aktivering, skjul og fortryd gennem den rigtige driver på en base med udkastet.
- [ ] Facit er personer, familier, børn pr. mor, placeringer og forbindelser, skrevet i hånden.
- [ ] 7b's egen kæde (`test-import-tillaeg.py`) er grøn på samme base, før og efter.

### Opgave 9: Prøveimport af bogen på en lokal kopi

Først når 7b er kørt i prod. Rækkefølge, vagter og stop følger 7b's prøvekopi. Kun antal og fejlkoder vises.
