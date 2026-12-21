#!/usr/bin/env bash
# 7b L0 Task 8: den tabeldækkende før/efter-sammenligning af en import (tests/sql/import-kontrol/snapshot.sql og
# sammenlign.sql) mod en COMMITTET syntetisk import med de rigtige writere (samme import som test-creation-import.sql's
# gruppe syntetisk, men committet; tests/sql/import-kontrol/test-*.sql). Kun lokalt/CI; aldrig mod prod.
# Brug (fra repo-roden): bash tests/sql/test-import-sammenligning.sh <db-præfiks>     (fx importcmp)
# Forbindelsen tages fra PG*-miljøet (lokalt: unix-socket; CI: PGHOST=localhost/PGUSER/PGPASSWORD), men kun til en
# LOKAL server: den fælles vagt tests/sql/import-kontrol/lokal-forbindelse.sh afviser PGSERVICE/PGSERVICEFILE/PGHOSTADDR
# og enhver anden PGHOST end tom, en socket-mappe, localhost eller 127.0.0.1 (IMPORT_MILJOE_IKKE_LOKAL), før første
# psql/createdb/dropdb, og kræver unix-socket på serversiden, når PGHOST er tom eller en sti. Rollen skal være
# superbruger (snapshot.sql kræver det, og uden_om_opdages bruger session_replication_role).
# dropdb --if-exists: en eksisterende base med et af scriptets egne navne (præfiks + endelse nedenfor) droppes uden at
# spørge. Vælg et præfiks, ingen anden base bruger.
# Databaser: scriptet opretter, genopretter og dropper KUN <præfiks>_t (skabelon: frisk schema.sql + committet fixture),
# klonerne <præfiks>_a, _u, _c, _m, _r, _f, _e, _e1, _e2, _s og _kr og de friske baser <præfiks>_ha, _hb og _hc (Task 9; hver
# bygget fra schema.sql + fixture, ikke klonet, så også fixturens uuid'er er forskellige) samt _kc og _ki (L1a Task 1:
# kollation C og ICU en-US) og klonerne _hs og _hp (af _hb), _ho, _ht, _hx1 og _hx2 (af _ha) (L1a Task 2) samt de
# friske _hn og _hd og klonerne _hv1, _hv2, _hv3, _hk1, _hk2, _hl, _hsa, _hsb, _hy (af _ha) og _hsc (af _hb) (L1a Task 3)
# og (fix-runde 1) den friske _hq og klonerne _hps, _hf1, _hf3, _hpa, _hpb (af _ha) og _hf2 (af _hb) samt (L1a Task 4)
# klonerne _ec (af _e) og _ub (af _a) og (PR 1's fix-bølge) klonerne _hst1, _hst3, _hsl1, _hsl2, _hdp1, _hdp3, _hkv1, _hkv3, _htr, _han, _hhs (af _ha),
# _hst2, _hdp2, _hkv2 (af _hb) og _er (af _a) samt (L1a PR 2, Task 5) klonerne _hsw1, _hsw3 (af _ha) og _hsw2 (af _hb)
# og (Task 6) _hpc1, _hpc3 (af _ha) og _hpc2 (af _hb) og (Task 7) _hrp1, _hrp3 (af _ha), _hrp2 (af _hb) og _hrp4 (af _hrp1) og (PR 2, N1/N2 og Codex' smalle runde) de friske baser _tr1, _tr2, _tr3, _tr4, _ru1, _ru2, _ru3, _ke1, _ke2 og _ke3
# (schema.sql + db-rls.sql uden test-fixture.sql).
# Ved succes droppes de alle; ved fejl står de tilbage til fejlfinding.
# Tilfældene (hver skriver én linje »OK <navn>«):
#   alt_fundet                       før → import → efter: exit 0, og antallet af diffnøgler = antallet af distinkte
#                                    (tabel, pk) på listen med anden nettoeffekt end »ingen«.
#   uden_om_opdages                  en person skrevet i importens transaktion med session_replication_role=replica →
#                                    IMPORT_SAMMENLIGNING_IKKE_PAA_LISTEN for den person.
#   fremmed_session_opdages          en anden forbindelse indsætter en note mellem de to snapshots → IKKE_PAA_LISTEN.
#   fremmed_update_af_logget_noegle  efter importens COMMIT ændrer en anden forbindelse koen på en importperson (og, på en
#                                    anden klon, efter på en change_event fra importen) → INDHOLD_AFVIGER.
#   midlertidig_kun_paa_listen       kvitteringerne (INSERT+DELETE, midlertidig, samme batch) giver ingen fejl; tre opdigtede
#                                    listenøgler uden diff giver hver IMPORT_SAMMENLIGNING_KUN_PAA_LISTEN: en enlig INSERT
#                                    (slettes), et INSERT+DELETE-par med klassen slettes i samme batch og et
#                                    INSERT+DELETE-par med klassen midlertidig på tværs af to batches (Ruling 23).
#   aendret_slettet_audit            (fix-runde 1, I2) før-snapshot MELLEM en committet red_authorize_reimport og batchen;
#                                    batchen ændrer en række fra før vinduet (identitet, rigtig writer), sletter en
#                                    importrække fra en tidligere batch og ændrer en person frem og tilbage → grøn med
#                                    ÆNDRET (identitet + autorisationen som audit), SLETTET og ingen diff for personen.
#                                    Fremmede UPDATEs bagefter → INDHOLD_AFVIGER for identiteten (ÆNDRET) og for
#                                    autorisationen (audit-ÆNDRET; L1a Task 4: expires_at står ikke i listens kolonner, så
#                                    også KOLONNE_IKKE_PAA_LISTEN); after_sha256 sat til NULL → SHA_MANGLER.
#   fremmed_cache_aendring_opdages   (L1a Task 4) klon _ec af _e: efter finalize ændrer en anden forbindelse kun
#                                    visning_navn på personen, hvis koen batchen ændrede frem og tilbage (listen: to UPDATE'er
#                                    med kolonnen koen) → IMPORT_SAMMENLIGNING_KOLONNE_IKKE_PAA_LISTEN med visning_navn,
#                                    præcis ét fund (cachen er undtaget i after_sha256, så det fangede intet før Task 4).
#   uberoert_nul_i_l1a               (L1a Task 4) uberoert.sql på _a's foer → efter (den syntetiske import peger ikke ind i
#                                    eksisterende rækker) → exit 0 og UBEROERT_OK 0 som sidste linje; vinduet rummer
#                                    importens rækker, og før-snapshottet har eksisterende rækker (ikke tomt).
#   uberoert_cache_afvist_uden_tilladelse  (L1a Task 4) klon _ub af _a: en anden forbindelse ændrer visning_navn på
#                                    fixturens linkperson (eksisterende, ikke importens) → IMPORT_UBEROERT_AFVIGER for den.
#   uberoert_tilladelsesliste        (L1a Task 4) samme ændring opregnet i -v tillad=<fil> med en grund → UBEROERT_OK 1 og
#                                    personen i den opregnede liste; en fil, der kun opregner en anden kolonne → AFVIGER;
#                                    en linje uden grund og en linje med en kolonne, der ikke er cache →
#                                    IMPORT_UBEROERT_TILLAD_UGYLDIG; opdigtede DELETE+INSERT-listerækker for linkpersonen i
#                                    vinduet gør den ikke til importens egen (stadig AFVIGER, med elementet).
#   uberoert_tillad_formatfejl       (Task 4 fix-runde 1, I1) en tilladelsesfil, der ikke findes, en linje med fem felter
#                                    og pk som array/ikke-json → IMPORT_UBEROERT_TILLAD_UGYLDIG med forklaringen.
#   uberoert_genindsat_foer_foer     (fix-runde 1, C1) _ub: ub6's DELETE+INSERT ligger før et nyt foer; visning_navn ændret
#                                    i vinduet og logget med en opdigtet UPDATE-listerække → sammenlign.sql grøn,
#                                    uberoert.sql AFVIGER for linkpersonen (den er ikke importens, kun fordi en INSERT
#                                    står før foer; importens første listerække for den er en DELETE).
#   kolonnebillede_mangler           (fix-runde 1, I1) foer_ub3's kolonnebillede for linkpersonen sat til NULL →
#                                    sammenlign.sql KOLONNE_IKKE_PAA_LISTEN og uberoert.sql AFVIGER, begge »kolonnebilledet
#                                    mangler«.
#   uberoert_slettet_fremmed         (fix-runde 1, I1; L1b Task 18 ændret) en fremmed række slettet i vinduet: en afledt
#                                    tabels (slaegtsnavn_karantaene) række står som SLETTET og tilladt (regen_person_visning
#                                    sletter den også for fremmede personer), en ikke-afledt tabels (note) som SLETTET og
#                                    afvist med {*}, også med en gyldig tilladelse (der står som ubrugt).
#   uberoert_roert_uden_nettoeffekt  (PR 1's fix-bølge, A3) klon _er af _a: opdigtede listerækker ændrer koen på
#                                    linkpersonen frem og tilbage (test-batch-aendret.sql -v trin=roert) → sammenlign.sql
#                                    grøn, uberoert.sql RØRT/AFVIGER med elementet (før: UBEROERT_OK 0); det samme for
#                                    visning_navn: uden tilladelse AFVIGER, opregnet → UBEROERT_OK 1; en anden forbindelses
#                                    ændring og tilbagerulning uden listerække → UBEROERT_OK 0 (dokumenteret rest).
#   vindue_kun_egne_raekker          efter alt_fundet: snapshot → ægte replay → snapshot; vinduet ser kun autorisationens
#                                    nøgle (indholdet stemmer med replay-logningens after_sha256); før→sidste er også
#                                    grøn; et snapshot, mens en efterladt koblet batch står open, afvises.
#   samme_resultat_to_baser          (Task 9, indholdshash.sql) to friske baser _ha og _hb med samme fixture og samme
#                                    import; i _hb rykkes alle sekvenser i public/private 1000 frem efter fixturen og før
#                                    importen. TOTAL er ens; hashen er deterministisk (to kørsler på _ha); antallet af
#                                    udskrevne linjer > 0 og = en uafhængig optælling af listens ikke-audit-nøgler med
#                                    nettoeffekt; importens bigint-nøgler i _ha og _hb er disjunkte (mindst én). Med L1a
#                                    Task 2 bærer referencerne stabile nøgler, så det beviser også, at nøglerne er ens på
#                                    tværs af baser med forskellige id'er.
#   byttede_tilhoersforhold_opdages  (L1a Task 2) klon _hs af _hb, hvor de to importpersoners identitetsreferencer er byttet
#                                    (test-noegler.sql -v trin=bytte): TOTAL ≠ _hb's, samme antal linjer, og kun
#                                    identitets- og identitetshændelseslinjerne afviger.
#   byttet_gennem_sorteringsnoegle   (fix-runde 1) klon _hp af _hb, hvor de to persona-placeringers basis_observation_id
#                                    er byttet (-v trin=bytte_obs; mål med sorteringsnøgle, ikke anker): TOTAL ≠ _hb's,
#                                    kun de to placeringslinjer afviger.
#   egne_felter_byttet_opdages       (fix-runde 1) kloner _hx1 og _hx2 af _ha, hvor henholdsvis p1 og p2 er levende
#                                    (-v trin=levende_p1/_p2): TOTAL _hx1 ≠ _hx2 (personlinjen bærer _noegle), kun de to
#                                    person-linjer afviger.
#   flere_observationer_samme_element (L1a Task 2) klon _ho af _ha med to klausulobservationer under samme element, ens
#                                    bortset fra klausulsættet, og en omtale på hver (på listen; -v trin=observationer):
#                                    import_kontrol.stabil_noegle giver to forskellige nøgler, hashen er grøn, og de fire
#                                    nye linjer er to forskellige observationer og to forskellige omtaler.
#   ens_eksisterende_rækker_tvetydige (L1a Task 2) klon _ht af _ha med en eksisterende person uden eksterne id'er ved siden
#                                    af fixturens linkperson (-v trin=tvilling): INDHOLDSHASH_NOEGLE_TVETYDIG for
#                                    importens text_mention (personen og tvillingen i detaljen) og (L1a Task 3) for
#                                    person 1's narrativ og person_create-payload, der linker til linkpersonen
#                                    ([[person:<id>|…]]): præcis tre fund, exit ≠ 0, ingen TOTAL; to kørsler giver det samme.
#   kun_navn_aendret_opdages         (L1a Task 3) frisk _hn med samme import, kun payloadens navne ændret
#                                    (test-import.sql -v navn=…): TOTAL ≠ _ha's, listens linjer ens, kun de to
#                                    person_create-AUDITPAYLOAD-linjer afviger.
#   vocab_fk_bevares                 (L1a Task 3) kloner _hv1/_hv2 af _ha med en fortolkningslignende kørsel og et forslag,
#                                    der kun adskiller sig i prædikatet (-v trin=forslag_a/_b): grønne, TOTAL afviger, kun
#                                    fortolkningslinjen; to seedede promotionsregler giver to forskellige stabile nøgler.
#   koersel_run_key_synlig           (L1a Task 3) _hv1 mod _hv3 (-v trin=forslag_c: kun runner-sha'en er anden): TOTAL
#                                    afviger, kun kørslens og forslagets linje.
#   koersler_uden_poster_entydige    (L1a Task 3) klon _hk1 med to fortolkningslignende kørsler uden kildeposter
#                                    (-v trin=to_forslag): grøn, to forskellige kørselslinjer (før: TVETYDIG).
#   manifestkoersler_tvetydige       (L1a Task 3) klon _hk2 med to kørsler uden kildeposter, hvis run_key er samme prefix
#                                    og hver sin batch-manifest-sha (-v trin=to_manifest): INDHOLDSHASH_NOEGLE_TVETYDIG
#                                    for begge, præcis to fund.
#   tekst_id_fri                     (L1a Task 3) frisk _hd, sekvenserne rykket 1000 frem FØR fixturen (linkpersonen har
#                                    et andet id): TOTAL = _ha's. Klon _hl (-v trin=link_p2: narrativet linker til p2):
#                                    TOTAL afviger, kun narrativlinjen.
#   sted_parent_reference            (L1a Task 3) tre steder (-v trin=steder_a) i _hsa (af _ha) og _hsc (af _hb, andre
#                                    id'er): TOTAL ens; _hsb (steder_b: sognet under det andet amt): TOTAL afviger, én
#                                    stedlinje.
#   aktoernavn_fjernes               (L1a Task 3) klon _hy (-v trin=aktoernavn: decided_by_name ændret): TOTAL = _ha's.
#   kun_basis_aendret_opdages        (Task 3 fix-runde 1) frisk _hq, kun payloadens placement_basis_sha256 ændret
#                                    (test-import.sql -v basis=…): TOTAL ≠, kun de to person_create-AUDITPAYLOAD-linjer.
#   payload_sha_ukendt_fejler        (fix-runde 1) klon _hps med en sha256-nøgle uden regel i en payload
#                                    (-v trin=payload_sha): INDHOLDSHASH_PAYLOAD_SHA_UKENDT, præcis ét fund.
#   fortolkning_med_observation      (fix-runde 1) et forslag med citeret klausul (-v trin=forslag_obs_p1) i _hf1 (af _ha)
#                                    og _hf2 (af _hb): grønne, samme TOTAL; _hf3 (citat fra en anden post): TOTAL afviger.
#   parter_byttet_opdages            (fix-runde 1) _hpa/_hpb: to forslags principal-parter byttet (-v trin=parter_a/_b):
#                                    TOTAL afviger, kun partlinjerne.
#   struktur_samme_total             (PR 1's fix-bølge, A1) en struktur som planens Task 5 (-v trin=struktur_a) i _hst1 (af
#                                    _ha) og _hst2 (af _hb) med en eksisterende rod ved siden af: grønne, samme TOTAL;
#                                    _hst3 (struktur_b: underlinje under en anden forælder): TOTAL afviger, én lineage-linje.
#   disposition_evidens_idfri        (fix-bølgen, B1) en klausul med maskinel disposition (evidence med batch_id,
#                                    manifest_sha256 m.fl.; -v trin=disp_a) i _hdp1 (af _ha) og _hdp2 (af _hb): samme TOTAL
#                                    (før: afveg); _hdp3 (disp_b: anden clause_rules_version): kun dispositionslinjen afviger.
#   payload_kvitteringer             (fix-bølgen, B2/B3) fem hændelser i L1a-writernes form med result_receipt
#                                    (-v trin=kvittering_a/_a2/_b) i _hkv1 (af _ha), _hkv2 (af _hb, uuid-ordnede arrays
#                                    omvendt) og _hkv3 (af _ha, anden deceased_basis): før PAYLOAD_SHA_UKENDT; nu samme
#                                    TOTAL for _hkv1/_hkv2 og kun relation_person_create-linjen afviger for _hkv3.
#   fortolkning_efter_tekstrevision  (fix-bølgen, B4) _htr (af _ha): samme forslag citeret fra sæt 1 og fra sæt 2 (efter en
#                                    tekstrevision med ens klausuler; -v trin=tekstrevision) → grøn, to fortolkningslinjer.
#   aktoernavn_ukendt_fejler         (fix-bølgen, C1) _han (af _ha) med en ny kolonne person.testet_by_name →
#                                    INDHOLDSHASH_AKTOERNAVN_UKENDT (før: fjernet tavst, samme TOTAL).
#   tekst_idfri_sammensat_pk         (fix-bølgen, C2) på _han: et tekst-token mod en tabel med sammensat primærnøgle →
#                                    INDHOLDSHASH_NOEGLEREGEL_UGYLDIG (før: rå fejl »key must not be null«).
#   haendelse_slettet_fejler         (fix-bølgen, C3) _hhs (af _ha): p1's person_create-hændelse slettet uden om listen og
#                                    p2's slettet med en DELETE-listerække (-v trin=haendelse_slettet) → to
#                                    INDHOLDSHASH_RAEKKE_MANGLER med »AUDITPAYLOAD:« (før: grøn, auditpayload=2, tavst).
#   tekstrevision_samme_total        (PR 2, N1) den RIGTIGE source_text_revision under en import
#                                    (import-kontrol/test-tekstrevision.sql -v variant=a) i de friske baser _tr1 og _tr2
#                                    (sekvenserne rykket 1000 frem før fixturen): samme TOTAL; tekstversionen, den
#                                    forældede fortolkning og dispositionerne med text_id står i linjerne (før:
#                                    INDHOLDSHASH_JSON_NOEGLE_UKENDT for text_id, og evidence med batch_id/before_text_id råt).
#   tekstrevision_tilhoer_opdages    (PR 2, N2) samme revision, hvor ægteskabsforslagets parter peger på hinandens persona
#                                    (_tr3, -v variant=parter) eller ægtefællens mention på det gamle sæt tilhører en anden
#                                    persona (_tr4, -v variant=persona): TOTAL ≠ _tr1's, kun revisionens AUDITPAYLOAD-linje
#                                    afviger (før, med N1 alene: samme TOTAL, fordi persona-id'erne og fortolkningsnøglen
#                                    blev filtreret ud af kvitteringen).
#   record_uuid_noegler              (PR 2, Codex' smalle runde) unummererede poster med record_key 'record-' ||
#                                    private.deterministic_uuid(…) (planens designvalg 8): source_text_revision
#                                    (test-tekstrevision.sql -v noegle=…; _ru1, _ru2 med rykkede sekvenser, _ru3 med en
#                                    anden nøgle) og source_evidence → clause_evidence → interpretation_proposal
#                                    (test-klausulevidens.sql; _ke1, _ke2, _ke3 tilsvarende): samme TOTAL med samme
#                                    nøgle, anden TOTAL med en anden; nøglen står eksakt i AUDITPAYLOAD-linjerne. Før:
#                                    INDHOLDSHASH_JSON_UUID_RAA for element_id i evidenskolonnerne, ingen TOTAL.
#   aendring_opdages                 (Task 9) frisk base _hc med samme import plus en fjerde batch, der sætter én
#                                    importpersons koen (test-import.sql -v aendring=1) → TOTAL ≠ _ha's, og præcis én
#                                    linje (person) afviger. Derefter en opdigtet listerække (UPDATE på en eksisterende
#                                    række) → én ÆNDRET-linje (fix-bølgen A2: DELETE-grenen er flyttet til
#                                    slettet_raekke_fejler).
#   slettet_raekke_fejler            (PR 1's fix-bølge, A2) _hsl1/_hsl2 (af _ha) sletter hver sit eksisterende sted
#                                    (-v trin=slet_a/_b): før samme TOTAL ({"_slettet":true}); nu
#                                    INDHOLDSHASH_SLETTET_NOEGLE_MANGLER, præcis ét fund, ingen TOTAL.
#   kontrolraekke_aendret            (Codex MELLEM1) klon _kr: importen alene er grøn (importens creation_import-række
#                                    går forberedt → delvist skrevet); derefter ændrer en anden forbindelse import_key og
#                                    (på et nyt snapshot) source_id → IMPORT_SAMMENLIGNING_KONTROLTABEL med kolonnen.
#   manglende_raekke_fejler          (Task 9, fix-runde 1) på _hc: importens text_mention slettes uden om listen (indtil
#                                    L1a Task 2 person 2's person_external_id, som nu er personens nøgleanker)
#                                    → INDHOLDSHASH_RAEKKE_MANGLER, exit ≠ 0, ingen TOTAL; en opdigtet
#                                    listerække i en ukendt tabel → også INDHOLDSHASH_TABEL_UKENDT.
#   samme_total_paa_tvaers_af_kollation  (L1a Task 1) to friske baser: _kc med createdb --locale=C og _ki med
#                                    --locale-provider=icu --icu-locale=en-US; samme fixture med opdigtet
#                                    rendition_metadata {"B","a","_x","1x"} (nøgler, som C og ICU ordner forskelligt;
#                                    importen skriver dem i private.source_rendition.metadata, som ikke er undtaget) og
#                                    samme import. Kræver: basernes standardkollation ordner metadataens nøgler forskelligt
#                                    (reimport_canonical_json_text afviger, så testen kan blive rød), source_rendition står
#                                    i hashen, TOTAL ≠ _ha's (metadataen er synlig), og TOTAL _kc = TOTAL _ki.
#   struktur_under_import_groen      (L1a PR 2, Task 5) structure_create med den rigtige writer under importen
#   struktur_ingen_fremmed_aendring  testslaegt-st-import (struktur-fixture.sql, struktur-import.sql -v kollision=1) på
#   struktur_writer_samme_total      _hsw1 og _hsw2 (forskudte id'er): sammenlign.sql grøn, uberoert.sql UBEROERT_OK 0
#   struktur_writer_byttet_opdages   (et afvist forsøg med fixturpersonens linjekode IX), samme TOTAL; _hsw3 med linje II
#                                    under linje I (struktur-byttet.sql): TOTAL afviger, én lineage-linje.
#   persona_under_import_groen       (L1a PR 2, Task 6) S1 (source_evidence) og S2b (record_persona_create) med de
#   persona_ingen_fremmed_aendring   rigtige writere under importen testslaegt-pc-import (persona-fixture.sql,
#   persona_writer_samme_total       persona-import.sql -v afvist=1) på _hpc1 og _hpc2 (forskudte id'er): sammenlign.sql
#   persona_writer_byttet_opdages    grøn, uberoert.sql UBEROERT_OK 0 (et afvist forsøg; den fremmede persona uberørt),
#                                    samme TOTAL med en record-<uuid>-nøgle; _hpc3 med byttede personanøgler
#                                    (persona-byttet.sql): TOTAL afviger i personaernes mentionlinjer.
#   placering_under_import_groen     (L1a PR 2, Task 7) S0, S1 og S4 (header_evidence og record_placement) med de rigtige
#   placering_ingen_fremmed_aendring writere under importen testslaegt-pl-import (placering-fixture.sql med en fremmed
#   placering_writer_samme_total     slægt og to placeringer på samme kilde; placering-import.sql -v afvist=1) på _hrp1 og
#   placering_writer_byttet_opdages  _hrp2 (forskudte id'er): sammenlign.sql grøn, uberoert.sql UBEROERT_OK 0 (det afviste
#   placering_evidens_lukket         forsøg på den fremmede post; de fremmede placeringer uberørte), samme TOTAL med en
#                                    record-<uuid>-nøgle; _hrp3 med byttede numre/slægtled for p1 og p2 (rigtig writer,
#                                    -v byttet=1): TOTAL afviger i placerings- og afgørelseslinjerne. _hrp4 (klon af
#                                    _hrp1): afgørelsens evidence med en ukendt nøgle, et ukendt niveau i header_ids og en
#                                    rå værdi (placering-evidens.sql) → INDHOLDSHASH_JSON_NOEGLE_UKENDT/_JSON_UUID_RAA.
#   Hver indholdshash-kørsel, der skal være grøn, kræver exit 0, mangler=0, tabel_ukendt=0, fund=0 og TOTAL som sidste
#   linje.
# En negativ sammenligning tæller kun, hvis exit ≠ 0 kommer fra værktøjets egen fejl (linjen IMPORT_SAMMENLIGNING_FEJL
# og »division by zero« fra SELECT 1/0) og den forventede kode med den forventede nøgle står i udskriften.
set -euo pipefail
p=${1:?database-praefiks}
# Ruling 29: præfikset skal være et rent basenavn; med »=« eller mellemrum læser psql -d det som en forbindelsesstreng.
[[ "$p" =~ ^[a-z][a-z0-9_]*$ ]] || { echo "IMPORT_SAMMENLIGNING_NAVN_UGYLDIG: præfiks='$p' er ikke et rent basenavn (^[a-z][a-z0-9_]*\$)" >&2; exit 1; }
D=tests/sql/import-kontrol
[ -f "$D/snapshot.sql" ] && [ -f "$D/sammenlign.sql" ] && [ -f "$D/indholdshash.sql" ] && [ -f "$D/uberoert.sql" ] && [ -f "$D/hjaelpere.sql" ] && [ -f "$D/test-noegler.sql" ] && [ -f "$D/lokal-forbindelse.sh" ] || { echo "IMPORT_SAMMENLIGNING_TEST_FEJL: snapshot.sql/sammenlign.sql/indholdshash.sql/uberoert.sql/hjaelpere.sql/test-noegler.sql/lokal-forbindelse.sh mangler i $D (kør fra repo-roden)" >&2; exit 1; }
# Miljøet: kun en lokal server (fælles fail-closed vagt; IMPORT_MILJOE_IKKE_LOKAL før enhver forbindelse, se filen).
# shellcheck source=import-kontrol/lokal-forbindelse.sh
. "$D/lokal-forbindelse.sh"
lokal_miljoe
lokal_server postgres
echo "IMPORT_SAMMENLIGNING_MILJOE: PGHOST=${PGHOST:-} server=${LOKAL_SERVER:-unix-socket}"
T="${p}_t"; A="${p}_a"; U="${p}_u"; C="${p}_c"; M="${p}_m"; R="${p}_r"; F="${p}_f"
E="${p}_e"; E1="${p}_e1"; E2="${p}_e2"; S="${p}_s"; HA="${p}_ha"; HB="${p}_hb"; HC="${p}_hc"; KR="${p}_kr"
KC="${p}_kc"; KI="${p}_ki"; HS="${p}_hs"; HO="${p}_ho"; HT="${p}_ht"; HP="${p}_hp"; HX1="${p}_hx1"; HX2="${p}_hx2"
HN="${p}_hn"; HD="${p}_hd"; HV1="${p}_hv1"; HV2="${p}_hv2"; HV3="${p}_hv3"; HK1="${p}_hk1"; HK2="${p}_hk2"; HL="${p}_hl"
HSA="${p}_hsa"; HSB="${p}_hsb"; HSC="${p}_hsc"; HY="${p}_hy"
HQ="${p}_hq"; HPS="${p}_hps"; HF1="${p}_hf1"; HF2="${p}_hf2"; HF3="${p}_hf3"; HPA="${p}_hpa"; HPB="${p}_hpb"
EC="${p}_ec"; UB="${p}_ub"
HST1="${p}_hst1"; HST2="${p}_hst2"; HST3="${p}_hst3"; HSL1="${p}_hsl1"; HSL2="${p}_hsl2"; ER="${p}_er"; HDP1="${p}_hdp1"; HDP2="${p}_hdp2"; HDP3="${p}_hdp3"
HKV1="${p}_hkv1"; HKV2="${p}_hkv2"; HKV3="${p}_hkv3"; HTR="${p}_htr"; HAN="${p}_han"; HHS="${p}_hhs"
HSW1="${p}_hsw1"; HSW2="${p}_hsw2"; HSW3="${p}_hsw3"; HPC1="${p}_hpc1"; HPC2="${p}_hpc2"; HPC3="${p}_hpc3"
HRP1="${p}_hrp1"; HRP2="${p}_hrp2"; HRP3="${p}_hrp3"; HRP4="${p}_hrp4"
TR1="${p}_tr1"; TR2="${p}_tr2"; TR3="${p}_tr3"; TR4="${p}_tr4"; RU1="${p}_ru1"; RU2="${p}_ru2"; RU3="${p}_ru3"; KE1="${p}_ke1"; KE2="${p}_ke2"; KE3="${p}_ke3"
BASER=("$T" "$A" "$U" "$C" "$M" "$R" "$F" "$E" "$E1" "$E2" "$S" "$HA" "$HB" "$HC" "$KR" "$KC" "$KI" "$HS" "$HO" "$HT" "$HP" "$HX1" "$HX2"
       "$HN" "$HD" "$HV1" "$HV2" "$HV3" "$HK1" "$HK2" "$HL" "$HSA" "$HSB" "$HSC" "$HY" "$HQ" "$HPS" "$HF1" "$HF2" "$HF3" "$HPA" "$HPB"
       "$EC" "$UB" "$HST1" "$HST2" "$HST3" "$HSL1" "$HSL2" "$ER" "$HDP1" "$HDP2" "$HDP3" "$HKV1" "$HKV2" "$HKV3" "$HTR" "$HAN" "$HHS"
       "$HSW1" "$HSW2" "$HSW3" "$HPC1" "$HPC2" "$HPC3" "$HRP1" "$HRP2" "$HRP3" "$HRP4" "$TR1" "$TR2" "$TR3" "$TR4" "$RU1" "$RU2" "$RU3" "$KE1" "$KE2" "$KE3")
# sammenlign() bruger IMP_FAST som import_id, når den er sat (kontrolraekke_aendret ændrer import_key, som imp() slår op på).
IMP_FAST=
# Valgfrit 2. argument: en mappe, hvor sammenligningernes udskrifter (*.log) gemmes til eftersyn.
logmappe=${2:-}
tmp=$(mktemp -d); trap '[ -n "$logmappe" ] && mkdir -p "$logmappe" && cp "$tmp"/*.log "$logmappe"/ 2>/dev/null; rm -rf "$tmp"' EXIT

fail() { echo "IMPORT_SAMMENLIGNING_TEST_FEJL: $1" >&2; exit 1; }
q() { local out; out=$(env -u PGOPTIONS psql -X -q -v ON_ERROR_STOP=1 -d "$1" "${@:2}" 2>&1) \
  || { echo "$out" | tail -20 >&2; fail "psql ${*:2} fejlede på $1"; }; }
a() { env -u PGOPTIONS psql -X -At -v ON_ERROR_STOP=1 -d "$1" -c "$2"; }
koer() { local db=$1 fil=$2 out; shift 2
  out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -d "$db" "$@" -f "$fil" 2>&1) || { echo "$out" | tail -20 >&2; fail "$fil fejlede på $db"; }; }
snap() { local out
  out=$(env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -v navn="$2" -d "$1" -f "$D/snapshot.sql" 2>&1) \
    || { echo "$out" >&2; fail "snapshot $2 på $1 fejlede"; }
  grep -q "^IMPORT_SNAPSHOT_OK: navn=$2 " <<<"$out" || { echo "$out" >&2; fail "snapshot $2 på $1: OK-linjen mangler"; }; }
# sammenlign <db> <foer> <efter> <logfil>: kør værktøjet, gem udskrift og exit-kode.
sammenlign() { local rc=0
  env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -v foer="$2" -v efter="$3" -v import_id="${IMP_FAST:-$(imp "$1")}" -d "$1" \
    -f "$D/sammenlign.sql" > "$4" 2>&1 || rc=$?
  echo "$rc"; }
groen() { local rc; rc=$(sammenlign "$@")
  [ "$rc" = 0 ] && grep -q '^IMPORT_SAMMENLIGNING_OK: ' "$4" || { cat "$4" >&2; fail "sammenligning $2 → $3 på $1 var ikke grøn (exit $rc)"; }; }
# roed <db> <foer> <efter> <logfil> <kode> <nøgle>: exit ≠ 0 fra værktøjets egen fejl, og »<kode>: <nøgle> « står der.
roed() { local rc; rc=$(sammenlign "$1" "$2" "$3" "$4")
  [ "$rc" != 0 ] || { cat "$4" >&2; fail "sammenligning $2 → $3 på $1 var grøn, forventede $5"; }
  grep -q '^IMPORT_SAMMENLIGNING_FEJL: ' "$4" && grep -q 'division by zero' "$4" \
    || { cat "$4" >&2; fail "sammenligning $2 → $3 på $1 fejlede uden værktøjets egen fejl (exit $rc)"; }
  grep -qF "$5: $6 (" "$4" || { cat "$4" >&2; fail "sammenligning $2 → $3 på $1: forventede »$5: $6«"; }; }
# L1a Task 4. uberoert <db> <foer> <efter> <logfil> [tillad-fil]: kør uberoert.sql, gem udskrift og exit-kode.
uberoert() { local rc=0 til=()
  [ -n "${5:-}" ] && til=(-v tillad="$5")
  env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -v foer="$2" -v efter="$3" -v import_id="$(imp "$1")" ${til[@]+"${til[@]}"} -d "$1" \
    -f "$D/uberoert.sql" > "$4" 2>&1 || rc=$?
  echo "$rc"; }
# ub_groen <db> <foer> <efter> <logfil> <antal> [tillad-fil]: exit 0 og »UBEROERT_OK <antal>« som sidste linje.
ub_groen() { local rc; rc=$(uberoert "$1" "$2" "$3" "$4" "${6:-}")
  [ "$rc" = 0 ] && [ "$(tail -n 1 "$4")" = "UBEROERT_OK $5" ] \
    || { cat "$4" >&2; fail "uberoert $2 → $3 på $1: forventede exit 0 og UBEROERT_OK $5 som sidste linje (exit $rc)"; }; }
# ub_roed <db> <foer> <efter> <logfil> <kode> <nøgle> [tillad-fil]: exit ≠ 0 fra værktøjets egen fejl
# (IMPORT_UBEROERT_FEJL + division by zero), »<kode>: <nøgle> (« står der, og ingen UBEROERT_OK.
ub_roed() { local rc; rc=$(uberoert "$1" "$2" "$3" "$4" "${7:-}")
  [ "$rc" != 0 ] && grep -q '^IMPORT_UBEROERT_FEJL: ' "$4" && grep -q 'division by zero' "$4" && grep -qF "$5: $6 (" "$4" \
    && ! grep -q '^UBEROERT_OK' "$4" \
    || { cat "$4" >&2; fail "uberoert $2 → $3 på $1: forventede $5 for $6, exit ≠ 0 og ingen UBEROERT_OK (exit $rc)"; }; }
# L1a Task 5: IMP_NOEGLE vælger en anden import end den syntetiske (strukturtilfældene bruger testslaegt-st-import).
imp() { a "$1" "SELECT id FROM private.creation_import WHERE import_key='${IMP_NOEGLE:-testslaegt-s-import}'"; }
indst() { a "$1" "SELECT vaerdi FROM import_kontrol_test.indstilling WHERE navn='$2'"; }
felt() { sed -n "s/^IMPORT_SAMMENLIGNING: .*[ (]$2=\([0-9]*\).*/\1/p" "$1"; }
# Task 9. frisk <db>: en frisk base (schema.sql + db-rls.sql + committet fixture), ikke en klon af skabelonen.
frisk() { createdb "$1"; for f in tests/sql/evidence-promotion-bootstrap.sql schema.sql db-rls.sql; do q "$1" -f "$f"; done
  koer "$1" "$D/test-fixture.sql"; }
# idhash <db> <logfil>: kør indholdshash.sql (exit 0, OK-linjen, mangler=0, fund=0 og præcis én TOTAL-linje, som er
# udskriftens SIDSTE linje, kræves) og skriv TOTAL-værdien.
idhash() { local rc=0
  env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -v import_id="$(imp "$1")" -d "$1" -f "$D/indholdshash.sql" > "$2" 2>&1 || rc=$?
  [ "$rc" = 0 ] && grep -q '^INDHOLDSHASH_OK: ' "$2" && grep -q '^INDHOLDSHASH: .* mangler=0 tabel_ukendt=0 .* fund=0$' "$2" \
    && [ "$(grep -c '^TOTAL|' "$2")" = 1 ] && tail -n 1 "$2" | grep -q '^TOTAL|[0-9a-f]\{64\}$' \
    || { cat "$2" >&2; fail "indholdshash på $1 fejlede eller sluttede ikke med TOTAL (exit $rc)"; }
  tail -n 1 "$2" | sed -n 's/^TOTAL|\([0-9a-f]\{64\}\)$/\1/p'; }
# idhash_roed <db> <logfil> <kode> <nøgle>: exit ≠ 0 fra værktøjets egen fejl (INDHOLDSHASH_FEJL + division by zero),
# »<kode>: <nøgle> (« står der, og ingen TOTAL-linje.
idhash_roed() { local rc=0
  env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -v import_id="$(imp "$1")" -d "$1" -f "$D/indholdshash.sql" > "$2" 2>&1 || rc=$?
  [ "$rc" != 0 ] && grep -q '^INDHOLDSHASH_FEJL: ' "$2" && grep -q 'division by zero' "$2" && grep -qF "$3: $4 (" "$2" \
    && ! grep -q '^TOTAL|' "$2" && ! grep -q '^INDHOLDSHASH_OK: ' "$2" \
    || { cat "$2" >&2; fail "indholdshash på $1: forventede $3 for $4, exit ≠ 0 og ingen TOTAL (exit $rc)"; }; }
# idlinjer <logfil>: listens linjer »tabel|klasse|nettoeffekt|idfri_sha«, bytevis sorteret.
idlinjer() { grep -E '^[a-z_.]+\|[a-z]+\|(NY|ÆNDRET|SLETTET)\|[0-9a-f]{64}$' "$1" | LC_ALL=C sort; }
# bigintnoegler <db>: importens ikke-audit-nøgler på listen, hvis pk kun har tal (bigint-id'er), bytevis sorteret.
bigintnoegler() { a "$1" "SELECT DISTINCT tabel||' '||pk::text FROM private.creation_import_write
  WHERE import_id='$(imp "$1")' AND klasse<>'audit'
    AND NOT EXISTS (SELECT 1 FROM jsonb_each(pk) e WHERE jsonb_typeof(e.value)<>'number')" | LC_ALL=C sort; }

# Kun scriptets egne baser (præfikset) genoprettes.
for d in "${BASER[@]}"; do dropdb --if-exists "$d"; done

# Skabelonen: frisk schema.sql + db-rls.sql og den committede fixture (ingen import endnu).
createdb "$T"
for f in tests/sql/evidence-promotion-bootstrap.sql schema.sql db-rls.sql; do q "$T" -f "$f"; done
koer "$T" "$D/test-fixture.sql"
[ "$(a "$T" "SELECT count(*) FROM private.creation_import_write")" = 0 ] || fail "skabelonen har allerede listerækker"

# ---------- alt_fundet ----------
createdb -T "$T" "$A"
snap "$A" foer
koer "$A" "$D/test-import.sql"
snap "$A" efter
groen "$A" foer efter "$tmp/alt.log"
IMP=$(imp "$A")
# Uafhængig optælling (SQL her, ikke værktøjets egen): diffnøgler uden kontroltabellerne og listens nøgler i vinduet
# med anden nettoeffekt end »ingen«.
n_diff=$(a "$A" "SELECT count(*) FROM (SELECT tabel,pk,sha FROM import_kontrol.snapshot WHERE navn='foer') f
  FULL JOIN (SELECT tabel,pk,sha FROM import_kontrol.snapshot WHERE navn='efter') e ON e.tabel=f.tabel AND e.pk=f.pk
  WHERE (f.tabel IS NULL OR e.tabel IS NULL OR f.sha<>e.sha)
    AND coalesce(e.tabel,f.tabel) NOT IN ('private.creation_import','private.creation_import_batch','private.creation_import_write')")
n_liste=$(a "$A" "SELECT count(*) FROM (SELECT (array_agg(op ORDER BY id))[1] AS foerste, (array_agg(op ORDER BY id DESC))[1] AS sidste
  FROM private.creation_import_write
  WHERE import_id='$IMP' AND id>(SELECT max_write_id FROM import_kontrol.snapshot_graense WHERE navn='foer')
    AND id<=(SELECT max_write_id FROM import_kontrol.snapshot_graense WHERE navn='efter')
  GROUP BY tabel,pk) x WHERE NOT (foerste='INSERT' AND sidste='DELETE')")
[ "$n_diff" -gt 0 ] && [ "$n_diff" = "$n_liste" ] || { cat "$tmp/alt.log" >&2; fail "alt_fundet: $n_diff diffnøgler ≠ $n_liste listenøgler med nettoeffekt"; }
[ "$(felt "$tmp/alt.log" diffnoegler)" = "$n_diff" ] || fail "alt_fundet: værktøjets diffnoegler ≠ $n_diff"
[ "$(grep -cE '^(NY|ÆNDRET|SLETTET) ' "$tmp/alt.log")" = "$n_diff" ] || fail "alt_fundet: ikke én udskrevet linje pr. diffrække"
echo "OK alt_fundet ($n_diff diffnøgler = $n_liste listenøgler)"

# ---------- uberoert_nul_i_l1a (L1a Task 4) ----------
# Den syntetiske import peger ikke ind i eksisterende rækker: ingen fremmed række er ændret mellem foer og efter.
# Ikke tomt: før-snapshottet har eksisterende rækker uden for kontroltabellerne, og vinduet har importens listerækker.
ub_groen "$A" foer efter "$tmp/ub0.log" 0
n_eks=$(sed -n 's/^IMPORT_UBEROERT: .* eksisterende=\([0-9]*\) .*/\1/p' "$tmp/ub0.log")
n_ublr=$(sed -n 's/^IMPORT_UBEROERT: .* listeraekker=\([0-9]*\) .*/\1/p' "$tmp/ub0.log")
[ -n "$n_eks" ] && [ "$n_eks" -gt 0 ] && [ "$n_ublr" = "$(felt "$tmp/alt.log" listeraekker)" ] \
  || { cat "$tmp/ub0.log" >&2; fail "uberoert_nul_i_l1a: før-snapshottet uden eksisterende rækker, eller vinduets listerækker ≠ sammenligningens"; }
echo "OK uberoert_nul_i_l1a (UBEROERT_OK 0; $n_eks eksisterende rækker prøvet, $n_ublr listerækker i vinduet)"

# ---------- midlertidig_kun_paa_listen, del 1: kvitteringerne ----------
# Vinduet rummer kvitteringernes INSERT+DELETE (klasse midlertidig, nettoeffekt ingen), og alt_fundet var grøn.
[ "$(a "$A" "SELECT count(*) FROM private.creation_import_write WHERE import_id='$IMP' AND klasse='midlertidig'")" = 4 ] \
  || fail "midlertidig_kun_paa_listen: forventede 4 kvitteringsrækker på listen"
[ "$(felt "$tmp/alt.log" ingen)" = 2 ] || { cat "$tmp/alt.log" >&2; fail "midlertidig_kun_paa_listen: forventede 2 nøgler med nettoeffekt ingen"; }

# ---------- vindue_kun_egne_raekker ----------
snap "$A" foer_replay
koer "$A" "$D/test-replay.sql"
snap "$A" efter_replay
groen "$A" foer_replay efter_replay "$tmp/replay.log"
auth=$(a "$A" "SELECT pk::text FROM private.creation_import_write WHERE element_id='replay' AND after_sha256 IS NOT NULL
  AND id>(SELECT max_write_id FROM import_kontrol.snapshot_graense WHERE navn='foer_replay')")
[ -n "$auth" ] || fail "vindue_kun_egne_raekker: replay-logningen mangler"
[ "$(felt "$tmp/replay.log" diffnoegler)" = 1 ] && [ "$(felt "$tmp/replay.log" listeraekker)" = 1 ] \
  && grep -qxF "NY private.reimport_authorization $auth" "$tmp/replay.log" \
  || { cat "$tmp/replay.log" >&2; fail "vindue_kun_egne_raekker: vinduet skulle kun se autorisationen $auth"; }
groen "$A" foer efter_replay "$tmp/hele.log"

# Klonerne til de negative tilfælde tages nu, før den efterladte batch.
createdb -T "$A" "$U"; createdb -T "$A" "$C"; createdb -T "$A" "$M"; createdb -T "$A" "$E"; createdb -T "$A" "$UB"; createdb -T "$A" "$ER"

koer "$A" "$D/test-efterladt-batch.sql"
rc=0; env -u PGOPTIONS psql -X -v ON_ERROR_STOP=1 -v navn=efterladt -d "$A" -f "$D/snapshot.sql" > "$tmp/efterladt.log" 2>&1 || rc=$?
batch=$(indst "$A" efterladt_batch)
[ "$rc" != 0 ] && grep -q "^IMPORT_SNAPSHOT_AABEN_BATCH: .*$batch" "$tmp/efterladt.log" && grep -q 'division by zero' "$tmp/efterladt.log" \
  || { cat "$tmp/efterladt.log" >&2; fail "vindue_kun_egne_raekker: snapshot med efterladt open batch blev ikke afvist (exit $rc)"; }
[ "$(a "$A" "SELECT (SELECT count(*) FROM import_kontrol.snapshot WHERE navn='efterladt')+(SELECT count(*) FROM import_kontrol.snapshot_graense WHERE navn='efterladt')")" = 0 ] \
  || fail "vindue_kun_egne_raekker: den afviste snapshot efterlod rækker"
echo "OK vindue_kun_egne_raekker"

# ---------- fremmed_update_af_logget_noegle ----------
person=$(a "$U" "SELECT pk::text FROM private.creation_import_write WHERE import_id='$(imp "$U")' AND tabel='person' AND op='INSERT' ORDER BY id LIMIT 1")
a "$U" "UPDATE public.person SET koen='ukendt' WHERE id=('$person'::jsonb->>'id')::bigint" >/dev/null
# Uden nyt snapshot: indholdskontrollen læser den aktuelle række, så værktøjet melder ændringen efter snapshottet.
roed "$U" foer efter_replay "$tmp/u-gammel.log" IMPORT_SAMMENLIGNING_AENDRET_EFTER_SNAPSHOT "person $person"
snap "$U" efter_fremmed
roed "$U" foer efter_fremmed "$tmp/u.log" IMPORT_SAMMENLIGNING_INDHOLD_AFVIGER "person $person"
event=$(a "$C" "SELECT pk::text FROM private.creation_import_write WHERE import_id='$(imp "$C")' AND tabel='change_event' AND op='INSERT' ORDER BY id LIMIT 1")
a "$C" "UPDATE public.change_event SET efter=coalesce(efter,'{}'::jsonb)||'{\"testslaegt\":\"fremmed\"}'::jsonb WHERE id=('$event'::jsonb->>'id')::bigint" >/dev/null
snap "$C" efter_fremmed
roed "$C" foer efter_fremmed "$tmp/c.log" IMPORT_SAMMENLIGNING_INDHOLD_AFVIGER "change_event $event"
echo "OK fremmed_update_af_logget_noegle"

# ---------- uberoert_cache_afvist_uden_tilladelse og uberoert_tilladelsesliste (L1a Task 4) ----------
# Klon _ub af _a (efter import og replay): en anden forbindelse ændrer kun visning_navn (cache) på fixturens linkperson,
# som fandtes før importen og ikke er oprettet af den. Uden tilladelsesliste afvises enhver fremmed ændring (designvalg
# 13); med en tilladelsesliste, der opregner (person, pk, visning_navn) med en grund, er den den ene tilladte.
link=$(indst "$UB" l0s.link)
[ -n "$link" ] && [ "$(a "$UB" "SELECT count(*) FROM private.creation_import_write WHERE tabel='person' AND pk=jsonb_build_object('id',$link::bigint)")" = 0 ] \
  || fail "uberoert: linkpersonen mangler eller står på listen"
lpk="{\"id\": $link}"
a "$UB" "UPDATE public.person SET visning_navn=coalesce(visning_navn,'')||' (fremmed)' WHERE id=$link" >/dev/null
snap "$UB" efter_ub
ub_roed "$UB" foer efter_ub "$tmp/ub1.log" IMPORT_UBEROERT_AFVIGER "person $lpk"
grep -qF "IMPORT_UBEROERT_AFVIGER: person $lpk (kolonner {visning_navn}" "$tmp/ub1.log" \
  && grep -qxF "FREMMED|ÆNDRET|person|$lpk|{visning_navn}|∅|afvist" "$tmp/ub1.log" \
  && [ "$(sed -n 's/^IMPORT_UBEROERT: .* fund=\([0-9]*\)$/\1/p' "$tmp/ub1.log")" = 1 ] \
  || { cat "$tmp/ub1.log" >&2; fail "uberoert_cache_afvist_uden_tilladelse: forventede præcis ét fund med visning_navn i den opregnede liste"; }
echo "OK uberoert_cache_afvist_uden_tilladelse"
# Tilladelseslisten: TSV »tabel<TAB>pk<TAB>kolonne<TAB>grund« (pk sammenlignes som jsonb, så mellemrum er ligegyldige).
printf '# opdigtet tilladelsesliste (L1a Task 4)\nperson\t{"id":%s}\tvisning_navn\tL1b-test: opdigtet grund, personen peges på\n' "$link" > "$tmp/tillad-ok.tsv"
ub_groen "$UB" foer efter_ub "$tmp/ub2.log" 1 "$tmp/tillad-ok.tsv"
grep -qxF "FREMMED|ÆNDRET|person|$lpk|{visning_navn}|∅|tilladt" "$tmp/ub2.log" \
  || { cat "$tmp/ub2.log" >&2; fail "uberoert_tilladelsesliste: personen står ikke som tilladt i den opregnede liste"; }
printf 'person\t{"id":%s}\tvisning_foedt\tL1b-test: en anden kolonne\n' "$link" > "$tmp/tillad-anden.tsv"
ub_roed "$UB" foer efter_ub "$tmp/ub3.log" IMPORT_UBEROERT_AFVIGER "person $lpk" "$tmp/tillad-anden.tsv"
printf 'person\t{"id":%s}\tvisning_navn\t  \n' "$link" > "$tmp/tillad-uden-grund.tsv"
ub_roed "$UB" foer efter_ub "$tmp/ub4.log" IMPORT_UBEROERT_TILLAD_UGYLDIG "linje 1" "$tmp/tillad-uden-grund.tsv"
printf 'person\t{"id":%s}\tvisning_navn\tL1b-test\nperson\t{"id":%s}\tkoen\tL1b-test: ikke cache\n' "$link" "$link" > "$tmp/tillad-ikke-cache.tsv"
ub_roed "$UB" foer efter_ub "$tmp/ub5.log" IMPORT_UBEROERT_TILLAD_UGYLDIG "linje 2" "$tmp/tillad-ikke-cache.tsv"
# En eksisterende række, importen sletter og indsætter igen i vinduet (DELETE+INSERT på listen, som regen_person_visning
# gør med slaegtsnavn_karantaene), er ikke importens egen: kun en INSERT før foer gør den til importens. Opdigtede
# listerækker (som på _m) for linkpersonen i importens seneste batch, efter efter_ub → stadig AFVIGER med elementet.
IMPUB=$(imp "$UB")
ub_batch=$(a "$UB" "SELECT batch_id FROM private.creation_import_write WHERE import_id='$IMPUB' ORDER BY id DESC LIMIT 1")
for op in DELETE INSERT; do
  a "$UB" "INSERT INTO private.creation_import_write(import_id,batch_id,element_id,seq,tabel,pk,op,klasse,egen)
    SELECT '$IMPUB','$ub_batch','opdigtet',(SELECT max(seq)+1 FROM private.creation_import_write WHERE batch_id='$ub_batch'),
           'person',jsonb_build_object('id',$link::bigint),'$op','slettes',true" >/dev/null
done
snap "$UB" efter_ub2
ub_roed "$UB" foer efter_ub2 "$tmp/ub6.log" IMPORT_UBEROERT_AFVIGER "person $lpk"
grep -qxF "FREMMED|ÆNDRET|person|$lpk|{visning_navn}|opdigtet|afvist" "$tmp/ub6.log" \
  || { cat "$tmp/ub6.log" >&2; fail "uberoert_tilladelsesliste: linkpersonen med DELETE+INSERT i vinduet står ikke som fremmed med elementet"; }
echo "OK uberoert_tilladelsesliste (opregnet med grund → UBEROERT_OK 1; anden kolonne → AFVIGER; uden grund og ikke-cache → TILLAD_UGYLDIG; DELETE+INSERT i vinduet er stadig fremmed)"

# ---------- uberoert_tillad_formatfejl (Task 4 fix-runde 1, I1) ----------
# Tilladelsesfilen fail-closed: en fil, der ikke findes, en linje med fem felter (ellers gyldig: uden antalskontrollen
# blev den accepteret) og pk, der ikke er et json-objekt (et array og ikke-json) → hver IMPORT_UBEROERT_TILLAD_UGYLDIG.
ub_roed "$UB" foer efter_ub "$tmp/ub7.log" IMPORT_UBEROERT_TILLAD_UGYLDIG "fil $tmp/findes-ikke.tsv" "$tmp/findes-ikke.tsv"
grep -qF "IMPORT_UBEROERT_TILLAD_UGYLDIG: fil $tmp/findes-ikke.tsv (filen findes ikke eller kan ikke læses)" "$tmp/ub7.log" \
  || { cat "$tmp/ub7.log" >&2; fail "uberoert_tillad_formatfejl: forventede »filen findes ikke eller kan ikke læses«"; }
printf 'person\t{"id":%s}\tvisning_navn\tL1b-test\tekstra felt\n' "$link" > "$tmp/tillad-fem.tsv"
ub_roed "$UB" foer efter_ub "$tmp/ub8.log" IMPORT_UBEROERT_TILLAD_UGYLDIG "linje 1" "$tmp/tillad-fem.tsv"
grep -qF 'IMPORT_UBEROERT_TILLAD_UGYLDIG: linje 1 (forventede 4 tab-adskilte felter (tabel, pk, kolonne, grund), fandt 5)' "$tmp/ub8.log" \
  || { cat "$tmp/ub8.log" >&2; fail "uberoert_tillad_formatfejl: forventede afvisning af fem felter"; }
printf 'person\t[%s]\tvisning_navn\tL1b-test: pk som array\nperson\tikke-json\tvisning_navn\tL1b-test: pk ikke json\n' "$link" > "$tmp/tillad-pk.tsv"
ub_roed "$UB" foer efter_ub "$tmp/ub9.log" IMPORT_UBEROERT_TILLAD_UGYLDIG "linje 1" "$tmp/tillad-pk.tsv"
grep -qF 'IMPORT_UBEROERT_TILLAD_UGYLDIG: linje 1 (pk er ikke et json-objekt)' "$tmp/ub9.log" \
  && grep -qF 'IMPORT_UBEROERT_TILLAD_UGYLDIG: linje 2 (pk er ikke et json-objekt)' "$tmp/ub9.log" \
  || { cat "$tmp/ub9.log" >&2; fail "uberoert_tillad_formatfejl: forventede afvisning af pk som array og som ikke-json"; }
echo "OK uberoert_tillad_formatfejl (fil findes ikke, fem felter, pk som array og ikke-json → TILLAD_UGYLDIG)"

# ---------- uberoert_genindsat_foer_foer (Task 4 fix-runde 1, C1) ----------
# ub6's opdigtede DELETE+INSERT for linkpersonen ligger nu FØR et nyt foer-snapshot. Rækken fandtes før importen (dens
# første listerække er DELETE), så den er ikke importens egen. En anden forbindelse ændrer visning_navn i vinduet, og en
# opdigtet UPDATE-listerække med korrekt after_sha256 logger det (som en L1b-writers regen): sammenlign.sql er grøn
# (listen er fuldstændig), men uberoert.sql skal opregne personen → AFVIGER med elementet.
snap "$UB" foer_ub3
a "$UB" "UPDATE public.person SET visning_navn=visning_navn||' (igen)' WHERE id=$link" >/dev/null
a "$UB" "INSERT INTO private.creation_import_write(import_id,batch_id,element_id,seq,tabel,pk,op,klasse,egen,kolonner,after_sha256)
  SELECT '$IMPUB','$ub_batch','opdigtet-regen',(SELECT max(seq)+1 FROM private.creation_import_write WHERE batch_id='$ub_batch'),
         'person',jsonb_build_object('id',$link::bigint),'UPDATE','projektion',false,ARRAY['visning_navn'],
         private.creation_import_after_sha('person',jsonb_build_object('id',$link::bigint))" >/dev/null
snap "$UB" efter_ub3
groen "$UB" foer_ub3 efter_ub3 "$tmp/ub10s.log"
ub_roed "$UB" foer_ub3 efter_ub3 "$tmp/ub10.log" IMPORT_UBEROERT_AFVIGER "person $lpk"
grep -qxF "FREMMED|ÆNDRET|person|$lpk|{visning_navn}|opdigtet-regen|afvist" "$tmp/ub10.log" \
  || { cat "$tmp/ub10.log" >&2; fail "uberoert_genindsat_foer_foer: linkpersonen står ikke som fremmed med elementet"; }
echo "OK uberoert_genindsat_foer_foer (DELETE+INSERT før foer gør ikke en ældre række til importens; sammenlign grøn, uberoert AFVIGER)"

# ---------- kolonnebillede_mangler (Task 4 fix-runde 1, I1) ----------
# Kolonnebilledet fjernes som ejer fra foer_ub3's række for linkpersonen (som et snapshot taget med en ældre
# snapshot.sql): sammenlign.sql → KOLONNE_IKKE_PAA_LISTEN med »kolonnebilledet mangler«, uberoert.sql → AFVIGER med
# samme forklaring.
a "$UB" "UPDATE import_kontrol.snapshot SET kolonner=NULL WHERE navn='foer_ub3' AND tabel='person' AND pk=jsonb_build_object('id',$link::bigint)" >/dev/null
roed "$UB" foer_ub3 efter_ub3 "$tmp/ub11s.log" IMPORT_SAMMENLIGNING_KOLONNE_IKKE_PAA_LISTEN "person $lpk"
grep -qF "IMPORT_SAMMENLIGNING_KOLONNE_IKKE_PAA_LISTEN: person $lpk (kolonnebilledet mangler i snapshot foer_ub3" "$tmp/ub11s.log" \
  && [ "$(felt "$tmp/ub11s.log" fund)" = 1 ] \
  || { cat "$tmp/ub11s.log" >&2; fail "kolonnebillede_mangler: sammenlign.sql meldte ikke det manglende kolonnebillede (præcis ét fund)"; }
ub_roed "$UB" foer_ub3 efter_ub3 "$tmp/ub11.log" IMPORT_UBEROERT_AFVIGER "person $lpk"
grep -qF "IMPORT_UBEROERT_AFVIGER: person $lpk (kolonnebilledet mangler i snapshot foer_ub3 eller efter_ub3" "$tmp/ub11.log" \
  && grep -qxF "FREMMED|ÆNDRET|person|$lpk|{?}|opdigtet-regen|afvist" "$tmp/ub11.log" \
  || { cat "$tmp/ub11.log" >&2; fail "kolonnebillede_mangler: uberoert.sql meldte ikke det manglende kolonnebillede"; }
echo "OK kolonnebillede_mangler (sammenlign.sql og uberoert.sql melder et manglende kolonnebillede)"

# ---------- uberoert_slettet_fremmed (Task 4 fix-runde 1, I1) ----------
# L1b Task 18 ændrer denne forventning (planens Task 18: »uberoert.sql får afledte karantænesletninger som tilladt afledning«).
# Før: enhver slettet fremmed række afvistes. Nu: en slettet fremmed række i en AFLEDT tabel (private.creation_import_afledt_tabel;
# regen_person_visning sletter slaegtsnavn_karantaene også for en fremmed person, schema.sql) er en afledning og tilladt uden
# tilladelse, mens en slettet fremmed række i en ikke-afledt tabel stadig afvises med {*}, også med en gyldig tilladelse.
# En fremmed række i den afledte tabel (slaegtsnavn_karantaene for linkpersonen, opdigtet) og en fremmed note (ikke afledt, opdigtet)
# indsættes før foer_ub4 og slettes af en anden forbindelse i vinduet: karantænen står som SLETTET og tilladt (også i den
# opregnede liste; en tilladelse for dens cache-kolonne bliver ubrugt), noten som SLETTET og afvist (præcis ét fund).
[ "$(a "$UB" "SELECT count(*) FROM public.slaegtsnavn_karantaene WHERE person_id=$link")" = 0 ] \
  || fail "uberoert_slettet_fremmed: linkpersonen har allerede en karantænerække"
a "$UB" "INSERT INTO public.slaegtsnavn_karantaene(person_id,n_distinct) VALUES ($link,2)" >/dev/null
nid=$(a "$UB" "WITH ny AS (INSERT INTO public.note(target_type,target_id,indhold) VALUES ('person',$link,'opdigtet note') RETURNING id) SELECT id FROM ny")
snap "$UB" foer_ub4
a "$UB" "DELETE FROM public.slaegtsnavn_karantaene WHERE person_id=$link" >/dev/null
a "$UB" "DELETE FROM public.note WHERE id=$nid" >/dev/null
snap "$UB" efter_ub4
kpk="{\"person_id\": $link}"
npk="{\"id\": $nid}"
ub_roed "$UB" foer_ub4 efter_ub4 "$tmp/ub12.log" IMPORT_UBEROERT_AFVIGER "note $npk"
grep -qF "IMPORT_UBEROERT_AFVIGER: note $npk (kolonner {*}; rækken er slettet og kan ikke tillades" "$tmp/ub12.log" \
  && grep -qxF "FREMMED|SLETTET|note|$npk|{*}|∅|afvist" "$tmp/ub12.log" \
  && grep -qxF "FREMMED|SLETTET|slaegtsnavn_karantaene|$kpk|{*}|∅|tilladt" "$tmp/ub12.log" \
  && ! grep -q "IMPORT_UBEROERT_AFVIGER: slaegtsnavn_karantaene" "$tmp/ub12.log" \
  && [ "$(sed -n 's/^IMPORT_UBEROERT: .* fund=\([0-9]*\)$/\1/p' "$tmp/ub12.log")" = 1 ] \
  || { cat "$tmp/ub12.log" >&2; fail "uberoert_slettet_fremmed: noten skal stå som SLETTET og afvist, karantænen som SLETTET og tilladt (præcis ét fund)"; }
printf 'slaegtsnavn_karantaene\t{"person_id":%s}\tn_distinct\tL1b-test: regen sletter karantænen\n' "$link" > "$tmp/tillad-slettet.tsv"
ub_roed "$UB" foer_ub4 efter_ub4 "$tmp/ub13.log" IMPORT_UBEROERT_AFVIGER "note $npk" "$tmp/tillad-slettet.tsv"
grep -qxF "TILLAD_UBRUGT|linje 1|slaegtsnavn_karantaene|$kpk|n_distinct" "$tmp/ub13.log" \
  && ! grep -q 'IMPORT_UBEROERT_TILLAD_UGYLDIG' "$tmp/ub13.log" \
  || { cat "$tmp/ub13.log" >&2; fail "uberoert_slettet_fremmed: tilladelsen skulle være gyldig, men ubrugt"; }
echo "OK uberoert_slettet_fremmed (SLETTET fremmed række → afledt tabel tilladt, ikke-afledt AFVIGER {*}, også med en gyldig tilladelse)"

# ---------- uberoert_roert_uden_nettoeffekt (PR 1's fix-bølge, A3) ----------
# Klon _er af _a. Importens listerækker rører fixturens linkperson (eksisterende, ikke importens) frem og tilbage
# (test-batch-aendret.sql -v trin=roert: to opdigtede UPDATE-listerækker med koen; en rigtig batch afvises af finalize med
# IMPORT_KONTROL_FREMMED_RAEKKE), så rækken er uændret. sammenlign.sql er grøn (listens fuldstændighed: ÆNDRET uden diff er
# undtaget); før gav uberoert.sql UBEROERT_OK 0, nu RØRT → AFVIGER med elementet (designvalg 13: importen må slet ikke røre
# Reventlow). Derefter samme mønster for cache-kolonnen visning_navn: uden tilladelse AFVIGER, opregnet → UBEROERT_OK 1
# (samme cache-regel som en nettoændring). Til sidst den dokumenterede rest: en anden sessions ændring og tilbagerulning
# UDEN listerække er usynlig (UBEROERT_OK 0).
snap "$ER" foer_r
koer "$ER" "$D/test-batch-aendret.sql" -v trin=roert
snap "$ER" efter_r
rpk=$(indst "$ER" roert_person)
groen "$ER" foer_r efter_r "$tmp/er_s.log"
[ "$(felt "$tmp/er_s.log" diffnoegler)" = 0 ] && [ "$(felt "$tmp/er_s.log" listeraekker)" = 2 ] \
  || { cat "$tmp/er_s.log" >&2; fail "uberoert_roert_uden_nettoeffekt: forventede ingen diff og to listerækker"; }
ub_roed "$ER" foer_r efter_r "$tmp/er1.log" IMPORT_UBEROERT_AFVIGER "person $rpk"
grep -qxF "FREMMED|RØRT|person|$rpk|{koen}|test-roert-fremmed|afvist" "$tmp/er1.log" \
  && grep -qF "IMPORT_UBEROERT_AFVIGER: person $rpk (kolonner {koen}; rørt uden nettoeffekt; uden tilladelse {koen}; element test-roert-fremmed" "$tmp/er1.log" \
  && [ "$(sed -n 's/^IMPORT_UBEROERT: .* fund=\([0-9]*\)$/\1/p' "$tmp/er1.log")" = 1 ] \
  || { cat "$tmp/er1.log" >&2; fail "uberoert_roert_uden_nettoeffekt: linkpersonen står ikke som RØRT og afvist (præcis ét fund)"; }
# Cache: visning_navn ændret og sat tilbage som ejer, to opdigtede UPDATE-listerækker med kolonnen visning_navn.
IMPER=$(imp "$ER"); er_batch=$(a "$ER" "SELECT batch_id FROM private.creation_import_write WHERE import_id='$IMPER' ORDER BY id DESC LIMIT 1")
rid=$(echo "$rpk" | sed 's/[^0-9]//g')
snap "$ER" foer_r2
a "$ER" "UPDATE public.person SET visning_navn=coalesce(visning_navn,'')||' (midlertidig)' WHERE id=$rid" >/dev/null
a "$ER" "UPDATE public.person SET visning_navn=nullif(regexp_replace(visning_navn,' \(midlertidig\)$',''),'') WHERE id=$rid" >/dev/null
for i in 1 2; do
  a "$ER" "INSERT INTO private.creation_import_write(import_id,batch_id,element_id,seq,tabel,pk,op,klasse,egen,kolonner)
    SELECT '$IMPER','$er_batch','test-roert-cache',(SELECT max(seq)+1 FROM private.creation_import_write WHERE batch_id='$er_batch'),
           'person','$rpk'::jsonb,'UPDATE','projektion',false,ARRAY['visning_navn']" >/dev/null
done
snap "$ER" efter_r2
[ "$(a "$ER" "SELECT count(*) FROM import_kontrol.snapshot f JOIN import_kontrol.snapshot e ON e.tabel=f.tabel AND e.pk=f.pk
  WHERE f.navn='foer_r2' AND e.navn='efter_r2' AND f.tabel='person' AND f.pk='$rpk'::jsonb AND f.sha=e.sha")" = 1 ] \
  || fail "uberoert_roert_uden_nettoeffekt: linkpersonen er ikke uændret mellem foer_r2 og efter_r2"
ub_roed "$ER" foer_r2 efter_r2 "$tmp/er2.log" IMPORT_UBEROERT_AFVIGER "person $rpk"
grep -qxF "FREMMED|RØRT|person|$rpk|{visning_navn}|test-roert-cache|afvist" "$tmp/er2.log" \
  || { cat "$tmp/er2.log" >&2; fail "uberoert_roert_uden_nettoeffekt: cache-rørt linkperson står ikke som afvist"; }
printf 'person\t%s\tvisning_navn\tfix-bølge-test: opdigtet grund\n' "$rpk" > "$tmp/tillad-roert.tsv"
ub_groen "$ER" foer_r2 efter_r2 "$tmp/er3.log" 1 "$tmp/tillad-roert.tsv"
grep -qxF "FREMMED|RØRT|person|$rpk|{visning_navn}|test-roert-cache|tilladt" "$tmp/er3.log" \
  || { cat "$tmp/er3.log" >&2; fail "uberoert_roert_uden_nettoeffekt: den opregnede cache-kolonne gjorde ikke RØRT tilladt"; }
# Den dokumenterede rest: en anden forbindelse ændrer koen og sætter den tilbage, ingen listerække → usynlig.
snap "$ER" foer_r3
koen0=$(a "$ER" "SELECT coalesce(koen,'NULL') FROM public.person WHERE id=$rid")
a "$ER" "UPDATE public.person SET koen=CASE WHEN koen IS NOT DISTINCT FROM 'kvinde' THEN 'mand' ELSE 'kvinde' END WHERE id=$rid" >/dev/null
a "$ER" "UPDATE public.person SET koen=nullif('$koen0','NULL') WHERE id=$rid" >/dev/null
snap "$ER" efter_r3
ub_groen "$ER" foer_r3 efter_r3 "$tmp/er4.log" 0
echo "OK uberoert_roert_uden_nettoeffekt (listerækker uden nettoeffekt på en fremmed række → RØRT/AFVIGER; cache-kolonne opregnet → tilladt; fremmed tilbagerulning uden listerække usynlig)"

# ---------- midlertidig_kun_paa_listen, del 2: opdigtede listenøgler uden diff ----------
# Indsat som ejer direkte i listen (efter importen, før snapshottet efter_opdigtet, altså i vinduet):
#   person -990099                    enlig INSERT, slettes, i den seneste batch         → netto NY uden diff;
#   person -990098                    INSERT+DELETE, slettes, i den seneste batch        → netto ingen uden for midlertidig;
#   person_create_receipt -990097     INSERT i den første batch, DELETE i den seneste, midlertidig → ingen på tværs af batches.
# Kvitteringerne (midlertidig, INSERT+DELETE i samme batch) står også i vinduet og må ikke give fund.
IMPM=$(imp "$M")
forste_batch=$(a "$M" "SELECT batch_id FROM private.creation_import_write WHERE import_id='$IMPM' ORDER BY id LIMIT 1")
sidste_batch=$(a "$M" "SELECT batch_id FROM private.creation_import_write WHERE import_id='$IMPM' ORDER BY id DESC LIMIT 1")
opdigt() { a "$M" "INSERT INTO private.creation_import_write(import_id,batch_id,element_id,seq,tabel,pk,op,klasse,egen)
  SELECT '$IMPM','$1','opdigtet',(SELECT max(seq)+1 FROM private.creation_import_write WHERE batch_id='$1'),'$2','$3'::jsonb,'$4','$5',true" >/dev/null; }
opdigt "$sidste_batch" person '{"id":-990099}' INSERT slettes
opdigt "$sidste_batch" person '{"id":-990098}' INSERT slettes
opdigt "$sidste_batch" person '{"id":-990098}' DELETE slettes
opdigt "$forste_batch" private.person_create_receipt '{"person_id":-990097}' INSERT midlertidig
opdigt "$sidste_batch" private.person_create_receipt '{"person_id":-990097}' DELETE midlertidig
snap "$M" efter_opdigtet
roed "$M" foer efter_opdigtet "$tmp/m.log" IMPORT_SAMMENLIGNING_KUN_PAA_LISTEN 'person {"id": -990099}'
grep -qF 'IMPORT_SAMMENLIGNING_KUN_PAA_LISTEN: person {"id": -990098} (liste=ingen uden for klassen midlertidig' "$tmp/m.log" \
  && grep -qF 'IMPORT_SAMMENLIGNING_KUN_PAA_LISTEN: private.person_create_receipt {"person_id": -990097} (liste=ingen på tværs af batches' "$tmp/m.log" \
  || { cat "$tmp/m.log" >&2; fail "midlertidig_kun_paa_listen: nettoeffekt ingen uden for midlertidig/samme batch blev ikke fundet"; }
[ "$(felt "$tmp/m.log" fund)" = 3 ] || { cat "$tmp/m.log" >&2; fail "midlertidig_kun_paa_listen: forventede præcis tre fund (kvitteringerne må ikke give fejl)"; }
echo "OK midlertidig_kun_paa_listen"

# ---------- aendret_slettet_audit (fix-runde 1, I2) ----------
# På _e (klon af _a efter replayen): autorisationen committes FØR før-snapshottet, batchen efter (gatewayens
# apply-tilstand). Grøn med ÆNDRET for identiteten (række fra før vinduet, rigtig writer) og for autorisationen (audit,
# fandtes før vinduet), SLETTET for importens text_mention fra batch 2, og ingen diff for personen, hvis koen blev ændret
# frem og tilbage (listen: to UPDATE'er, netto ÆNDRET uden diff, undtaget).
koer "$E" "$D/test-batch-aendret.sql" -v trin=autoriser
snap "$E" foer_aendret
koer "$E" "$D/test-batch-aendret.sql" -v trin=batch
snap "$E" efter_aendret
groen "$E" foer_aendret efter_aendret "$tmp/aendret.log"
eauth=$(a "$E" "SELECT jsonb_build_object('id',vaerdi)::text FROM import_kontrol_test.indstilling WHERE navn='aendret_auth'")
eident=$(indst "$E" aendret_identitet); eslet=$(indst "$E" aendret_slettet); euden=$(indst "$E" aendret_uden_diff)
grep -qxF "ÆNDRET private.reimport_authorization $eauth" "$tmp/aendret.log" \
  && grep -qxF "ÆNDRET private.source_persona_identity $eident" "$tmp/aendret.log" \
  && grep -qxF "SLETTET text_mention $eslet" "$tmp/aendret.log" \
  && ! grep -qF " person $euden" "$tmp/aendret.log" \
  || { cat "$tmp/aendret.log" >&2; fail "aendret_slettet_audit: forventede ÆNDRET (audit + identitet), SLETTET og ingen diff for $euden"; }
[ "$(a "$E" "SELECT count(*) FROM private.creation_import_write WHERE batch_id='$(indst "$E" aendret_batch)' AND tabel='person'
  AND pk='$euden'::jsonb AND op='UPDATE'")" = 2 ] || fail "aendret_slettet_audit: personen har ikke to UPDATE'er på listen"
[ "$(felt "$tmp/aendret.log" fund)" = 0 ] || fail "aendret_slettet_audit: grøn kørsel med fund"
# Rød: fremmede UPDATEs efter COMMIT på en ÆNDRET-nøgle og på audit-nøglen; after_sha256 NULL som seneste listerække.
createdb -T "$E" "$E1"; createdb -T "$E" "$E2"; createdb -T "$E" "$S"; createdb -T "$E" "$EC"
# updated_at (identitetens vagt identity_state_has_event kræver, at evidence m.fl. stemmer med hændelsen).
a "$E1" "UPDATE private.source_persona_identity SET updated_at=updated_at+interval '1 second'
  WHERE source_persona_id=('$eident'::jsonb->>'source_persona_id')::uuid" >/dev/null
snap "$E1" efter_fremmed
roed "$E1" foer_aendret efter_fremmed "$tmp/e1.log" IMPORT_SAMMENLIGNING_INDHOLD_AFVIGER "private.source_persona_identity $eident"
[ "$(felt "$tmp/e1.log" fund)" = 1 ] || { cat "$tmp/e1.log" >&2; fail "aendret_slettet_audit: forventede ét fund (identitet)"; }
a "$E2" "UPDATE private.reimport_authorization SET expires_at=expires_at+interval '1 minute'
  WHERE id=('$eauth'::jsonb->>'id')::uuid" >/dev/null
snap "$E2" efter_fremmed
roed "$E2" foer_aendret efter_fremmed "$tmp/e2.log" IMPORT_SAMMENLIGNING_INDHOLD_AFVIGER "private.reimport_authorization $eauth"
# L1a Task 4: expires_at står ikke i audit-listerækkens kolonner (consumed_at, status), så kolonnediffen melder den også.
grep -qF "IMPORT_SAMMENLIGNING_KOLONNE_IKKE_PAA_LISTEN: private.reimport_authorization $eauth (kolonner {expires_at} ikke på listen {consumed_at,status})" "$tmp/e2.log" \
  && [ "$(felt "$tmp/e2.log" fund)" = 2 ] \
  || { cat "$tmp/e2.log" >&2; fail "aendret_slettet_audit: forventede to fund for autorisationen (indhold + kolonnen expires_at)"; }
# SHA_MANGLER: finalize sætter altid after_sha256, så den nulstilles som ejer på identitetens seneste listerække.
a "$S" "UPDATE private.creation_import_write SET after_sha256=NULL WHERE id=(SELECT max(id) FROM private.creation_import_write
  WHERE tabel='private.source_persona_identity' AND pk='$eident'::jsonb)" >/dev/null
snap "$S" efter_null
roed "$S" foer_aendret efter_null "$tmp/s.log" IMPORT_SAMMENLIGNING_SHA_MANGLER "private.source_persona_identity $eident"
[ "$(felt "$tmp/s.log" fund)" = 1 ] || { cat "$tmp/s.log" >&2; fail "aendret_slettet_audit: forventede ét fund (SHA_MANGLER)"; }
echo "OK aendret_slettet_audit"

# ---------- fremmed_cache_aendring_opdages (L1a Task 4) ----------
# Klon _ec af _e: personen, hvis koen batchen ændrede frem og tilbage, står på listen med to UPDATE'er (kolonnen koen)
# og havde ingen diff. Efter finalize ændrer en anden forbindelse kun visning_navn (cache) på den. after_sha256 undtager
# cachen, så indholdskontrollen ser intet; kolonnediffen skal melde visning_navn, som listen ikke nævner.
[ "$(a "$EC" "SELECT string_agg(DISTINCT k, ',') FROM private.creation_import_write w, unnest(w.kolonner) k
  WHERE w.batch_id='$(indst "$EC" aendret_batch)' AND w.tabel='person' AND w.pk='$euden'::jsonb")" = koen ] \
  || fail "fremmed_cache_aendring_opdages: personens listerækker nævner ikke præcis kolonnen koen"
a "$EC" "UPDATE public.person SET visning_navn=coalesce(visning_navn,'')||' (fremmed)' WHERE id=('$euden'::jsonb->>'id')::bigint" >/dev/null
snap "$EC" efter_cache
roed "$EC" foer_aendret efter_cache "$tmp/ec.log" IMPORT_SAMMENLIGNING_KOLONNE_IKKE_PAA_LISTEN "person $euden"
grep -qF "IMPORT_SAMMENLIGNING_KOLONNE_IKKE_PAA_LISTEN: person $euden (kolonner {visning_navn} ikke på listen {koen}" "$tmp/ec.log" \
  && [ "$(felt "$tmp/ec.log" fund)" = 1 ] \
  || { cat "$tmp/ec.log" >&2; fail "fremmed_cache_aendring_opdages: forventede præcis ét fund med visning_navn uden for listens {koen}"; }
echo "OK fremmed_cache_aendring_opdages"

# ---------- kontrolraekke_aendret (Codex MELLEM1) ----------
# Importens egen creation_import-række må kun ændre status forberedt → delvist skrevet og updated_at (finalize, trin 6):
# importen alene er grøn (positiv); en fremmed ændring af import_key og derefter af source_id mellem snapshots giver
# hver IMPORT_SAMMENLIGNING_KONTROLTABEL for rækken med kolonnen i detaljen.
createdb -T "$T" "$KR"
IMPKR=$(imp "$KR")
[ -n "$IMPKR" ] || fail "kontrolraekke_aendret: importen findes ikke i skabelonen"
snap "$KR" foer
koer "$KR" "$D/test-import.sql"
snap "$KR" efter
groen "$KR" foer efter "$tmp/kr.log"
# Positiv: importen ændrede faktisk rækken (status forberedt → delvist skrevet), og sammenligningen var grøn.
[ "$(a "$KR" "SELECT string_agg(navn||'='||(raekke->>'status'),',' ORDER BY navn DESC) FROM import_kontrol.snapshot_kontrolraekke
  WHERE navn IN ('foer','efter') AND pk->>'id'='$IMPKR'")" = 'foer=forberedt,efter=delvist skrevet' ] \
  || fail "kontrolraekke_aendret: kolonnebilledet viser ikke forberedt → delvist skrevet for importens række"
a "$KR" "UPDATE private.creation_import SET import_key=import_key||'-fremmed' WHERE id='$IMPKR'" >/dev/null
snap "$KR" efter_noegle
IMP_FAST=$IMPKR
roed "$KR" foer efter_noegle "$tmp/kr1.log" IMPORT_SAMMENLIGNING_KONTROLTABEL "private.creation_import {\"id\": \"$IMPKR\"}"
grep -qF 'ændrede kolonner {import_key,status,updated_at}' "$tmp/kr1.log" && [ "$(felt "$tmp/kr1.log" fund)" = 1 ] \
  || { cat "$tmp/kr1.log" >&2; fail "kontrolraekke_aendret: import_key skulle stå som ændret kolonne (præcis ét fund)"; }
a "$KR" "UPDATE private.creation_import i SET import_key='testslaegt-s-import',
  source_id=(SELECT min(s.id) FROM public.source s WHERE s.id<>i.source_id) WHERE i.id='$IMPKR'" >/dev/null
snap "$KR" efter_kilde
roed "$KR" foer efter_kilde "$tmp/kr2.log" IMPORT_SAMMENLIGNING_KONTROLTABEL "private.creation_import {\"id\": \"$IMPKR\"}"
grep -qF 'ændrede kolonner {source_id,status,updated_at}' "$tmp/kr2.log" && [ "$(felt "$tmp/kr2.log" fund)" = 1 ] \
  || { cat "$tmp/kr2.log" >&2; fail "kontrolraekke_aendret: source_id skulle stå som ændret kolonne (præcis ét fund)"; }
IMP_FAST=
echo "OK kontrolraekke_aendret (importen alene grøn; fremmed import_key og source_id → IMPORT_SAMMENLIGNING_KONTROLTABEL)"

# ---------- uden_om_opdages ----------
createdb -T "$T" "$R"
snap "$R" foer
koer "$R" "$D/test-import.sql" -v uden_om=1
snap "$R" efter
roed "$R" foer efter "$tmp/r.log" IMPORT_SAMMENLIGNING_IKKE_PAA_LISTEN "person {\"id\": $(indst "$R" uden_om_person)}"
echo "OK uden_om_opdages"

# ---------- fremmed_session_opdages ----------
createdb -T "$T" "$F"
snap "$F" foer
note=$(a "$F" "INSERT INTO public.note(target_type,target_id,indhold) SELECT 'person',vaerdi::bigint,'testslaegt-s fremmed note'
  FROM import_kontrol_test.indstilling WHERE navn='l0s.link' RETURNING id" | head -1)
koer "$F" "$D/test-import.sql"
snap "$F" efter
roed "$F" foer efter "$tmp/f.log" IMPORT_SAMMENLIGNING_IKKE_PAA_LISTEN "note {\"id\": $note}"
echo "OK fremmed_session_opdages"

# ---------- samme_resultat_to_baser (Task 9) ----------
# To friske baser med samme fixture og samme import; i _hb rykkes ALLE sekvenser i public/private (også identity-
# sekvenser) 1000 frem efter fixturen og før importen, så importens bigint-id'er er forskellige fra _ha's.
frisk "$HA"; frisk "$HB"
n_seq=$(a "$HB" "SELECT count(setval(format('%I.%I',schemaname,sequencename)::regclass,coalesce(last_value,start_value)+1000,true))
  FROM pg_sequences WHERE schemaname IN ('public','private')")
[ "$n_seq" -gt 0 ] || fail "samme_resultat_to_baser: ingen sekvenser rykket i $HB"
koer "$HA" "$D/test-import.sql"
koer "$HB" "$D/test-import.sql"
tot_a=$(idhash "$HA" "$tmp/ha.log"); tot_a2=$(idhash "$HA" "$tmp/ha2.log"); tot_b=$(idhash "$HB" "$tmp/hb.log")
[ -n "$tot_a" ] && [ "$tot_a" = "$tot_a2" ] || fail "samme_resultat_to_baser: TOTAL er ikke deterministisk på $HA ($tot_a / $tot_a2)"
# Ikke tom: linjerne > 0 og = en uafhængig optælling (SQL her) af listens nøgler med nettoeffekt uden for audit.
idlinjer "$tmp/ha.log" > "$tmp/ha.linjer"; idlinjer "$tmp/hb.log" > "$tmp/hb.linjer"
n_lin=$(wc -l < "$tmp/ha.linjer" | tr -d ' ')
n_uafh=$(a "$HA" "SELECT count(*) FROM (SELECT w.tabel, (array_agg(w.op ORDER BY w.id))[1] AS f,
    (array_agg(w.op ORDER BY w.id DESC))[1] AS s, bool_or(w.klasse='audit') AS au
    FROM private.creation_import_write w WHERE w.import_id='$(imp "$HA")' GROUP BY w.tabel, w.pk) x
  LEFT JOIN private.creation_import_tabelklasse() k ON k.tabel=x.tabel
  WHERE NOT (x.f='INSERT' AND x.s='DELETE') AND NOT x.au AND k.klasse IS DISTINCT FROM 'audit'")
[ "$n_lin" -gt 0 ] && [ "$n_lin" = "$n_uafh" ] \
  || { cat "$tmp/ha.log" >&2; fail "samme_resultat_to_baser: $n_lin linjer ≠ $n_uafh ikke-audit-nøgler med nettoeffekt"; }
# Id'erne er faktisk forskellige: importens bigint-nøgler i _ha og _hb er disjunkte, og der er mindst én.
bigintnoegler "$HA" > "$tmp/ha.noegler"; bigintnoegler "$HB" > "$tmp/hb.noegler"
n_big_a=$(wc -l < "$tmp/ha.noegler" | tr -d ' '); n_big_b=$(wc -l < "$tmp/hb.noegler" | tr -d ' ')
n_faelles=$(LC_ALL=C comm -12 "$tmp/ha.noegler" "$tmp/hb.noegler" | wc -l | tr -d ' ')
[ "$n_big_b" -gt 0 ] && [ "$n_big_a" = "$n_big_b" ] && [ "$n_faelles" = 0 ] \
  || fail "samme_resultat_to_baser: bigint-nøgler A=$n_big_a B=$n_big_b fælles=$n_faelles (forventede >0, ens antal, 0 fælles)"
[ "$tot_a" = "$tot_b" ] \
  || { diff "$tmp/ha.linjer" "$tmp/hb.linjer" >&2 || true; fail "samme_resultat_to_baser: TOTAL $tot_a ($HA) ≠ $tot_b ($HB)"; }
echo "OK samme_resultat_to_baser (TOTAL $tot_a; $n_lin linjer; $n_big_b bigint-nøgler, alle med andet id i $HB; $n_seq sekvenser rykket)"

# ---------- byttede_tilhoersforhold_opdages (L1a Task 2) ----------
# Klon _hs af _hb: de to importpersoners identitetsreferencer byttes (test-noegler.sql -v trin=bytte; persona p1's
# identitet og hændelser peger på person p2 og omvendt). Rækkerne, listen og alt id-frit indhold er det samme, så før
# L1a gav det samme TOTAL; nu bærer canonical_person_id personens stabile nøgle, så TOTAL afviger, og præcis
# identitets- og identitetshændelseslinjerne er forskellige.
createdb -T "$HB" "$HS"
koer "$HS" "$D/test-noegler.sql" -v trin=bytte
tot_s=$(idhash "$HS" "$tmp/hs.log")
idlinjer "$tmp/hs.log" > "$tmp/hs.linjer"
LC_ALL=C comm -3 "$tmp/hb.linjer" "$tmp/hs.linjer" | sed 's/^[[:space:]]*//' | cut -d'|' -f1 | LC_ALL=C sort -u > "$tmp/hs.tabeller"
[ "$tot_s" != "$tot_b" ] && [ "$(wc -l < "$tmp/hs.linjer" | tr -d ' ')" = "$(wc -l < "$tmp/hb.linjer" | tr -d ' ')" ] \
  && [ "$(tr '\n' ' ' < "$tmp/hs.tabeller")" = 'private.source_persona_identity private.source_persona_identity_event ' ] \
  || { cat "$tmp/hs.tabeller" >&2; diff "$tmp/hb.linjer" "$tmp/hs.linjer" >&2 || true
       fail "byttede_tilhoersforhold_opdages: TOTAL $tot_s ($HS) skulle afvige fra $tot_b ($HB) i præcis identitetslinjerne"; }
echo "OK byttede_tilhoersforhold_opdages (TOTAL $tot_s ≠ $tot_b; kun identitet og identitetshændelser afviger)"

# ---------- byttet_gennem_sorteringsnoegle (L1a Task 2, fix-runde 1, review Minor 1) ----------
# Klon _hp af _hb: de to importpersonaers placeringer bytter basis_observation_id (test-noegler.sql -v trin=bytte_obs).
# Målet er private.source_observation, hvis nøgle er en sorteringsnøgle (ikke et anker): TOTAL ≠ _hb's, samme antal
# linjer, og kun de to source_persona_placement-linjer afviger.
createdb -T "$HB" "$HP"
koer "$HP" "$D/test-noegler.sql" -v trin=bytte_obs
tot_p=$(idhash "$HP" "$tmp/hp.log")
idlinjer "$tmp/hp.log" > "$tmp/hp.linjer"
LC_ALL=C comm -13 "$tmp/hb.linjer" "$tmp/hp.linjer" > "$tmp/kun-hp.linjer"
LC_ALL=C comm -3 "$tmp/hb.linjer" "$tmp/hp.linjer" | sed 's/^[[:space:]]*//' | cut -d'|' -f1 | LC_ALL=C sort -u > "$tmp/hp.tabeller"
[ "$tot_p" != "$tot_b" ] && [ "$(wc -l < "$tmp/hp.linjer" | tr -d ' ')" = "$(wc -l < "$tmp/hb.linjer" | tr -d ' ')" ] \
  && [ "$(tr '\n' ' ' < "$tmp/hp.tabeller")" = 'private.source_persona_placement ' ] \
  && [ "$(wc -l < "$tmp/kun-hp.linjer" | tr -d ' ')" = 2 ] \
  || { cat "$tmp/hp.tabeller" >&2; diff "$tmp/hb.linjer" "$tmp/hp.linjer" >&2 || true
       fail "byttet_gennem_sorteringsnoegle: TOTAL $tot_p ($HP) skulle afvige fra $tot_b ($HB) i præcis de to placeringslinjer"; }
echo "OK byttet_gennem_sorteringsnoegle (TOTAL $tot_p ≠ $tot_b; kun de to persona-placeringer afviger)"

# ---------- egne_felter_byttet_opdages (L1a Task 2, fix-runde 1, review Important 1) ----------
# To kloner af _ha: i _hx1 er importperson p1 levende, i _hx2 er det p2 (test-noegler.sql -v trin=levende_p1/_p2); alt
# andet er ens. Personreglen er et anker (de eksterne id'er), så uden rækkens egen nøgle (_noegle) i personlinjen gav de
# samme TOTAL. Nu: TOTAL _hx1 ≠ TOTAL _hx2, og kun de to person-linjer afviger.
createdb -T "$HA" "$HX1"; createdb -T "$HA" "$HX2"
koer "$HX1" "$D/test-noegler.sql" -v trin=levende_p1
koer "$HX2" "$D/test-noegler.sql" -v trin=levende_p2
tot_x1=$(idhash "$HX1" "$tmp/hx1.log"); tot_x2=$(idhash "$HX2" "$tmp/hx2.log")
idlinjer "$tmp/hx1.log" > "$tmp/hx1.linjer"; idlinjer "$tmp/hx2.log" > "$tmp/hx2.linjer"
LC_ALL=C comm -3 "$tmp/hx1.linjer" "$tmp/hx2.linjer" | sed 's/^[[:space:]]*//' | cut -d'|' -f1 | LC_ALL=C sort -u > "$tmp/hx.tabeller"
[ "$tot_x1" != "$tot_x2" ] && [ "$tot_x1" != "$tot_a" ] && [ "$tot_x2" != "$tot_a" ] \
  && [ "$(tr '\n' ' ' < "$tmp/hx.tabeller")" = 'person ' ] \
  && [ "$(LC_ALL=C comm -3 "$tmp/hx1.linjer" "$tmp/hx2.linjer" | wc -l | tr -d ' ')" = 4 ] \
  || { cat "$tmp/hx.tabeller" >&2; diff "$tmp/hx1.linjer" "$tmp/hx2.linjer" >&2 || true
       fail "egne_felter_byttet_opdages: TOTAL $tot_x1 ($HX1) / $tot_x2 ($HX2) skulle afvige fra hinanden i præcis de to person-linjer"; }
echo "OK egne_felter_byttet_opdages (TOTAL $tot_x1 ≠ $tot_x2; levende på hver sin importperson; kun person-linjerne afviger)"

# ---------- flere_observationer_samme_element (L1a Task 2) ----------
# Klon _ho af _ha: to klausulobservationer under samme element, id-frit ens bortset fra klausulsættet, og en omtale på
# hver, id-frit ens bortset fra observationen (test-noegler.sql -v trin=observationer; de fire rækker på listen). De to
# observationer får hver sin stabile nøgle (ingen tvetydighed, intet ordinal), hashen er grøn, og de to omtalelinjer er
# forskellige (før L1a var de ens, fordi observation_id blev fjernet).
createdb -T "$HA" "$HO"
koer "$HO" "$D/test-noegler.sql" -v trin=observationer
obs_a=$(indst "$HO" noegle_obs_a); obs_b=$(indst "$HO" noegle_obs_b)
# indholdshash.sql ruller sine hjælpere tilbage; her kaldes stabil_noegle direkte (Task 3's grænseflade), så de indlæses.
q "$HO" -f "$D/hjaelpere.sql"
n_a=$(a "$HO" "SELECT import_kontrol.stabil_noegle('private.source_observation',jsonb_build_object('id','$obs_a'))")
n_b=$(a "$HO" "SELECT import_kontrol.stabil_noegle('private.source_observation',jsonb_build_object('id','$obs_b'))")
tot_o=$(idhash "$HO" "$tmp/ho.log")
idlinjer "$tmp/ho.log" > "$tmp/ho.linjer"
LC_ALL=C comm -13 "$tmp/ha.linjer" "$tmp/ho.linjer" > "$tmp/kun-ho.linjer"
[[ "$n_a" =~ ^[0-9a-f]{64}$ ]] && [[ "$n_b" =~ ^[0-9a-f]{64}$ ]] && [ "$n_a" != "$n_b" ] \
  && [ "$(grep -c '^private\.source_observation|' "$tmp/kun-ho.linjer")" = 2 ] \
  && [ "$(grep -c '^private\.source_mention|' "$tmp/kun-ho.linjer")" = 2 ] \
  && [ "$(wc -l < "$tmp/kun-ho.linjer" | tr -d ' ')" = 4 ] && [ "$(LC_ALL=C sort -u "$tmp/kun-ho.linjer" | wc -l | tr -d ' ')" = 4 ] \
  && [ "$tot_o" != "$tot_a" ] \
  || { cat "$tmp/kun-ho.linjer" >&2; fail "flere_observationer_samme_element: nøgler $n_a / $n_b, eller de fire nye linjer er ikke to forskellige observationer og to forskellige omtaler"; }
echo "OK flere_observationer_samme_element (to observationer, to nøgler; to omtalelinjer skilles af observationens nøgle)"

# ---------- ens_eksisterende_rækker_tvetydige (L1a Task 2) ----------
# Klon _ht af _ha: en eksisterende person uden eksterne id'er (ikke på listen) ved siden af fixturens linkperson, som
# importens text_mention peger på (test-noegler.sql -v trin=tvilling). Person-reglens nøgle kan ikke skille dem, så
# hashen afviser text_mention-linjen med INDHOLDSHASH_NOEGLE_TVETYDIG (personen og nøglen i detaljen), exit ≠ 0 og
# ingen TOTAL; den falder ikke tilbage på et ordinal eller id. To kørsler giver samme afvisning.
createdb -T "$HA" "$HT"
koer "$HT" "$D/test-noegler.sql" -v trin=tvilling
tvilling=$(indst "$HT" noegle_tvilling)
tm_pk=$(a "$HT" "SELECT DISTINCT pk::text FROM private.creation_import_write WHERE import_id='$(imp "$HT")' AND tabel='text_mention'")
[ -n "$tm_pk" ] || fail "ens_eksisterende_rækker_tvetydige: importens text_mention står ikke på listen"
# L1a Task 3: id'er i tekst erstattes af den stabile nøgle, så person 1's narrativ (»[[person:<linkperson>|…]]«) og
# dens person_create-payload (AUDITPAYLOAD, narrative.text) giver også et fund: præcis tre.
narr_pk=$(a "$HT" "SELECT DISTINCT w.pk::text FROM private.creation_import_write w JOIN public.narrative n ON n.id=(w.pk->>'id')::bigint
  WHERE w.import_id='$(imp "$HT")' AND w.tabel='narrative' AND n.tekst LIKE '%[[person:%'")
ev_pk=$(a "$HT" "SELECT DISTINCT w.pk::text FROM private.creation_import_write w JOIN private.reimport_event e ON e.id=(w.pk->>'id')::bigint
  WHERE w.import_id='$(imp "$HT")' AND w.tabel='private.reimport_event' AND e.element_id='person-create:testslaegt-s-p1'")
[ -n "$narr_pk" ] && [ -n "$ev_pk" ] || fail "ens_eksisterende_rækker_tvetydige: p1's narrativ eller reimport_event står ikke på listen"
for k in 1 2; do
  idhash_roed "$HT" "$tmp/ht$k.log" INDHOLDSHASH_NOEGLE_TVETYDIG "text_mention $tm_pk"
  grep -qF "(kolonne maal_id: person nøgle " "$tmp/ht$k.log" && grep -qF "{\"id\": $tvilling}" "$tmp/ht$k.log" \
    && grep -qF "INDHOLDSHASH_NOEGLE_TVETYDIG: narrative $narr_pk (kolonne tekst: person nøgle " "$tmp/ht$k.log" \
    && grep -qF "INDHOLDSHASH_NOEGLE_TVETYDIG: private.reimport_event $ev_pk (payload: person nøgle " "$tmp/ht$k.log" \
    && grep -q "^INDHOLDSHASH: .* mangler=0 tabel_ukendt=0 .* noeglefund=3 fund=3$" "$tmp/ht$k.log" \
    || { cat "$tmp/ht$k.log" >&2; fail "ens_eksisterende_rækker_tvetydige: forventede præcis tre fund (text_mention, narrativets tekst, payloaden), person og tvillingen $tvilling i detaljen"; }
done
echo "OK ens_eksisterende_rækker_tvetydige (INDHOLDSHASH_NOEGLE_TVETYDIG for text_mention, narrativets [[person:…]] og payloaden → person; tvillingen er ikke på listen)"

# ---------- L1a Task 3: indhold, der var usynligt, og hashreglerne ----------
# allelinjer <logfil>: listens linjer OG AUDITPAYLOAD-linjerne, bytevis sorteret (idlinjer tager kun listens).
allelinjer() { grep -E '^([a-z_.]+\|[a-z]+\|(NY|ÆNDRET|SLETTET)|AUDITPAYLOAD\|[a-z_.]+\|[a-z_]+\|[^|]*)\|[0-9a-f]{64}$' "$1" | LC_ALL=C sort; }
# afvigende <fil1> <fil2>: de afvigende linjers første felt(er) (tabel eller AUDITPAYLOAD|tabel|operation), unikt, på én linje.
afvigende() { LC_ALL=C comm -3 "$1" "$2" | sed 's/^[[:space:]]*//' \
  | awk -F'|' '{ if ($1=="AUDITPAYLOAD") print $1"|"$2"|"$3; else print $1 }' | LC_ALL=C sort -u | tr '\n' ' '; }
allelinjer "$tmp/ha.log" > "$tmp/ha.alle"

# kun_navn_aendret_opdages: samme import i en frisk base, kun person_create-payloadens navne er ændret
# (test-import.sql -v navn=…). Navnet står kun i audit-hændelsens payload (reimport_event); før L1a Task 3 gav det
# samme TOTAL. Nu: TOTAL ≠ _ha's, listens linjer er identiske, og kun de to person_create-AUDITPAYLOAD-linjer afviger.
frisk "$HN"
koer "$HN" "$D/test-import.sql" -v navn=testperson-ny
tot_n=$(idhash "$HN" "$tmp/hn.log")
idlinjer "$tmp/hn.log" > "$tmp/hn.linjer"; allelinjer "$tmp/hn.log" > "$tmp/hn.alle"
[ "$(a "$HN" "SELECT string_agg(payload->>'name',',' ORDER BY element_id) FROM private.reimport_event WHERE operation='person_create'")" = 'testperson-ny1,testperson-ny2' ] \
  || fail "kun_navn_aendret_opdages: navnene i $HN's payload er ikke de ændrede"
grep -q '^INDHOLDSHASH: .* auditpayload=4 ' "$tmp/ha.log" && grep -q '^INDHOLDSHASH: .* auditpayload=4 ' "$tmp/hn.log" \
  || fail "kun_navn_aendret_opdages: forventede fire AUDITPAYLOAD-linjer (to source_evidence, to person_create)"
[ "$tot_n" != "$tot_a" ] && cmp -s "$tmp/ha.linjer" "$tmp/hn.linjer" \
  && [ "$(afvigende "$tmp/ha.alle" "$tmp/hn.alle")" = 'AUDITPAYLOAD|private.reimport_event|person_create ' ] \
  && [ "$(LC_ALL=C comm -3 "$tmp/ha.alle" "$tmp/hn.alle" | wc -l | tr -d ' ')" = 4 ] \
  || { diff "$tmp/ha.alle" "$tmp/hn.alle" >&2 || true; fail "kun_navn_aendret_opdages: TOTAL $tot_n ($HN) skulle afvige fra $tot_a i præcis de to person_create-payloads"; }
echo "OK kun_navn_aendret_opdages (TOTAL $tot_n ≠ $tot_a; listens linjer ens; kun de to person_create-AUDITPAYLOAD-linjer afviger)"

# vocab_fk_bevares og koersel_run_key_synlig: kloner af _ha med én fortolkningslignende kørsel uden kildeposter og ét
# forslag (test-noegler.sql -v trin=forslag_a/_b/_c). a og b adskiller sig kun i prædikatet (person.name/person.byname,
# en tekst-FK til private.interpretation_predicate): før gav det INDHOLDSHASH_NOEGLEREGEL_MANGLER (ingen nøgleregel for
# opslagstabellen; før L1a Task 2 blev kolonnen fjernet). Nu: grønne, TOTAL a ≠ b, kun fortolkningslinjen afviger.
# a og c adskiller sig kun i runner-sha'en (kørslens run_key og input_sha256): før L1a Task 3 fjernede undtagelsen dem.
# Nu: TOTAL a ≠ c, og kun kørslens og forslagets linje afviger (forslaget peger på kørslens nøgle).
createdb -T "$HA" "$HV1"; createdb -T "$HA" "$HV2"; createdb -T "$HA" "$HV3"
koer "$HV1" "$D/test-noegler.sql" -v trin=forslag_a
koer "$HV2" "$D/test-noegler.sql" -v trin=forslag_b
koer "$HV3" "$D/test-noegler.sql" -v trin=forslag_c
tot_v1=$(idhash "$HV1" "$tmp/hv1.log"); tot_v2=$(idhash "$HV2" "$tmp/hv2.log"); tot_v3=$(idhash "$HV3" "$tmp/hv3.log")
idlinjer "$tmp/hv1.log" > "$tmp/hv1.linjer"; idlinjer "$tmp/hv2.log" > "$tmp/hv2.linjer"; idlinjer "$tmp/hv3.log" > "$tmp/hv3.linjer"
[ "$tot_v1" != "$tot_v2" ] && [ "$(afvigende "$tmp/hv1.linjer" "$tmp/hv2.linjer")" = 'private.interpretation ' ] \
  && [ "$(LC_ALL=C comm -3 "$tmp/hv1.linjer" "$tmp/hv2.linjer" | wc -l | tr -d ' ')" = 2 ] \
  || { diff "$tmp/hv1.linjer" "$tmp/hv2.linjer" >&2 || true; fail "vocab_fk_bevares: TOTAL $tot_v1 / $tot_v2 skulle afvige i præcis fortolkningslinjen"; }
# De to andre opslagsregler (interpretation_promotion.rule_key/rule_version → interpretation_promotion_rule, og dens
# rule_key → interpretation_promotion_rule_line) prøves direkte på schema.sql's seedede regler: to regler giver to
# forskellige nøgler (en promotionsrække kan endnu ikke hashes: interpretation_id og batch_id peger på tabeller uden regel).
q "$HV1" -f "$D/hjaelpere.sql"
n_r1=$(a "$HV1" "SELECT import_kontrol.stabil_noegle('private.interpretation_promotion_rule',jsonb_build_object('rule_key','person-name-v1','rule_version',1))")
n_r2=$(a "$HV1" "SELECT import_kontrol.stabil_noegle('private.interpretation_promotion_rule',jsonb_build_object('rule_key','person-byname-v1','rule_version',1))")
[[ "$n_r1" =~ ^[0-9a-f]{64}$ ]] && [[ "$n_r2" =~ ^[0-9a-f]{64}$ ]] && [ "$n_r1" != "$n_r2" ] \
  || fail "vocab_fk_bevares: promotionsreglernes nøgler $n_r1 / $n_r2 er ikke to forskellige nøgler"
echo "OK vocab_fk_bevares (TOTAL $tot_v1 ≠ $tot_v2; kun prædikatet er forskelligt, kun fortolkningslinjen afviger; to promotionsregler, to nøgler)"
[ "$tot_v1" != "$tot_v3" ] && [ "$(afvigende "$tmp/hv1.linjer" "$tmp/hv3.linjer")" = 'private.extraction_run private.interpretation ' ] \
  && [ "$(LC_ALL=C comm -3 "$tmp/hv1.linjer" "$tmp/hv3.linjer" | wc -l | tr -d ' ')" = 4 ] \
  || { diff "$tmp/hv1.linjer" "$tmp/hv3.linjer" >&2 || true; fail "koersel_run_key_synlig: TOTAL $tot_v1 / $tot_v3 skulle afvige i kørslens og forslagets linje"; }
echo "OK koersel_run_key_synlig (TOTAL $tot_v1 ≠ $tot_v3; kun runner-sha'en er forskellig; kørsel og forslag afviger)"

# koersler_uden_poster_entydige: to fortolkningslignende kørsler uden kildeposter og personaer, ens bortset fra
# runner-sha'en (-v trin=to_forslag). Før L1a Task 3: INDHOLDSHASH_NOEGLE_TVETYDIG (run_key var ikke i nøglen). Nu:
# grøn, og de to nye kørselslinjer er forskellige.
createdb -T "$HA" "$HK1"
koer "$HK1" "$D/test-noegler.sql" -v trin=to_forslag
tot_k1=$(idhash "$HK1" "$tmp/hk1.log")
idlinjer "$tmp/hk1.log" > "$tmp/hk1.linjer"
LC_ALL=C comm -13 "$tmp/ha.linjer" "$tmp/hk1.linjer" > "$tmp/kun-hk1.linjer"
[ "$(grep -c '^private\.extraction_run|' "$tmp/kun-hk1.linjer")" = 2 ] && [ "$(wc -l < "$tmp/kun-hk1.linjer" | tr -d ' ')" = 2 ] \
  && [ "$(LC_ALL=C comm -23 "$tmp/ha.linjer" "$tmp/hk1.linjer" | wc -l | tr -d ' ')" = 0 ] \
  || { cat "$tmp/kun-hk1.linjer" >&2; fail "koersler_uden_poster_entydige: forventede to nye, forskellige kørselslinjer"; }
echo "OK koersler_uden_poster_entydige (TOTAL $tot_k1; to kørsler uden kildeposter, hver sin linje)"

# manifestkoersler_tvetydige (modsat retning): to kørsler uden kildeposter, hvis run_key er samme prefix og hver sin
# batch-manifest-sha (-v trin=to_manifest). Normaliseret er de ens, så nøglen kan ikke skille dem:
# INDHOLDSHASH_NOEGLE_TVETYDIG for begge (kolonne _noegle), præcis to fund, ingen TOTAL.
createdb -T "$HA" "$HK2"
koer "$HK2" "$D/test-noegler.sql" -v trin=to_manifest
run0=$(indst "$HK2" to_manifest_0); run1=$(indst "$HK2" to_manifest_1)
idhash_roed "$HK2" "$tmp/hk2.log" INDHOLDSHASH_NOEGLE_TVETYDIG "private.extraction_run {\"id\": \"$run0\"}"
grep -qF "INDHOLDSHASH_NOEGLE_TVETYDIG: private.extraction_run {\"id\": \"$run1\"} (kolonne _noegle: " "$tmp/hk2.log" \
  && grep -q "^INDHOLDSHASH: .* mangler=0 tabel_ukendt=0 .* noeglefund=2 fund=2$" "$tmp/hk2.log" \
  || { cat "$tmp/hk2.log" >&2; fail "manifestkoersler_tvetydige: forventede TVETYDIG for begge kørsler (præcis to fund)"; }
echo "OK manifestkoersler_tvetydige (to manifest-afledte kørsler uden kildeposter → INDHOLDSHASH_NOEGLE_TVETYDIG)"

# tekst_id_fri: en frisk base, hvor sekvenserne rykkes 1000 frem FØR fixturen, så også fixturens linkperson har et andet
# id end i _ha (i _hb rykkes de efter fixturen). Person 1's narrativ og payload linker til linkpersonen
# ([[person:<id>|…]]): før L1a Task 3 hashedes id'et (TOTAL afveg); nu står personens stabile nøgle i stedet: TOTAL = _ha's.
createdb "$HD"
for f in tests/sql/evidence-promotion-bootstrap.sql schema.sql db-rls.sql; do q "$HD" -f "$f"; done
a "$HD" "SELECT count(setval(format('%I.%I',schemaname,sequencename)::regclass,coalesce(last_value,start_value)+1000,true))
  FROM pg_sequences WHERE schemaname IN ('public','private')" >/dev/null
koer "$HD" "$D/test-fixture.sql"
koer "$HD" "$D/test-import.sql"
[ "$(indst "$HA" l0s.link)" != "$(indst "$HD" l0s.link)" ] || fail "tekst_id_fri: linkpersonen har samme id i $HA og $HD"
tot_d=$(idhash "$HD" "$tmp/hd.log")
allelinjer "$tmp/hd.log" > "$tmp/hd.alle"
[ "$tot_d" = "$tot_a" ] || { diff "$tmp/ha.alle" "$tmp/hd.alle" >&2 || true; fail "tekst_id_fri: TOTAL $tot_d ($HD) ≠ $tot_a ($HA)"; }
# Linkets indhold tæller: peger narrativet på importperson p2 i stedet (-v trin=link_p2), afviger kun narrativlinjen.
createdb -T "$HA" "$HL"
koer "$HL" "$D/test-noegler.sql" -v trin=link_p2
tot_l=$(idhash "$HL" "$tmp/hl.log")
allelinjer "$tmp/hl.log" > "$tmp/hl.alle"
[ "$tot_l" != "$tot_a" ] && [ "$(afvigende "$tmp/ha.alle" "$tmp/hl.alle")" = 'narrative ' ] \
  && [ "$(LC_ALL=C comm -3 "$tmp/ha.alle" "$tmp/hl.alle" | wc -l | tr -d ' ')" = 2 ] \
  || { diff "$tmp/ha.alle" "$tmp/hl.alle" >&2 || true; fail "tekst_id_fri: et link til en anden person skulle give en anden narrativlinje"; }
echo "OK tekst_id_fri (TOTAL $tot_d = $tot_a med linkpersonen på et andet id; link til p2: $tot_l, kun narrativlinjen afviger)"

# sted_parent_reference: tre steder (to amter og et sogn under amt A; -v trin=steder_a) i en klon af _ha og en af _hb
# (andre id'er): før L1a Task 3 hashedes place.parent_id (bigint uden FK) med id'et (TOTAL afveg); nu står amtets
# stabile nøgle: TOTAL ens. Sognet under amt B i stedet (-v trin=steder_b): TOTAL afviger, kun én stedlinje.
createdb -T "$HA" "$HSA"; createdb -T "$HB" "$HSC"; createdb -T "$HA" "$HSB"
koer "$HSA" "$D/test-noegler.sql" -v trin=steder_a
koer "$HSC" "$D/test-noegler.sql" -v trin=steder_a
koer "$HSB" "$D/test-noegler.sql" -v trin=steder_b
[ "$(a "$HSA" "SELECT string_agg(id::text,',' ORDER BY navn) FROM public.place WHERE navn LIKE 'testslaegt-s %'")" \
  != "$(a "$HSC" "SELECT string_agg(id::text,',' ORDER BY navn) FROM public.place WHERE navn LIKE 'testslaegt-s %'")" ] \
  || fail "sted_parent_reference: stederne har samme id'er i $HSA og $HSC"
tot_sa=$(idhash "$HSA" "$tmp/hsa.log"); tot_sc=$(idhash "$HSC" "$tmp/hsc.log"); tot_sb=$(idhash "$HSB" "$tmp/hsb.log")
idlinjer "$tmp/hsa.log" > "$tmp/hsa.linjer"; idlinjer "$tmp/hsb.log" > "$tmp/hsb.linjer"
[ "$(grep -c '^place|' "$tmp/hsa.linjer")" = 3 ] && [ "$tot_sa" = "$tot_sc" ] && [ "$tot_sa" != "$tot_sb" ] \
  && [ "$(afvigende "$tmp/hsa.linjer" "$tmp/hsb.linjer")" = 'place ' ] \
  && [ "$(LC_ALL=C comm -3 "$tmp/hsa.linjer" "$tmp/hsb.linjer" | wc -l | tr -d ' ')" = 2 ] \
  || { diff "$tmp/hsa.linjer" "$tmp/hsb.linjer" >&2 || true; fail "sted_parent_reference: TOTAL $tot_sa ($HSA) / $tot_sc ($HSC) / $tot_sb ($HSB)"; }
echo "OK sted_parent_reference (TOTAL $tot_sa ens med andre sted-id'er; sognet under et andet amt: $tot_sb, én stedlinje afviger)"

# aktoernavn_fjernes: decided_by_name på importens afgørelser, identiteter og identitetshændelser sat til en anden
# redaktør (-v trin=aktoernavn): før L1a Task 3 hashedes navnet (TOTAL afveg, så kopi og prod skulle køres af samme
# redaktør); nu fjernes *_by_name som aktør: TOTAL = _ha's.
createdb -T "$HA" "$HY"
koer "$HY" "$D/test-noegler.sql" -v trin=aktoernavn
tot_y=$(idhash "$HY" "$tmp/hy.log")
[ "$tot_y" = "$tot_a" ] || { allelinjer "$tmp/hy.log" | diff "$tmp/ha.alle" - >&2 || true; fail "aktoernavn_fjernes: TOTAL $tot_y ($HY) ≠ $tot_a"; }
echo "OK aktoernavn_fjernes (TOTAL $tot_y = $tot_a med $(indst "$HY" aktoernavn_raekker) rækker med et andet decided_by_name)"

# ---------- L1a Task 3, fix-runde 1 ----------
# kun_basis_aendret_opdages (review I1): som kun_navn_aendret_opdages, men kun person_create-payloadens
# placement_basis_sha256 er ændret (test-import.sql -v basis=…). Sha'en står kun i payloaden og i den undtagne
# placeringsafgørelses evidence, så den er kun synlig gennem payload_noegler()'s behold-regel: TOTAL ≠ _ha's, listens
# linjer ens, kun de to person_create-AUDITPAYLOAD-linjer afviger.
frisk "$HQ"
koer "$HQ" "$D/test-import.sql" -v basis=6666666666666666666666666666666666666666666666666666666666666666
tot_q=$(idhash "$HQ" "$tmp/hq.log")
idlinjer "$tmp/hq.log" > "$tmp/hq.linjer"; allelinjer "$tmp/hq.log" > "$tmp/hq.alle"
[ "$(a "$HQ" "SELECT count(*) FROM private.reimport_event WHERE operation='person_create' AND payload->>'placement_basis_sha256'=repeat('6',64)")" = 2 ] \
  || fail "kun_basis_aendret_opdages: placement_basis_sha256 er ikke ændret i $HQ's payloads"
[ "$tot_q" != "$tot_a" ] && cmp -s "$tmp/ha.linjer" "$tmp/hq.linjer" \
  && [ "$(afvigende "$tmp/ha.alle" "$tmp/hq.alle")" = 'AUDITPAYLOAD|private.reimport_event|person_create ' ] \
  && [ "$(LC_ALL=C comm -3 "$tmp/ha.alle" "$tmp/hq.alle" | wc -l | tr -d ' ')" = 4 ] \
  || { diff "$tmp/ha.alle" "$tmp/hq.alle" >&2 || true; fail "kun_basis_aendret_opdages: TOTAL $tot_q ($HQ) skulle afvige fra $tot_a i præcis de to person_create-payloads"; }
echo "OK kun_basis_aendret_opdages (TOTAL $tot_q ≠ $tot_a; kun placement_basis_sha256 ændret; kun de to person_create-AUDITPAYLOAD-linjer afviger)"

# payload_sha_ukendt_fejler (review I2): en sha256-nøgle i en payload uden regel i import_kontrol.payload_noegler()
# (-v trin=payload_sha: testslaegt_sha256 i p1's person_create-hændelse) fjernes ikke længere tavst:
# INDHOLDSHASH_PAYLOAD_SHA_UKENDT for hændelsen, præcis ét fund, ingen TOTAL.
createdb -T "$HA" "$HPS"
koer "$HPS" "$D/test-noegler.sql" -v trin=payload_sha
ev_ps=$(a "$HPS" "SELECT DISTINCT w.pk::text FROM private.creation_import_write w JOIN private.reimport_event e ON e.id=(w.pk->>'id')::bigint
  WHERE w.import_id='$(imp "$HPS")' AND w.tabel='private.reimport_event' AND e.element_id='person-create:testslaegt-s-p1'")
idhash_roed "$HPS" "$tmp/hps.log" INDHOLDSHASH_PAYLOAD_SHA_UKENDT "private.reimport_event $ev_ps"
grep -qF 'nøglen testslaegt_sha256 har ingen regel' "$tmp/hps.log" \
  && grep -q "^INDHOLDSHASH: .* mangler=0 tabel_ukendt=0 .* noeglefund=1 fund=1$" "$tmp/hps.log" \
  || { cat "$tmp/hps.log" >&2; fail "payload_sha_ukendt_fejler: forventede præcis ét fund med nøglen i detaljen"; }
echo "OK payload_sha_ukendt_fejler (ukendt sha256-nøgle i payloaden → INDHOLDSHASH_PAYLOAD_SHA_UKENDT, ingen TOTAL)"

# fortolkning_med_observation (Ruling 7): et forslag med en citeret klausul (interpretation_observation, som
# write_interpretation_proposal altid skriver; -v trin=forslag_obs_p1) i en klon af _ha og en af _hb (andre id'er):
# grønne og samme TOTAL (private.interpretation har en indholdsnøgle; før: INDHOLDSHASH_NOEGLEREGEL_MANGLER). Samme
# forslag med citat fra en anden post (-v trin=forslag_obs_p2): TOTAL afviger, kun forslags- og citatlinjen.
createdb -T "$HA" "$HF1"; createdb -T "$HB" "$HF2"; createdb -T "$HA" "$HF3"
koer "$HF1" "$D/test-noegler.sql" -v trin=forslag_obs_p1
koer "$HF2" "$D/test-noegler.sql" -v trin=forslag_obs_p1
koer "$HF3" "$D/test-noegler.sql" -v trin=forslag_obs_p2
tot_f1=$(idhash "$HF1" "$tmp/hf1.log"); tot_f2=$(idhash "$HF2" "$tmp/hf2.log"); tot_f3=$(idhash "$HF3" "$tmp/hf3.log")
idlinjer "$tmp/hf1.log" > "$tmp/hf1.linjer"; idlinjer "$tmp/hf2.log" > "$tmp/hf2.linjer"; idlinjer "$tmp/hf3.log" > "$tmp/hf3.linjer"
[ "$(grep -c '^private\.interpretation_observation|' "$tmp/hf1.linjer")" = 1 ] && [ "$(grep -c '^private\.interpretation|' "$tmp/hf1.linjer")" = 1 ] \
  && [ "$tot_f1" = "$tot_f2" ] && [ "$tot_f1" != "$tot_f3" ] \
  && [ "$(afvigende "$tmp/hf1.linjer" "$tmp/hf3.linjer")" = 'private.interpretation private.interpretation_observation ' ] \
  && [ "$(LC_ALL=C comm -3 "$tmp/hf1.linjer" "$tmp/hf3.linjer" | wc -l | tr -d ' ')" = 4 ] \
  || { diff "$tmp/hf1.linjer" "$tmp/hf2.linjer" >&2 || true; diff "$tmp/hf1.linjer" "$tmp/hf3.linjer" >&2 || true
       fail "fortolkning_med_observation: TOTAL $tot_f1 ($HF1) / $tot_f2 ($HF2) / $tot_f3 ($HF3)"; }
echo "OK fortolkning_med_observation (TOTAL $tot_f1 ens med andre id'er; citat fra en anden post: $tot_f3, forslags- og citatlinjen afviger)"

# parter_byttet_opdages (Ruling 8): to forslag med hver sin principal-part (-v trin=parter_a: person.name → persona p1,
# person.byname → p2) og det samme med parterne byttet (parter_b). interpretation_party.interpretation_key er en uuid
# uden FK; før blev den fjernet, så byttet gav samme TOTAL. Nu nøgles den som fortolkningsfamiliens version 1: TOTAL
# afviger, kun de to partlinjer.
createdb -T "$HA" "$HPA"; createdb -T "$HA" "$HPB"
koer "$HPA" "$D/test-noegler.sql" -v trin=parter_a
koer "$HPB" "$D/test-noegler.sql" -v trin=parter_b
tot_pa=$(idhash "$HPA" "$tmp/hpa.log"); tot_pb=$(idhash "$HPB" "$tmp/hpb.log")
idlinjer "$tmp/hpa.log" > "$tmp/hpa.linjer"; idlinjer "$tmp/hpb.log" > "$tmp/hpb.linjer"
[ "$tot_pa" != "$tot_pb" ] && [ "$(afvigende "$tmp/hpa.linjer" "$tmp/hpb.linjer")" = 'private.interpretation_party ' ] \
  && [ "$(LC_ALL=C comm -3 "$tmp/hpa.linjer" "$tmp/hpb.linjer" | wc -l | tr -d ' ')" = 4 ] \
  || { diff "$tmp/hpa.linjer" "$tmp/hpb.linjer" >&2 || true; fail "parter_byttet_opdages: TOTAL $tot_pa ($HPA) / $tot_pb ($HPB) skulle afvige i præcis partlinjerne"; }
echo "OK parter_byttet_opdages (TOTAL $tot_pa ≠ $tot_pb; parterne byttet mellem to forslag; kun partlinjerne afviger)"

# ---------- PR 1's fix-bølge ----------
# struktur_samme_total (A1): en struktur som planens Task 5 (structure_create: slægt, rodlinje, to underlinjer med
# parent_lineage_id, stamtavleskema, entries og brorækker; -v trin=struktur_a) i en klon af _ha og en af _hb (andre id'er),
# med en eksisterende rod for fixturens slægt ved siden af. Før: INDHOLDSHASH_NOEGLEREGEL_MANGLER (lineage havde ingen
# nøgleregel); med Ruling 12's ordlyd (source_id, kode) alene: INDHOLDSHASH_NOEGLE_TVETYDIG for de to rødder. Nu: grønne,
# samme TOTAL, og de ni strukturlinjer står der. Underlinje II under linje I i stedet for roden (-v trin=struktur_b): TOTAL
# afviger, kun én lineage-linje.
createdb -T "$HA" "$HST1"; createdb -T "$HB" "$HST2"; createdb -T "$HA" "$HST3"
koer "$HST1" "$D/test-noegler.sql" -v trin=struktur_a
koer "$HST2" "$D/test-noegler.sql" -v trin=struktur_a
koer "$HST3" "$D/test-noegler.sql" -v trin=struktur_b
# Id'erne er forskudte: linjernes egne id'er og de rå source_id/slaegt_id, de peger på, er forskellige på de to baser
# (strukturens kilde og slægt får id fra sekvenserne, som er rykket i _hb), så samme TOTAL viser, at de indgår som de
# refererede rækkers stabile nøgler (reference_noegle), ikke som tal.
st_ids() { a "$1" "SELECT string_agg(format('%s/%s/%s',id,coalesce(source_id::text,'-'),slaegt_id),',' ORDER BY kode NULLS FIRST)
  FROM public.lineage WHERE slaegt_id IN (SELECT id FROM public.slaegt WHERE slug='testslaegt-a')"; }
st1=$(st_ids "$HST1"); st2=$(st_ids "$HST2")
[ -n "$st1" ] && [ "$st1" != "$st2" ] \
  && [ "$(a "$HST1" "SELECT DISTINCT source_id FROM public.lineage WHERE kode IS NOT NULL AND slaegt_id IN (SELECT id FROM public.slaegt WHERE slug='testslaegt-a')")" \
       != "$(a "$HST2" "SELECT DISTINCT source_id FROM public.lineage WHERE kode IS NOT NULL AND slaegt_id IN (SELECT id FROM public.slaegt WHERE slug='testslaegt-a')")" ] \
  && [ "$(a "$HST1" "SELECT id FROM public.slaegt WHERE slug='testslaegt-a'")" != "$(a "$HST2" "SELECT id FROM public.slaegt WHERE slug='testslaegt-a'")" ] \
  || fail "struktur_samme_total: linjer, source_id eller slaegt_id har samme tal i $HST1 ($st1) og $HST2 ($st2)"
tot_st1=$(idhash "$HST1" "$tmp/hst1.log"); tot_st2=$(idhash "$HST2" "$tmp/hst2.log"); tot_st3=$(idhash "$HST3" "$tmp/hst3.log")
idlinjer "$tmp/hst1.log" > "$tmp/hst1.linjer"; idlinjer "$tmp/hst3.log" > "$tmp/hst3.linjer"
LC_ALL=C comm -13 "$tmp/ha.linjer" "$tmp/hst1.linjer" | cut -d'|' -f1 | LC_ALL=C sort | uniq -c | tr -s ' ' | tr '\n' ';' > "$tmp/hst1.nye"
[ "$tot_st1" = "$tot_st2" ] && [ "$tot_st1" != "$tot_st3" ] \
  && [ "$(cat "$tmp/hst1.nye")" = ' 3 lineage; 1 lineage_scheme; 2 lineage_scheme_entry; 2 lineage_scheme_entry_lineage; 1 slaegt;' ] \
  && [ "$(afvigende "$tmp/hst1.linjer" "$tmp/hst3.linjer")" = 'lineage ' ] \
  && [ "$(LC_ALL=C comm -3 "$tmp/hst1.linjer" "$tmp/hst3.linjer" | wc -l | tr -d ' ')" = 2 ] \
  || { cat "$tmp/hst1.nye" >&2; diff "$tmp/hst1.linjer" "$tmp/hst3.linjer" >&2 || true
       fail "struktur_samme_total: TOTAL $tot_st1 ($HST1) / $tot_st2 ($HST2) / $tot_st3 ($HST3)"; }
echo "OK struktur_samme_total (TOTAL $tot_st1 ens med andre id'er og to rødder i tabellen; underlinje under anden forælder: $tot_st3, én linje afviger)"

# disposition_evidens_idfri (B1, Ruling 9a): en klausul og dens maskinelle disposition med evidence som clause_write_set
# (batch_id, element_id, manifest_sha256, clause_rules_version; -v trin=disp_a) i en klon af _ha og en af _hb. Før: TOTAL
# afveg (batch_id er batchens uuid). Nu: samme TOTAL; med en anden clause_rules_version (disp_b) afviger kun
# dispositionslinjen (det id-frie indhold er stadig synligt).
createdb -T "$HA" "$HDP1"; createdb -T "$HB" "$HDP2"; createdb -T "$HA" "$HDP3"
koer "$HDP1" "$D/test-noegler.sql" -v trin=disp_a
koer "$HDP2" "$D/test-noegler.sql" -v trin=disp_a
koer "$HDP3" "$D/test-noegler.sql" -v trin=disp_b
[ "$(a "$HDP1" "SELECT evidence->>'batch_id' FROM private.clause_disposition")" != "$(a "$HDP2" "SELECT evidence->>'batch_id' FROM private.clause_disposition")" ] \
  || fail "disposition_evidens_idfri: dispositionerne har samme batch_id i $HDP1 og $HDP2"
tot_dp1=$(idhash "$HDP1" "$tmp/hdp1.log"); tot_dp2=$(idhash "$HDP2" "$tmp/hdp2.log"); tot_dp3=$(idhash "$HDP3" "$tmp/hdp3.log")
idlinjer "$tmp/hdp1.log" > "$tmp/hdp1.linjer"; idlinjer "$tmp/hdp3.log" > "$tmp/hdp3.linjer"
[ "$(grep -c '^private\.clause_disposition|' "$tmp/hdp1.linjer")" = 1 ] && [ "$tot_dp1" = "$tot_dp2" ] && [ "$tot_dp1" != "$tot_dp3" ] \
  && [ "$(afvigende "$tmp/hdp1.linjer" "$tmp/hdp3.linjer")" = 'private.clause_disposition ' ] \
  && [ "$(LC_ALL=C comm -3 "$tmp/hdp1.linjer" "$tmp/hdp3.linjer" | wc -l | tr -d ' ')" = 2 ] \
  || { diff "$tmp/hdp1.linjer" "$tmp/hdp3.linjer" >&2 || true; fail "disposition_evidens_idfri: TOTAL $tot_dp1 ($HDP1) / $tot_dp2 ($HDP2) / $tot_dp3 ($HDP3)"; }
echo "OK disposition_evidens_idfri (TOTAL $tot_dp1 ens med forskellige batch-id'er; anden clause_rules_version: $tot_dp3, kun dispositionslinjen afviger)"

# payload_kvitteringer (B2/B3, Ruling 9b/c): fem reimport_event-rækker i de rigtige writeres form (clause_evidence,
# interpretation_proposal med result_receipt, record_persona, relation_person_create, source_text_revision; -v
# trin=kvittering_a) i en klon af _ha og (kvittering_a2: arrays, writerne ordner efter uuid, i omvendt rækkefølge) en af
# _hb. Før: INDHOLDSHASH_PAYLOAD_SHA_UKENDT for ledger_sha256 m.fl. (tre hændelser), og result_receipt blev fjernet helt
# (deceased_basis usynlig). Nu: grønne, samme TOTAL, ni AUDITPAYLOAD-linjer; kun deceased_basis ændret (kvittering_b):
# TOTAL afviger, kun relation_person_create-linjen.
createdb -T "$HA" "$HKV1"; createdb -T "$HB" "$HKV2"; createdb -T "$HA" "$HKV3"
koer "$HKV1" "$D/test-noegler.sql" -v trin=kvittering_a
koer "$HKV2" "$D/test-noegler.sql" -v trin=kvittering_a2
koer "$HKV3" "$D/test-noegler.sql" -v trin=kvittering_b
tot_kv1=$(idhash "$HKV1" "$tmp/hkv1.log"); tot_kv2=$(idhash "$HKV2" "$tmp/hkv2.log"); tot_kv3=$(idhash "$HKV3" "$tmp/hkv3.log")
allelinjer "$tmp/hkv1.log" > "$tmp/hkv1.alle"; allelinjer "$tmp/hkv2.log" > "$tmp/hkv2.alle"; allelinjer "$tmp/hkv3.log" > "$tmp/hkv3.alle"
grep -q '^INDHOLDSHASH: .* auditpayload=9 ' "$tmp/hkv1.log" && [ "$tot_kv1" = "$tot_kv2" ] && [ "$tot_kv1" != "$tot_kv3" ] \
  && [ "$(afvigende "$tmp/hkv1.alle" "$tmp/hkv3.alle")" = 'AUDITPAYLOAD|private.reimport_event|relation_person_create ' ] \
  && [ "$(LC_ALL=C comm -3 "$tmp/hkv1.alle" "$tmp/hkv3.alle" | wc -l | tr -d ' ')" = 2 ] \
  || { diff "$tmp/hkv1.alle" "$tmp/hkv2.alle" >&2 || true; diff "$tmp/hkv1.alle" "$tmp/hkv3.alle" >&2 || true
       fail "payload_kvitteringer: TOTAL $tot_kv1 ($HKV1) / $tot_kv2 ($HKV2) / $tot_kv3 ($HKV3)"; }
echo "OK payload_kvitteringer (TOTAL $tot_kv1 ens med andre id'er, tidsstempler og uuid-rækkefølge; kun deceased_basis ændret: $tot_kv3, én AUDITPAYLOAD-linje afviger)"

# fortolkning_efter_tekstrevision (B4, Ruling 9d): to forslag med samme prædikat og værdi på samme post, hvert med citat fra
# sit klausulsæt (sæt 1 og sæt 2 bundet til en tekstversion, samme klausultekst; -v trin=tekstrevision), som før og efter
# en tekstrevision, der ikke ændrer klausulerne. Fortolkningsnøglen har ingen text_version, men klausulsættet bærer den:
# grøn (ingen INDHOLDSHASH_NOEGLE_TVETYDIG), to forskellige fortolkningslinjer.
createdb -T "$HA" "$HTR"
koer "$HTR" "$D/test-noegler.sql" -v trin=tekstrevision
tot_tr=$(idhash "$HTR" "$tmp/htr.log")
idlinjer "$tmp/htr.log" > "$tmp/htr.linjer"
[ "$(grep -c '^private\.interpretation|' "$tmp/htr.linjer")" = 2 ] \
  && [ "$(grep '^private\.interpretation|' "$tmp/htr.linjer" | LC_ALL=C sort -u | wc -l | tr -d ' ')" = 2 ] \
  || { cat "$tmp/htr.log" >&2; fail "fortolkning_efter_tekstrevision: forventede to forskellige fortolkningslinjer"; }
echo "OK fortolkning_efter_tekstrevision (TOTAL $tot_tr; samme forslag før og efter en tekstrevision har hver sin nøgle)"

# aktoernavn_ukendt_fejler (C1): en ny kolonne testet_by_name på person (DDL kun i klonen _han af _ha). Før fjernede
# mønsteret *_by_name den tavst (samme TOTAL som _ha); nu er aktørlisten eksplicit, og kolonnen er
# INDHOLDSHASH_AKTOERNAVN_UKENDT, præcis ét fund, ingen TOTAL.
createdb -T "$HA" "$HAN"
a "$HAN" "ALTER TABLE public.person ADD COLUMN testet_by_name text" >/dev/null
idhash_roed "$HAN" "$tmp/han.log" INDHOLDSHASH_AKTOERNAVN_UKENDT 'person {"kolonne": "testet_by_name"}'
grep -q "^INDHOLDSHASH: .* mangler=0 tabel_ukendt=0 .* noeglefund=1 fund=1$" "$tmp/han.log" \
  || { cat "$tmp/han.log" >&2; fail "aktoernavn_ukendt_fejler: forventede præcis ét fund"; }
echo "OK aktoernavn_ukendt_fejler (et *_by_name uden for aktørlisten → INDHOLDSHASH_AKTOERNAVN_UKENDT, ingen TOTAL)"

# tekst_idfri_sammensat_pk (C2): et tekst-token, hvis type peger på en tabel med sammensat primærnøgle (i en transaktion,
# der rulles tilbage, peger import_kontrol.polymorf_tabel på text_mention). Før: rå fejl »key must not be null«; nu
# INDHOLDSHASH_NOEGLEREGEL_UGYLDIG, som indholdshash.sql gør til et fund.
q "$HAN" -f "$D/hjaelpere.sql"
c2=$(env -u PGOPTIONS psql -X -At -d "$HAN" -c "BEGIN; CREATE OR REPLACE FUNCTION import_kontrol.polymorf_tabel(p_type text)
  RETURNS text LANGUAGE sql IMMUTABLE AS \$\$ SELECT 'text_mention'::text \$\$;
  SELECT import_kontrol.tekst_idfri('[[person:1|testslaegt-s]]'); ROLLBACK;" 2>&1 || true)
grep -q '^ERROR:  INDHOLDSHASH_NOEGLEREGEL_UGYLDIG$' <<<"$c2" && grep -q 'tabellen text_mention har ikke en primærnøgle med én kolonne' <<<"$c2" \
  || { echo "$c2" >&2; fail "tekst_idfri_sammensat_pk: forventede INDHOLDSHASH_NOEGLEREGEL_UGYLDIG"; }
echo "OK tekst_idfri_sammensat_pk (sammensat primærnøgle → INDHOLDSHASH_NOEGLEREGEL_UGYLDIG, ikke en rå fejl)"

# haendelse_slettet_fejler (C3): to af importens reimport_event-rækker forsvinder (p1's uden om listen: nøglen NY uden
# række; p2's med en opdigtet DELETE-listerække: nettoeffekt »ingen«). Før: grøn med auditpayload=2 (de to
# AUDITPAYLOAD-linjer forsvandt tavst). Nu: INDHOLDSHASH_RAEKKE_MANGLER for begge med »AUDITPAYLOAD:«, ingen TOTAL.
createdb -T "$HA" "$HHS"
koer "$HHS" "$D/test-noegler.sql" -v trin=haendelse_slettet
hs1=$(indst "$HHS" haendelse_p1); hs2=$(indst "$HHS" haendelse_p2)
idhash_roed "$HHS" "$tmp/hhs.log" INDHOLDSHASH_RAEKKE_MANGLER "private.reimport_event {\"id\": $hs1}"
grep -qF "INDHOLDSHASH_RAEKKE_MANGLER: private.reimport_event {\"id\": $hs1} (AUDITPAYLOAD: nettoeffekt NY" "$tmp/hhs.log" \
  && grep -qF "INDHOLDSHASH_RAEKKE_MANGLER: private.reimport_event {\"id\": $hs2} (AUDITPAYLOAD: nettoeffekt ingen" "$tmp/hhs.log" \
  && grep -q "^INDHOLDSHASH: .* mangler=2 tabel_ukendt=0 .* fund=2$" "$tmp/hhs.log" \
  || { cat "$tmp/hhs.log" >&2; fail "haendelse_slettet_fejler: forventede to RAEKKE_MANGLER for hændelserne"; }
echo "OK haendelse_slettet_fejler (slettede reimport_event-rækker → INDHOLDSHASH_RAEKKE_MANGLER, ingen TOTAL)"

# ---------- PR 2: source_text_revision gennem importen (N1/N2, Codex' runde 2 på fix-bølgen) ----------
# tom_base <db> [ryk]: en frisk base (schema.sql + db-rls.sql) uden test-fixture.sql; med ryk rykkes alle sekvenser i
# public/private 1000 frem, før test-tekstrevision.sql bygger sin fixture og import.
tom_base() { createdb "$1"; for f in tests/sql/evidence-promotion-bootstrap.sql schema.sql db-rls.sql; do q "$1" -f "$f"; done
  if [ "${2:-}" = ryk ]; then
    a "$1" "SELECT count(setval(format('%I.%I',schemaname,sequencename)::regclass,coalesce(last_value,start_value)+1000,true))
      FROM pg_sequences WHERE schemaname IN ('public','private')" >/dev/null
  fi; }
# tekstrevision_samme_total (N1): den rigtige writer (red_begin_import_batch → red_apply_reimport_source_text_revision →
# red_finalize_import_batch) på to friske baser med forskellige id'er. Den skriver text_id i clause_disposition.evidence,
# batch_id/manifest_sha256/before_text_id/actor_name i source_observation_text.evidence og text_id_before/_after i den
# forældede fortolknings decision_evidence. Før: INDHOLDSHASH_JSON_NOEGLE_UKENDT (text_id), og source_observation_text's
# evidence blev hashet råt. Nu: lukkede projektioner, text_id'er som tekstversionens stabile nøgle; samme TOTAL.
tom_base "$TR1"; tom_base "$TR2" ryk
koer "$TR1" "$D/test-tekstrevision.sql" -v variant=a
koer "$TR2" "$D/test-tekstrevision.sql" -v variant=a
tot_tr1=$(idhash "$TR1" "$tmp/tr1.log"); tot_tr2=$(idhash "$TR2" "$tmp/tr2.log")
idlinjer "$tmp/tr1.log" > "$tmp/tr1.linjer"; allelinjer "$tmp/tr1.log" > "$tmp/tr1.alle"
[ "$(a "$TR1" "SELECT count(*) FROM private.clause_disposition WHERE evidence ? 'text_id'")" -gt 0 ] \
  && [ "$(a "$TR1" "SELECT string_agg(s.id::text,',') FROM private.source_observation_text s")" \
       != "$(a "$TR2" "SELECT string_agg(s.id::text,',') FROM private.source_observation_text s")" ] \
  && [ "$(a "$TR1" "SELECT max(id) FROM private.reimport_event")" != "$(a "$TR2" "SELECT max(id) FROM private.reimport_event")" ] \
  || fail "tekstrevision_samme_total: writeren skrev ikke text_id, eller id'erne er ens på $TR1 og $TR2"
[ "$tot_tr1" = "$tot_tr2" ] && [ "$(grep -c '^private\.source_observation_text|' "$tmp/tr1.linjer")" = 1 ] \
  && [ "$(grep -c '^private\.clause_disposition|' "$tmp/tr1.linjer")" = 4 ] \
  && [ "$(grep -c '^private\.interpretation|' "$tmp/tr1.linjer")" = 1 ] \
  && grep -q '^AUDITPAYLOAD|private\.reimport_event|source_text_revision|' "$tmp/tr1.alle" \
  || { allelinjer "$tmp/tr2.log" | diff "$tmp/tr1.alle" - >&2 || true; fail "tekstrevision_samme_total: TOTAL $tot_tr1 ($TR1) / $tot_tr2 ($TR2)"; }
echo "OK tekstrevision_samme_total (TOTAL $tot_tr1 ens for den rigtige source_text_revision med forskellige id'er)"

# tekstrevision_tilhoer_opdages (N2): revisionen læser, men skriver ikke parterne og persona-koblingerne om; kvitteringens
# parties_dropped og personas_on_old_set er det eneste sted, de ses. Før fjernede projektionen source_persona_id,
# interpretation_key og uuid-elementerne og sorterede resten som mængde, så byttede parter eller en anden persona på
# det gamle sæt gav samme TOTAL. Nu omsættes de til fortolkningsfamiliens og personaens stabile nøgle før sorteringen.
tom_base "$TR3"; tom_base "$TR4"
koer "$TR3" "$D/test-tekstrevision.sql" -v variant=parter
koer "$TR4" "$D/test-tekstrevision.sql" -v variant=persona
tot_tr3=$(idhash "$TR3" "$tmp/tr3.log"); tot_tr4=$(idhash "$TR4" "$tmp/tr4.log")
allelinjer "$tmp/tr3.log" > "$tmp/tr3.alle"; allelinjer "$tmp/tr4.log" > "$tmp/tr4.alle"
for k in 3 4; do
  [ "$(afvigende "$tmp/tr1.alle" "$tmp/tr$k.alle")" = 'AUDITPAYLOAD|private.reimport_event|source_text_revision ' ] \
    && [ "$(LC_ALL=C comm -3 "$tmp/tr1.alle" "$tmp/tr$k.alle" | wc -l | tr -d ' ')" = 2 ] \
    || { diff "$tmp/tr1.alle" "$tmp/tr$k.alle" >&2 || true; fail "tekstrevision_tilhoer_opdages: _tr$k skulle afvige fra _tr1 i præcis revisionens AUDITPAYLOAD-linje"; }
done
[ "$tot_tr3" != "$tot_tr1" ] && [ "$tot_tr4" != "$tot_tr1" ] && [ "$tot_tr3" != "$tot_tr4" ] \
  || fail "tekstrevision_tilhoer_opdages: TOTAL $tot_tr1 / $tot_tr3 (parter) / $tot_tr4 (persona) skulle være forskellige"
echo "OK tekstrevision_tilhoer_opdages (byttede parter: $tot_tr3; anden persona på det gamle sæt: $tot_tr4; ≠ $tot_tr1)"

# record_uuid_noegler (PR 2, Codex' smalle runde på N1/N2): de fem unummererede poster har record_key 'record-' ||
# private.deterministic_uuid(…) (planens designvalg 8; stabil, ikke en database-id). Elementnøglen
# <operation>:record-<uuid> står i clause_disposition.evidence (clause_evidence, interpretation_proposal,
# source_text_revision), source_observation_text.evidence og interpretation.decision_evidence. Før: UUID-vagten under
# behold afviste den (INDHOLDSHASH_JSON_UUID_RAA, ingen TOTAL). Nu: reglen elementnoegle bevarer den eksakt, og
# payload-projektionen gør ikke record-<uuid> til <uuid> (så to unummererede poster ikke falder sammen).
tom_base "$RU1"; tom_base "$RU2" ryk; tom_base "$RU3"; tom_base "$KE1"; tom_base "$KE2" ryk; tom_base "$KE3"
nk_a=$(a "$RU1" "SELECT 'record-'||private.deterministic_uuid('{\"efter_record_key\":\"testslaegt-u\",\"ordinal\":1,\"unummereret\":true}')")
nk_b=$(a "$RU1" "SELECT 'record-'||private.deterministic_uuid('{\"efter_record_key\":\"testslaegt-u\",\"ordinal\":2,\"unummereret\":true}')")
[[ "$nk_a" =~ ^record-[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] && [ "$nk_a" != "$nk_b" ] \
  || fail "record_uuid_noegler: nøglerne $nk_a / $nk_b har ikke formen record-<uuid>"
koer "$RU1" "$D/test-tekstrevision.sql" -v variant=a -v noegle="$nk_a"
koer "$RU2" "$D/test-tekstrevision.sql" -v variant=a -v noegle="$nk_a"
koer "$RU3" "$D/test-tekstrevision.sql" -v variant=a -v noegle="$nk_b"
koer "$KE1" "$D/test-klausulevidens.sql" -v noegle="$nk_a"
koer "$KE2" "$D/test-klausulevidens.sql" -v noegle="$nk_a"
koer "$KE3" "$D/test-klausulevidens.sql" -v noegle="$nk_b"
tot_ru1=$(idhash "$RU1" "$tmp/ru1.log"); tot_ru2=$(idhash "$RU2" "$tmp/ru2.log"); tot_ru3=$(idhash "$RU3" "$tmp/ru3.log")
tot_ke1=$(idhash "$KE1" "$tmp/ke1.log"); tot_ke2=$(idhash "$KE2" "$tmp/ke2.log"); tot_ke3=$(idhash "$KE3" "$tmp/ke3.log")
[ "$tot_ru1" = "$tot_ru2" ] && [ "$tot_ru1" != "$tot_ru3" ] && [ "$tot_ke1" = "$tot_ke2" ] && [ "$tot_ke1" != "$tot_ke3" ] \
  || fail "record_uuid_noegler: source_text_revision $tot_ru1/$tot_ru2/$tot_ru3, klausulkæden $tot_ke1/$tot_ke2/$tot_ke3"
# Writerne skrev faktisk nøglen i evidenskolonnerne, og den står eksakt (ikke som <uuid>) i AUDITPAYLOAD-linjerne.
[ "$(a "$KE1" "SELECT count(*) FROM private.clause_disposition WHERE evidence->>'element_id' LIKE '%:$nk_a'")" = 3 ] \
  && [ "$(a "$RU1" "SELECT count(*) FROM private.source_observation_text WHERE evidence->>'element_id'='source-text-revision:$nk_a'")" = 1 ] \
  && [ "$(grep -c "^AUDITPAYLOAD|private\.reimport_event|[a-z_]*|[a-z-]*:$nk_a|" "$tmp/ke1.log")" = 3 ] \
  && [ "$(grep -c "^AUDITPAYLOAD|private\.reimport_event|source_text_revision|source-text-revision:$nk_a|" "$tmp/ru1.log")" = 1 ] \
  && ! grep -q '<uuid>' "$tmp/ke1.log" \
  || { cat "$tmp/ke1.log" >&2; fail "record_uuid_noegler: nøglen står ikke i evidence og eksakt i AUDITPAYLOAD-linjerne"; }
echo "OK record_uuid_noegler (record-<uuid>: source_text_revision $tot_ru1, klausulkæden $tot_ke1 ens med andre id'er; en anden nøgle: $tot_ru3 / $tot_ke3)"

# ---------- aendring_opdages (Task 9) ----------
# Samme import i en frisk base plus en fjerde batch, der ændrer én opdigtet værdi (en importpersons koen): TOTAL skal
# afvige fra _ha's, og præcis én linje (person) må være forskellig (audit-rækkerne fra den ekstra batch tæller ikke).
frisk "$HC"
koer "$HC" "$D/test-import.sql" -v aendring=1
tot_c=$(idhash "$HC" "$tmp/hc.log")
idlinjer "$tmp/hc.log" > "$tmp/hc.linjer"
LC_ALL=C comm -23 "$tmp/ha.linjer" "$tmp/hc.linjer" > "$tmp/kun-ha.linjer"
LC_ALL=C comm -13 "$tmp/ha.linjer" "$tmp/hc.linjer" > "$tmp/kun-hc.linjer"
[ -n "$tot_c" ] && [ "$tot_c" != "$tot_a" ] || { cat "$tmp/hc.log" >&2; fail "aendring_opdages: TOTAL er uændret ($tot_c)"; }
[ "$(wc -l < "$tmp/kun-ha.linjer" | tr -d ' ')" = 1 ] && [ "$(wc -l < "$tmp/kun-hc.linjer" | tr -d ' ')" = 1 ] \
  && grep -q '^person|slettes|NY|' "$tmp/kun-ha.linjer" && grep -q '^person|slettes|NY|' "$tmp/kun-hc.linjer" \
  || { cat "$tmp/kun-ha.linjer" "$tmp/kun-hc.linjer" >&2; fail "aendring_opdages: forventede præcis én afvigende person-linje"; }
# Del 2: grenen ÆNDRET (den syntetiske import giver kun NY). En opdigtet listerække indsat som ejer i importens seneste
# batch (som opdigt i midlertidig_kun_paa_listen): en UPDATE på fixturens linkperson (rækken findes → ÆNDRET). Grenen
# SLETTET prøves i slettet_raekke_fejler (PR 1's fix-bølge, A2: før gav en DELETE på en nøgle, der ikke fandtes, en linje
# med {"_slettet":true}; nu er enhver SLETTET-nøgle et fund). Linjeantallet udledes af _hc's.
n_c=$(wc -l < "$tmp/hc.linjer" | tr -d ' '); n_c_ny=$(grep -c '|NY|' "$tmp/hc.linjer")
IMPC=$(imp "$HC"); hc_batch=$(a "$HC" "SELECT batch_id FROM private.creation_import_write WHERE import_id='$IMPC' ORDER BY id DESC LIMIT 1")
link=$(indst "$HC" l0s.link)
opdigt_hc() { a "$HC" "INSERT INTO private.creation_import_write(import_id,batch_id,element_id,seq,tabel,pk,op,klasse,egen,kolonner)
  SELECT '$IMPC','$hc_batch','opdigtet',(SELECT max(seq)+1 FROM private.creation_import_write WHERE batch_id='$hc_batch'),
         '$1','$2'::jsonb,'$3','$4','$3'='INSERT',CASE WHEN '$3'='UPDATE' THEN ARRAY['koen'] END" >/dev/null; }
opdigt_hc person "{\"id\":$link}" UPDATE projektion
idhash "$HC" "$tmp/hc2.log" >/dev/null
[ "$(grep -c '|ÆNDRET|' "$tmp/hc2.log")" = 1 ] && grep -q '^person|slettes|ÆNDRET|[0-9a-f]\{64\}$' "$tmp/hc2.log" \
  && ! grep -q '|SLETTET|' "$tmp/hc2.log" \
  && grep -q "^INDHOLDSHASH: linjer=$((n_c+1)) (NY=$n_c_ny ÆNDRET=1 SLETTET=0) mangler=0 " "$tmp/hc2.log" \
  || { cat "$tmp/hc2.log" >&2; fail "aendring_opdages: grenen ÆNDRET gav ikke den dokumenterede linje"; }
echo "OK aendring_opdages (TOTAL $tot_c ≠ $tot_a; én person-linje afviger; ÆNDRET som dokumenteret)"

# ---------- slettet_raekke_fejler (PR 1's fix-bølge, A2) ----------
# To kloner af _ha med to eksisterende steder (ikke listet); i _hsl1 sletter importen sted A, i _hsl2 sted B (opdigtet
# DELETE-listerække; -v trin=slet_a/_b). Før: én linje »place|slettes|SLETTET|<sha af {"_slettet":true}>« i begge, samme
# TOTAL, selvom to forskellige rækker var slettet. Nu: INDHOLDSHASH_SLETTET_NOEGLE_MANGLER for den slettede række (den
# stabile nøgle kan ikke dannes uden før-billede), præcis ét fund, ingen TOTAL.
createdb -T "$HA" "$HSL1"; createdb -T "$HA" "$HSL2"
koer "$HSL1" "$D/test-noegler.sql" -v trin=slet_a
koer "$HSL2" "$D/test-noegler.sql" -v trin=slet_b
sl_a=$(indst "$HSL1" slet_a); sl_b=$(indst "$HSL2" slet_b)
[ "$(a "$HSL1" "SELECT count(*) FROM public.place WHERE id=$sl_a")" = 0 ] && [ "$(a "$HSL2" "SELECT count(*) FROM public.place WHERE id=$sl_b")" = 0 ] \
  && [ "$(a "$HSL1" "SELECT count(*) FROM public.place WHERE id=$sl_b")" = 1 ] \
  || fail "slettet_raekke_fejler: stederne er ikke slettet som forventet"
idhash_roed "$HSL1" "$tmp/hsl1.log" INDHOLDSHASH_SLETTET_NOEGLE_MANGLER "place {\"id\": $sl_a}"
idhash_roed "$HSL2" "$tmp/hsl2.log" INDHOLDSHASH_SLETTET_NOEGLE_MANGLER "place {\"id\": $sl_b}"
for k in 1 2; do
  grep -q "^INDHOLDSHASH: .*SLETTET=1) mangler=0 tabel_ukendt=0 .* fund=1$" "$tmp/hsl$k.log" && ! grep -q '|SLETTET|' "$tmp/hsl$k.log" \
    || { cat "$tmp/hsl$k.log" >&2; fail "slettet_raekke_fejler: forventede præcis ét fund og ingen SLETTET-linje"; }
done
echo "OK slettet_raekke_fejler (to baser sletter hver sit sted → INDHOLDSHASH_SLETTET_NOEGLE_MANGLER, ingen TOTAL)"

# ---------- manglende_raekke_fejler (Task 9, fix-runde 1, I3) ----------
# En NY-nøgle, hvis række er slettet bagefter uden om listen (en anden session sletter importens text_mention, uden
# indstilling), må ikke give en tavs TOTAL: INDHOLDSHASH_RAEKKE_MANGLER, exit ≠ 0, ingen TOTAL. Derefter også en
# opdigtet listerække i en tabel, der ikke findes → INDHOLDSHASH_TABEL_UKENDT (begge fund i samme kørsel).
# L1a Task 2: indtil da blev person 2's person_external_id slettet. Det er nu også personens nøgleanker (nøglereglen for
# person), så sletningen gjorde person 2 tvetydig med fixturens linkperson og gav seks INDHOLDSHASH_NOEGLE_TVETYDIG-fund
# ud over det ene, tilfældet prøver; text_mention refereres ikke af andre rækker.
pe_pk=$(a "$HC" "SELECT DISTINCT pk::text FROM private.creation_import_write WHERE import_id='$IMPC' AND tabel='text_mention'")
[ -n "$pe_pk" ] || fail "manglende_raekke_fejler: importens text_mention står ikke på listen"
[ "$(a "$HC" "DELETE FROM public.text_mention WHERE kilde_type='narrative' AND maal_type='person'
  AND kilde_id=('$pe_pk'::jsonb->>'kilde_id')::bigint AND maal_id=('$pe_pk'::jsonb->>'maal_id')::bigint RETURNING 1" | head -1)" = 1 ] \
  || fail "manglende_raekke_fejler: text_mention $pe_pk fandtes ikke"
idhash_roed "$HC" "$tmp/hc3.log" INDHOLDSHASH_RAEKKE_MANGLER "text_mention $pe_pk"
grep -q "^INDHOLDSHASH: .* mangler=1 tabel_ukendt=0 .* fund=1$" "$tmp/hc3.log" \
  || { cat "$tmp/hc3.log" >&2; fail "manglende_raekke_fejler: forventede præcis ét fund (mangler=1)"; }
opdigt_hc private.findes_ikke '{"id":-990079}' INSERT slettes
idhash_roed "$HC" "$tmp/hc4.log" INDHOLDSHASH_TABEL_UKENDT 'private.findes_ikke {"id": -990079}'
grep -qF "INDHOLDSHASH_RAEKKE_MANGLER: text_mention $pe_pk (" "$tmp/hc4.log" \
  && grep -q "^INDHOLDSHASH: .* mangler=1 tabel_ukendt=1 .* fund=2$" "$tmp/hc4.log" \
  || { cat "$tmp/hc4.log" >&2; fail "manglende_raekke_fejler: forventede begge fund (mangler=1, tabel_ukendt=1)"; }
echo "OK manglende_raekke_fejler (INDHOLDSHASH_RAEKKE_MANGLER og INDHOLDSHASH_TABEL_UKENDT, exit ≠ 0, ingen TOTAL)"

# ---------- samme_total_paa_tvaers_af_kollation (L1a Task 1) ----------
# Samme fixture og import på en C-base og en ICU en-US-base (prods provider). Profilens rendition_metadata får opdigtede
# nøgler, som de to kollationer ordner forskelligt (C: 1x < B < _x < a; ICU: _x < 1x < a < B); importen skriver dem i
# private.source_rendition.metadata (ikke undtaget). TOTAL skal være ens: værktøjet kanoniserer selv med COLLATE "C".
KMETA='{"B":1,"a":2,"_x":3,"1x":4}'
createdb --locale=C -T template0 "$KC"
createdb --locale-provider=icu --icu-locale=en-US -T template0 "$KI"
[ "$(a "$KC" "SELECT datlocprovider::text||'/'||datcollate FROM pg_database WHERE datname=current_database()")" = 'c/C' ] \
  && [ "$(a "$KI" "SELECT datlocprovider::text||'/'||coalesce(datlocale,'') FROM pg_database WHERE datname=current_database()")" = 'i/en-US' ] \
  || fail "samme_total_paa_tvaers_af_kollation: baserne har ikke kollation C og ICU en-US"
for d in "$KC" "$KI"; do
  for f in tests/sql/evidence-promotion-bootstrap.sql schema.sql db-rls.sql; do q "$d" -f "$f"; done
  koer "$d" "$D/test-fixture.sql" -v rendition_metadata="$KMETA"
  koer "$d" "$D/test-import.sql"
done
# Forudsætningen for, at testen kan blive rød: metadataen er skrevet ens, men basernes standardkollation ordner nøglerne
# forskelligt (skemaets reimport_canonical_json_text sorterer uden COLLATE "C").
meta() { a "$1" "SELECT $2 FROM private.source_rendition WHERE rendition_key='l0s-l0s-profil-a'"; }
meta_kc=$(meta "$KC" 'metadata::text'); meta_ki=$(meta "$KI" 'metadata::text')
orden_kc=$(meta "$KC" 'private.reimport_canonical_json_text(metadata)')
orden_ki=$(meta "$KI" 'private.reimport_canonical_json_text(metadata)')
[ "$meta_kc" = "$meta_ki" ] && [ "$meta_kc" = '{"B": 1, "a": 2, "1x": 4, "_x": 3}' ] && [ "$orden_kc" != "$orden_ki" ] \
  || fail "samme_total_paa_tvaers_af_kollation: metadataen er ikke skrevet ens ($meta_kc / $meta_ki), eller baserne ordner nøglerne ens (C: $orden_kc / ICU: $orden_ki)"
tot_kc=$(idhash "$KC" "$tmp/kc.log"); tot_ki=$(idhash "$KI" "$tmp/ki.log")
grep -q '^private\.source_rendition|' "$tmp/kc.log" && [ "$tot_kc" != "$tot_a" ] \
  || { cat "$tmp/kc.log" >&2; fail "samme_total_paa_tvaers_af_kollation: source_rendition mangler i hashen, eller metadataen ændrer ikke TOTAL"; }
idlinjer "$tmp/kc.log" > "$tmp/kc.linjer"; idlinjer "$tmp/ki.log" > "$tmp/ki.linjer"
[ "$tot_kc" = "$tot_ki" ] \
  || { diff "$tmp/kc.linjer" "$tmp/ki.linjer" >&2 || true; fail "samme_total_paa_tvaers_af_kollation: TOTAL $tot_kc (C) ≠ $tot_ki (ICU en-US)"; }
echo "OK samme_total_paa_tvaers_af_kollation (TOTAL $tot_kc på C og ICU en-US; skemaets nøgleorden C $orden_kc ≠ ICU $orden_ki)"

# ---------- L1a Task 5: structure_create med den rigtige writer (udførelsens Ruling 14 og 16) ----------
# _hsw1 (klon af _ha) og _hsw2 (klon af _hb: sekvenserne rykket 1000 frem, så kilde-, slægts- og linje-id'er er andre):
# struktur-fixture.sql committes (kilde med sekvens-id, strukturprofil, importen testslaegt-st-import og en eksisterende
# person med person_external_id-linje IX i kilden), derefter foer → struktur-import.sql -v kollision=1 (et afvist forsøg
# med linjekoden IX og derefter testslaegt-a med linjerne I og II, begin → writer → finalize, committet) → efter.
#   struktur_under_import_groen       sammenlign.sql grøn på begge baser.
#   struktur_ingen_fremmed_aendring   uberoert.sql: exit 0 og UBEROERT_OK 0 (det afviste forsøg og den rigtige kørsel rører
#                                     ingen eksisterende række; fixturens person med linjen IX er i før-snapshottet).
#   struktur_writer_samme_total       indholdshash.sql på writerens output: samme TOTAL på _hsw1 og _hsw2, og kilde-, slægts-
#                                     og linje-id'erne er forskellige; de ni strukturlinjer og writerens AUDITPAYLOAD-linje
#                                     står der.
#   struktur_writer_byttet_opdages    _hsw3 (klon af _ha) med samme kørsel, hvorefter linje II hænges under linje I i stedet
#                                     for roden (struktur-byttet.sql): TOTAL afviger, og kun én lineage-linje afviger.
for f in struktur-hjaelpere.sql struktur-fixture.sql struktur-import.sql struktur-byttet.sql; do
  [ -f "$D/$f" ] || fail "struktur: $D/$f mangler"
done
IMP_NOEGLE=testslaegt-st-import
createdb -T "$HA" "$HSW1"; createdb -T "$HB" "$HSW2"; createdb -T "$HA" "$HSW3"
for d in "$HSW1" "$HSW2"; do
  koer "$d" "$D/struktur-fixture.sql"
  snap "$d" st_foer
  koer "$d" "$D/struktur-import.sql" -v kollision=1
  snap "$d" st_efter
  groen "$d" st_foer st_efter "$tmp/$d.sammenlign.log"
  ub_groen "$d" st_foer st_efter "$tmp/$d.uberoert.log" 0
  [ "$(a "$d" "SELECT count(*) FROM import_kontrol.snapshot WHERE navn='st_foer' AND tabel='person_external_id'
               AND pk=jsonb_build_object('person_id',$(indst "$d" st.person),'source_id',$(indst "$d" st.source))")" = 1 ] \
    || fail "struktur_ingen_fremmed_aendring: fixturens person med linjen IX står ikke i før-snapshottet på $d"
  [ "$(a "$d" "SELECT count(*) FROM public.slaegt WHERE slug='testslaegt-x'")" = 0 ] \
    || fail "struktur_ingen_fremmed_aendring: det afviste forsøg efterlod en slægt på $d"
done
echo "OK struktur_under_import_groen (sammenlign.sql grøn på $HSW1 og $HSW2)"
echo "OK struktur_ingen_fremmed_aendring (UBEROERT_OK 0 på begge baser; kollisionen med linjen IX afvist)"
sw_ids() { a "$1" "SELECT format('%s/%s/%s',(SELECT id FROM public.slaegt WHERE slug='testslaegt-a'),
  (SELECT string_agg(id::text,',' ORDER BY kode NULLS FIRST) FROM public.lineage
    WHERE slaegt_id=(SELECT id FROM public.slaegt WHERE slug='testslaegt-a')),$(indst "$1" st.source))"; }
sw1=$(sw_ids "$HSW1"); sw2=$(sw_ids "$HSW2")
[ "$(cut -d/ -f1 <<<"$sw1")" != "$(cut -d/ -f1 <<<"$sw2")" ] && [ "$(cut -d/ -f2 <<<"$sw1")" != "$(cut -d/ -f2 <<<"$sw2")" ] \
  && [ "$(cut -d/ -f3 <<<"$sw1")" != "$(cut -d/ -f3 <<<"$sw2")" ] \
  || fail "struktur_writer_samme_total: slægts-, linje- eller kilde-id'er er ens på $HSW1 ($sw1) og $HSW2 ($sw2)"
tot_sw1=$(idhash "$HSW1" "$tmp/hsw1.log"); tot_sw2=$(idhash "$HSW2" "$tmp/hsw2.log")
idlinjer "$tmp/hsw1.log" > "$tmp/hsw1.linjer"; idlinjer "$tmp/hsw2.log" > "$tmp/hsw2.linjer"
cut -d'|' -f1 "$tmp/hsw1.linjer" | LC_ALL=C sort | uniq -c | tr -s ' ' | tr '\n' ';' > "$tmp/hsw1.tabeller"
[ "$tot_sw1" = "$tot_sw2" ] \
  && [ "$(cat "$tmp/hsw1.tabeller")" = ' 3 lineage; 1 lineage_scheme; 2 lineage_scheme_entry; 2 lineage_scheme_entry_lineage; 1 slaegt;' ] \
  && [ "$(grep -c '^AUDITPAYLOAD|private\.reimport_event|structure_create|structure-create:[0-9a-f]\{64\}|[0-9a-f]\{64\}$' "$tmp/hsw1.log")" = 1 ] \
  || { cat "$tmp/hsw1.tabeller" >&2; diff "$tmp/hsw1.linjer" "$tmp/hsw2.linjer" >&2 || true
       grep '^AUDITPAYLOAD' "$tmp/hsw1.log" "$tmp/hsw2.log" >&2 || true
       fail "struktur_writer_samme_total: TOTAL $tot_sw1 ($HSW1) / $tot_sw2 ($HSW2)"; }
echo "OK struktur_writer_samme_total (TOTAL $tot_sw1 ens på to baser med forskudte id'er: $sw1 / $sw2)"
koer "$HSW3" "$D/struktur-fixture.sql"
koer "$HSW3" "$D/struktur-import.sql"
koer "$HSW3" "$D/struktur-byttet.sql"
tot_sw3=$(idhash "$HSW3" "$tmp/hsw3.log")
idlinjer "$tmp/hsw3.log" > "$tmp/hsw3.linjer"
[ "$tot_sw3" != "$tot_sw1" ] && [ "$(afvigende "$tmp/hsw1.linjer" "$tmp/hsw3.linjer")" = 'lineage ' ] \
  && [ "$(LC_ALL=C comm -3 "$tmp/hsw1.linjer" "$tmp/hsw3.linjer" | wc -l | tr -d ' ')" = 2 ] \
  || { diff "$tmp/hsw1.linjer" "$tmp/hsw3.linjer" >&2 || true
       fail "struktur_writer_byttet_opdages: TOTAL $tot_sw3 ($HSW3) skulle afvige fra $tot_sw1 i præcis én lineage-linje"; }
echo "OK struktur_writer_byttet_opdages (linje II under linje I: TOTAL $tot_sw3 ≠ $tot_sw1, én lineage-linje afviger)"
IMP_NOEGLE=

# ---------- L1a Task 6: record_persona_create med den rigtige writer (udførelsens Ruling 16) ----------
# _hpc1 (klon af _ha) og _hpc2 (klon af _hb: sekvenserne rykket 1000 frem, så kildens id er et andet, og personaernes
# uuid'er, der afledes af kilden, også er det): persona-fixture.sql committes (kilde med sekvens-id, profilerne, importen
# testslaegt-pc-import og en fremmed kildepost med persona), derefter foer → persona-import.sql -v afvist=1 (S1 med
# source_evidence; et afvist S2b-forsøg med forkert tekst-sha; S2b for personpost 1 og den unummererede post
# record-<uuid>, committet) → efter.
#   persona_under_import_groen        sammenlign.sql grøn på begge baser.
#   persona_ingen_fremmed_aendring    uberoert.sql: exit 0 og UBEROERT_OK 0; den fremmede persona er i før-snapshottet, og
#                                     det afviste forsøg efterlod ingen persona.
#   persona_writer_samme_total        indholdshash.sql på writernes output: samme TOTAL på _hpc1 og _hpc2 med forskellige
#                                     kilde-id'er og persona-uuid'er; S2b's to persona- og to mentionlinjer og to
#                                     AUDITPAYLOAD-linjer for record_persona_create (den ene med record-<uuid>) står der.
#   persona_writer_byttet_opdages     _hpc3 (klon af _ha) med samme kørsel, hvorefter de to personaers nøgler byttes
#                                     (persona-byttet.sql): TOTAL afviger, og kun source_persona_mention-linjer afviger.
for f in persona-hjaelpere.sql persona-fixture.sql persona-import.sql persona-byttet.sql; do
  [ -f "$D/$f" ] || fail "persona: $D/$f mangler"
done
IMP_NOEGLE=testslaegt-pc-import
createdb -T "$HA" "$HPC1"; createdb -T "$HB" "$HPC2"; createdb -T "$HA" "$HPC3"
for d in "$HPC1" "$HPC2"; do
  koer "$d" "$D/persona-fixture.sql"
  snap "$d" pc_foer
  koer "$d" "$D/persona-import.sql" -v afvist=1
  snap "$d" pc_efter
  groen "$d" pc_foer pc_efter "$tmp/$d.sammenlign.log"
  ub_groen "$d" pc_foer pc_efter "$tmp/$d.uberoert.log" 0
  [ "$(a "$d" "SELECT count(*) FROM import_kontrol.snapshot WHERE navn='pc_foer' AND tabel='private.source_persona'
               AND pk=jsonb_build_object('id','$(indst "$d" pc.fremmed_persona)')")" = 1 ] \
    || fail "persona_ingen_fremmed_aendring: den fremmede persona står ikke i før-snapshottet på $d"
  [ "$(a "$d" "SELECT count(*) FROM private.source_persona WHERE persona_key='pc:testslaegt-pc-p2'")" = 0 ] \
    || fail "persona_ingen_fremmed_aendring: det afviste forsøg efterlod en persona på $d"
done
echo "OK persona_under_import_groen (sammenlign.sql grøn på $HPC1 og $HPC2)"
echo "OK persona_ingen_fremmed_aendring (UBEROERT_OK 0 på begge baser; det afviste forsøg efterlod intet)"
pc_ids() { a "$1" "SELECT format('%s/%s',$(indst "$1" pc.source),(SELECT string_agg(id::text,',' ORDER BY persona_key COLLATE \"C\")
  FROM private.source_persona WHERE source_id=$(indst "$1" pc.source) AND persona_key LIKE 'pc:%'))"; }
pc1=$(pc_ids "$HPC1"); pc2=$(pc_ids "$HPC2")
[ "$(cut -d/ -f1 <<<"$pc1")" != "$(cut -d/ -f1 <<<"$pc2")" ] && [ "$(cut -d/ -f2 <<<"$pc1")" != "$(cut -d/ -f2 <<<"$pc2")" ] \
  || fail "persona_writer_samme_total: kilde-id eller persona-uuid'er er ens på $HPC1 ($pc1) og $HPC2 ($pc2)"
tot_pc1=$(idhash "$HPC1" "$tmp/hpc1.log"); tot_pc2=$(idhash "$HPC2" "$tmp/hpc2.log")
idlinjer "$tmp/hpc1.log" > "$tmp/hpc1.linjer"; idlinjer "$tmp/hpc2.log" > "$tmp/hpc2.linjer"
cut -d'|' -f1 "$tmp/hpc1.linjer" | LC_ALL=C sort | uniq -c | tr -s ' ' | tr '\n' ';' > "$tmp/hpc1.tabeller"
[ "$tot_pc1" = "$tot_pc2" ] \
  && [ "$(cat "$tmp/hpc1.tabeller")" = ' 2 private.extraction_run; 4 private.source_mention; 4 private.source_observation; 2 private.source_persona; 2 private.source_persona_mention; 4 private.source_record; 4 private.source_record_anchor_event; 4 private.source_record_occurrence; 1 private.source_rendition;' ] \
  && [ "$(grep -c '^AUDITPAYLOAD|private\.reimport_event|record_persona_create|record-persona-create:[^|]*|[0-9a-f]\{64\}$' "$tmp/hpc1.log")" = 2 ] \
  && [ "$(grep -c '^AUDITPAYLOAD|private\.reimport_event|record_persona_create|record-persona-create:record-6f1d2c3b-4a59-4e87-9d6c-5b4a39281706|[0-9a-f]\{64\}$' "$tmp/hpc1.log")" = 1 ] \
  || { cat "$tmp/hpc1.tabeller" >&2; diff "$tmp/hpc1.linjer" "$tmp/hpc2.linjer" >&2 || true
       grep '^AUDITPAYLOAD' "$tmp/hpc1.log" "$tmp/hpc2.log" >&2 || true
       fail "persona_writer_samme_total: TOTAL $tot_pc1 ($HPC1) / $tot_pc2 ($HPC2)"; }
echo "OK persona_writer_samme_total (TOTAL $tot_pc1 ens på to baser med forskudte id'er: $pc1 / $pc2; tabeller $(cat "$tmp/hpc1.tabeller"))"
koer "$HPC3" "$D/persona-fixture.sql"
koer "$HPC3" "$D/persona-import.sql"
koer "$HPC3" "$D/persona-byttet.sql"
tot_pc3=$(idhash "$HPC3" "$tmp/hpc3.log")
idlinjer "$tmp/hpc3.log" > "$tmp/hpc3.linjer"
[ "$tot_pc3" != "$tot_pc1" ] && [ "$(afvigende "$tmp/hpc1.linjer" "$tmp/hpc3.linjer")" = 'private.source_persona_mention ' ] \
  || { diff "$tmp/hpc1.linjer" "$tmp/hpc3.linjer" >&2 || true
       fail "persona_writer_byttet_opdages: TOTAL $tot_pc3 ($HPC3) skulle afvige fra $tot_pc1 i source_persona_mention-linjerne"; }
echo "OK persona_writer_byttet_opdages (byttede personanøgler: TOTAL $tot_pc3 ≠ $tot_pc1, $(LC_ALL=C comm -3 "$tmp/hpc1.linjer" "$tmp/hpc3.linjer" | wc -l | tr -d ' ') source_persona_mention-linjer afviger)"
IMP_NOEGLE=
# ---------- L1a Task 7: header_evidence og record_placement med de rigtige writere (udførelsens Ruling 16) ----------
# _hrp1 (klon af _ha) og _hrp2 (klon af _hb: sekvenserne rykket 1000 frem, så kilde-, slægts-, entry- og rendition-id'er
# og dermed overskrifternes og placeringernes uuid'er er andre): placering-fixture.sql committes (kilde med sekvens-id,
# fire profiler, importen testslaegt-pl-import og en fremmed slægt med to placeringer på samme kilde), derefter foer →
# placering-import.sql -v afvist=1 (S0, S1, S4's overskrifter i to kørsler, et afvist forsøg på den fremmede post og S4's
# placeringer af fire poster, heraf den unummererede record-<uuid>; committet) → efter.
#   placering_under_import_groen      sammenlign.sql grøn på begge baser.
#   placering_ingen_fremmed_aendring  uberoert.sql: exit 0 og UBEROERT_OK 0; de fremmede placeringer og afgørelser er i
#                                     før-snapshottet og har stadig kun deres egne (migration) rækker.
#   placering_writer_samme_total      indholdshash.sql på writernes output: samme TOTAL på _hrp1 og _hrp2 med forskellige
#                                     kilde-id'er og placerings-uuid'er; placerings- og afgørelseslinjerne og
#                                     AUDITPAYLOAD-linjerne for header_evidence og record_placement (én med record-<uuid>)
#                                     står der. Afgørelsens evidence (header_ids med observations-uuid'er) går gennem den
#                                     lukkede projektion (import_kontrol.json_kolonne_regler, reglen overskrift_ids).
#   placering_writer_byttet_opdages   _hrp3 (klon af _ha) med samme kørsel, men p1 og p2 har byttet nummer og slægtled
#                                     (placering-import.sql -v byttet=1, rigtig writer): TOTAL afviger, og listens afvigende
#                                     linjer er kun placerings- og afgørelseslinjer.
#   placering_overskrift_tilhoersforhold_opdages
#                                     _hrp4 (klon af _hrp1): p1's header_ids.slaegtled peger på den anden gyldige
#                                     slægtledsobservation ved tegn 150. TOTAL skal afvige fra _hrp1, og kun afgørelsens
#                                     linje må afvige. En mutant, der mapper overskrift_ids' værdier til en konstant, skal
#                                     derfor gøre testen rød.
#   placering_evidens_lukket          _hrp4: p1's afgørelse med en ukendt evidence-nøgle eller et ukendt
#                                     niveau i header_ids → INDHOLDSHASH_JSON_NOEGLE_UKENDT; header_ids.linje som tekst
#                                     → INDHOLDSHASH_JSON_UUID_RAA (placering-evidens.sql).
for f in placering-hjaelpere.sql placering-fixture.sql placering-import.sql placering-evidens.sql; do
  [ -f "$D/$f" ] || fail "placering: $D/$f mangler"
done
IMP_NOEGLE=testslaegt-pl-import
createdb -T "$HA" "$HRP1"; createdb -T "$HB" "$HRP2"; createdb -T "$HA" "$HRP3"
for d in "$HRP1" "$HRP2"; do
  koer "$d" "$D/placering-fixture.sql"
  snap "$d" pl_foer
  koer "$d" "$D/placering-import.sql" -v afvist=1
  snap "$d" pl_efter
  groen "$d" pl_foer pl_efter "$tmp/$d.sammenlign.log"
  ub_groen "$d" pl_foer pl_efter "$tmp/$d.uberoert.log" 0
  [ "$(a "$d" "SELECT count(*) FROM import_kontrol.snapshot s JOIN private.source_record_placement p ON s.pk=jsonb_build_object('id',p.id)
               WHERE s.navn='pl_foer' AND s.tabel='private.source_record_placement'
                 AND p.scheme_entry_id=$(indst "$d" pl.fremmed_entry)")" = 2 ] \
    || fail "placering_ingen_fremmed_aendring: de fremmede placeringer står ikke i før-snapshottet på $d"
  [ "$(a "$d" "SELECT string_agg(DISTINCT format('%s/%s',d.version,d.decision_origin),',') FROM private.source_record_placement p
               JOIN private.source_record_placement_decision d ON d.placement_id=p.id
               WHERE p.scheme_entry_id=$(indst "$d" pl.fremmed_entry)")" = '1/migration' ] \
    || fail "placering_ingen_fremmed_aendring: de fremmede placeringer har fået en ny afgørelse på $d"
done
echo "OK placering_under_import_groen (sammenlign.sql grøn på $HRP1 og $HRP2)"
echo "OK placering_ingen_fremmed_aendring (UBEROERT_OK 0 på begge baser; det afviste forsøg på den fremmede post efterlod intet)"
rp_ids() { a "$1" "SELECT format('%s/%s',$(indst "$1" pl.source),(SELECT string_agg(p.id::text,',' ORDER BY r.record_key COLLATE \"C\")
  FROM private.source_record_placement p JOIN private.source_record r ON r.id=p.source_record_id
  WHERE r.source_id=$(indst "$1" pl.source) AND r.record_key NOT LIKE 'testslaegt-pl-fremmed-%'))"; }
rp1=$(rp_ids "$HRP1"); rp2=$(rp_ids "$HRP2")
[ "$(cut -d/ -f1 <<<"$rp1")" != "$(cut -d/ -f1 <<<"$rp2")" ] && [ "$(cut -d/ -f2 <<<"$rp1")" != "$(cut -d/ -f2 <<<"$rp2")" ] \
  || fail "placering_writer_samme_total: kilde-id eller placerings-uuid'er er ens på $HRP1 ($rp1) og $HRP2 ($rp2)"
tot_rp1=$(idhash "$HRP1" "$tmp/hrp1.log"); tot_rp2=$(idhash "$HRP2" "$tmp/hrp2.log")
idlinjer "$tmp/hrp1.log" > "$tmp/hrp1.linjer"; idlinjer "$tmp/hrp2.log" > "$tmp/hrp2.linjer"
cut -d'|' -f1 "$tmp/hrp1.linjer" | LC_ALL=C sort | uniq -c | tr -s ' ' | tr '\n' ';' > "$tmp/hrp1.tabeller"
[ "$tot_rp1" = "$tot_rp2" ] \
  && [ "$(cat "$tmp/hrp1.tabeller")" = ' 5 lineage; 2 lineage_scheme; 3 lineage_scheme_entry; 3 lineage_scheme_entry_lineage; 3 private.extraction_run; 4 private.source_mention; 11 private.source_observation; 4 private.source_record; 4 private.source_record_anchor_event; 11 private.source_record_occurrence; 4 private.source_record_placement; 4 private.source_record_placement_decision; 1 private.source_rendition; 2 slaegt;' ] \
  && [ "$(grep -c '^AUDITPAYLOAD|private\.reimport_event|header_evidence|header-evidence:pl-regel-v[12]:[0-9]*|[0-9a-f]\{64\}$' "$tmp/hrp1.log")" = 7 ] \
  && [ "$(grep -c '^AUDITPAYLOAD|private\.reimport_event|record_placement|record-placement:[^|]*|[0-9a-f]\{64\}$' "$tmp/hrp1.log")" = 4 ] \
  && [ "$(grep -c '^AUDITPAYLOAD|private\.reimport_event|record_placement|record-placement:record-3c9e2a1d-7b48-4f05-a6d2-91e8b7c40f53|[0-9a-f]\{64\}$' "$tmp/hrp1.log")" = 1 ] \
  || { cat "$tmp/hrp1.tabeller" >&2; diff "$tmp/hrp1.linjer" "$tmp/hrp2.linjer" >&2 || true
       grep '^AUDITPAYLOAD' "$tmp/hrp1.log" "$tmp/hrp2.log" >&2 || true
       fail "placering_writer_samme_total: TOTAL $tot_rp1 ($HRP1) / $tot_rp2 ($HRP2)"; }
echo "OK placering_writer_samme_total (TOTAL $tot_rp1 ens på to baser med forskudte id'er: $rp1 / $rp2; tabeller $(cat "$tmp/hrp1.tabeller"))"
koer "$HRP3" "$D/placering-fixture.sql"
koer "$HRP3" "$D/placering-import.sql" -v byttet=1
tot_rp3=$(idhash "$HRP3" "$tmp/hrp3.log")
idlinjer "$tmp/hrp3.log" > "$tmp/hrp3.linjer"
[ "$tot_rp3" != "$tot_rp1" ] \
  && [ "$(afvigende "$tmp/hrp1.linjer" "$tmp/hrp3.linjer")" = 'private.source_record_placement private.source_record_placement_decision ' ] \
  && [ "$(LC_ALL=C comm -3 "$tmp/hrp1.linjer" "$tmp/hrp3.linjer" | wc -l | tr -d ' ')" = 8 ] \
  || { diff "$tmp/hrp1.linjer" "$tmp/hrp3.linjer" >&2 || true
       fail "placering_writer_byttet_opdages: TOTAL $tot_rp3 ($HRP3) skulle afvige fra $tot_rp1 i placerings- og afgørelseslinjerne"; }
echo "OK placering_writer_byttet_opdages (p1 og p2 med byttede numre: TOTAL $tot_rp3 ≠ $tot_rp1, to placerings- og to afgørelseslinjer afviger på hver side)"
createdb -T "$HRP1" "$HRP4"
rp_beslutning=$(a "$HRP4" "SELECT 'private.source_record_placement_decision '||jsonb_build_object('id',d.id)::text
  FROM private.source_record_placement_decision d JOIN private.source_record_placement p ON p.id=d.placement_id
  JOIN private.source_record r ON r.id=p.source_record_id
  WHERE r.source_id=$(indst "$HRP4" pl.source) AND r.record_key='testslaegt-pl-p1'")
koer "$HRP4" "$D/placering-evidens.sql" -v trin=byttet_overskrift
tot_rp4=$(idhash "$HRP4" "$tmp/hrp4-byttet-overskrift.log")
idlinjer "$tmp/hrp4-byttet-overskrift.log" > "$tmp/hrp4-byttet-overskrift.linjer"
[ "$tot_rp4" != "$tot_rp1" ] \
  && [ "$(afvigende "$tmp/hrp1.linjer" "$tmp/hrp4-byttet-overskrift.linjer")" = 'private.source_record_placement_decision ' ] \
  && [ "$(LC_ALL=C comm -3 "$tmp/hrp1.linjer" "$tmp/hrp4-byttet-overskrift.linjer" | wc -l | tr -d ' ')" = 2 ] \
  || { diff "$tmp/hrp1.linjer" "$tmp/hrp4-byttet-overskrift.linjer" >&2 || true
       fail "placering_overskrift_tilhoersforhold_opdages: TOTAL $tot_rp4 skulle afvige fra $tot_rp1 i præcis p1's afgørelseslinje"; }
echo "OK placering_overskrift_tilhoersforhold_opdages (p1's slaegtled peger på en anden gyldig observation: TOTAL $tot_rp4 ≠ $tot_rp1; kun afgørelseslinjen afviger)"
for spec in ukendt_noegle:INDHOLDSHASH_JSON_NOEGLE_UKENDT ukendt_niveau:INDHOLDSHASH_JSON_NOEGLE_UKENDT raa_vaerdi:INDHOLDSHASH_JSON_UUID_RAA; do
  koer "$HRP4" "$D/placering-evidens.sql" -v trin="${spec%%:*}"
  idhash_roed "$HRP4" "$tmp/hrp4-${spec%%:*}.log" "${spec##*:}" "$rp_beslutning"
  [ "$(grep -c '^INDHOLDSHASH_JSON_' "$tmp/hrp4-${spec%%:*}.log")" = 1 ] \
    || { cat "$tmp/hrp4-${spec%%:*}.log" >&2; fail "placering_evidens_lukket: ${spec%%:*} gav ikke præcis ét fund"; }
done
echo "OK placering_evidens_lukket (ukendt nøgle og ukendt niveau → INDHOLDSHASH_JSON_NOEGLE_UKENDT; rå værdi → INDHOLDSHASH_JSON_UUID_RAA)"
IMP_NOEGLE=

for d in "${BASER[@]}"; do dropdb "$d"; done
echo IMPORT_SAMMENLIGNING_TEST_OK
