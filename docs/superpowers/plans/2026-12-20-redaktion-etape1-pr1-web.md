# Redaktionen, etape 1, PR 1 (web) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Redaktøren mister ikke indtastet arbejde, kan ikke slette bogens udsagn fra web og bliver spurgt før følsomme handlinger — uden databaseændring.

**Architecture:** Nye små enheder uden for `Redaktion.tsx`: en bekræftelsesdialog, en tekstfunktion fra `Change` til dansk, en kvittering i stedet for RPC-vinduet og et register over ugemte formularer, som routeren spørger. `Redaktion.tsx` kobler dem på de eksisterende skrivekald. Øvetilstand er stadig slået til som standard; det ændres først i PR 3.

**Tech Stack:** React 18, TypeScript, Vite, vitest + Testing Library, Playwright.

**Spec:** `docs/superpowers/specs/2026-12-20-redaktion-etape1-tillid-design.md` (afsnit 3 (kun klienten), 4 (undtagen »Fortryd«), 5 og 6; »Rækkefølge«, PR 1)

## Global Constraints

- Ingen ændringer i `schema.sql`, `db-*.sql` eller `mobile/`. Ingen nye RPC-kald.
- `dryRun` starter fortsat som `true`. Rollen `redaktion` er den eneste, hvis adfærd ændres.
- Ingen dialog eller kvittering må love »kan fortrydes i historikken« for slet oplysning, slet relation eller fjern samme-person (kommer med PR 3). De siger »Kan endnu ikke fortrydes herfra«.
- Ordlyd: »Øvetilstand«, aldrig »Dry-run«, i synlig tekst. »Øvetilstand: intet bliver gemt« og »Slå fra« i båndet.
- Beskyttet række: »Fra bogen« og »Bogens udsagn slettes ikke. Er det læst forkert, rettes det.«
- Dialoger: fokus starter på »Annullér«, Escape annullerer, fokus vender tilbage til knappen, og en igangværende skrivning kan ikke sendes igen.
- Testdata er opdigtede med negative id'er. Ingen Claude-attribution i commits.
- Kør fra roden: `npm run test -w web -- <fil>`; efter **hver** opgave: `npm run build -w web` og `npm --workspace web exec -- tsc --noEmit -p tsconfig.test.json` (testfilerne typetjekkes kun dér). Hele porten til sidst: begge dele, `npm run lint -w web -- --max-warnings 10` og `npm run test -w web`.

## Review Focus

1. Dobbeltklik på »Slet« i dialogen: præcis ét kald (Task 1).
2. Opslaget af bogens udsagn fejler: intet kryds, ikke et kryds (Task 3).
3. Redaktøren skifter person, mens en dialog er åben: dialogen lukker og rammer ikke den nye person (Task 4).
4. Browserens tilbageknap to gange med ugemt tekst: adressen og den viste post passer stadig sammen (Task 6).
5. En formular ændret og sat tilbage til udgangspunktet: ingen advarsel (Task 7).

## Filer

| Fil | Ansvar |
|---|---|
| Ny `web/src/components/BekraeftDialog.tsx` | Dialog + hook `useBekraeft` |
| Ny `web/src/data/aendringTekst.ts` | `Change` → dansk tekst |
| Ny `web/src/components/SkriveKvittering.tsx` | Bånd nederst + foldet »Teknisk« |
| Ny `web/src/data/ugemt.ts` | Register og hook for ugemte formularer |
| `web/src/router.ts` | Vagt før navigation, indeks i `history.state` |
| `web/src/data/redaktionRead.ts` | `fraBogen` på `PersonRelation` |
| `web/src/Redaktion.tsx` + formularkomponenter | Kobler det på |

---

### Task 1: Fælles bekræftelsesdialog

**Files:**
- Create: `web/src/components/BekraeftDialog.tsx`
- Modify: `web/src/components/kortredaktoer/Dialog.tsx`, `web/src/components/useModalFokus.ts`
- Test: `web/src/components/__tests__/BekraeftDialog.test.tsx`, `useModalFokus.test.tsx`

**Interfaces:**
- Consumes: `Dialog` fra `./kortredaktoer/Dialog`, `useModalFokus` (`startFokus`).
- Produces:

```ts
export type BekraeftValg = {
  titel: string;
  tekst: React.ReactNode;
  knap: string;                    // fx 'Slet oplysning'
  fortrydelse: string;             // fx 'Kan endnu ikke fortrydes herfra.'
  farlig?: boolean;                // rød knap
  udfoer: () => Promise<unknown>;
};
export function useBekraeft(noegle: string): {   // skifter noegle, lukkes en åben dialog
  spoerg: (valg: BekraeftValg) => void;
  dialog: React.ReactNode;         // renderes af kalderen
};
```

`Dialog` får to valgfri props: `startFokus?: RefObject<HTMLElement | null>` (gives videre til `useModalFokus`) og `oeverst?: boolean`. `oeverst` renderer dialogen i en portal på `document.body` med `zIndex: 200` (`MediaDetaljeOverlay` ligger på 120, overlays i `Redaktion.tsx` op til 150) og stopper `click`-hændelsen ved dialogens yderste element; React-hændelser bobler ellers gennem portalen til overlayets `onClose`. Bekræftelse, ugemt-dialog og fejldialog bruger altid `oeverst`.

`useModalFokus` får en stak på modulniveau: kun det senest åbnede lag reagerer på Escape og Tab.

- [ ] **Step 1: Skriv testene**

```tsx
test('fokus starter på Annullér, og Escape udfører intet', …)   // expect(document.activeElement).toBe(getByRole('button', { name: 'Annullér' })); efter Escape: udfoer 0 kald, ingen dialog, fokus på åbneknappen
test('dobbeltklik udfører én gang', …)                         // udfoer = udskudt promise; to klik; expect(udfoer).toHaveBeenCalledTimes(1); knappen disabled
test('dialogen lukker, når udfoer er færdig', …)
test('dialogen bliver åben og kan prøves igen, når udfoer kaster', …) // role="alert" med fejlteksten
test('skifter nøglen, lukkes dialogen uden at udføre', …)       // rerender med ny noegle
test('teksten om fortrydelse vises', …)
test('klik i dialogen rammer ikke et omgivende overlays onClick', …)
// useModalFokus.test.tsx
test('to lag: Escape lukker kun det øverste', …)
test('to lag: Tab når alle knapper i det øverste og forlader det ikke', …)
```

- [ ] **Step 2: Kør og se dem fejle.** `npm run test -w web -- BekraeftDialog` → FAIL (modulet findes ikke)
- [ ] **Step 3: Implementér** efter signaturen. Spær med en ref, ikke kun state, så to klik i samme tick fanges.
- [ ] **Step 4: Kør igen** → PASS, også `npm run test -w web -- kortredaktoer useModalFokus`
- [ ] **Step 5: Commit** `feat(web): fælles bekræftelsesdialog til redaktionen (#552)`

### Task 2: Dansk kvittering, og formularen bliver åben i øvetilstand

**Files:**
- Create: `web/src/data/aendringTekst.ts`, `web/src/components/SkriveKvittering.tsx`
- Modify: `web/src/Redaktion.tsx` (`run` 945, `gemOplysning` 999, `fortrydChangeSet` 1047, topbar 1263, `renderWriteModal` 3159 og de øvrige `setWriteView`-kald), `web/src/components/FamilieArkVisning.tsx:230`, `kortredaktoer/Dialog.tsx`, synlig »Dry-run«-tekst i `web/src/components/**`
- Test: `web/src/data/__tests__/aendringTekst.test.ts`, `web/src/components/__tests__/SkriveKvittering.test.tsx`, `web/src/__tests__/Redaktion.kildefelt.test.tsx`

**Interfaces:**
- Produces:

```ts
// »Dødsår rettet« / »rette dødsår til 1761«. Udtømmende: Record<Change['art'], …>, så en ny art giver TypeScript-fejl.
export function aendringTekst(c: Change): { udfoert: string; villeGoere: string };

export type Kvittering = { slags: 'gemt' | 'oevelse' | 'forslag'; tekst: string; teknisk: string };
export function SkriveKvittering(p: { kvittering: Kvittering | null; onLuk: () => void }): JSX.Element | null;
```

Regler for `aendringTekst`: feltnavnet kommer fra redaktionens eksisterende feltetiketter (`FELT_DEFS`/`EKSTRA_FELT_DEFS`; flyt dem til `web/src/data/redaktionFelter.ts` og importér begge steder). Værdien tages kun med for felter på højst 80 tegn; biografi- og historietekst gengives aldrig. Id'er og RPC-navne står aldrig i teksten.

- [ ] **Step 1: Skriv testene**

```ts
expect(aendringTekst({ art: 'redigerOplysning', felt: 'doed', vaerdi: '1761', subjektType: 'person', subjektId: '-1' }))
  .toEqual({ udfoert: 'Død rettet', villeGoere: 'rette død til »1761«' });
expect(aendringTekst({ art: 'sletOplysning', subjektType: 'person', subjektId: '-1', assertionId: '-5' }).udfoert).toBe('Oplysning slettet');
test.each(ALLE_ARTER)('%s: ingen RPC-navn, JSON eller id i teksten', …)   // not.toMatch(/red_|\{|-\d/)
```

```tsx
// SkriveKvittering
test('gemt: role=status, teksten, teknisk foldet sammen', …)    // <details> uden open
test('øvelse: »Øvetilstand: ville rette død til »1761«. Intet er gemt.«', …)
// Redaktion.kildefelt
test('i øvetilstand bliver formularen og det indtastede stående efter Gem', …)  // submitChange → ok(); input har stadig værdien; kvitteringen vises
test('gemt lukker formularen og viser kvittering uden dialog', …)               // queryByRole('dialog') er null
test('fejl viser dialog med den oversatte fejl, og formularen bliver', …)
test('båndet vises i øvetilstand og »Slå fra« fjerner det', …)
```

- [ ] **Step 2: Kør og se dem fejle.**
- [ ] **Step 3: Implementér.** `run` sætter kvittering ved succes og øvelse; kun fejl bruger `Dialog`. `gemOplysning` og `DatoForm` lukker kun, når `res !== undefined && !res.dryRun`. Det samme gælder `opretPersonFlow` (dialogen lukker i dag i øvetilstand) og `ForaeldreUkendtControl.marker` (genindlæser og overskriver valgene); hver får en test. Minihistorien er allerede rigtig (`storySave.ts:20`). Erstat `renderWriteModal`. Kvitteringen ligger i en portal med `zIndex: 190`, så den ses over billedvinduet. Kvitteringen står til den lukkes eller næste skrivning. Topbarens kontakt bliver en `<button aria-pressed>` med teksten »Øvetilstand til« / »Øvetilstand fra«; tastaturbrugbar.
- [ ] **Step 4: Opdatér eksisterende tests**, der klikker på »Dry-run · skriver ikke« eller venter »Dry-run …« (`grep -rn "Dry-run" web/src --include='*.test.tsx'`), til de nye tekster. Ingen assertion må svækkes: tester en test, at formularen lukkede i øvetilstand, vendes forventningen efter spec'en.
- [ ] **Step 5: Kør** `npm run test -w web` → PASS, og `grep -rn "Dry-run" web/src --include='*.tsx' | grep -v __tests__` viser kun kommentarer.
- [ ] **Step 6: Commit** `feat(web): forståelig kvittering og øvetilstand, der ikke kasserer formularen (#552)`

### Task 3: Intet kryds ved bogens udsagn

**Files:**
- Modify: `web/src/data/redaktionRead.ts:1015-1038`, `web/src/Redaktion.tsx:2507` (`linkRow`), `2601-2603`
- Test: `web/src/data/__tests__/personRelationer.test.ts` (ny), `web/src/__tests__/Redaktion.relationer.test.tsx` (ny)

**Interfaces:**
- Produces: `PersonRelation` får `fraBogen: boolean`. `true`, når relationen har mindst én påstand, hvor `uforanderlig` ikke er `false`, **eller** når opslaget fejlede.

- [ ] **Step 1: Skriv testene**

```ts
// relation med uforanderlig=true → true; =null → true; kun false → false; ingen påstande → false
// fejl fra assertion-opslaget → alle rækker fraBogen === true, og relationerne returneres stadig
// 250 relationer → assertion hentes i bidder (fetchInChunks), alle får rigtig værdi
```

```tsx
test('bogens embede har ingen Fjern-knap, men »Fra bogen« med forklaring', …)
test('et embede uden påstand har Fjern-knap', …)                // role button, navn 'Fjern Eksempelembede'
```

- [ ] **Step 2: Kør og se dem fejle.**
- [ ] **Step 3: Implementér.** Opslag: `assertion` med `target_type='relation'`, `target_id in (…)`, felterne `target_id,uforanderlig`, i bidder med `fetchInChunks` (`web/src/data/forside/kilder.ts:38`). `linkRow` får et valgfrit `beskyttet?: string`; er det sat, vises teksten i stedet for krydset. Krydset bliver en `<button aria-label="Fjern …">`.
- [ ] **Step 4: Kør** begge filer og `npm run test -w web -- SammenlignUdgaver` (bruger også `fetchPersonRelationer`) → PASS
- [ ] **Step 5: Commit** `fix(web): bogens embeder og ejerforhold kan ikke slettes med ét klik (#552)`

### Task 4: Spørg først i Redaktion.tsx

**Files:**
- Modify: `web/src/Redaktion.tsx` (linjerne i tabellen), `web/src/components/LevendeKnap.tsx` (kun udseende, hvis nødvendigt)
- Test: `web/src/__tests__/Redaktion.spoergFoerst.test.tsx` (ny)

**Interfaces:**
- Consumes: `useBekraeft(`${entity}:${recordId}`)` fra Task 1, `fraBogen` fra Task 3.

| Linje i dag | `art` | Titel · det, dialogen viser · fortrydelse |
|---|---|---|
| 2455 | `sletOplysning` | »Slet oplysningen?« · felt, værdi, kilde · »Kan endnu ikke fortrydes herfra.« |
| 2601, 2603 | `sletRelation` | »Fjern embedet/godset?« · navn, rolle, periode · samme |
| 2565 | `sletFamilieLink` | »Fjern barnet fra familien?« · barnets og forældrenes navne, »Personen slettes ikke.« · »Kan fortrydes i historikken på barnets side.« |
| 2613 | `fjernSammeSom` | »Er det ikke samme person?« · begge navne · »Kan endnu ikke fortrydes herfra.« |
| 1925, 2198, 2200 | `sletRelation` (billede) | »Fjern billedet herfra?« · titel, antal andre steder, det bruges (`mediaAnvendelse`; ukendt → »Andre anvendelser er ikke kontrolleret.«) · »Kan endnu ikke fortrydes herfra.« |
| 2193, 3263 | `tilbagetraekFakta` | »Fjern oplysningen fra siden?« · nuværende værdi · »Kan endnu ikke fortrydes herfra.« |
| 1560 | `setPrivat` | Til: »Skjul personen for læserne?« Fra: »Kan læserne se personen?« med LevendeKnaps forbehold om levende · »Kan fortrydes i historikken.« |
| 1658 | `setStoryStatus` | Til `publiceret`: »Vis historien for læserne?« Fra `publiceret`: »Skjul historien for læserne?« Andre skift spørger ikke · »Kan fortrydes i personens historik.« |

`red_slet_familie_link` og `red_set_privat` sætter personen som subjekt (`schema.sql:11156`, `9893`), så deres løfte passer allerede i dag; for familielinket er det **barnet**, ikke den forælder, redaktøren står på.

- [ ] **Step 1: Skriv testene** — én pr. række, alle med samme form:

```tsx
klik(handling);
expect(mocks.submitChange).not.toHaveBeenCalled();
expect(dialog).toHaveTextContent(…det, dialogen viser…);
klik('Annullér'); expect(mocks.submitChange).not.toHaveBeenCalled();
klik(handling); klik(dialogens knap); expect(mocks.submitChange).toHaveBeenCalledTimes(1);
```

plus: `skift person med åben dialog → dialogen er væk, 0 kald`, og `»Gør til konklusion«, rækkefølge og sikkerhed spørger ikke`.

- [ ] **Step 2: Kør og se dem fejle.**
- [ ] **Step 3: Implementér.** Klikbare `div`/`span` for netop disse handlinger bliver `<button>`.
- [ ] **Step 4: Kør** `npm run test -w web` → PASS
- [ ] **Step 5: Commit** `feat(web): redaktionen spørger før sletning og synlighedsskift (#552)`

### Task 5: Spørg først i komponenterne

**Files:**
- Modify: `web/src/components/FamilieArkVisning.tsx:110,162`, `FeedStyring.tsx:97`, `web/src/components/MediaDetaljeOverlay.tsx:450-471`, `PersonNarrativeRecordEditor.tsx:285`, `SammenlignUdgaver.tsx:381,402,413-437,769,827,872`
- Test: `web/src/components/__tests__/{MediaDetaljeOverlay,PersonNarrativeRecordEditor,SammenlignUdgaver}.test.tsx`, `FeedStyring.test.tsx` (ny), `web/src/__tests__/Redaktion.familieark.test.tsx`

**Interfaces:**
- Consumes: `useBekraeft` fra Task 1.

Ordlyd:
- Erstat fil: »Erstat billedet alle steder?« · filnavn · »Kan ikke fortrydes med en knap. Det gamle billede kan lægges ind igen som ny fil.«
- Slet billede: bruger samme dialog i stedet for dobbeltklik-mønstret; `sletAdvarsel` er brødteksten · »Kan genoprettes med »Genopret«.«
- Familiearket, slet påstand og fjern barn: samme ordlyd som `sletOplysning` og `sletFamilieLink` i Task 4.
- Feed-styring, afpublicér: »Skjul historien for læserne?« · »Kan fortrydes i personens historik.«
- Sammenlign udgaver, fortryd samme person: samme ordlyd som `fjernSammeSom` i Task 4.
- Kassér kladde: »Kassér kladden?« · »Teksten går tabt.« · »Kan ikke fortrydes.«
- Publicér valgte/hele udgaven: »Publicér N personer?« · »Familiemedlemmer, der ikke er publiceret, følger med. Personer, der er skjult af privatlivsregler, forbliver skjult.« · »Kan endnu ikke fortrydes herfra.« Kvitteringen bruger RPC'ens `personer_afstaget`: »N personer publiceret«. Erstatter `window.confirm` i linje 427; `window.confirm` i linje 402 (afvis alle kandidater) bruger også dialogen · »Kan fortrydes under Historik.«

- [ ] **Step 1: Skriv testene** med formen fra Task 4, plus `annulleret filvalg rydder filfeltet, så samme fil kan vælges igen` og `kvitteringen viser personer_afstaget, ikke antal valgte`.
- [ ] **Step 2: Kør og se dem fejle.**
- [ ] **Step 3: Implementér.**
- [ ] **Step 4: Kør** de tre filer → PASS; `grep -rn "window.confirm" web/src | grep -v __tests__` er tom
- [ ] **Step 5: Commit** `feat(web): spørg før filskift, kassering og publicering (#552)`

### Task 6: Router med vagt og register over ugemte formularer

**Files:**
- Create: `web/src/data/ugemt.ts`
- Modify: `web/src/router.ts`, `web/src/Redaktion.tsx:591-599,1162,2168`
- Test: `web/src/data/__tests__/ugemt.test.tsx`, `web/src/__tests__/router.test.ts`, `web/src/__tests__/Redaktion.ugemt.test.tsx` (ny)

**Interfaces:**
- Produces:

```ts
// ugemt.ts — register på modulniveau; tomt, når ingen formular er ændret
export function useUgemt(f: { noegle: string; navn: string; aendret: boolean; nulstil: () => void }): void; // afmelder sig ved unmount
export function ugemteFormularer(praefiks?: string): { noegle: string; navn: string }[];
// Kører fortsaet straks, hvis intet (inden for praefiks) er ugemt. Ellers åbnes dialogen; »Forlad uden at gemme«
// kalder nulstil() på de berørte formularer, afmelder dem og kører fortsaet. Al oprydning hører til i fortsaet.
export function forladSikkert(fortsaet: () => void, praefiks?: string): void;

// router.ts
export type Navigationsvagt = (fortsaet: () => void) => boolean;  // true = navigationen holdes; kald fortsaet() for at gennemføre
export function saetNavigationsvagt(v: Navigationsvagt | null): void;
// navigate() beholder signaturen; holdes den, sker intet, før fortsaet() kaldes
```

`history.state` bliver `{ ...(opts.state ?? {}), navIndeks: number }`. Eksisterende læsere af `prevFocusId` og `fokusId` er uændrede, og kald, der sender `window.history.state` med `replace`, beholder indekset.

Ved modulindlæsning stemples den aktuelle indgang med `replaceState({ ...state, navIndeks: 0 })`, hvis den mangler indeks; en frisk sideindlæsning har ingen. Routeren skriver altid sit eget indeks sidst.

Tilbage/frem: er vagten aktiv, gendannes adressen med `history.go(−forskel)`, hvor forskellen er mellem de to indeks, og det popstate-kald, gendannelsen selv udløser, ignoreres. `fortsaet()` kører `history.go(forskel)` forbi vagten. Mangler målets indeks (hash-link eller en indgang fra før denne udgave), eller er forskellen 0, gennemføres navigationen uden vagt; `history.go(0)` må aldrig kaldes, for det genindlæser siden.

- [ ] **Step 1: Skriv testene**

```ts
// router
test('uden vagt er navigate, replace, state og popstate som før', …)
test('holdt navigate ændrer hverken adresse eller usePath', …)
test('fortsaet gennemfører præcis én gang', …)
test('tilbage med aktiv vagt gendanner adressen, og lyttere får ikke den nye sti', …)
test('første sideindlæsning → navigate → ugemt → tilbage spørger', …)
test('hash-link med ugemt tekst genindlæser ikke siden', …)
test('to gange tilbage med »Bliv« hver gang ender på samme adresse', …)
test('indgang uden navIndeks giver almindelig tilbage', …)
// ugemt: til/fra, to formularer, unmount
```

```tsx
// Redaktion: åbn ret-formular, skriv tekst, og for hvert af: anden person, andet menupunkt, »Vis på websiden«, log ud, tilbage
expect(dialog).toHaveTextContent('Du har ugemte ændringer');
klik('Bliv') → samme person, teksten står der;  klik('Forlad uden at gemme') → navigationen sker
test('efter »Forlad« spørger næste navigation ikke igen', …)
test('»Åbn filsiden« + »Bliv« bevarer det valgte billede', …)   // Redaktion.tsx:2874, 2799
test('beforeunload forhindres kun, når noget er ugemt', …)
```

- [ ] **Step 2: Kør og se dem fejle.**
- [ ] **Step 3: Implementér.** `goToEntity` og `openRecord` kalder kun `navigate`; den eksisterende effekt på `path` sætter `entity`/`recordId`. `goToEntity` rydder `query` i `fortsaet`-delen. `doLogout` og billedsletningens spring (2168) går gennem `forladSikkert`. `afslut()` i »Åbn filsiden« (2874) og oprydningen i billedvinduets `onClose` (2166-2168) flyttes ind i `fortsaet`. Dialogen bruger `Dialog` med knapperne »Bliv« (startfokus) og »Forlad uden at gemme«. Vagten sættes kun, mens Redaktion er monteret.
- [ ] **Step 4: Kør** `npm run test -w web` → PASS (særligt `Redaktion.personSkift`, `Folgesvend.test`, `Link.test`, `nav.test`)
- [ ] **Step 5: Commit** `feat(web): advar om ugemte ændringer ved navigation (#552)`

### Task 7: Kobl formularerne på

**Files:**
- Modify: `web/src/Redaktion.tsx` (oplysningsformularerne via `sc`/`kv`, `narrativUdkast`, `storyEditor`, `nyUdgave`, `mediaPick`, forældre-ukendt, `personNarrativeRefresh` 1073/1753), `PersonNarrativeRecordEditor.tsx`, `FamilieArkVisning.tsx` (`DatoForm`), `GodsRedigering.tsx`, `MediaDetaljeOverlay.tsx`, `OcrKildepanel.tsx`, `VaabenEjere.tsx`, `OpretPersonDialog.tsx`, `kortredaktoer/{StedPlacering,RetNavnDialog,NytStedDialog,FlytDialog,SammenlaegDialog,Navneformer}.tsx`
- Test: `web/src/__tests__/Redaktion.ugemt.test.tsx` og den berørte komponents testfil

**Interfaces:**
- Consumes: `useUgemt`, `forladSikkert` fra Task 6.
- Nøgler: `<område>:<id>`, fx `oplysning:<assertionId>`, `historie:<storyId|ny>`, `kildepost:<sourceId>:<recordKey>`, `billede:<mediaId>:<felt>`.

»Ændret« betyder: nuværende værdi afviger fra den, formularen åbnede med. En åben, urørt formular er ikke ugemt. Efter vellykket gem er den ikke ugemt; efter øvelse eller fejl er den det stadig. En dialog, der lukkes med Escape eller klik udenfor med ændret indhold, stiller samme spørgsmål.

To regler ud over navigation:

1. **Et gem nulstiller aldrig en anden ændret formular.** `loadPerson` (`Redaktion.tsx:733`) kaldes i dag efter hvert gem og lukker bl.a. `storyEditor`, `editingAssert` og `mediaPick`. Del den: genindlæsning af samme person henter data og lader formularer stå; kun postskift nulstiller. I `MediaDetaljeOverlay` må ny `fakta` kun opdatere felter, der ikke er ændret.
2. **Skift uden navigation går gennem `forladSikkert`** med det smalleste præfiks: Liste/Kvalitetsark (`Redaktion.tsx:1317`), udgavefaner (`vaelgUdgave`, 776), ny celle i kvalitetsarket (`OcrKildepanel.tsx:140-147`), åbning af en anden oplysningsformular (2452) og `setFormular` i `FamilieArkVisning`.

Postskift nulstiller også `addingFact`, `addingNyFelt`, `scratch` og `kildeValg`, som i dag overlever det.

- [ ] **Step 1: Skriv testene** — tabeltest med én række pr. formular: `åbn → ingen; skriv → navnet i ugemteFormularer(); sæt tilbage → ingen; skriv + gemt → ingen; skriv + øvelse → stadig; skriv + fejl → stadig`. Desuden:

```tsx
test('gem af én oplysning lader en påbegyndt minihistorie stå', …)
test('fjern ét billedfelt lader ugemt tekst i de andre stå', …)
test.each(['Liste/Kvalitetsark', 'udgavefane', 'celle i kvalitetsark', 'anden oplysning', 'anden familieformular'])('%s spørger ved ugemt tekst', …)
test('fortrudt publicering af kildepost B bevarer kladden i kildepost A', …)
test('fortrudt publicering af kildepost A med kladde i A spørger først', …)
```

- [ ] **Step 2: Kør og se dem fejle.**
- [ ] **Step 3: Implementér.** Erstat React-nøglen `${p.id}:${personNarrativeRefresh}` med `p.id` og giv editoren en `revision`-prop: ved ny revision genhentes posterne, og kun kladder, hvis posts `stateSha256` er ændret, nulstilles.
- [ ] **Step 4: Kør** `npm run test -w web` → PASS
- [ ] **Step 5: Commit** `feat(web): alle redaktionens formularer melder ugemte ændringer (#552)`

### Task 8: Browserprøve, dokumentation og PR

**Files:**
- Create: `web/e2e/redaktion-tillid.spec.ts`; Modify: `web/e2e/fixtures.ts` (redaktørsession og de læsninger, personeditoren bruger), `docs/changelog.md`

- [ ] **Step 1: Skriv e2e-testen** med opdigtet person og mocket Supabase:
  1. åbn person → ret dødsår → gem i øvetilstand → formularen står der, kvitteringen vises, 0 skrivekald;
  2. slet egen oplysning → spørg → Annullér → 0 skrivekald;
  3. ret tekst → klik anden person → »Bliv« → teksten står der; tilbageknap → samme spørgsmål;
  4. bogens embede har ingen Fjern-knap;
  5. billedvindue → »Fjern billedet herfra« → bekræftelsen er synlig øverst, og »Annullér« lader billedvinduet være åbent.
- [ ] **Step 2: Kør hele porten:** lint, vitest, build og `PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx playwright test` (fra `web/`). `feed.spec.ts` kan fejle på main; sammenlign da med main.
- [ ] **Step 3: Skriv changelog-post** og commit `test(web): browserprøve af redaktionens etape 1 (#552)`.
- [ ] **Step 4: Opret draft-PR** efter `docs/pull_request_template.md`. Titel: `[MÅ MERGES] feat(web): redaktionen mister ikke arbejde og spørger før sletning (#552)`, når Opus-slutkontrollen er grøn. Mobil-linje: »mobil: følger i issue — spærringen kommer til mobilen med databasen i PR 2«. Skriv e2e-resultatet i PR'en.
- [ ] **Step 5: Prøve i preview** med projektejeren: øvetilstand, sletning, ugemt tekst. Merge er projektejerens.
