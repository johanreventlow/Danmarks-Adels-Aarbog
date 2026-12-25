# Redaktionen: overdragelse af etape 3-7 til cloudsessioner

Etape 2 gøres færdig på projektejerens Mac (2a, 2b og 2c er på hjemmesiden 25/12; 2d og 2e mangler). Resten af redaktionen kan i hovedsagen designes, planlægges og bygges i skyen.
Læs først [`docs/cloud-sessioner.md`](../../cloud-sessioner.md) (fælles regler for skyen), derefter dette.

- **Design:** [`2026-12-23-redaktion-samlet-interface-design.md`](../specs/2026-12-23-redaktion-samlet-interface-design.md). Godkendt af
  projektejeren 23/12 som paraply. Etape 3-7 får hver et kort eget design og en plan, som godkendes hver for sig.
- **Tjeklister:** #552 (samlet), #868 (forbedringer efter brug), #555, #556, #557, #781.
- **Det må ikke genåbnes uden projektejeren:** ét samlet interface; menuen i designets afsnit 4; »Sammenlign udgaver« bliver ikke fast;
  læserne ser mærket »Redaktionens oplysning«, men kun kilden, når den er valgt på kildelisten, og aldrig redaktørens frie noter.
  Det sidste er besluttet 25/12 og går forud for designets afsnit 6.1 og 12.

## Hvad kan begynde hvornår

| Spor | Kan begynde, når | Rammer prod? |
|---|---|---|
| A. Design af etape 3 (Overblik, søgning, menu) | nu (kun dokumenter) | nej |
| B. Web-punkterne i #868 | 2d er merget | nej |
| C. App-punkterne i #868 | 2e (#903) er merget | nej |
| D. Byg etape 3 | A og planen er godkendt, og 2d er merget | formentlig én læsefunktion til »Seneste ændringer« |
| E. Design og byggeri af etape 4 | etape 3's ramme (den fælles liste over slags poster) er merget | ventes nej; versionsvagt på sted (#843) gør |
| F. Etape 5, 6 og 7 | i rækkefølge; designet må laves, mens etapen før bygges | 5 og 6: ja. 7: nej |

Projektejeren er rådet til at bruge etape 2 lidt, før rækkefølgen af 3-6 ligger fast. Spørg om rækkefølgen, når A forelægges.

Hold ét spor ad gangen i `web/src/Redaktion.tsx`, `web/src/redaktion/SamletPerson.tsx` og `mobile/src/app/redaktion/person/[id].tsx`.
De filer gav konflikter ved næsten hver fletning i etape 2.

## Sådan arbejder en etape

1. **Tæl først i koden**, hvad de skærme, etapen rører, kan i dag. Designets afsnit 5 er udgangspunktet, ikke facit.
2. **Kort design** i `docs/superpowers/specs/`, med svar på »hvad rammer prod?« og koblingen til roadmappet. Uafhængigt review. Så projektejerens ja.
3. **Plan** i `docs/superpowers/plans/`, højst så lang som nødvendigt. Uafhængigt review. Så projektejerens ja.
4. **Byg** med test først, én commit pr. opgave, og et uafhængigt review pr. opgave. Til sidst et review af hele grenen.
5. **Draft-PR** efter `docs/pull_request_template.md` med »mobil:«-linje. Merge kræver projektejerens ja til netop den PR.

## Lært i etape 2

- **Kernen afgør, hvad læserne ser.** Reglerne ligger i `@daa/core` (`editionFacts.ts`, `redaktionensOplysning.ts`, `laeserneSer.ts`).
  Skriv ingen kopi i web eller app. Nye id-felter på linjerne må ikke tælle med, når kernen sammenligner før og efter.
- **Ens person i to udgaver er to rækker.** »Ret« skal åbne den række, det viste kommer fra. Prøv altid med en ældre udgave valgt.
- **Læsernes startpakke har et loft** (`web/scripts/byg.test.mjs`). Redaktionskode hentes først, når en redaktør bruger den; loftet hæves ikke.
- **Gæster og medlemmer** får hverken knapper, opslag eller kode. Hver etape har en test, der kan fejle på det.
- **Udebliver et svar fra databasen,** må der ikke stå, at der er gemt, og »Gem« må ikke være hovedknappen igen, før redaktøren har set efter.
- **Ugemt tekst** må aldrig forsvinde ved skift af person, udgave, fane eller bruger. Ved skift af bruger skal den til gengæld ryddes.
- **Hver knap skal ende i en formular eller en forklaring.** Et fejlet opslag vises som en fejl, aldrig som »ingen« eller 0.
- **jsdom viser ikke layout.** Tag skærmbilleder i 1280 og 390 px med Playwright og opdigtede data, og se på dem.
- **`fetchForaeldreUkendtMarkering` kaster ved fejl,** og mobiltests med personskærmen skal have attrapper for `fetchForaeldreSlot` og `fetchBarnFamilie`.

## Startbesked til spor A

```
Lav designet til redaktionens etape 3 (Overblik, fælles søgning og ny menu). Kun design, ingen kode.
Læs først docs/cloud-sessioner.md og docs/superpowers/plans/2026-12-25-redaktion-sky-overdragelse.md, derefter designet, de henviser til
(afsnit 4, 5, 6.3 og 7), og issue #552. Tæl i koden, hvad de nuværende menupunkter kan. Mål ikke i prod; skriv i stedet de tal, du
mangler, som en liste med færdige læseforespørgsler, jeg kan få kørt på Mac'en.
Forklar mig i hverdagssprog, hvad jeg skal tage stilling til, ét spørgsmål ad gangen. Slut med en draft-PR med designet.
```

## Startbesked til spor B og C (efter merge af 2d og 2e)

```
Ret web-punkterne [eller: app-punkterne] i issue #868. Læs først docs/cloud-sessioner.md og
docs/superpowers/plans/2026-12-25-redaktion-sky-overdragelse.md. Tag ikke punkterne under »Før redaktør nummer to får adgang«; de kræver
databaseændringer. Tjek hvert punkt i koden, før du retter; noget kan være løst. Kryds af i issuet, når det er merget. Én draft-PR.
```

## Bliver på Mac'en

Afslutningen af etape 2 (2d og 2e), prøver med rigtige data, telefonbyg, og alt, der skriver i eller måler på prod.
