# Målekørslen på en kopi (7b L1b, §9 i delplanen)

Kørt 23/12 på en lokal kopi af prod (dump fra efter §110) med de rigtige data fra DAA 2018-20 (Walstorp, Muggele, Revenfeld). Kun tal, koder og hashes;
poster nævnes med linje og nummer. Alle svar var foreløbige og mærket »måling« (»afdoed«, `ny_person`, `ikke_oprettet`, `overset_godkendt-1`). De bruges aldrig i prod.
S3 kom fra cachen: 0 modelkald. Prod er ikke rørt.

## Konklusion

Kæden når `skrevet` med 0 dækningshuller, og importen kan fortrydes og aktiveres. Det kræver tre DDL-rettelser og de Python-rettelser, der står nedenfor. Uden dem stopper den rigtige kørsel.
Projektejeren får 118 kort, flest dødskort (67). Ingen kandidat på et kort er levende.

## Fejl, kørslen fandt

| Sted | Kode | Rettelse |
|---|---|---|
| `freeze_s3` med 14 profiler | `FORBEREDELSE_S3_OUTPUT_UGYLDIG` | Python, grenen `fix/7b-maalekoersel` |
| `private.foraeldre_par_vaerdi_ok`: `ref.sex` er null (»børn«) for 32 af 58 par | `IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG` | DDL: md5 `da787e01d95bb92451eac72c35e4de96` → `3f13d57da839c8084258b837c4b4b3f5` |
| `public.red_apply_reimport_family_create`: børneklausulens spænd er et udsnit af hele afsnittet; 0 af 21 fandtes | `FAMILY_CREATE_KLAUSUL_UKENDT` | DDL: md5 `c583cb7c93f7fd3633562b8ed9c9f3e3` → `0d920e1715d0ddb832880bdbfb9add57`; derefter 21 af 21 |
| `private.assertion_binding_current`: 27.294.164 rækker pr. kald (0,6-2,7 s) | ydelse | DDL: md5 `a9f1bf5f87bd104c470159fd511a63f4` → `f6ebdc26236526cf0488bcc4621f69b0`; derefter 2.284 kald på 0,16 s. 190 af 190 gyldige og 17 af 17 afviste bindinger gav samme svar |
| S7a: prøven af 163 fakta brugte autorisationens 10 minutter | `REIMPORT_WRITER_AUTHORIZATION_INVALID` | Python: prøven gentages ikke, når det frosne trin er autoriseret |
| S8: 1 familie (VI-6) med 2 børn (VI-9, VI-10), der kun er parret af navne | `MANIFEST_ELEMENT_KORT` (`navnepar`) | Python: kort før hovedgodkendelsen (`venter_paa_navnepar`) |

Note 24/12: de sidste to DDL-rettelser blev lavet om, før de kom i prod (#864; `docs/database-current-state.md` §112). Prod har `red_apply_reimport_family_create` med md5 `01d36253…` og
`assertion_binding_current` med `460d531c…`; tabellens `0d920e17…` og `f6ebdc26…` var målekørslens foreløbige udgaver. `foraeldre_par_vaerdi_ok` er den samme. Kopiprøven 24/12 kørte med prods udgaver.

De øvrige hårde stop var 0: `flere_klausuler`, `prod_person`, `co_principal`, `klyngebarn`, `MANIFEST_OPRETTELSESPOST_MANGLER`. Kørslen brugte rettelserne på kopien. Navneparrene blev holdt ude af S8 med et
målescript; kortet er bygget bagefter og efterprøvet med tests og mod kopiens tekster (3 poster, alle med tekst), ikke i en fuld kørsel.

## L1a

104 poster, 101 personaer, 93 placeringer, 1.409 forslag, 41 vielser. Krydstjek: 60 ok, 33 ikke testet, 0 afvigelser. Poster uden person: 3. Frie ægteskabsmarkører: 11.
Udtræk: `RELATION_EXTRACT_OK elementer=42`, parkeret `flere_klausuler` 1, `ingen_hovedperson` 1, `intet_navn` 1, `praedikat_ikke_i_profil` 39; ingen af dem er importens egne.

## Kort

| Kort | Antal | Fordeling |
|---|---:|---|
| Identitet, hovedposter | 18 | 14 prod-kandidat, 2 uden navn, 2 usikker klynge eller grænsepar |
| Dødsgrundlag, hovedposter | 26 | |
| Slægt | 8 | 5 Walstorp, 3 Revenfeld |
| Dækning | 14 | 11 markører (»Gift med NN«), 3 slægtstekster |
| Navnepar | 2 | VI-9 og VI-10 under VI-6 |
| Identitet, ægtefæller | 9 | 4 prod-kandidat, 5 grænsepar eller usikker klynge |
| Dødsgrundlag, ægtefæller | 41 | 18 klausuler har et årstal efter 1906, 1 har intet |
| Køn | 0 | |
| **I alt** | **118** | |

Gate A: 101 klynger (83 `ny_person`, 18 kort). Gate B: 41 klynger (32 `ny_person`, 9 kort). Ingen blev bundet til en eksisterende person.

## Trin

| Trin | Elementer | Udeladt eller sprunget over | Manifest (sha) |
|---|---:|---|---|
| godkendelse | 207 dispositioner: identitet 101, foraeldre_par 58, doedsgrundlag 26, aegteskab 11, slaegt 8, hovedpost 3 | | `b48d419c` |
| accept | 165 | | `5ae93527` |
| s5 | 101 | udeladt 0 | `3026f7f7` |
| identitetsregel | tomt | | |
| s7a | 163 | `ikke_en_ren_dato` 2 | `79e33380` |
| koen | 27 | `koen_ingen_kilde` 1 | `baada23a` |
| relationspersona | 41 | `udeladt_fremmede` 1 | `0212ba0a` |
| aegtefaelle-navn | 41 | | `b1af6a0f` |
| aegtefaelle-accept | tomt | | |
| tillaeg | 1 | | `637c1aa7` |
| identitetsregel-aegtefaelle | tomt | | |
| s6 | 41 | | `5c59b70b` |
| s7a-aegtefaelle | 41 | | `bc680f13` |
| s8-familie | 132: family_create 50, interpretation_accept 41, family_marriage 41 | `ingen_boern_uden_for_aegteskab` 12 | `594ce1d8` |
| s8-medlemskab | 101 | | `30840143` |

Dækning: hul 0.

## Basen før og efter `skrevet`

| Tabel | Før | Efter | Forskel |
|---|---:|---:|---:|
| person | 2221 | 2363 | +142 (101 hovedposter, 41 ægtefæller; alle `staged`) |
| family | 815 | 865 | +50 |
| family_member | 2817 | 2966 | +149 (58 børn) |
| fact | 9059 | 9263 | +204 |
| assertion | 12301 | 12505 | +204 |
| citation | 11273 | 11477 | +204 |
| conclusion | 11447 | 11651 | +204 |
| narrative | 1290 | 1383 | +93 |
| slaegt | 1 | 4 | +3 |
| lineage | 7 | 14 | +7 |
| source_persona | 1508 | 1650 | +142 |
| persona_identitet | 1466 | 1608 | +142 |
| change_set | 6774 | 6894 | +120 |
| change_event | 32566 | 32686 | +120 |

`person_slaegt_membership` +101 (slægt 11: 15, 14: 28, 17: 58), `person_lineage_membership` +93. Uændret: 171 levende (0 uden værdi), 1.107 Reventlow, haendelse, place, relation.
**Som gæst før aktivering:** 1.726 personer, 0 levende, 2.166 familiemedlemmer, 1.100 narrativer, 1.109 koordinater, alt uændret. Kun `family` (+50 rækker med id og type) og `slaegt` (+3) og `lineage` (+7) kan
læses; se »Synlighed« nedenfor.

## Aktivering, fortrydelse og rensning (hver på sin kopi)

- **Aktivering:** 0,9 s; 142 personer, 3 slægter, 93 narrativer, 0 udskudt. Som gæst bagefter: 1.868 personer, 0 levende, 2.315 familiemedlemmer, 1.193 narrativer, 1.210 koordinater. Skjul 1,1 s, derefter
  fortryd 13,5 s. Fortryd direkte fra publiceret afvises: `IMPORT_STATUS_UGYLDIG`. En ny kørsel på en færdig import svarer `allerede_skrevet`.
- **Fortrydelse:** 11,4 s med prods grænse på 2 minutter. 71 af 73 tabeller er som før (sha før `65baa988fe122ad8faf3fd3563b65034f7582f3ddfd8c6e1a52e4284565d5acd`, efter
  `9d99660ba119c2d04a14582d9629f734a795ccdabd8251fd92ff4a6861a05d0c`). De to andre er kandidatregistreringen (`source_persona_identity_candidate` +39, `…_run` +2). Skelettet bliver efter
  designet. Status er `forberedt`, kørsel 2. Kørsel 2 er ikke prøvet på de rigtige data.
- **Rensning (§9 punkt 9):** 1: `RENS_KAN_IKKE: publiceringshistorik` (1 fund; 4 af 5 prøvede tekster uden fund). 2: 93 poster i 93 sæt. 3: `FORTRYD_RENSET`, også med force. 4: 93 rensede uændret, 2.392
  poster før og efter. 5: ikke prøvet.

## VII-3 (to mulige ægtefæller)

Bogens ene klausul er blevet til to vielser og to personaer med samme klausultekst (761 tegn); de er ikke parkeret som `dublet`. Ja til begge giver 2 ægteskaber og en familie uden ægtefælle med barnet; ja til
én giver 1 ægteskab og samme børnefamilie; nej til begge giver kun børnefamilien. Dækningen er 0 i alle tre. VI-30 har også to vielser i samme klausul; dér er begge ægteskaber rigtige. Teksten
kan altså ikke bruges til at afgøre det, og kæden viser i stedet, at klausulen deles: `deler_klausul_med` på identitets- og dødskortet og `delte_klausuler` i tillæggets rapport (2 grupper: VI-30 og VII-3).

## Tid

I basen, sekunder: interpretation_proposal 35,9 og 4,6; S5 3,0; S7a 9,7; relationspersona 8,5; tillæg 1,5; S6 57,3 (under belastning); S7a for ægtefæller 2,2; S8-familie 9,1; hvert af de andre trin under 1,2.
Tallene er med DDL-rettelsen af `assertion_binding_current`. Et kald af driveren tog 20-100 s, op til 434 s under belastning.

## Forslag, der ikke bliver til noget i denne fase

S3 gav 1.409 forslag. L1b accepterer 206 af dem: `person.name` 140, `person.death` 37 og `person.birth` 29; dertil kommer 41 vielser og 21 børneklausuler, som L1b selv udleder. De øvrige 1.203 forslag står i basen som
`proposed` og kan ikke ses i appen. Biografien viser bogens tekst, så oplysningerne kan læses dér, men ikke søges eller vises som fakta.

| Kommer i | Prædikater (antal) |
|---|---|
| Brugt som grundlag, ikke som egne oplysninger | `relation.child` 24, `relation.parent` 14 (forældreparrene), `event.marriage` 49 (vielserne; dato og sted for vielsen bliver ikke til et faktum) |
| L2, fakta (S7b) | `person.rank` 36, `person.floruit` 31, `person.title` 30, `person.military_service` 20, `person.burial` 8, `person.education` 8, `person.residence` 7, `person.occupation` 5, `event.travel` 4, `person.baptism` 4, `person.name_variant` 4, `person.byname` 3, `person.ennoblement` 3, `person.decoration` 2, `lineage.adelsnavn` 4 |
| L3, godser og embeder (S9) | `person.estate` 50, `event.appointment` 49, `person.office` 22, `person.court_office` 19, `event.acquisition` 12, `event.dismissal` 6, `mention.estate` 87, `mention.organisation` 34, `mention.place` 374 |
| L4, tekster og henvisninger (S10) | `reference.cross_reference` 62, `lineage.introduction` 18, `genealogy.generation_header` 1, `mention.person` 213 |

Fordelingen på L2-L4 følger designets trin S7b, S9 og S10; den er min læsning af `2026-12-01-7b-samlet-importvej-design.md`, ikke en ny beslutning. Dertil i L1b: 2 datoer i S7a, som ikke er rene datoer, 1 person uden kilde til køn og
det forælderled, navnepar-kortet lader stå åbent.

## »Ja, det er forælderen« for et navnepar

Importen kan ikke skrive det ærligt i dag. `red_apply_reimport_family_create` kræver for hvert barn et `foraeldre_par`, der består `foraeldre_par_vaerdi_ok` (mindst én klausul med reference), og en børneklausul med
netop det spænd (`FAMILY_CREATE_PAR_MANGLER`, `FAMILY_CREATE_BARN_KLAUSUL`). Et ja uden klausul ville kræve DDL:

1. en egen form for `foraeldre_par` uden klausuler, bundet til de to posters tekst og med højst `formodet`;
2. at `family_create` og dens payloadkontrol tager et barn uden børneklausul;
3. at bindingens tilstand (`boerneklausul_binding_state`) og læserens kilde til leddet kan bygge på posterne i stedet for en klausul;
4. at dækning og fortrydelse kender den nye form.

Redaktionen kan allerede skrive leddet: `red_tilfoej_barn(familie, barn, 'barn', 'formodet')`, og `red_opret_foraeldrefamilie` først, hvis forælderen ikke har en familie. Prøvet på en kopi med VI-9 og VI-6. **Men et sådant led spærrer for
at fortryde importen** (`IMPORT_FORTRYD_AFVIGELSE`, `INDGAAENDE_FK` på `family_member`), til det er fjernet igen. Opgaverne i rapporten skal derfor først laves, når importen er godkendt.

## Synlighed før aktivering (web og mobil)

Ingen læserflade viser de tre slægter, de syv linjer eller de 50 familier uden medlemmer:

- `slaegt` læses kun som opslag fra slug til id for våbenskjoldet (`web/src/data/public.ts:187`, `mobile/src/data/load.ts:307` og `:477`); appen spørger kun på Reventlow.
- `lineage` hentes af både web og mobil, men linjelisterne bygges af de synlige personers linjer (`packages/core/src/lineage.ts`, `medlemmer`), våbnene af deres kobling, præsenslisten af `presens_kode` (null for de nye) og
  »Om slægten« af et offentligt linjeafsnit. Koden VI findes nu hos to slægter, men Reventlows VI hører til 1939-udgaven, og linjernes `slaegtsnavn` er tomt, så hverken nøgler eller navne ændres for Reventlow. En ny linje
  med samme kode i samme udgave ville derimod kollidere: opslaget er på (kilde, kode).
- `family` læses ikke af læserfladerne; de bruger `family_member`, som er lukket for importens personer. Der var i forvejen 159 familier uden synlige medlemmer (levende).

Redaktionen viser dem: familielisten (`web/src/data/familieArk.ts:138`) får de 50 familier, og linjevælgerne får de nye linjer, web's våbenejere kun de 4 med kode. Slægtsvælgeren viser kun `status='active'`.
Et skjult krav til L4: »Om slægten« (`packages/core/src/omSlaegten.ts`, `byggAboutSections`) tager det første slægtsafsnit, den finder, uden at se på hvilken slægt. Får en af de nye slægter et offentligt slægtsafsnit, kan det
blive vist som Reventlows. Importen skriver ingen i denne fase.

## Rigtige data mod fixturerne

- `ref.sex` er null 32, mand 18, kvinde 8. `uncertain` er altid false, `gen_through` altid null, `kuld` null, I, II eller III. Par har altid konfidens `sikker`.
- Klausuler er hele afsnit (op til 3.911 tegn) med både postens og udgavens koordinater; fixturerne havde korte klausuler med ét sæt.
- 35 prædikater mod fixturens ene. Værdien er `{normalized: null, raw}` eller, for `person.*`, en skalar. Konfidens ned til 0,5.
- 21 af 24 S3-børneklausuler kan `relation_child_ref` ikke læse.

## Hashes i øvrigt

S8 i VII-3-varianterne: ja til én `64c80440` og `15790b8d`; nej til begge `84a9f8c4` og `889ea363`. Relationspersonaernes manifest: `0212ba0a8022bcdbea0830787923b6e9bf5f8232e8d3c1894cd3057f2ec0e948`.
