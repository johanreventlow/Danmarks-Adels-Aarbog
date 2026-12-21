# Godser #471, fase 2b: 2018-20's tabte perioder, udledte perioder og ejere uden periode i kronologien — design

Dato 2026-12-01 · issue #471 · følger fase 2 (`docs/superpowers/specs/2026-11-30-godser-471-fase2-design.md`, prod §64).
Projektejerens afgørelser 2026-12-01 er markeret (PE).

## Hvorfor

- **2018-20-importen mistede perioder i postens overskrift** (målt 1/12 på en læsekopi): »Otto til Wittenberg med
  Tresdorf (1667-†)« gav Wittenberg ingen periode og Tresdorf »1667«; »Iwan til Gaarz (1496-†)« gav »1496«;
  »Hinrich til Dunkelstorf (-1353)« og »Henneke til Ziesendorf (-1419-1428-)« gav ingen. Ca. 55 kandidater blandt
  afdøde. Fase 2 rørte dem ikke (kun 1939-rækker med parentes i citatet).
- **Levende ejere står uden periode**, selv om forgængeren står med »…-†« og en kendt dødsdato (Wittenberg: Friedrich
  »1939-†«, † 13. juli 2002; den nuværende ejer har ingen periode).
- **Ejere uden periode** ligger i en blok nederst (»Uden årstal i bogen«), uden for kronologien.

## Mål

1. **(PE) Overskriftens perioder:** hver kandidat får bogens periode fra postens overskrift, ordret (»1667-†«,
   »-1428-«, »-1419-1428-«), godkendt pr. række i et interaktivt ark som i fase 2.
2. **(PE) Udledte perioder for levende ejere:** gemmes som tekst, der ikke kan forveksles med bogens:
   »<år>– (udledt af forgængerens død)«. **(PE) Gæster ser intet om levende ejere (valg A, uændret).**
3. **(PE) Ejere uden periode placeres i kronologien** med teksten **»Periode ikke angivet«** — uden yderligere
   forklaring (ikke »· placeret efter dødsår«).

## Ikke-mål

- 1939-rækker (fase 2), de 15 `ikke_gods`-rækker (#393), staged personer, sted/andet navn (fase 3).
- #409 (1939-datoernes `date_min/date_max`) — selvstændig opgave bagefter (PE: rækkefølge 1, 2, 3).
- Strukturerede datoer; ny DDL (skrivevejen `red_ret_ejerforhold` er i prod).

## Anti-mål

- En periode, der ikke står i bogen, uden at teksten siger det (invariant 7) — gælder især de udledte.
- Levende personers navne eller tekst i ark, plan, runbook eller committede filer (invariant 8).
- En række rettet ud fra et årstal i brødteksten (»Skrives 1729 til Brunsholm«) i stedet for overskriften.

## Design

### A. Overskriftens perioder (2018-20)

- **Kandidater:** person → gods-forhold med en besiddelsesrolle, valgt påstands kilde DAA 2018-20, person
  `levende IS FALSE AND NOT privat AND NOT staged AND NOT person_gruppe_skjult`, og `periode_raw` er NULL eller ikke
  lig overskriftens periode for godset.
- **Overskriften** er narrativets tekst til første » – « (tankestreg med mellemrum), fx »Otto til Wittenberg med
  Tresdorf (1667-†).«. Kun personens egen, publicerede narrativ (samme port som fase 2's biografi).
- **Regler (forslag, ikke afgørelse):**
  - »X (P)«: X får P.
  - »X med Y (P)«: X og Y får P (samme besiddelse). Forvalgt.
  - »X og Y (P)« eller listeelementer »…, X og Y (P)«: Y får P forvalgt; X får P som forslag **uden forvalg**.
  - »X, Y (P), Z«: kun Y får P.
  - Står godset i overskriften uden periode: ingen ændring.
  - Står godset ikke i overskriften (fx kun i brødteksten): **ingen ændring**, rækken står under »Enkle«.
  - Er nuværende `periode_raw` en afkortning af P (»1496« mod »1496-†«): forslaget er P, forvalgt.
  - Er nuværende `periode_raw` noget andet end P (begge med år): **intet forvalg** (»Du skal vælge«).
- Perioden skrives ordret som i bogen (tankestreger, »†«, »ca.«, »-1428-«).

### B. Udledte perioder for levende ejere

- **Kandidater:** gods-forhold til en levende person (kun relations-id og godsets navn læses — aldrig personens navn
  eller tekst), hvor godset har en afdød forgænger, hvis periode ender på »†«, hvis dødsår er kendt, og som er den
  seneste afdøde ejer på godset.
- **Forslag:** »<forgængerens dødsår>– (udledt af forgængerens død)«, **uden forvalg** (ejeren kan have overtaget
  før dødsfaldet). Kortet viser godset, forgængerens navn (afdød), periode og dødsdato — ikke den levende ejers navn.
- Den udledte tekst indeholder et årstal, så `red_ret_ejerforhold` godtager den.
- **Kilden er redaktionen, ikke bogen.** `red_ret_ejerforhold` kopierer den valgte påstands citation (DAA 2018-20).
  Runbooken retter derfor, i samme ændringssæt, den nye påstands citation til en fritekst-kilde uden udgave:
  `citat_tekst = 'Udledt af redaktionen: forgængerens død (†<år>)'`, `source_id/side/kvalitet = NULL` (projektets
  mønster for redaktørens egne oplysninger). Fortryd fjerner den med resten af ændringssættet.

### C. Kørsel

- **Ingen ny DDL og intet nyt R-script.** Den godkendte plan oversættes til et SQL-runbook
  (`docs/runbooks/2026-12-01-godser-fase2b.sql`), der i én transaktion for hver række:
  1. tjekker, at relationens `periode_raw`, `rolle` og den valgte påstand er præcis som i arket (ellers stop);
  2. kalder `red_ret_ejerforhold(relation, rolle, periode)` som redaktør med eget ændringssæt
     (`app.change_set_id` nulstilles mellem kaldene);
  og til sidst udskriver ændringssættenes id'er. Prøves først med en afsluttende fejl (rollback), som i fase 2.
- Fortryd: ændringssættene baglæns (`red_fortryd_change_set`), som fase 2's runbook.

### D. Visning: ejere uden periode i kronologien (web + mobil via `@daa/core`)

- `byggEjerraekke` placerer en ejer uden årstal i perioden:
  - har samme person en dateret linje på godset: den udaterede tomme linje skjules (som i dag);
  - ellers efter personens **dødsår**, og mangler det, det seneste år personen nævnes (floruit; PE 2026-12-01); ved samme år står den udaterede **før** den daterede (gav 37/47 rigtige mod 13/47
    omvendt, #471-kommentar 27/11);
  - uden dødsår: sidst i rækken.
- Linjens periode vises som **»Periode ikke angivet«**, når der ingen periodetekst er; har linjen bogens tekst uden år
  (»Bredenberg S.«), vises teksten.
- Overskriften »Uden årstal i bogen« og den separate blok forsvinder.

## Rækkefølge (PE)

1. A + B: værktøj, ark, projektejerens svar, runbook, prøve, kørsel.
2. D: visningen.
3. Erfaringer: afsnit om godser og ejerforhold i `docs/evidensbaseret-genimport/ny-udgave-erfaringer.md`.
