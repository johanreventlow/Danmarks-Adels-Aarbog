# Præsenslister: forundersøgelse (Reventlow, DAA 1997-2014)

Målt 2026-12-24. Ingen databaseændring. Sag: #883; beslutning: `docs/decisions.md` 2026-12-24; koncept:
[spec](../../superpowers/specs/2026-12-24-praesenslister-koncept-design.md). Bogtekst og navne ligger kun lokalt i `work_praesensliste_reventlow/`.
**Status: seks lister er læst, kontrolleret, koblet og eksporteret uden bopæl. De kan ikke importeres endnu (se mangellisten).**

## Resultat

| Udgave | PDF-sider | Poster | Nulevende | Personer | Fundet i stamtavlen 2018-20 |
|---|---|---|---|---|---|
| 1997-99 | 374-378 | 52 | 39 | 84 | 84 |
| 2000-02 | 258-261 | 51 | 38 | 82 | 82 |
| 2003-05 | 310-313 | 50 | 35 | 80 | 80 |
| 2006-08 | 343-346 | 55 | 48 | 92 | 92 |
| 2009-11 | 341-345 | 51 | 47 | 85 | 85 |
| 2012-14 | 358-362 | 54 | 48 | 89 | 89 |

Det er 313 poster og 114 forskellige personer. »Personer« tæller også ægtefæller og forældre, der kun er nævnt i en post,
og den afdøde mand bag »enke 2. juni 1990«, som ikke har noget navn i listen. Han kobles på vielsesåret (9 poster, 3 mænd).
»Nulevende« gælder, da bogen udkom: 10 af de 39 i 1997-99 og 2 af de 48 i 2012-14 har en dødsdato i en senere kilde.

**Læsning.** Opus og Sonnet læste hver for sig, og PDF'ens tekstlag var tredje vidne. 36 linjer var uens, næsten kun i tegnsætning; tvivlen er afgjort på
den forstørrede scanning. **Opdeling:** 0 ulæste linjer. Rettelsesfilerne rummer 5 af bogens trykfejl, én post, som bogen har sat under
den forkerte gren, og én ægtefælles navn og stilling i to udgaver, som værktøjet delte forkert.
**Familiebånd:** to læsere, der ikke så værktøjets svar, bestemte forælder, kuld og ægtefæller for alle poster. De var enige med
det om forælder og kuld i 313 af 313 og om ægtefæller i 304; de sidste 9 er enker, hvis mand ikke er nævnt ved navn.
Alt er lavet af Claude, intet af et menneske.

## Listerne mod hinanden

| Ny udgave | Nyt | Ændret | Modstrid | Ikke genfundet | Nye personer | Personer væk |
|---|---|---|---|---|---|---|
| 2000-02 | 2 | 4 | 1 | 4 | 0 | 2 |
| 2003-05 | 3 | 1 | 0 | 0 | 0 | 2 |
| 2006-08 | 17 | 4 | 1 | 7 | 25 | 13 |
| 2009-11 | 9 | 5 | 2 | 5 | 1 | 8 |
| 2012-14 | 7 | 4 | 0 | 0 | 4 | 0 |

De første fire talkolonner er oplysninger om personer, der også stod i en tidligere liste. Springet i 2006-08 skyldes mest, at redaktionen ændrede
opstillingen; de 25 »nye« er derfor ikke 25 fødte eller indgiftede. Alle 25, der faldt ud undervejs, var registreret som døde i en liste.

## Listerne mod stamtavlen 2018-20

| Oplysning | Bekræftet | Modstrid | Nyt i stamtavlen |
|---|---|---|---|
| Fødselsdato | 106 | 5 | 3 |
| Dødsdato | 41 | 2 | 7 |
| Vielsesdato | 41 | 1 | 12 |
| Fødested | 64 | 1 | 40 |
| Forælder | 63 | 0 | 8 |
| Navn | 102 | 0 | 12 |

- Fødselsdatoen bruges også til at koble. Det skjuler ingen fejl her, for alle 114 blev fundet; en forkert dato ville ellers have efterladt en person uden træf.
  Regnes fødselsdatoerne ikke med, stemmer 82 af 85 datoer, også 96 %.
- 7 forskelle er set efter og forklaret: fire er tal eller former, kilderne selv forklarer, én er en trykfejl, og to datoer afgør stamtavlen fra 1939 til
  fordel for 2018-20. 7 er åbne og ligger i det lokale ark `work_praesensliste_reventlow/ark.html`.
- Stilling: 26 bekræftet, 23 ændret eller kun delvis genfundet. Stamtavlen skriver stillinger i løbende tekst, så de er slået op som hele ord.

**Som om kun 1939 fandtes.** 34 af de 114 personer stod i 1939-stamtavlen, 80 gjorde ikke. Tallet er en overgrænse: op til fem af de 80 (født 1780 og
1848 eller gift 1883, 1937 og 1938) burde stå i bogen fra 1939. For den ene viser værktøjet et muligt træf, som ikke er afgjort.

## Kør det igen

```bash
python3 .claude/skills/daa-presens/scripts/presens_parser.py <udgave>/verificeret.txt --udgave daa:2012-14 --rettelser <udgave>/rettelser.json --ud <udgave>/poster.json
```
```bash
python3 .claude/skills/daa-presens/scripts/presens_sammenlign.py <poster.json i trykt rækkefølge> --stamtavle clean-v2.json --rettelser kobling.json --ud sammenligning.json
```
Som om kun 1939 fandtes:
```bash
python3 .claude/skills/daa-presens/scripts/presens_sammenlign.py <poster.json i trykt rækkefølge> --gammel-stamtavle clean_1939_v3.json --stamtavle clean-v2.json --ud sammenligning-1939.json
```
```bash
python3 .claude/skills/daa-presens/scripts/presens_eksport.py <udgave>/poster.json --sammenligning sammenligning.json --pdf-sha256 <sha> --ud <udgave>/importklar.json
```

Alle tre viser kun antal og stopper ved ulæste linjer, flertydige koblinger og bopæl i eksporten.

## Mangelliste

»Spærrer« betyder, at importen ikke kan gennemføres uden en ændring.

| # | Mangel | Følge | Bevis | Art |
|---|---|---|---|---|
| 0 | Importen kan binde en kildepost til en person, vi har, men ikke skrive en eneste oplysning om personen, kun et familiebånd til en familie, den selv opretter | **Spærrer alt i Reventlow 2012-14**, også når 2-3a er løst. Den største mangel; tilføjet 2026-12-24 | `kraev_egen_person` i `fact_create`, `koen_rule`, `family_create`, `family_marriage`, `membership_create`, `spouse_create` (`IMPORT_PERSON_FREMMED`) | Ny importart: [tillægget](../../superpowers/specs/2026-12-24-praesenslister-kendte-personer-design.md) |
| 1 | Kæden opretter ikke selv en kilde | Hver liste skal findes som kilde, før noget kan begynde | Som Bardenfleths mangel 1 | Afgørelse |
| 2 | En kildepost kan kun bindes til en person, der er offentlig **og** registreret som død. Det første kræves to gange: når afgørelsen godkendes, og når den bruges | Spærrer alle nulevende, også dem vi allerede har | `IMPORT_GODKENDELSE_DISPOSITION_UGYLDIG`, `check_import_regel` (`person_offentlig`, `IMPORT_REGEL_MAALPERSON_IKKE_AFDOED`) | Udvidelse med værn |
| 2a | Kildeposten skal selv vise, at personen er død, også når personen er kendt | Spærrer hver post uden dødsdato eller dødskort | `IMPORT_REGEL_DOEDSGRUNDLAG`, `PERSON_FROM_PERSONA_DOEDSGRUNDLAG`, `SPOUSE_CREATE_DOEDSGRUNDLAG` | Udvidelse med værn |
| 3 | Nye personer og ægtefæller oprettes altid som døde og ikke-private | Spærrer nye børn og ægtefæller. For Reventlow er der ingen nye | `red_apply_reimport_person_from_persona`, `red_apply_reimport_spouse_create` | Udvidelse med værn |
| 3a | En ny person uden plads i stamtavlen må kun oprettes i en slægt, som importen selv har oprettet | Spærrer nye børn i en slægt, vi har, fordi lister ikke giver nogen plads (mangel 5). Rammer ikke Reventlow 2012-14 | `PERSON_FROM_PERSONA_SLAEGT_FREMMED` | Udvidelse |
| 4 | Politikkerne for udtræk gælder kun 2018-20 og 1939 og udelukker nulevende | Ingen liste kan sendes gennem udtrækket | `evidence_runner.py` (`POLICY_EDITION`, `principal_living`) | Listerne har ikke brug for et modeludtræk: parserens påstande skal kunne gå direkte ind som forslag |
| 5 | En placering med en anden linje end stamtavlens giver »conflict« | Listens egne linjenumre ville skabe falske konflikter | `private.membership_component_states` | Regel: lister får ingen placering i stamtavlen |
| 6 | Godkendelse sker pr. person og vielse | Hundredvis af bekræftelser ville kræve hver sin afgørelse | `creation_import_disposition` | Samlet godkendelse pr. udfald, bundet til arkets kontrolsum |
| 7 | Familiebånd kan stå i bogens overskrift, ikke i posten | Et bånd til en person uden egen post kan ikke dokumenteres med postens tekst | `slægtskab_til_overhoved` i eksporten (62 i alt) | Overskriften skal kunne være kildested |
| 8 | Fortrydelse er bygget til en ny slægt | Undersøgt: nye rækker på en kendt person kan fortrydes, med fire grænser (tillæggets T6). En ændret konklusion kan ikke | `red_apply_reimport_import_reverse` | Tillægget skriver kun nye rækker |
| 9 | Personsletningen lader den ordrette kildepost stå. Det er besluttet 2026-11-14, også for en GDPR-slettet person (rettet 2026-12-25) | En nulevende, der vil slettes, efterlader sin tekst i `private`. Afgjort 2026-12-25: for præsenslister skal teksten kunne slettes før første import ([designets](../../superpowers/specs/2026-12-24-praesenslister-kendte-personer-design.md) afsnit 6) | »bogens lag« i `person_purge_undtagelser`; `authorized_elements`; `reimport_event.payload` | Egen databaseændring (B1) |

Tre af dem deles med [Bardenfleth](../bardenfleth-forundersoegelse/README.md) og bør løses én gang: 2a svarer til Bardenfleths 4 (dødsreglen), 3 til 2 og 3
(oprettes som døde) og 4 til 5 (udtrækspolitik). Mangel 0, 2 og 3a har ingen modpart dér, for Bardenfleth opretter en ny slægt.
Tillægget løser 0 og 2-8 i én import pr. liste (projektejeren 2026-12-25): det både opdaterer kendte personer og opretter nye børn og ægtefæller.

## Slægter med gammel stamtavle

Fra registret i DAA 2012-14: 142 slægter er mærket som nulevende. Redaktionen opgav 189 i 2006-08, så listen er en undergrænse. Årstallet er det seneste
bind, hvor registret peger på noget, der ligner en fuld stamtavle. Det er et skøn: for de 93 slægter, hvis bind findes
lokalt, har et script talt sider med ordet »slægtled« og slægtens navn, og 79 passer. `?` = passer ikke eller kan ikke tælles, `*` = bindet findes ikke lokalt.

| Seneste stamtavle | Slægter | Hvilke |
|---|---|---|
| før 1900 | 13 | Løvenstierne 1885*, Stockfleth 1886*, Bildt 1887*, Oxholm 1887*, de Fontenay (le Sage de Fontenay) 1889*, de Serène d'Acqueria 1889*, Levetzow 1890*, Arenfeldt 1893?, Bornemann 1893?, Scheel 1893?, Grubbe 1895*, Harbou 1897*, von Hedemann 1898? |
| 1900-29 | 34 | Thott 1900*, Adeler 1906*, Krieger 1907*, af Gyldenfeldt 1908*, von Kløeker 1908*, Bauditz-Baudissin 1909*, Stemann 1909*, Waltersdorff 1910*, Barnekow 1912*, Ross 1912*, Stibolt 1912*, Sundt 1913*, von Buchwald 1913*, von der Maase 1913*, von Munthe af Morgenstierne 1915?, Galtung 1916*, Sponneck 1916*, Kaas [m. mur] 1917*, de Lichtenberg 1917*, de Roepstorff 1917*, von Irgens-Bergh 1917*, Fabritius-Tengnagel 1920*, Folsach 1920*, Leth (Steensen-Leth) 1920*, von Gæhler 1922?, von Schreeb 1923*, Holck 1925*, Ramel 1925*, von Holck 1925*, Wibe 1927*, Schaffalitzky de Muckadell 1928*, Walkendorff 1928*, von Lützow 1928*, Schulin 1929 |
| 1930-59 | 54 | Rantzau 1930*, Høegh-Guldberg 1931*, von Späth 1931*, Bartholin - von Barthlin 1932, Rosenørn 1932, Schack 1932, Berner 1934, Bernstorff 1934, Lerche 1934, Schimmelmann 1934, von Plessen 1934, von Hielmcrone 1935?, von Thienen 1935, Brockdorff 1936, Benzon 1937, Hambro 1937, de Svanenskiold 1937, von Jessen 1937, Hobe 1938, Reventlow 1939, Lüttichau 1940, Güntersberg-Güntelberg 1941, Hegermann-Hegermann-Lindencrone 1941, Hoppe 1941, Luckner 1941, Blücher - Blücher af Altona 1942, Gersdorff 1943, Skeel 1943, von Sperling 1943, Hauch 1944, Fønss 1945, Haxthausen 1945, de Thurah 1945, Bielke 1946, Koefoed 1946, Oldenburg 1946, Vedel - Wedel-Heinen 1946, de Cederfeld - Cederfeld de Simonsen 1946, von Kauffmann 1947, Bardenfleth 1948, Reedtz 1948?, Huitfeldt 1949, Løvenskiold 1949, Beck 1951, Lasson [I] 1951, von Zypthen 1951?, Anker 1952, Blixen-Finecke 1953, Wichfeld 1953, Sehested 1954?, Rosenvinge 1955, Mylius 1956, Lillienschiold 1957*, Moth [af 1698] 1958-59 |
| 1960-89 | 20 | von Linstow 1960*, von Scholten 1961?, Brockenhuus 1962, Lindholm 1963, Bülow 1964, Conradt-Eberlin 1965, de Klauman 1965, Knuth 1966, Wleugel 1967, Neergaard 1968-69, Raben 1970-71, Rømeling 1972-73, von Lowzow 1976-78, Jermiin 1979-81, Scavenius 1979-81, Bille 1985-87, Barner 1988-90, Clauson Kaas 1988-90, Hoff 1988-90, von Holstein 1988-90 |
| 1990-2014 | 21 | Bang 1991-93, Moltke 1991-93, Rosenkrantz 1991-93, Ahlefeldt 1994-96*, Castenschiold-Castenskiold 1994-96*, Linde 1994-96*, Undall 1994-96*, Danneskiold-Samsøe 1997-99, Wedel (Wedell) 1997-99, Juul [m. lilje] 2000-02, Gyldenstierne 2003-05, Krabbe [af Damsgård] 2003-05, Krabbe [af Østergård] 2003-05, Obelitz 2003-05?, Dorrien 2006-08?, Gyldenkrone 2006-08, Teilman 2006-08, Treschow 2009-11, Haugwitz-Hardenberg-Reventlow 2012-14, af Rosenborg 2012-14?, von Bertouch 2012-14 |

**Hvilke lister står de i?** Et script har ledt efter slægtens navn som overskrift i listeafsnittet i hvert bind:

| 1997-99 | 2000-02 | 2003-05 | 2006-08 | 2009-11 | 2012-14 | Mindst to lister |
|---|---|---|---|---|---|---|
| 73 | 101 | 77 | 120 | 125 | 125 | 127 |

Tallene er undergrænser, også i 2012-14, hvor registret selv nævner 142: tekstlaget i de tre ældste bind gengiver mange overskrifter forkert, og 14 slægter blev slet ikke fundet
(bl.a. Ahlefeldt). Det viser scriptets begrænsning, ikke at de mangler i bøgerne. Der er altså som regel flere lister at sammenligne for hver slægt, ligesom for Reventlow.

**Forslag til rækkefølge.** Bardenfleth (1948) og Ahlefeldt er allerede undersøgt som stamtavler og bør tages først. Derefter slægter, hvor det seneste bind
ligger lokalt og er fra før 1960. Slægter fra før ca. 1920 er sværere: opstillingen er en anden, og der er flere led mellem stamtavlen og listerne.
Andre slægter må også læses, når deres sider er på allowlisten (`docs/decisions.md` 2026-12-25, #630).
