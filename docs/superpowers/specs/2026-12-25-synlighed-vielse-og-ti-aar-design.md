# Hvad gæster ser: vielser og ti år efter døden — design (B0 #883, #909)

Status: godkendt af projektejeren 2026-12-26. Intet er bygget. Reglerne er prøvet som prototype på en engangsdatabase med opdigtede data; prod er ikke rørt.

| Regel | Besluttet? |
|---|---|
| **A. Et barn skjuler ikke forældrenes vielse** | Ja, projektejeren 2026-12-25 (`docs/decisions.md`) |
| **B. En død person er skjult i ti år efter dødsfaldet** | Ja, projektejeren 2026-12-26, med tabellen i afsnit 3 og grænsen på 110 år |

De to regler designes sammen, fordi de ændrer det samme svar: hvad en gæst må se. De bygges og udrulles hver for sig, A først. »Gæst« er her også et almindeligt medlem; de ser det samme.
Redaktøren ser alt som i dag.

**Roadmap:** A er en forudsætning for at oprette nye personer fra præsenslister (B9 i [planen](../plans/2026-12-25-praesenslister-tillaeg.md)). B er et selvstændigt GDPR-spor (invariant 8).

## 1. Reglerne i dag

- En **person** ses, når vedkommende er død, ikke privat og ikke kladde, og ingen anden post om samme person er levende eller privat (`person_offentlig`).
- En **familie** ses, når alle medlemmer ses (`family_offentlig`). Ét skjult barn skjuler derfor vielse, skilsmisse, noter, billeder og kilder for hele familien.

## 2. Regel A: vielsen

| Familien | Vielse og skilsmisse | Alt andet om familien |
|---|---|---|
| Alle medlemmer må ses | Ses, som i dag | Ses, som i dag |
| Mindst to ægtefæller, og alle ægtefæller må ses; et barn er skjult | **Ses (nyt)** | Skjult, som i dag |
| En ægtefælle er skjult | Skjult, som i dag | Skjult, som i dag |
| Kun én ægtefælle er registreret, og et barn er skjult | Skjult, som i dag | Skjult, som i dag |

Den sidste linje er et valg: vi ved ikke, hvem den manglende ægtefælle er, så reglen vælger den sikre side.

**Løsningen.** En ny funktion, `family_par_offentligt(familie)`, svarer på række to. Læsereglen for fakta (`anon_read` og `auth_read` på `fact`) får ét »eller«: faktum er en vielse eller skilsmisse, og
parret må ses. `family_offentlig` ændres ikke, så billeder, beskrivelser, fortællinger og kildevisning (`public_family_sources`) er urørte.

**Det følger ikke med.** Påstande, konklusioner, kildehenvisninger og noter arver i dag faktummets synlighed. En note eller et citat er fri tekst og kan nævne barnet. I prototypen kunne en gæst læse en note på
vielsen. Derfor:

| Ved vielsen | Gæster ser det |
|---|---|
| Dato og sted (faktum, konklusion og en påstand, der kun er en dato) | Ja |
| Kildehenvisning med citat, og noter | Kun når hele familien må ses |
| Fri tekst ved dato og sted (`vaerdi_tekst`, en henvisning, `calendar` og `date_raw` med andet end en kalender og en dato, og stedets `detalje`) | Kun når hele familien må ses (blokken `vielse-tekst`, `docs/decisions.md` 2026-12-26) |

**Kan barnet udledes?** En gæst kan se, at vielsen mangler en kilde, og kan spørge `entitet_offentlig('family', id)`, som svarer nej. Det afslører, at *noget* i familien er skjult, men ikke hvem eller hvor mange.
Det kan man også i dag, hvor vielsen mangler helt.

**Årstal i `visning_floruit` ændres ikke.** Feltet tæller fortsat kun vielser i familier, hvor alle må ses. Det kan altså vise for lidt, aldrig for meget.

## 3. Regel B: ti år efter døden

En person, der må ses efter reglerne i afsnit 1, skal desuden bestå denne prøve:

| Hvad vi ved | Gæster ser personen |
|---|---|
| Død for mere end ti år siden | Ja |
| Død inden for de seneste ti år | Nej |
| Kun dødsåret kendes | Ja, ti år efter årets udgang |
| Død efter en dato inden for de seneste ti år, fx »efter 2020« | Nej |
| Dødsår ukendt, født for under 110 år siden | Nej |
| Dødsår ukendt, født tidligere | Ja, som i dag |
| Hverken dødsår eller fødselsår kendes | Ja, som i dag |

- **Alle poster om samme person tæller sammen.** Ellers ville en ældre udgaves post uden dødsår skjule en person, hvis død står i den nyere. Den seneste dato i gruppen gælder.
- **Begravelse og dåb** tæller som død og fødsel. Det er en tilføjelse til #909.
- **»Efter 1990«** har ingen øvre grænse. Ligger grænsen mere end ti år tilbage, regnes dødsåret som ukendt. »Født efter 1950« regnes som født i 1950.
- **Dagen:** personen ses fra dagen efter tiårsdagen. Kendes kun året, er det 1. januar.
- **Uenige kilder:** den valgte påstand gælder, også når konklusionen er omstridt.
- **Reglen kan kun skjule.** Den gør aldrig en levende, privat eller kladde synlig.

**Følger at kende:**

- **Der kommer huller i stamtræet.** Levende er oftest yderst i træet, men en nylig død eller en person født i 1920 uden dødsår kan have børn, der stadig ses. De står så uden den forælder, og »er vi i familie?« finder
  ikke vej gennem personen. Forespørgslen i afsnit 7 tæller dem.
- Et barn født i 1930, som bogen kun kalder »† ung«, er skjult til 2041.
- Et medlem kan ikke foreslå en rettelse til en skjult person eller sætte et bogmærke.

### Løsningen: regn ud ved hvert opslag

| Mulighed | Vurdering |
|---|---|
| **Slå livsdatoerne op, hver gang `person_offentlig` spørges** | **Valgt.** Altid rigtigt, også når ti-års-dagen passeres uden at nogen ændrer noget |
| Gem en dato »må ses fra« på personen | Hurtigere, men en ekstra kopi af reglen. En glemt opdatering kunne vise en person for tidligt. Af samme grund fravalgt i #622 |

Målt på 20.000 opdigtede personer: hele personlisten tager 0,6-0,8 s i dag og 1,5-2,7 s med reglen. Det er ca. 0,05-0,1 ms mere pr. person, altså 0,1-0,2 s for de 1.726 personer, en gæst ser i dag.
Vokser basen mod 20.000, skal valget genbesøges. En variant, der slog hele gruppen op på én gang, var ti gange langsommere; planen skal derfor måle den endelige form, ikke kun læse den.

**`person_offentlig` deles i to:** dagens regel bliver en privat grundregel, og `person_offentlig` er grundreglen plus ti-års-prøven. Så kan importen bruge grundreglen og opfører sig som i dag. Familier, billeder, fortællinger, hændelser og regel A følger dermed med af sig selv.

### Det, der også skal ændres

| Sted | Hvorfor |
|---|---|
| `regen_person_floruit` | Har sin egen kopi af familiereglen. Den skal kende prøven, og feltet regnes om ved indførelsen. Når de ti år er gået, viser feltet for lidt, indtil det regnes om; det er sikkert |
| Triggere på livsdatoer | En ny eller rettet dødsdato kan skjule en person. Så skal ægtefællernes `visning_floruit` regnes om, som ved »levende« i dag |
| `private.person_slet_aarsag` | En nylig død kan ikke længere slettes fortrydeligt, kun »Slet helt«. Årsagen skal have et navn, ellers står der »ukendt« |
| Redaktionen på web og mobil | Fortæller redaktøren, hvad gæster ser, med egne kopier af reglen: `laeserneSer.ts`, `web/src/data/public.ts` og `laesereKanSe` i `packages/core/src/faktaVisning.ts`. De skal have svaret fra databasen. `sletVej.ts` skal kende den nye årsag |
| Importen | Syv steder i `schema.sql` kræver, at en kendt person må ses: `import_godkendelse_tillaeg`, `red_apply_reimport_import_godkendelse`, `udskyd_partner`, `udskudte_skriv`, `check_import_regel`, `red_apply_reimport_family_create` og `red_apply_reimport_family_marriage`. En nylig død ville standse importen. De skal kalde grundreglen |
| Verify-enheder og facit-tests | `adgangsregel-622` og floruit-låsen beskriver den gamle regel |

Derfor indføres B ikke, mens en import er i gang.

## 4. Rækkefølge

1. **Efter 7b's første import og #915.** #915 ændrer samme læseregel for fakta: et tilbagetrukket faktum ses kun af redaktøren. Regel A skrives oven på den, og det skal også gælde vielser.
2. **Regel A** som egen DDL.
3. **Regel B** som egen DDL. Tallene i afsnit 7 tælles igen lige før.

A først er også bedst for B: ellers ville et barn, der døde for tre år siden, skjule forældrenes vielse.

Hver DDL følger den faste vej: kopi, `kraev-frisk`, generalprøve, projektejerens ja. Begge kan rulles tilbage ved at lægge de gamle regler ind igen; ingen data ændres ud over `visning_floruit`.

## 5. Bevis

- **Som gæst og medlem:** hver linje i tabellerne i afsnit 2 og 3, også med flere poster om samme person. Barnet, noten og citatet kan hverken ses eller hentes gennem de samlede kald (`public_slaegt_familier`, `public_person_kreds`).
- **Uden for reglerne er alt uændret:** facit før og efter er ens for alle andre rækker.
- **Dagen skifter:** en person, der døde for præcis ti år siden, prøves dagen før, på dagen og dagen efter.
- **Fart:** personlisten, fakta og de samlede kald måles før og efter.
- **Hjemmeside og app:** en familie med vielse, men uden kilde og med et skjult barn, vises pænt.

## 6. Risici

- **Personer forsvinder for gæster.** I dag kun 4 (afsnit 7), men grænsen på 110 år kan ramme flere, når nye slægter kommer ind.
- **204 synlige personer har hverken fødselsår eller dødsår.** Reglen kan ikke fange en nylig død blandt dem.
- **Appens kopi på telefonen** kan vise en nyligt skjult person, indtil den er hentet igen, højst 30 dage.
- **Fri tekst om andre.** Reglerne skjuler personens egen side. En afdøds biografi kan stadig nævne en nylig død slægtning, som den i dag kan nævne en levende.

## 7. Tallene

Talt i prod af projektejeren 2026-12-26 (kun antal; poster om samme person tæller som én):

| Hvad | Antal |
|---|---|
| Personer, der skjules: død inden for ti år | 4 |
| Personer, der skjules: dødsår ukendt, født for under 110 år siden | 0 |
| Personer, uændret: død for mere end ti år siden | 661 |
| Personer, uændret: dødsår ukendt, født tidligere | 45 |
| Personer, uændret: hverken dødsår eller fødselsår | 204 |
| Skjulte forældre, hvis børn stadig ses | 0 |
| Familier, hvis vielse ses i dag | 436 |
| Familier, hvis vielse også ses med regel A | 9 |
| Familier, hvis vielse skjules igen af regel B | 2 |

Forespørgslen afløser den i #909. Den læser kun, viser kun antal og er prøvet på opdigtede data. Den køres på Mac'en eller i Supabases SQL-vindue.

```sql
BEGIN READ ONLY;
WITH synlig AS MATERIALIZED (
  SELECT p.id FROM public.person p WHERE public.person_offentlig(p.id)
), datoer AS (  -- alle poster om samme person (samme_som) regnes sammen; »person« er gruppens laveste id
  SELECT s.id,
         (SELECT min(g.pid) FROM public._samme_som_gruppe(s.id) g) AS person,
         max(a.date_max) FILTER (WHERE f.faktatype IN ('død','begravelse')) AS doed,
         max(greatest(a.date_min,a.date_max)) FILTER (WHERE f.faktatype IN ('død','begravelse')) AS doed_senest,
         max(greatest(a.date_min,a.date_max)) FILTER (WHERE f.faktatype IN ('fødsel','dåb')) AS foedt
    FROM synlig s
    CROSS JOIN LATERAL public._samme_som_gruppe(s.id) g
    LEFT JOIN (public.fact f
         JOIN public.conclusion c ON c.target_type='fact' AND c.target_id=f.id AND c.status IN ('afklaret','omstridt')
         JOIN public.assertion a ON a.id=c.valgt_assertion_id)
      ON f.subjekt_type='person' AND f.subjekt_id=g.pid AND f.faktatype IN ('død','begravelse','fødsel','dåb')
   GROUP BY s.id
), gruppe AS (
  SELECT id, person, CASE
    WHEN doed_senest >= current_date - interval '10 years' THEN '1 personer, der skjules: død inden for 10 år'
    WHEN doed IS NOT NULL THEN '3 personer, uændret: død for mere end 10 år siden'
    WHEN foedt >= current_date - interval '110 years' THEN '2 personer, der skjules: dødsår ukendt, født for under 110 år siden'
    WHEN foedt IS NOT NULL THEN '4 personer, uændret: dødsår ukendt, født tidligere'
    ELSE '5 personer, uændret: hverken dødsår eller fødselsår' END AS gruppe
    FROM datoer
), medlem AS (
  SELECT m.family_id, m.rolle, g.person, g.id IS NOT NULL AS nu, coalesce(left(g.gruppe,1) NOT IN ('1','2'),false) AS efter
    FROM public.family_member m LEFT JOIN gruppe g ON g.id=m.person_id
), familie AS (
  SELECT family_id, bool_and(nu) AS i_dag,
         bool_and(nu) OR coalesce(count(*) FILTER (WHERE rolle='partner')>=2 AND bool_and(nu) FILTER (WHERE rolle='partner'),false) AS med_a,
         bool_and(efter) OR coalesce(count(*) FILTER (WHERE rolle='partner')>=2 AND bool_and(efter) FILTER (WHERE rolle='partner'),false) AS med_a_og_b
    FROM medlem GROUP BY 1
), vielse AS (
  SELECT f.* FROM familie f WHERE EXISTS (SELECT 1 FROM public.fact x
    WHERE x.subjekt_type='family' AND x.subjekt_id=f.family_id AND x.faktatype IN ('vielse','skilsmisse'))
)
SELECT gruppe, count(DISTINCT person) AS antal FROM gruppe GROUP BY 1
UNION ALL SELECT '6 heraf (1+2) forældre, hvis børn stadig ses', count(DISTINCT f.person) FROM medlem f
  WHERE f.rolle='partner' AND f.nu AND NOT f.efter AND EXISTS (SELECT 1 FROM medlem b WHERE b.family_id=f.family_id AND b.rolle='barn' AND b.efter)
UNION ALL SELECT '7 familier, hvis vielse ses i dag', count(*) FROM vielse WHERE i_dag
UNION ALL SELECT '8 familier, hvis vielse også ses med regel A', count(*) FROM vielse WHERE med_a AND NOT i_dag
UNION ALL SELECT '9 familier af 7 og 8, hvis vielse skjules af regel B', count(*) FROM vielse WHERE med_a AND NOT med_a_og_b
ORDER BY 1;
ROLLBACK;
```

## 8. Spørgsmål til projektejeren

1. **Afgjort 2026-12-26:** Tabellen i afsnit 3 og grænsen på 110 år er godkendt, efter at tallene var set (»Godkend reglen«).
2. **Afgjort 2026-12-26:** Kilden til vielsen er skjult for gæster, når et barn er skjult (»Ja, skjul kilden«).
