# #543 — renset navn for født i slægten (kort design)

Dato: 2026-12-02 · Issue: #543 · Hænger sammen med #537/#539 (ingifte) og #541 (markerede poster)

## Hvorfor

Personsidens faktaliste viser for født i slægten bogens egen navnetekst, også når redaktøren har renset navnet (#521,
valgt påstand uden kilde). Titlen bliver så stående i navnelinjen (»Fornavne: Hildeborg Sophie Comtesse Reventlow«),
mens overskriften viser det rensede navn. For ingifte er det løst af #539; for født i slægten er delingen slået fra
(#537 variant A), så rettelsen nåede dem ikke.

## Omfang (prod 2/12, afdøde)

15 navnerækker / 13 personer (samme_som-grupper), født i slægten (ikke-teknisk linje på et gruppemedlem), valgt navn
uden udgavekilde ≠ bogens påstand:

- titel står i linjen: 824/1673, 826, 1642, 1649, 1650, 1657, 1658, 1663, 1681
- #541 har allerede foldet titlen væk, men linjen viser bogens »Detlef de Reventlou« / »Conrad de Reventlow«, mens det
  valgte er »Detlef« / »Conrad«: gruppen 178/298/1354 og 255/392/1198
- stavning: 1353 (bogen »Sven«, valgt »Iven«)
- tom bogtekst: 1770 (bogens påstand uden tekst)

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
- Linjen viser det valgte navn + `bogensNavn` (eksisterende `bogensNavnTekst`). Tom bogtekst → ingen »skriver«-linje.
- »Rummer slægtsnavnet« (builderens kald, kan rettes): det valgte navns sidste ord = bogtekstens sidste ord (normaliseret
  som `sammeSlaegtsnavn`). Robust mod stavevarianter (»de Reventlou«/»Reventlow«, »Reventlow-Wittenberg«, »Rowland«),
  fordi der sammenlignes med bogens egen tekst. Eksempler: 1642 → »Navn: Hildeborg Sophie Reventlow«; 298 →
  »Fornavne: Detlef« + »DAA 2018-20 skriver: Detlef de Reventlou«; 1770 → »Fornavne: Hartvig« uden note.
- `faktaTypeNavn` får besked om etiketten fra linjen (web `PersonFakta.tsx`, mobil `person/[id].tsx`).
- Tests i core (editionFacts/faktaVisning) med opdigtede navne; web- og mobil-komponenttest for etiket + note.

## Overladt til builderen

Feltnavne, præcis placering af logikken mellem `medFornavne` og `visningForFoedtISlaegten`, og hvordan omstridte eller
ikke-entydige navne holdes udenfor (som i dag: kun entydigt, ikke-omstridt navn).

## Opfølgning (ikke her)

De ~41 bogrækker med slægtsnavn under »Fornavne« uden renset navn — eget issue, hvis projektejeren ønsker samme etiketregel.

## Prod

Ren visning i web/mobil + core. Ingen DDL, ingen dataændring. Rammer prod ved merge (Vercel).
