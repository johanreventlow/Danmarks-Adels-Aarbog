# Personside: ingiftes navn som »Fornavne« + »Fødenavn« (#537, variant B)

Status: godkendt af projektejeren 30/11 (revideret efter review); implementeret samme dag (plan
`docs/superpowers/plans/2026-11-30-fornavne-foedenavn.md`). Kort design.

## Hvorfor

For ingifte rummer navne-faktummet også pigenavnet (»Anna Hansen«, opdigtet eksempel). Siden #538 (variant A) hedder
rækken »Navn« for ingifte, og `fødenavn`-rækken skjules, når navnet ender på den (#401, løsning A, 20/11). Pigenavnet
står derfor ikke for sig. Projektejeren besluttede 30/11 variant B: del navnet i to rækker, når fødenavnet er registreret.

## Mål

Ingift med afklaret `fødenavn`, hvis navn ender på det:

- **Fornavne:** Anna
- **Fødenavn:** Hansen

Uden `fødenavn` er visningen uændret (»Navn: Anna Hansen«). Født i slægten er uændret (»Fornavne«).

**Ikke-mål:** ingen dataændring (navne-påstanden forbliver hele påstanden, invariant 1); ingen udfyldning af
manglende fødenavne (separat issue: kræver bog eller redaktør); H1, statuslinje, præsensliste og stamtræ røres ikke.

**Anti-mål:** et falsk »✓ også i …« eller en falsk uenighed (»1939 skriver: Anna Hansen« ved »Fornavne: Anna«); en
udgaves oplysning, der forsvinder uden spor.

## Målt i prod 30/11 (kun antal)

- 108 personrækker har `fødenavn`; alle har ét afklaret udsagn; navnet ender på fødenavnet i alle 108; 0 hvor navnet
  er fødenavnet alene. 55 fødenavne er flerordede (opdelingen bruger hele strengen, så det er uproblematisk).
- 102 af de 108 er foldet (samme_som) med i alt 129 andre rækker; 74 har selv et `fødenavn`. Kun **1** foldet række
  uden eget fødenavn har et navn, der ender på gruppens fødenavn.
- 36 fødenavne står i en foldet gruppe, hvor en anden udgave har et **andet** fødenavn (ikke kun bindestreg/versaler).
  En regel om »præcis ét fødenavn for hele personen« ville derfor spærre for dem; reglen gælder pr. visning (nedenfor).
- Resten efter opdelingen (de 108): 0 ender på et partikelord (von/de/af …), 0 rummer tegn eller titelord.

**Rettelse efter preview-fund 30/11:** målingen ovenfor er lavet på det *valgte* navn. Udgavevisningen viser
derimod bogens egen påstand, og hos 105 af de 108 er det valgte navn #521's rensede navn uden udgavekilde, mens bogens
tekst bærer titlen (»Anna komtesse Hansen«). En deling af den viste tekst gav »Fornavne: Anna komtesse«. Projektejeren
valgte B: fornavnene tages fra det valgte navn, og bogens tekst står under (regel 3a).

## Tilgange

1. **Opdeling i `@daa/core` før sammenligningen (valgt).** `fakta()` i `packages/core/src/editionFacts.ts`
   omskriver navne-værdierne, før linjer, noter og »Kun i …« bygges. Noterne sammenligner fornavne med fornavne;
   web og mobil får det samme.
2. Opdeling ved visning i hver app. Fravalgt: dobbelt logik, og noterne ville sammenligne hele navne med
   fornavne (falske »skriver«).
3. Behold #401-skjul og skift kun etiket. Fravalgt: pigenavnet står stadig ikke for sig (det er issuets formål).

## Regel (revideret efter review 30/11)

Grundprincip: **navnet deles kun i en visning, der også viser fødenavnet**, og **al sammenligning sker på de udelte
værdier**. Opdelingen er ren tekstvisning af linjen.

1. **Hvilket fødenavn** (præciseret efter slutreview 30/11, I2): alle fødenavne, der står i en visning sammen med
   navnet. Et `navn`-faktum med udgave U: fødenavne med udgave U **og** uden udgave (de står også i U's visning). Et
   `navn`-faktum uden udgave (står i alle visninger; også hele `valgt == null`-stien): kræver mindst ét fødenavn uden
   udgave, og så tæller **alle** fødenavne. Blandt dem skal der være **præcis én** distinkt viste værdi (lighed = `normBindestreg` + trim, eksporteres fra
   `slaegtsnavn.ts`), og ingen af dem må være omstridt, uden vist værdi eller have `andre`/`usikre`.
2. **Hvilke navne:** kun et `navn`-faktum med vist værdi og uden `andre`/`usikre` (samme betingelse, som #401 brugte
   på fødenavnet). Omstridte navne og navne med flere udsagn vises udelt som »Navn«.
3. **Opdelingen** = `udenSlaegtsnavnTilSidst(navn, fødenavn)` (helt ord til sidst; står intet tilbage, bevares
   navnet). Værn: deles ikke, hvis resten ender på et partikelord med lille begyndelsesbogstav (von, van, de, du, da,
   di, af, zu, zum, vom, der, la, le, til) — 0 tilfælde i prod 30/11, men reglen må ikke give »Fornavne: Anna von«.
3a. **Bogens tekst ≠ valgt navn** (preview-fund 30/11, projektejeren valgte B): viser udgavevisningen bogens egen
   påstand i stedet for redaktørens valgte navn (vist ≠ valgt, fx #521's rensede navn uden kilde), deles det valgte
   navn, og linjen får `bogensNavn = { udgave, vaerdi: bogens tekst }`, vist som »DAA 2018-20 skriver: …« under
   fornavnene. Er det valgte navn netop bogens fornavne, deles bogens tekst uden `bogensNavn`. Ender det valgte navn
   ikke på fødenavnet: udelt som før. `vaerdi` er stadig bogens tekst og det, der sammenlignes.
3b. **Født i slægten** (projektejeren 30/11, variant A): web og mobil fjerner fødenavn-rækker (også under »Kun i …«) og
   delingen (`visningForFoedtISlaegten` i core). Slægtsnavnet kommer fra linjen.
4. **Sammenligning uændret:** `norm` i `linjerFor`, puljer, »✓ også i …«, »… skriver: …« og »Kun i …« bruger den
   udelte værdi (som i dag). Andre udgavers værdier i noter og »Kun i …« vises ordret og udelt (bogens ord, og den
   udgaves fødenavn står ikke nødvendigvis i visningen). Dermed ingen falsk ✓ (»Anna« vs. »Anna Hansen«) og ingen
   falsk uenighed (»Anna« vs. »Anna Hansen.«). Under en delt linje får en »skriver«-værdi, der er lig fornavnene,
   teksten »(uden fødenavn)« (`udgaveNoteTekst(note, linje)`; projektejeren 30/11 efter slutreview M1 — 6 personer i
   prod), så »Fornavne: Anna« + »DAA 1939 skriver: Anna« ikke ligner en uenighed mellem ens tekster.
5. **Etiket og tekst:** `UdgaveFaktaLinje.vaerdi` forbliver den udelte værdi (al sammenligning og eksisterende
   invarianter uændret); et nyt valgfrit felt `fornavne?: string` bærer den delte tekst. Er det sat, viser appen
   det under etiketten »Fornavne« (`faktaTypeNavn` får option `fornavne`; `faktaLinjeVaerdi(l)` = `l.fornavne ?? l.vaerdi`). »Kun i …« får intet flag (vises udelt → »Navn«). Ikke-delt navn hos
   ingift: »Navn« (som A). Født i slægten: »Fornavne« uanset.
6. **Fødenavnsrækken** vises altid (#401-filteret `udenOverfloedigtFoedenavn` fjernes). Følge: `udgaverMedFakta` kan
   nu vise en udgave, hvis eneste faktum er fødenavnet (korrekt; test).
7. **Placering:** efterbehandling i `fakta()` (dækker `valgt == null` og begge `faktaRaa`-kald ved relative datoer).
   `relativeDatoer` (parrer tre `faktaRaa`-kald på indeks) røres ikke. Sammenlagte linjer (`linjerFor`, efter udelt
   `norm`): kun delt, hvis alle sammenlagte fakta var delt ens, og linjen hverken er omstridt eller har andre udsagn
   (slutreview I1).

Kendt forskel: statuslinjen bruger `model.foedenavne` uden omstridt-/flertydighedstjek; faktalisten er strengere.
Accepteret (statuslinjen viser kun fødenavnet ved egen adelstitel).

## Berørte filer

- `packages/core/src/editionFacts.ts` (regel 1-5), `packages/core/src/faktaVisning.ts` (etiket-option)
- `web/src/components/PersonFakta.tsx`, `mobile/src/app/person/[id].tsx` (paritet: send flaget videre)
- Tests med opdigtede navne: `packages/core/src/__tests__/editionFacts.test.ts`, `faktaVisning.test.ts`, web
  `PersonFakta.test.tsx`
- `docs/decisions.md`: #401-reglen (skjul fødenavn) afløses af #537 (del navnet)

## Review 30/11 (Opus, uafhængig)

Optaget: delt kun hvor fødenavnet vises (A1), sammenligning på udelte værdier (A2), partikelværn (B1, målt 0),
kun navne uden andre udsagn (B2), placering i `fakta()` (B3), test for `udgaverMedFakta`, præcis lighedsdefinition.
Den oprindelige regel (»præcis ét fødenavn for hele den foldede person«) er forkastet: den ville spærre 36 og flytte
pigenavnets kilde til en anden udgave.

Tests skal dække (opdigtede navne): delt i egen udgave; ikke delt i udgave uden eget fødenavn; ✓ kun ved ens udelte
værdier; OCR-punktum giver ikke ny uenighed; omstridt navn/fødenavn → udelt; to forskellige fødenavne i samme visning
→ udelt; partikelrest → udelt; `valgt == null`; relativ dato-sti; udgave med kun fødenavn i vælgeren; #401-tests
(`editionFacts.test.ts` ~885-908) vendt.

## Overladt til implementøren

Navnet på flaget; testopbygning.
