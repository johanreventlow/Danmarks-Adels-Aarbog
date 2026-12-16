# Kandidatgatens måling på kopi 3 (7b L1b, Task 5)

Målt 10/12 af controlleren på L1a's kopi 3 (lokal prod-kopi, kun læsning, kun tal). Import `434f852d` (Walstorp,
Muggele, Revenfeld), led A. Ingen navne eller datoer i denne fil.

## Grundtal

| | Antal |
|---|---:|
| Personas i importen | 101 |
| heraf med fødsels- eller dødsår | 42 |
| heraf med navn på ét ord (kun fornavn) | 66 |
| Prod-personer, gaten sammenligner med | 1802 |

## Første version: over loftet (stopreglen udløst)

Gaten som først bygget brugte den evidens-normaliserede score. Her bliver et navn uden årstal til ren
navnelighed (Jaro-Winkler, op til 1,0). Resultatet var 92/92/91 kort ved kandidattærsklen 0,5/0,6/0,7, mod et loft på
30. 49 af de 50 personas med eksakt navnetræf havde et navn på ét ord (fornavnsfæller, median 6 kandidater).
Planens tærskler og L1a's kontrol (0,556) er på standardskalaen, hvor et navn uden årstal højst giver 0,6.

| Regel (personas med prod-kandidat) | 0,5 | 0,6 | 0,7 |
|---|---:|---:|---:|
| Evidens-normaliseret (først bygget) | 99 | 99 | 97 |
| Standardskala, ethvert træf | 89 | 55 | 5 |
| Standardskala, kun overlappende år | 14 | 10 | 5 |
| Overlappende år ELLER samme efternavn (≥ 2 ord) | 15 | 10 | – |

Projektejeren valgte 10/12 den sidste regel ved 0,5 (afgørelse B31 i
[pr2-afgoerelser.md](pr2-afgoerelser.md)).

## Låst regel og resultat

- Kandidat: standardscore ≥ **0,5** og (overlappende år eller samme efternavn, navn på mindst to ord). Kendte år, der
  ikke overlapper, giver veto.
- Sikker sammenlægning i klyngningen: standardscore ≥ **0,7**, ens navnenøgle (personas har intet køn, så »Frederik«
  og »Frederikke« må ikke kunne lægges sammen), mindst ét overlappende år og intet modsigende år. Accepteret rest:
  samme fulde navn og samme fødselsår lægges sammen, medmindre Task 7's regel (to placerede medlemmer → kort) fanger
  det.

| Resultat (gate-version `import-gate-2`) | Antal |
|---|---:|
| Klynger | 101 |
| Klynger med mere end ét medlem | 0 |
| Kort i alt | **14** |
| heraf prod-kandidat | 10 |
| heraf uden brugbart navn | 2 |
| heraf usikker klynge (grænsepar) | 2 |
| Ny person uden kort | 87 |
| Prod-kandidater pr. kort | 0-3 |
| Kandidater til registrering | 19 |

## Task 4b

8 af de 10 kort med prod-kandidat er hovedposter (persona-nøgle med slægtled og nummer). Planens betingelse »mindst én
hovedpost med prod-kandidat« er opfyldt, så **Task 4b bygges** efter Task 8 (B5).

**Udskudt 16/12 (projektejeren).** Forælder-sammenfaldet nedenfor bekræfter ingen af kandidaterne, så de er sandsynligvis
navnefæller, og 4b bliver næppe brugt i denne import. En post, hvor kortet alligevel siger »samme person«, står på
L2-listen (Task 8) og publiceres ikke automatisk. 4b tages op igen ved en senere slægt; rammen er B33 i
`pr2-afgoerelser.md`.

## Forælder-sammenfald (målt 11/12, projektejerens spørgsmål)

Kan en persona genkendes på, at dens forælder er en prod-person? Forælder-barn-parrene kommer fra PR 1's krydstjek
(60 par i importen), kandidaterne fra gaten ovenfor, prod-forældrene fra `family_member`.

| Mål | Antal |
|---|---:|
| Børn i importen, hvis forælder har en prod-kandidat | 23 |
| heraf med egen prod-kandidat i forvejen | 2 |
| Prod-barn af forælderens kandidat med samme navnenøgle som barnet | 0 |
| Prod-barn af forælderens kandidat med samme første fornavn | 0 |
| Kort, hvor både barn og forælder har kandidater, og prod-familien bekræfter parret | 0 af 6 id-par |

For de tre nye slægter giver forældresignalet ingen nye træf og bekræfter ingen af kortenes kandidater. Det taler for,
at kandidaterne i de pågældende kort er navnefæller snarere end samme personer, men afgørelsen tages på kortene.
Signalet bygges ikke ind i gaten nu; det noteres til senere slægter, hvor en gren kan stå i prod.
