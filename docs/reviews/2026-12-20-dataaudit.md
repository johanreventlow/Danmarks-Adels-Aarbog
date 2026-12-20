# Dataaudit 2026-12-20

**Status:** godkendt af projektejeren, og de ti rettelser er kørt i prod 2026-12-20 (ændringssæt 9789-9798, `docs/database-current-state.md` §96). Selve auditten brugte kun SELECT. Runde 2 er kørt samme dag (ændringssæt 9834-9844, §98): 948, 1116, 1129, familie 659's vielsessted, 1047's citat og ægtefællernes oplysninger. Runde 3 er også kørt samme dag (ændringssæt 9849-9850, §99): person 6's biografi er hel, og 1526 har 1939's »† 1660«. Fundene herunder viser tilstanden før rettelserne.

**Kort sagt:** Auditten fandt 15 fejl med høj sikkerhed (16 fund, fordi den afkortede biografi blev fundet i to områder). Ti af dem kan rettes med de eksisterende redaktørfunktioner og ligger klar i en runbook. Læserne får i dag seks datouenigheder mellem udgaverne uden nogen note.

## Antal pr. kategori

| Kategori | Kontroller | Høj | Middel | Lav | Fund i alt |
|---|---:|---:|---:|---:|---:|
| Kronologi | 11 | 2 | 3 | 1 | 6 |
| Relationer | 14 | 1 | 4 | 9 | 14 |
| Udgaveuenighed | 11 | 3 | 33 | 3 | 39 |
| Forkert person/tilskrivning | 12 | 8 | 1 | 1 | 10 |
| OCR og orddeling | 11 | 2 | 8 | 3 | 13 |
| **I alt** | **59** | **16** | **49** | **17** | **82** |

Sikkerheden er sat efter modbeviset. »Fund« er gennemgåede poster, ikke alle træf: fx gav K3-01 44 træf og K5-08 109 træf på et kendt tema. De fleste middel-fund er ægte uenigheder mellem bøgerne, som ikke skal rettes. Sidetal er databasens PDF-sider (PDF-s. 526 = trykt s. 37).

## Fejl med høj sikkerhed, rangordnet efter betydning for læseren

| # | Person | Modstridende værdier | Kilde | Kontrol | Forslag | Rettelse i runbook |
|---|---|---|---|---|---|---|
| 1 | 321 | Barn i forkert ægteskab: f. 2. okt. 1859, men den registrerede mor (762) døde 7. marts 1857 | DAA 2018-20 nr. 30; DAA 1939 | K1-05 | Flyt til familie 212 (302 + 763) | 1 |
| 2 | 731 / 753 | Cai von Rantzau findes to gange: begge * 25. okt. 1650, † 15. jan. 1704, samme forældre | DAA 2018-20 nr. 63 og 93; DAA 1939 | K2-12 | Saml med `samme_som` | 3 |
| 3 | 108 | Død ca. 1620 vist på Benedicte; bogen giver datoen til ægtefællen Joachim von Brockdorff (637) | DAA 2018-20 nr. 73 | K4-02 | Træk faktum 330 tilbage, skjul hændelse 443 | 6 |
| 4 | 679 | Død 1738, men gift 1741 og 1750; DAA 1939 har 1783 | DAA 2018-20 nr. 27 (trykfejl, siden set); DAA 1939 PDF-s. 526 | K1-06 | Vælg 1783 med 1939 som kilde; behold 1738 som påstand | 2 |
| 5 | 1045 | Begravelse 11. april 1661 på Mette; tilhører ægtefællen Henning Pogwisch (1526). Mette døde 1668 | DAA 1939 PDF-s. 517; DAA 2018-20 nr. 131 | K4-02 | Træk faktum 9460 tilbage | 5 |
| 6 | 1035 | »Vielse 1511«: året, hvor hustruen fik Gram forskrevet. Parret var gift senest 1494 | DAA 1939 PDF-s. 511; DAA 2018-20 | K4-08 | Træk faktum 11167 tilbage | 9 |
| 7 | 116 | Bisat i Neustadt Kirke vist på Cai; tilhører ægtefællen Anna von Rantzau (645) | DAA 2018-20 nr. 80; DAA 1939 | K4-02 | Træk faktum 353 tilbage | 8 |
| 8 | 108 | »Levede 1564« vist på Benedicte; tilhører ægtefællen (637). Bygger på ordstillingen alene | DAA 2018-20 nr. 73 | K4-02 | Træk faktum 329 tilbage | 7 |
| 9 | 1132 | Dødssted »Bedstemoderen i Kiel«; bogen: »hos Bedstemoderen i Kiel« | DAA 1939 PDF-s. 532 | K3-07 | Flyt faktum 9774 til Kiel (sted 5) | 4 |
| 10 | 955 | Godset »Quais« hedder »Quals« | DAA 1939 PDF-s. 502 (trykket set) | K4-04 | Ret gods 256 og sted 1237 | 10 |
| 11 | 948 | Dødsfaktum »afgik 1746 – uklart om …«: ordlyden er udtrækkets egen; gruppen døde 1777 | DAA 1939 PDF-s. 598 | K3-02 | Din afgørelse: jeres beslutning 16/11 lod 1746 stå ved siden af 1777 | – |
| 12 | 6 | Biografien stopper efter »Gift 1673«; hustru og ti børn mangler i teksten (findes som data). Fundet i to områder | DAA 2018-20 nr. 103 | K4-11, K5-04 | Løst i runde 3: resten er føjet til fra bogudtrækket (§99) | – |
| 13 | 346 / 1406 | Vielsessted Bordesholm; det er mandens embedssted. 1939 nævner intet vielsessted | DAA 1939 PDF-s. 590 | K3-11 | Tøm stedet på faktum 11985; ingen `red_*`-funktion kan det i dag | – |
| 14 | 1047 | Navnets kildecitat stammer fra en anden post (staged, afdød person; vises ikke) | DAA 1939 PDF-s. 517 | K4-01 | Ret citation 11104 i en ceremoni som 2/12; navnet er rigtigt | – |
| 15 | 1116, 1129 | Linjeskift fra bogens spalte inde i titlen; ren form | DAA 1939 PDF-s. 529 og 531 | K5-03 | `red_ret_ocr_paastand`, lav prioritet | – |

Hver kontrol er forespørgslen, der fandt fejlen: `tools/dataaudit/kontroller/<område>-<nr>-….sql`, kørt efter `port.sql`.

### Modbeviset

En uafhængig agent fik 21 påstande uden finderens argumenter og prøvede at vælte dem mod bøgerne. 15 holdt, seks blev svækket og ingen blev modbevist eller kunne ikke findes. Tre af de 15 var først vurderet lavere (116, 948 og 1116/1129). Svækket og derfor ikke høj: 1802 (to fund) og 929 og 974, som er kendte eller tilbagetrukne tekster, læserne ikke får; de 14 tekster med blød bindestreg (#600); og titler inde i fem navne (kendt, bevidst udskudt).

## Uenigheder, som læseren ikke får at vide

Læserens egen kode blev kørt som gæst for 770 personer, der findes i begge udgaver.

| Person | DAA 2018-20 (vises) | DAA 1939 (skjult) | Regel i koden |
|---|---|---|---|
| 407 | skilt 3. okt. 1888 | skilt 1883 | `packages/core/src/skilsmisse.ts:38-53` |
| 237 | gift 1627 | gift 1628 | `web/src/components/PersonSide.tsx:79-84` |
| 282 | gift 26. okt. 1708 | gift 24. okt. 1708 | samme |
| 294 | gift 1703 | gift 1705 | samme |
| 306 | gift 16. juni 1831 | gift 16. juli 1831 | samme |
| 526 | gift 24. dec. 1700 | gift 24. dec. 1701 | samme |

- **Vielsessteder:** 40 forskelle, heraf 16 egentlige modsigelser, vises ikke ved ægteskabet (#737).
- **Leveår ved navnet, i stamtræ og lister:** følger kun nyeste udgave; 33 træf. Forskellen kan ses i faktalisten.
- **Kortet:** viser kun nyeste udgaves sted. For 39, 317 og 912 vises hændelsen slet ikke, fordi kun 1939-stedet har et punkt.

Forslag: vis 1939-datoen som note ved ægteskabet. Det er en ændring i web og mobil, ikke i data.

## Runbook for de ti klareste fejl

`docs/runbooks/2026-12-20-dataaudit-ti-rettelser.sql`, kørt gennem `tools/dataaudit/rettelser/ti-rettelser.zsh`:

1. `--backup`: fuld kopi til `~/.private/dataaudit-ti-rettelser/` med sha256.
2. `--proeve`: alle ti rettelser og deres fortrydelse i én transaktion, som rulles tilbage. Skal ende med `PROEVE_OK`.
3. `--jeg-mener-det`: kørslen. Kræver en backup fra det seneste døgn.
4. `--fortryd`: fortryder de ti ændringssæt baglæns. Backuppen er nødudgangen.

Kørslen stopper, før noget skrives, hvis en række ikke står som målt. Antallene herunder er målt i den lokale øvelse; afviger prod, stopper kørslen med `DA10_ANTAL`, og intet gemmes:

| Rettelse | Ventede rækkeændringer |
|---|---|
| 1 | påstand +1, citat +1, konklusion 2 ændret, familiemedlem −1/+1 og 2 ændret |
| 2 | påstand +1, citat +1, konklusion 1 ændret |
| 3 | kobling −1/+2, påstand −1/+2, konklusion −1/+2 |
| 4 | faktum 1 ændret |
| 5, 7, 8, 9 | konklusion 1 ændret i hver |
| 6 | konklusion 1 og hændelse 1 ændret |
| 10 | gods 1, sted 1 og citat 1 ændret, navneform +1 |

**Skal vurderes før et ja**

- Rettelse 2 er et redaktionelt valg mellem to trykte datoer, ikke en afskriftsfejl.
- Rettelse 7 (108, »levede 1564«) er den svageste af de ti: den hviler på ordstillingen i bogen.
- Rettelserne fjerner data fra den forkerte person, men lægger dem ikke på ægtefællen. Det kan gøres bagefter.
- Rettelse 10: `red_saet_estate` gemmer automatisk det gamle navn »Quais« som kildecitat på ejerforholdet, selv om trykket har »Quals«, og »Quais« bliver stående som navneform på stedet.
- Rettelse 3 sletter kobling 2702 og dens påstand 14800 og opretter koblingen igen med nye id'er.
- Rettelse 1 rører kun 2018-20-rækken. 1939-rækken 1796 mangler stadig forældrelink (familie 630).

## Gentagelse efter hver import

`tools/dataaudit/audit.zsh` kører alle 59 kontroller mod prod, kun læsning; se `tools/dataaudit/README.md`. 24 kontroller er pålidelige og giver exit 1 ved nye træf. 35 er gemte kandidatlister, som kræver øjne. `tests/sql/test-dataaudit.sh` planter en opdigtet fejl pr. pålidelig kontrol og efterprøver, at ingen af de 59 viser levende, private eller staged personer.

## Kunne ikke verificeres

**Kørslen**

- Runbooken er øvet lokalt og derefter prøvet og kørt i prod af projektejeren 2026-12-20.
- Den samlede `audit.zsh` er kørt mod prod 2026-12-20 efter rettelserne: `DATAAUDIT_OK: 59 kontroller, 0 nye i de pålidelige`. De nye træf på kandidatlisterne er ikke gennemgået enkeltvis ud over fundene i denne rapport.
- 35 kandidatlister er kun prøvet for, om de kan køre, og om de skjuler levende. K4-10 er aldrig prøvet på en kendt fejl.

**Data uden for rækkevidde**

- 86 personer er lukket af GDPR-porten (levende, mulige levende eller staged) og er ikke kontrolleret. 42 vielser/skilsmisser med en lukket part er kun talt.
- 705 personer mangler grænser for fødsel og 661 for død. 719 af 1.731 forælder/barn-par, 1.318 datofakta og 814 af 1.272 embeder og ejerforhold mangler datogrænser og kan ikke kontrolleres for kronologi.
- 1.915 af 5.490 personpåstande har intet citat, og 366 har et for kort. Forældrepåstande har næsten aldrig et rigtigt citat, så forkerte forældre fanges kun via datoer og numre.
- For 279 af 1.018 daterede fakta med sted blev stedet ikke fundet ordret i bogens tekst.
- Mindst 48 datopar mellem udgaverne kunne ikke sammenlignes.
- 3.207 ord, der kun forekommer én gang i 2018-20-teksterne, er ikke slået op. Dubletter med forskellig stavemåde eller uden datoer fanges ikke.

**Kilder og visning**

- Selve trykket er kun set for 679, 108, 955 og 929 (og 1802 af OCR-agenten). Resten bygger på tekstlæsninger af bøgerne.
- Siderne for 300 og 580 er ikke åbnet, selv om de to OCR-læsninger er uenige.
- Fem datouenigheder i relationsområdet (K2-13) blev ikke slået op dér.
- At læserne ikke får teksterne 643 og 1176, er sluttet af beslutninger og kode, ikke målt som gæst.
- Mobilappen og den tegnede side er ikke set; visningen er målt gennem den delte kode og webbens regler.

**Afvigelser fra GDPR-reglen undervejs**

Flere agentforespørgsler kørte uden den fælles port, herunder biografiopslag i områderne tilskrivning og udgaver og tre opslag i `private`-tabeller under modbeviset. Efterkontrol af 54 navngivne personer: ingen er i en gruppe med en levende eller privat person. De to brede stikprøver (citater og familienoter) kunne heller ikke ramme en gruppe med en levende eller privat person. Enkelte opslag uden personliste, fx på samme_som-aliasser, er dækket via gruppen, men ikke talt række for række.

Kontrollerne filtrerede først ikke private narrativer på åbne personer. Det er rettet i porten. Prod har ingen private narrativer eller noter, så intet er vist.

## Øvrige fund (middel og lav)

| Kategori | Sikkerhed | Person | Andre id | Værdi A | Værdi B | Kilde | Kontrol/nøgle | Kendt | Forslag |
|---|---|---|---|---|---|---|---|---|---|
| Kronologi | middel | 270 | 718, 1507, 1146 | barn født 1678 i Glückstadt (døbt 28. april, 1939: 23 April) | mor Anna Maria von Weltzien, død ca. 1672 (1939: o. 1672) | DAA 1939 s. 534 og DAA 2018-20 | `K1-05/166:270:718:foedt_efter_moders_doed` | – | Ingen datarettelse; evt. redaktionel note om at moderens dødsår er usikkert (barnet kan være af 3. ægteskab). |
| Kronologi | middel | 291 | 728 | barn født * 1701, † ung (men 1728-29 kammerjunker) | mor Anna Hedwig von Qualen født 1642 (59 år ved fødslen), død 18. marts 1717 | DAA 2018-20 | `K1-05/176:291:728:moder_over_55` | – | Redaktionel gennemgang mod trykken; ingen automatisk rettelse. |
| Kronologi | middel | 1470 | – | født 1648 (i Haderslev) | død 25. jan. 1755 | DAA 1939 s. ca. 524-526 (bogens side ikke bekræftet) | `K1-03/1470:over100` | – | Slå op i 1939-PDF'en; hvis trykken har 1648 er det bogens egen fejl: behold, evt. note. |
| Relationer | middel | 120 | 1005 | DAA 2018-20 nr. 84: barn af 2. ægteskab (Anna von Pogwisch), familie 78 | DAA 1939: barn af 1. ægteskab (Anna Rantzau), familie 410 | DAA 2018-20 nr. 84 / DAA 1939 s. 515 | `K2-06/g120:120/1005` | – | Redaktionel afgørelse af moderen; behold begge påstande (invariant 1), vælg gældende forælderfamilie med kilde 2018-20 (nyest, mere detaljeret) eller markér omstridt. |
| Relationer | middel | 948 | – | 1939 s. 598: »afgik 1746 som Hofdame i Plön« | 2018-20 nr. 126: * sept. 1712, † 23. okt. 1777 i Preetz, Konventualinde i Preetz | DAA 2018-20 / DAA 1939 (PDF-s. 598) | `K2-13/r3195` | – | Overvej at fjerne samme_som og lade 1939-rækken stå særskilt, eller markér identifikationen som formodet; redaktionel afgørelse. |
| Relationer | middel | 1821 | – | 1939: f. 1579, † 20. dec. 1665 | 2018-20: * 15. sept. 1599 på Ankershagen, † 12. aug. 1638 i Rostock af pest | DAA 2018-20 / DAA 1939 | `K2-13/r2705` | – | Behold begge påstande; redaktionen vælger den gældende (2018-20 mere specifik). Udgaveuenighed, hører også til udgave-området. |
| Relationer | middel | 1566 | – | 1939: † 20. dec. 1665 | 2018-20: † 8. sept. 1656 | DAA 2018-20 / DAA 1939 | `K2-13/r1913` | – | Udgaveuenighed; redaktionel afgørelse, evt. kontrol mod PDF-side 530. |
| Udgaveuenighed | middel | 407 | 823, 1301, 1672 | DAA 2018-20: skilt 3. okt. 1888 | DAA 1939: skilt 1883 | DAA 2018-20 / DAA 1939 | `K3-04/3300-11786` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. Vis evt. 1939-datoen som note ved ægteskabet. |
| Udgaveuenighed | middel | 237 | 714, 1126, 1567 | DAA 2018-20: gift 1627 | DAA 1939: gift 1628 | DAA 2018-20 / DAA 1939 (PDF-s. 530) | `K3-04/2876-11351` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. Vis evt. 1939-datoen som note ved ægteskabet. |
| Udgaveuenighed | middel | 282 | 741, 1156, 1588 | DAA 2018-20: gift 26. okt. 1708 | DAA 1939: gift 24 Okt. 1708 | DAA 2018-20 / DAA 1939 (PDF-s. 535) | `K3-04/2967-11439` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. Vis evt. 1939-datoen som note ved ægteskabet. |
| Udgaveuenighed | middel | 294 | 754, 1167, 1600 | DAA 2018-20: gift 1703 | DAA 1939: gift 1705 | DAA 2018-20 / DAA 1939 (PDF-s. 538) | `K3-04/3014-11501` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. Vis evt. 1939-datoen som note ved ægteskabet. |
| Udgaveuenighed | middel | 306 | 765, 1371, 1702 | DAA 2018-20: gift 16. juni 1831 | DAA 1939: gift 16 Juli 1831 | DAA 2018-20 / DAA 1939 (PDF-s. 585) | `K3-04/3061-11892` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. Vis evt. 1939-datoen som note ved ægteskabet. |
| Udgaveuenighed | middel | 526 | 893, 1202, 1617 | DAA 2018-20: gift 24. dec. 1700 | DAA 1939: gift 24 Dec. 1701 | DAA 2018-20 / DAA 1939 (PDF-s. 543) | `K3-04/3589-11567` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. Vis evt. 1939-datoen som note ved ægteskabet. |
| Udgaveuenighed | middel | 586 | 920, 1286, 1662 | Garnisons Kirke, København | Brahetrolleborg | DAA 2018-20 / DAA 1939 (PDF-s. 572) | `K3-06/3705-11753` | #737 | Ingen rettelse; tages med i #737. |
| Udgaveuenighed | middel | 558 | 575, 1278, 1657 | Vesterborg Kirke | Pederstrup | DAA 2018-20 / DAA 1939 (PDF-s. 571) | `K3-06/3653-11734` | #737 | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 530 | 897, 1240, 1636 | Christianssæde | Skjørringe Kirke | DAA 2018-20 / DAA 1939 (PDF-s. 550) | `K3-06/3605-11629` | #737 | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 529 | 896, 1239, 1635 | Vallø | Tirsted Kirke | DAA 2018-20 / DAA 1939 (PDF-s. 548) | `K3-06/3601-11612` | #737 | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 713 | 1821 | DAA 2018-20: 12. aug. 1638 | DAA 1939: 20 Dec. 1665 | DAA 2018-20 / DAA 1939 (PDF-s. 530) | `K3-01/713:død` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 712 | 1566 | DAA 2018-20: 8. sept. 1656 | DAA 1939: 20 Dec. 1665 | DAA 2018-20 / DAA 1939 (PDF-s. 530) | `K3-01/712:død` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 541 | 1249 | DAA 2018-20: 1. maj 1848 | DAA 1939: 17 Apr. 1853 | DAA 2018-20 / DAA 1939 (PDF-s. 552) | `K3-01/541:død` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 713 | 1821 | DAA 2018-20: 1599 | DAA 1939: 1579 | DAA 2018-20 / DAA 1939 (PDF-s. 530) | `K3-01/713:fødsel` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 112 | 1036 | DAA 2018-20: 1602 | DAA 1939: 1632 | DAA 2018-20 / DAA 1939 (PDF-s. 515) | `K3-01/112:død` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 113 | 1777 | DAA 2018-20: 20. dec. 1563 | DAA 1939: 20 Nov. 1583 | DAA 2018-20 / DAA 1939 (PDF-s. 515) | `K3-01/113:begravelse` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 94 | 995 | DAA 2018-20: ca. 1484 | DAA 1939: o. 1495 | DAA 2018-20 / DAA 1939 (PDF-s. 512) | `K3-01/94:fødsel` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 158 | 1102 | DAA 2018-20: 12. jan. 1741 | DAA 1939: 19 Marts 1738 | DAA 2018-20 / DAA 1939 (PDF-s. 526) | `K3-01/158:død` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 411 | 1305 | DAA 2018-20: 18. febr. 1924 | DAA 1939: 12 Jan. 1920 | DAA 2018-20 / DAA 1939 (PDF-s. 575) | `K3-01/411:død` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 325 | 1387 | DAA 2018-20: 18. juli 1927 | DAA 1939: 18 Juli 1924 | DAA 2018-20 / DAA 1939 (PDF-s. 588) | `K3-01/325:død` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 421 | 1314 | DAA 2018-20: 6. jan. 1888 | DAA 1939: 6 (5) Jan. 1885 | DAA 2018-20 / DAA 1939 (PDF-s. 576) | `K3-03/421:død` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 287 | 1161 | DAA 2018-20: ca. 1689 | DAA 1939: 1692 | DAA 2018-20 / DAA 1939 (PDF-s. 536) | `K3-01/287:fødsel` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 408 | 1302 | DAA 2018-20: 15. juni 1853 | DAA 1939: 15 Juni 1855 | DAA 2018-20 / DAA 1939 (PDF-s. 575) | `K3-01/408:fødsel` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 258 | 1134 | DAA 2018-20: 21. febr. 1705 | DAA 1939: 4 April 1704 | DAA 2018-20 / DAA 1939 (PDF-s. 532) | `K3-01/258:død` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 305 | 1370 | DAA 2018-20: 2. juli 1842 | DAA 1939: 2 Juli 1841 | DAA 2018-20 / DAA 1939 (PDF-s. 585) | `K3-01/305:død` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 254 | 1130 | DAA 2018-20: Detlef | DAA 1939: Heinrich | DAA 2018-20 / DAA 1939 (PDF-s. 532) | `K3-08/254:navn` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 282 | 1156 | DAA 2018-20: Catharina Amalia | DAA 1939: Charlotte Amalie | DAA 2018-20 / DAA 1939 (PDF-s. 535) | `K3-08/282:navn` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 562 | 1268 | DAA 2018-20: Ludvig Christian Ditlev Fredrik Leopold Ernst | DAA 1939: Johan Ludvig Leopold | DAA 2018-20 / DAA 1939 (PDF-s. 555) | `K3-08/562:navn` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 38 | 1081 | DAA 2018-20: Sophia Margrethe | DAA 1939: Sophie Magdalene | DAA 2018-20 / DAA 1939 (PDF-s. 522) | `K3-08/38:navn` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 320 | 1357 | DAA 2018-20: Emkendorf | DAA 1939: Berlin | DAA 2018-20 / DAA 1939 (PDF-s. 582) | `K3-05/1077-10615` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 414 | 1308 | DAA 2018-20: Kiel | DAA 1939: Preetz | DAA 2018-20 / DAA 1939 (PDF-s. 575) | `K3-05/1584-10446` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 317 | 1381 | DAA 2018-20: Sankt Jürgens Kirkegård, Kiel | DAA 1939: Haderslev | DAA 2018-20 / DAA 1939 (PDF-s. 587) | `K3-05/1060-10725` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Udgaveuenighed | middel | 819 | 1668 | DAA 2018-20: Frederiksberg | DAA 1939: Etelsen | DAA 2018-20 / DAA 1939 (PDF-s. 573) | `K3-05/3281-11773` | – | Ingen rettelse: begge bøger siger det, databasen har læst rigtigt. |
| Forkert person/tilskrivning | middel | 1030 | 1511 | panthaver Maslow (1645–) på Achim | Bogen: »Gift med Dorothea von Bülow (…) (F.: …), fik 1645 (28. juni) Maslow i pant på fire år af brødrene … von Bassewitz« | DAA 1939 | `K4-05/2465` | – | Projektejeren afgør; evt. flyt pantet til Dorothea (1511). |
| OCR og orddeling | middel | 1802 | – | … navnlig Holdorf; 1258 | Kilden fortsætter: »1258 Vidne ved Fyrst Johans Afstaaelse af Møllen i Börzow … Hans Sønner antages at have været:« | DAA 1939 s. 505 | `K5-04/narr:1176` | – | Gendan hele posten; tekstrevision afvist (1 hændelse, A2) – løs ved genimport. |
| OCR og orddeling | middel | 929 | – | Wibe (iiebur-⏎gis) | Kilden: »Wibe (Wiebur-⏎gis)« | DAA 1939 s. 499 | `K5-02/narr:598` | – | Ret til »Wiebur­gis« (og saml linjedelingen). Narrativ 598 har 0 hændelser; narrativ 1197 (samme person) har 7; tjek at det er 598, der indeholder fejlen. |
| OCR og orddeling | middel | 974 | – | Christianssæde og Re-⏎ventlow (Desc… | Kilden: samme linjedeling i trykket | DAA 1939 s. 509 | `K5-02/narr:643` | – | Saml ordet (fjern »-⏎«). Narrativ 643 har 0 hændelser, så tekstrevision er tilladt. |
| OCR og orddeling | middel | 1802 | – | Mæg-⏎ling · pommer-⏎ske · Biskops-⏎tienden | Mægling · pommerske · Biskopstienden | DAA 1939 s. 505 | `K5-02/narr:1176:hyph` | – | Saml de tre ord sammen med trunkeringsretten (K5-04). |
| OCR og orddeling | middel | 13 | 126 | lübecker- klerikeren | lübecker-klerikeren | DAA 2018-20 | `K5-02/2018:13` | – | Fjern mellemrummet efter bindestregen i de 5 tekster (6 personer). |
| OCR og orddeling | middel | 458 | 1347 | Henning Detlev Aage Einar (2018-20) | Henning Detlev Aage Einer (1939) | DAA 1939 s. 579 | `K5-07/grp:458:Einar/Einer` | – | Kontrollér PDF-siden; er trykket »Einer«, bevares det som udgaveuenighed (SKRIVEMAADE), ellers red_ret_ocr_felt. |
| OCR og orddeling | middel | 221 | 252, 284, 344, 395, 432, 463, 470, 515, 518, 521, 529, 531, 558 | Blød bindestreg U+00AD i narrativ | samlet ord | DAA 2018-20 | `K5-01/14` | #600 | Ret via en smal A2-undtagelse (decisions 2026-12-03) eller ved genimport. |
| OCR og orddeling | middel | 1627 | 1671, 1632, 1634, 1555 | Navnepåstanden indeholder titel, stilling og gods | fx »Gustav Frederik« | DAA 1939 s. 545 | `K5-08/ass:1627` | decisions 2026-10-03 | Ret navnet til selve navnet; titel/gods til egne fakta. |
| Kronologi | lav | 1030 | – | panthaver af Maslow (relation 2465), periode 1645- | død (-1635) | DAA 1939 s. 524 | `K1-08/2465:starter_efter_doed` | – | Redaktionel vurdering; evt. flyt til Dorothea eller markér som formodet. |
| Relationer | lav | 1036 | – | 1939 s. 515: † 1632 i Flensborg | 2018-20 nr. 77: † 1602 i Flensborg | DAA 2018-20 / DAA 1939 (PDF-s. 515) | `K2-13/r2809` | – | Ingen; udgaveuenighed (behold begge påstande). |
| Relationer | lav | 1040 | – | 1939 s. 516: f. 1582 | 2018-20: * ca. 1588, † 6. dec. 1628 | DAA 2018-20 / DAA 1939 | `K2-13/r2729` | – | Ingen her; se udgave-kontrollerne. |
| Relationer | lav | 995 | – | 1939 s. 512: f. o. 1495 | 2018-20: * ca. 1484 | DAA 2018-20 / DAA 1939 | `K2-13/r2728` | – | Ingen her; se udgave-kontrollerne. |
| Relationer | lav | 1355 | – | 1939: f. 1750 | 2018-20: f. 1. dec. 1760 | DAA 2018-20 / DAA 1939 | `K2-13/r2950` | – | Ingen her; se udgave-kontrollerne. |
| Relationer | lav | 1249 | – | 1939 s. 552: † 17. apr. 1853 | 2018-20: † 1. maj 1848 | DAA 2018-20 / DAA 1939 | `K2-13/r1650` | – | Ingen her; se udgave-kontrollerne. |
| Relationer | lav | 1305 | – | 1939 s. 575: † 12. jan. 1920 | 2018-20: † 18. febr. 1924 | DAA 2018-20 / DAA 1939 | `K2-13/r1737` | – | Ingen her; se udgave-kontrollerne. |
| Relationer | lav | 1464 | – | familie 381: 1 partner, 0 børn | ingen modpart | redaktionel | `K2-07/f381` | – | Tilføj familien til listen over bevidste mål (eller slet ikke-brugt tom familie ved genimport). |
| Relationer | lav | 977 | – | familie 396: 1 partner, 0 børn | ingen modpart | redaktionel | `K2-07/f396` | – | Tilføj familien til listen over bevidste mål (eller slet ikke-brugt tom familie ved genimport). |
| Relationer | lav | 931 | – | familie 715: 1 partner, 0 børn | ingen modpart | redaktionel | `K2-07/f715` | – | Tilføj familien til listen over bevidste mål (eller slet ikke-brugt tom familie ved genimport). |
| Udgaveuenighed | lav | 210 | 1849 | DAA 2018-20: Hinrich, nævnt 1442-1477 | DAA 1939: Henning, levede 1456-94 | DAA 2018-20 / DAA 1939 (PDF-s. 508) | `manuel/2909` | – | Menneskelig kontrol af samme_som-relation 2909. Ellers ingen rettelse. |
| Udgaveuenighed | lav | 300 | 1365 | DAA 2018-20: 18. nov. 1885 | DAA 1939: 16 Nov. 1885 | DAA 2018-20 / DAA 1939 (PDF-s. 584) | `K3-01/300:død` | – | Åbn PDF-siden, før noget ændres. |
| Udgaveuenighed | lav | 580 | 1281 | DAA 2018-20: 17. aug. 1840 | DAA 1939: 16 Aug. 1840 | DAA 2018-20 / DAA 1939 (PDF-s. 572) | `K3-01/580:fødsel` | – | Åbn PDF-siden, før noget ændres. |
| Forkert person/tilskrivning | lav | 677 | 672, 150, 142 | »bisat 14. febr. 1716« på svigerdatteren NN | »bisat 14. febr. 1716 i Kaleby« på svigermoderen Catharina von dem Bussche | DAA 2018-20 | `K4-06/1/død/672,677/710663a1` | – | Ingen rettelse; evt. redaktionel note. |
| OCR og orddeling | lav | 1022 | – | Hertug Johan af Sochsen-Lauenborg | sandsynligvis »Sachsen-Lauenborg« | DAA 1939 s. 505 | `K5-OV/1022:Sochsen` | – | Slå op i PDF ved højere opløsning; ret evt. med red_ret_ocr_felt (narrativ 691 har 9 hændelser, så kun hvis A2 åbnes). |
| OCR og orddeling | lav | 1022 | 1033, 1761, 1764, 1766, 1767, 1771, 1774, 1775, 1777, 1778, 1801, 1807, 571, 932, 936 | Blød bindestreg i citattekst | - | DAA 1939 | `K5-11/16` | decisions 2026-12-03 | Ingen. |
| OCR og orddeling | lav | 1780 | – | (null) | (null) | DAA 1939 | `K5-10/person:1780` | #388 | Ingen (kendt). |
