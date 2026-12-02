# #543 — renset navn for født i slægten (kort design)

Dato: 2026-12-02 · Issue: #543 · Hænger sammen med #537/#539 (ingifte) og #541 (markerede poster)

## Hvorfor

Personsidens faktaliste viser for født i slægten bogens egen navnetekst, også når redaktøren har renset navnet (#521,
valgt påstand uden kilde). Titlen bliver så stående i navnelinjen (»Fornavne: Hildeborg Sophie Comtesse Reventlow«),
mens overskriften viser det rensede navn. For ingifte er det løst af #539; for født i slægten er delingen slået fra
(#537 variant A), så rettelsen nåede dem ikke.

## Omfang (prod 2/12, afdøde)

Rådata: 15 navnerækker / 13 personer (samme_som-grupper), født i slægten (ikke-teknisk linje på et gruppemedlem), valgt
navn uden udgavekilde ≠ bogens påstand. Efter review (2/12, sporet gennem koden) er **9 rækker reelt synlige**:

- titel står i linjen (1939): 1642, 1649, 1650, 1657, 1658, 1663, 1681
- linjen viser bogens »Detlef de Reventlou« / »Conrad de Reventlow«, mens det valgte er »Detlef« / »Conrad« (2018-20):
  298 (gruppe 178/298/1354) og 392 (gruppe 255/392/1198). 178's »Detlef lensgreve de Reventlou« er ikke dækket af
  298 (`navnDaekker`), men står som dæmpet `ogsaaSom`-note (#541).

Ikke berørt: 824/1673 og 826 skjules allerede (gruppens egen post 417/1310/409 dækker dem, `udenDaekkedeOmtaler` →
`navnDaekker`); 1353 er rettet i data siden målingen (begge navnepåstande »Iven …« med kilde DAA 1939); 1770's bogpåstand
er tom (»—«), så vist = valgt allerede i dag (»Fornavne: Hartvig«) — kun en test, der fastholder det.

1657's rensede navn rummer stadig embedstitlen (»Geheimekonferensraad …«) — datarest, redaktøren retter selv; ikke
visningens opgave.

## Mål / ikke-mål

- Mål: navnelinjen viser redaktørens valgte navn; bogens tekst står under (»DAA 1939 skriver: …«), så bogens ord aldrig
  forsvinder. Web og mobil ens (logikken i `@daa/core`).
- Mål: etiketten er »Navn«, når det viste navn rummer slægtsnavnet; ellers »Fornavne« som i dag.
- Ikke-mål: ændre sammenligningen. `vaerdi` forbliver bogens tekst, så ✓, »… skriver« og »Kun i …« er uændrede.
- Ikke-mål: de ~41 bogrækker for født i slægten, hvor bogens egen tekst (uden renset navn) rummer slægtsnavnet og står
  under »Fornavne«. De er uændrede i denne leverance (opfølgning, se nedenfor).
- Anti-mål: skære slægtsnavnet af navnet. Der er intet pålideligt at skære efter (fødenavn er fravalgt for født i
  slægten; 178's fødenavn »Reventlow« mod navnets »de Reventlou»).

## Tilgange

- **A (valgt af projektejeren 2/12):** vis det valgte navn som det står, bogens tekst under; etiket »Navn«, når navnet
  rummer slægtsnavnet.
- B: skær slægtsnavnet fra og behold »Fornavne« — fravalgt: intet pålideligt grundlag at skære efter (se anti-mål).
- C: vis det valgte navn under »Fornavne« uanset indhold — fravalgt af projektejeren (etiketten ville lyve).

## Design

- Core bærer redaktørens valgte navn videre på navnelinjen for født i slægten (i dag smides `valgtVaerdi` væk i
  `medFornavne`, og core kender ikke `foedtISlaegten`; `visningForFoedtISlaegten` er stedet, der ved det).
- **Nyt felt**, ikke genbrug af `fornavne`: fx `valgtNavn: { vaerdi; udgave; medSlaegtsnavn: boolean }` på
  `UdgaveFaktaLinje`. Genbrug af `fornavne` ville give »(uden fødenavn)« i `udgaveNoteTekst` (`faktaVisning.ts:33`) og
  tvunget »Fornavne« i `faktaTypeNavn`.
- Logikken skal ligge **uden for** fødenavn-tjekket i `medFornavne` (`editionFacts.ts:340` returnerer, når der ikke er
  fødenavn — det gælder næsten alle født i slægten). De 11 født i slægten med fødenavn fra #521 må ikke tage #537-vejen
  i stedet; `visningForFoedtISlaegten` (`faktaVisning.ts:52`) fjerner i dag `fornavne`/`bogensNavn` og skal i stedet
  bruge `valgtNavn`.
- `valgtNavn` sættes kun for et entydigt, ikke-omstridt navn i en udgaves visning, aldrig for et `markeret` faktum
  (#541) og ikke i visningen uden udgaver. Sammenlægningen i `linjerFor` (`editionFacts.ts:528-531`) skal bære feltet
  som `fornavne`/`bogensNavn` i dag.
- Linjen viser `valgtNavn.vaerdi` og under den bogens tekst (»DAA 1939 skriver: …«, som `bogensNavnTekst`).
- **»Rummer slægtsnavnet«** (revideret efter review): valgt og bog ender på samme ord, **og** det ord er et slægtsord
  (`input.slaegtsnavn`, som `slaegtsord` i `udenDaekkedeOmtaler`) **eller** står i bogteksten efter en adelstitel
  (`erAdelsTitel`) eller partikel (`PARTIKLER`). Rent »samme sidste ord« fejler for rene fornavne, hvor redaktøren kun
  rettede noget foran (kaldenavn fjernet, stavning rettet), og for fornavne som »Rowland«. Alle 9 reelle rækker:
  1939-rækkerne → »Navn: Hildeborg Sophie Reventlow« osv.; 298 → »Fornavne: Detlef« + »DAA 2018-20 skriver: Detlef de
  Reventlou«; 392 tilsvarende.
- `faktaTypeNavn` får etiketten fra linjen (web `PersonFakta.tsx:62`, mobil `person/[id].tsx:463`). »Kun i …« og
  visningen uden udgaver er uændrede.
- Tests: core (editionFacts/faktaVisning) med opdigtede navne, inkl. negativtilfældene ovenfor, markeret faktum, tom
  bogtekst og født i slægten med #521-fødenavn; web-komponenttest for etiket + note. Mobilens faktavisning står inline
  uden komponenttest → dækkes af core-test + `tsc` (ingen udtrækning i denne leverance).

### Accepteret konsekvens

- 298's række under 2018-20 får op til fire tekster: »Fornavne: Detlef«, »DAA 2018-20 skriver: Detlef de Reventlou«,
  #541's dæmpede »… nævner ham også som III-104: Detlef lensgreve de Reventlou« og en anden udgaves »DAA 1939 skriver: …«.
- Etiketten kan skifte mellem udgaverne for samme person (»Navn« under 1939, »Fornavne« under 2018-20, når 2018-20's
  tekst er rene fornavne).
- Kendt rest: skriver en anden udgave præcis det viste valgte navn, ligner »… skriver: X« en uenighed mellem ens tekster
  (samme problem, #537 løste med »(uden fødenavn)«). Ingen af de 9 rækker rammer det i dag.

## Overladt til builderen

Feltnavne og præcis placering af logikken mellem `medFornavne` og `visningForFoedtISlaegten`.

## Opfølgning (ikke her)

De ~41 bogrækker med slægtsnavn under »Fornavne« uden renset navn — eget issue, hvis projektejeren ønsker samme etiketregel.

## Prod

Ren visning i web/mobil + core. Ingen DDL, ingen dataændring. Rammer prod ved merge (Vercel).
