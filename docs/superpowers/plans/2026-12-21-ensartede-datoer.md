# Ensartede datoer Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Samme dato vises ens i faktafelter og leveår i web og mobil, uden at kildens forbehold går tabt.

**Architecture:** Én ren funktion, `visDato`, i `packages/core` omskriver kildens tekst ved visning. Den kaldes i `factValue` (fakta) og i `fmtVisningsAar`/`kortLivsdato` (leveår). Den ikke-omskrevne tekst følger med internt, hvor koden afgør, om to oplysninger er den samme.

**Tech Stack:** TypeScript, vitest (core, feed, web), jest (mobil), Playwright.

**Spec:** `docs/superpowers/specs/2026-12-21-ensartede-datoer-design.md`

## Global Constraints

- Ingen databaseændring. `foedtTekst`, `doedTekst`, `date_raw` og `vaerdi_tekst` forbliver rå i modellen.
- Månedsformer: jan., feb., marts, april, maj, juni, juli, aug., sept., okt., nov., dec.
- Forstås teksten ikke, vises den ordret; kun mellemrum og linjeskift samles.
- Navnetyper (`navn`, `tilnavn`, `fødenavn`) og `overhoved` omskrives aldrig.
- Moduler, som `fields.ts` bruger, må kun have relative importer (Edge-funktionen). Brug ikke `Date`.
- Kun opdigtede datoer og navne i tests. Prod-værdier må aldrig i repo, commits eller PR.
- Commits: Conventional Commits på dansk, ingen Claude-attribution og ingen Claude-Session-linje. Push kun fra hovedsessionen.
- Kør uafhængige testsuiter samtidigt i ét kald.

## Review Focus

1. Tekst og datofelt med samme dato i to skrivemåder: datoen vises én gang (Task 2).
2. En dato efterfulgt af tvivl, »3 Juni 1977 (?)« eller »3 Juni 1977?«: vises ordret (Task 1).
3. Kun den ene udgave har et forbehold, `ABT 1767` mod `1767`: noten »… skriver« består (Task 2).
4. Tekst uden årstal, »ung« og »(-1358)«, i leveårslinjen: uændret (Task 3).
5. En allerede omskrevet værdi omskrives igen (samlede personer): samme resultat (Task 1).

---

### Task 1: `visDato` og fælles månedsliste

**Files:**
- Create: `packages/core/src/visDato.ts`, `packages/core/src/__tests__/visDato.test.ts`
- Modify: `packages/core/src/factEquality.ts` (måneder), `packages/core/src/vielse.ts:9` (importér listen), `packages/core/src/relativeDates.ts` (`gyldigDag`, `USIKKER`), `packages/core/src/index.ts`, `web/src/data/forside/__tests__/edgeImporter.test.ts`

**Interfaces:**
- Produces: `visDato(raw: string): string` (visDato.ts, eksporteret fra index); `MAANED_KORT: readonly string[]` (factEquality.ts, 12 former, index 0 = `jan.`); `gyldigDag(aar: number, maaned: number, dag: number): boolean` (eksporteret fra relativeDates.ts, ikke fra index).

- [ ] **Step 1: Installér i worktreen.** `npm ci` fra worktreens rod. Uden den slår `@daa/core` op i hovedmappens kode.

- [ ] **Step 2: Skriv testen `visDato.test.ts`**

```ts
import { describe, expect, it } from 'vitest';
import { visDato } from '../visDato';

describe('visDato', () => {
  it.each([
    ['3 Juni 1977', '3. juni 1977'], ['03 JUN 1977', '3. juni 1977'], ['3. juni 1977', '3. juni 1977'],
    ['03.06.1977', '3. juni 1977'], ['14. febr. 1645', '14. feb. 1645'], ['14 FEB 1645', '14. feb. 1645'],
    ['4 Decbr. 1676', '4. dec. 1676'], ['6 MAY 1800', '6. maj 1800'], ['7 OCT 1800', '7. okt. 1800'],
    ['12\nSept. 1701', '12. sept. 1701'], ['† 5. dec. 1720', '5. dec. 1720'], ['29. febr. 1500', '29. feb. 1500'],
    ['1712 (25. marts)', '25. marts 1712'], ['1977 (juni)', 'juni 1977'], ['JUN 1977', 'juni 1977'], ['1977', '1977'],
    ['ABT 1767', 'ca. 1767'], ['o. 1767', 'ca. 1767'], ['omkr. 1767', 'ca. 1767'], ['omkring 1767', 'ca. 1767'],
    ['circa 1767', 'ca. 1767'], ['* ca. 1767', 'ca. 1767'], ['ABT JUN 1977', 'ca. juni 1977'],
    ['AFT 1834', 'efter 1834'], ['eft. 1834', 'efter 1834'], ['† efter 1834', 'efter 1834'],
    ['AFT 17 JAN 1670', 'efter 17. jan. 1670'], ['BEF 1606', 'før 1606'], ['† før 1606', 'før 1606'],
    ['senest 1414', 'senest 1414'], ['tidligst 1414', 'tidligst 1414'],
  ])('hele teksten: %j → %j', (raw, vist) => {
    expect(visDato(raw)).toBe(vist);
    expect(visDato(vist)).toBe(vist);
  });

  it.each([
    ['døbt 03 Juni 1977 i X Kirke', 'døbt 3. juni 1977 i X Kirke'],
    ['døbt 3 Juni 1977, begr. 9 Juli 1977', 'døbt 3. juni 1977, begr. 9. juli 1977'],
    ['døbt omkr. 1767 i X Kirke', 'døbt omkr. 1767 i X Kirke'],
    ['døbt 03.06.1977 i X Kirke', 'døbt 03.06.1977 i X Kirke'],
    ['Kammerherre 1712 (25. marts)', 'Kammerherre 1712 (25. marts)'],
  ])('inde i tekst: %j → %j', (raw, vist) => expect(visDato(raw)).toBe(vist));

  it.each([
    '1475?', '147(5?)', '1475 (?)', '3 Juni 1977?', '3 Juni 1977 (?)', 'døbt 3 Juni 1977? i X', '1342/1353',
    '3 Juni 1977/78', '1708-1712', '-1353', '(-1358)', '21-22 April 1644', '21.–22. April 1644', '31. april 1500',
    '29 FEB 1701', '03.13.1977', 'ung', '† lille', 's.d.', '10. s.m.', '6 Febr. s. A.', '…', '',
    'BET 1700 AND 1705', 'kort før 1761',
  ])('ordret: %j', (raw) => expect(visDato(raw)).toBe(raw));
});
```

- [ ] **Step 3: Kør den, og se den fejle.** `npm run test -w @daa/core -- visDato` → FAIL (modulet findes ikke).

- [ ] **Step 4: Månedsnavne.** I `factEquality.ts`: eksportér `MAANED_KORT`, og føj til `MAANEDER`: `january, february, march, may, june, july, oct, october, december`-navnene samt `septbr, oktbr, octbr, novbr, decbr`. `vielse.ts` importerer `MAANED_KORT` og mister sin egen liste.

- [ ] **Step 5: Relative datoer.** I `relativeDates.ts`: eksportér `gyldigDag`, og føj `abt|aft|bef|eft|omkring` til `USIKKER`. Tilføj i `relativeDates.test.ts`:

```ts
it.each(['ABT 1767', 'AFT 1767', 'BEF 1767', 'eft. 1767'])('usikker reference %s opløser ikke s.å.', (ref) => {
  expect(oploesRelativDato('3. maj s.å.', ref)).toBeNull();
});
```

- [ ] **Step 6: Implementér `visDato`.** Rækkefølge:
  1. Saml `\s+` til ét mellemrum, og trim.
  2. Prøv hele teksten uden ledende `*`, `†`, `⚭`: valgfrit forbehold + kerne. Kernen er `D[.] MÅNED[.] ÅÅÅÅ`, `DD.MM.ÅÅÅÅ`, `ÅÅÅÅ (D[.] MÅNED[.])`, `ÅÅÅÅ (MÅNED[.])`, `MÅNED[.] ÅÅÅÅ` eller `ÅÅÅÅ`. Måneder slås op med `maanedNummer`, dage prøves med `gyldigDag`. Forbehold uden hensyn til versaler: `abt|ca|circa|omkr|omkring|o.` → `ca.`; `aft|eft|efter` → `efter`; `bef|før` → `før`; `senest` og `tidligst` beholdes. `o` kræver punktum.
  3. Ellers erstattes hvert `D[.] MÅNED[.] ÅÅÅÅ` inde i teksten, når dagen findes. Spring over, når der lige foran står et ciffer, `/`, `-`, `–` eller `—` (evt. med mellemrum), eller når der lige efter (evt. med mellemrum) står `?`, `(?`, `/`, `-`, `–`, `—` eller et ciffer.
  4. Et ledende `†`/`*` bevares i den uforståede tekst.

- [ ] **Step 7: Eksportér** `visDato` fra `index.ts`, og føj `../../../../../packages/core/src/visDato.ts` til fillisten i `edgeImporter.test.ts`.

- [ ] **Step 8: Kør samtidigt** `npm run test -w @daa/core`, `npm run typecheck -w @daa/core` og `npm run test -w web -- edgeImporter`. Forventet: alt grønt.

- [ ] **Step 9: Commit** `feat(core): visDato skriver datoer ens og beholder kildens forbehold`

---

### Task 2: Fakta på personsiden

**Files:**
- Modify: `packages/core/src/personFacts.ts:98-108`, `packages/core/src/editionFacts.ts` (`VaerdiFor`, `raaVaerdi`, `Paastand`, `FaktumVisning`, `distinkte`, `referencer`, `daekker`, `daekkerMarkeret`, `oploser`, `linjerFor`, `puljer`, `byggUdgaveFakta`)
- Test: `packages/core/src/__tests__/personFacts.test.ts`, `packages/core/src/__tests__/editionFacts.test.ts`

**Interfaces:**
- Consumes: `visDato(raw: string): string`.
- Produces: `factValue(r: PublicPersonFactRow, del?: (v: string) => string, form?: 'vist' | 'kilde'): string` med `'vist'` som standard. `'kilde'` giver nøjagtigt dagens resultat. `kildeVaerdi: string` på `FaktumVisning` og `Pulje`-poster samt `kildeVaerdier: string[]` på `Linje` (kildeformen af **alle** sammenlagte fakta) er interne og må ikke komme med i `UdgaveFaktaLinje`.
- Produces (intern i editionFacts.ts): `type Dobbeltform = { vaerdi: string; kildeVaerdi: string }` og `ensFakta(t: string, a: Dobbeltform, b: Dobbeltform): boolean`, sand når `faktaVaerdierEns` er sand for de to `vaerdi` **eller** for de to `kildeVaerdi`. Den sidste del er dagens regel, så ingen enighed går tabt.

- [ ] **Step 1: Skriv test i `personFacts.test.ts`** (brug filens `row`)

```ts
describe('factValue skriver datoer ens', () => {
  const v = (faktatype: string, vaerdi_tekst: string | null, date_raw: string | null) =>
    factValue(row({ faktatype, vaerdi_tekst, date_raw }));
  it('datofelt og tekst', () => {
    expect(v('fødsel', null, '03 JUN 1977')).toBe('3. juni 1977');
    expect(v('fødsel', '03 JUN 1977', '3. juni 1977')).toBe('3. juni 1977');
    expect(v('titel', 'Kammerherre', '1712 (25. marts)')).toBe('Kammerherre, 25. marts 1712');
  });
  it('datoen vises én gang, når den står i teksten før eller efter omskrivningen', () => {
    expect(v('titel', 'Kammerherre 1712 (25. marts)', '1712 (25. marts)')).toBe('Kammerherre 1712 (25. marts)');
    expect(v('dåb', 'døbt omkr. 1767 i X Kirke', 'omkr. 1767')).toBe('døbt omkr. 1767 i X Kirke');
    expect(v('dåb', 'døbt JUN 1977 i X Kirke', 'JUN 1977')).toBe('døbt JUN 1977 i X Kirke');
    expect(v('dåb', 'døbt 03 JUN 1977', '3. juni 1977')).toBe('døbt 3. juni 1977');
  });
  it.each(['navn', 'tilnavn', 'fødenavn', 'overhoved'])('%s omskrives ikke', (t) => {
    expect(v(t, 'Anna 3 Juni 1977', null)).toBe('Anna 3 Juni 1977');
  });
  it('kildeform er uændret', () => {
    expect(factValue(row({ faktatype: 'fødsel', date_raw: '03 JUN 1977' }), undefined, 'kilde')).toBe('03 JUN 1977');
  });
});
```

- [ ] **Step 2: Skriv test i `editionFacts.test.ts`** med filens egne hjælpere til to udgaver:
  - Fødsel `3 Juni 1977` i 1939 og `3. juni 1977` i 2018-20, **1939 valgt** → linjen er »3. juni 1977« med `art: 'enig'` og ingen »skriver«.
  - Fødsel `03 JUN 1977` mod `3. juni 1977` → `art: 'enig'` (i dag »skriver«).
  - Titel »Kammerherre 1712 (25. marts)« i den ene udgave mod »Kammerherre« + `1712 (25. marts)` i den anden → `enig`, og intet under »Kun i …«. Samme test med `JUN 1977` og `o. 1767`.
  - De samme to titelrækker i samme udgave → én linje. Står de begge i den anden udgave, vises værdien kun én gang i »Kun i …«.
  - Titlerne »Kammerherre« + `ABT 1767` og »Kammerherre« + `o. 1767` i samme udgave → én linje. Den anden udgaves »Kammerherre o. 1767« giver `enig` og står ikke under »Kun i …«.
  - Dåb »døbt 1712 (25. marts)« mod »døbt« + `1712 (25. marts)` → `enig`, ingen »skriver«.
  - Fødsel `1712 (25. marts)` mod `1712, 25. marts` → `enig`.
  - Fødsel `1767` i 2018-20 og `ABT 1767` i 1939 → note »skriver« med værdien `ca. 1767`.
  - Død `12 Aug. 1708` + begravelse `29. s.m.` → begravelsen er »29. aug. 1708«.
  - Død `ABT 1767` + begravelse `s.å.` → begravelsen er »s.å.«.
  - Død `1712 (25. marts)` + begravelse `s.d.` → begravelsen er »25. marts 1712«.
  - #541: egen post med dåb »døbt omkr. 1767 i X Kirke« og omtale med dåb `omkr. 1767`, ens grænser → ingen ekstra linje for omtalen.
  - Samme #541-tilfælde for en markeret post (`daekkerMarkeret`), hvor omtalen mangler grænser og begge skriver datoen ens.

- [ ] **Step 3: Kør, og se dem fejle.** `npm run test -w @daa/core -- personFacts editionFacts` → FAIL for de ændrede datoer. #541-testene og titel- og dåbstestene er regressionstests: de er grønne i dag og skal forblive det. Titel- og dåbstestene bliver røde, hvis `ensFakta` udelades i Step 5.

- [ ] **Step 4: Implementér `factValue`.** Anvend `del` først. Datofeltet udelades, hvis `datoVisesIForvejen` er sand for kildeformen eller for den viste form af begge dele. I `'vist'` køres `visDato` på begge dele, undtagen for de fire navnetyper.

- [ ] **Step 5: Implementér `editionFacts`.** `VaerdiFor` får `form` som andet argument, som sendes videre i **alle fire** `factValue`-kald i `oploser`. `kildeVaerdi` sættes, hvor `vaerdi` sættes fra en påstand; for steder og tomme værdier er den lig `vaerdi`. Alle sammenligninger mellem to faktaværdier i filen går gennem `ensFakta`:
  - `ens` i `byggUdgaveFakta`, både for ✓ og for det, der er dækket under »Kun i …«. Linjen er ens, når en hvilken som helst af dens `kildeVaerdier` passer.
  - sammenlægningen i `linjerFor`: samme type og ens `norm` **eller** ens norm af en af linjens `kildeVaerdier`; faktummets kildeform føjes til listen. Tomme og uopløste relative værdier lægges fortsat aldrig sammen.
  - `distinkte`, `laegKunI`, `stedForVaerdi` og `referencer`, som derfor skal arbejde på poster med begge former; det, der vises, er altid `vaerdi`
  - `daekker` og `daekkerMarkeret`. For `daekker` gælder enten/eller også `staarITeksten`. Kravene til grænser, kvalifikator og sikkerhed er uændrede.

  Sammenligninger af navne bruger fortsat deres nuværende regler.

- [ ] **Step 6: Opdatér gamle forventninger.** Kør hele core-suiten. Ret kun en forventning, når forskellen alene er skrivemåden efter specens tabel. Enhver ændring i antal linjer, ✓ eller noter skal kunne forklares med specens afsnit om følger; ellers er det en fejl i koden.

- [ ] **Step 7: Kør samtidigt** core-test, core-typecheck og `npm run test -w web`. Ret web-forventninger efter samme regel. Redaktionens tests skal være grønne uden ændringer.

- [ ] **Step 8: Commit** `feat(core): faktafelter viser datoer ens på tværs af kilder`

---

### Task 3: Leveår, feed og kort

**Files:**
- Modify: `packages/core/src/fields.ts` (`FORBEHOLD`, `FORBEHOLD_SOM`, `kortLivsdato`, `fmtVisningsAar`)
- Test: `packages/core/src/__tests__/fields.test.ts`, `aarSpaend.test.ts`, `collapseSameAs.test.ts`; `packages/feed/src/__tests__/pool.test.ts`; berørte tests i web og mobil

**Interfaces:**
- Consumes: `visDato`. Signaturerne er uændrede. `fmtYears` ændres ikke, fordi redaktionen bruger den direkte.

- [ ] **Step 1: Skriv tests i `fields.test.ts`**

```ts
test('fmtVisningsAar skriver datoer ens', () => {
  expect(fmtVisningsAar('03 JUN 1977', '† 14. febr. 1999', null)).toBe('* 3. juni 1977 † 14. feb. 1999');
  expect(fmtVisningsAar('ABT 1767', 'AFT 1834', null)).toBe('* ca. 1767 † efter 1834');
  expect(fmtVisningsAar(null, '† ung', null)).toBe('† ung');
  expect(fmtVisningsAar(null, '(-1358)', null)).toBe('† (-1358)');
  expect(fmtVisningsAar(null, null, '1712 (25. marts)')).toBe('Nævnes 25. marts 1712');
});
test('kortLivsdato beholder engelske forbehold', () => {
  expect(kortLivsdato('ABT 1767')).toBe('ca. 1767');
  expect(kortLivsdato('AFT 17 JAN 1670')).toBe('efter 1670');
  expect(kortLivsdato('BEF 1606')).toBe('før 1606');
  expect(kortLivsdato('omkring 1767')).toBe('ca. 1767');
  expect(kortLivsdato('1712 (25. marts)')).toBe('1712');
});
```

I `aarSpaend.test.ts`: `begivenhedsSpaend('fødsel', …)` for en person med `foedtTekst: 'ABT 1767'` giver et omtrentligt spænd, som `ca. 1767` gør. I `pool.test.ts`: føj en person med `foedtTekst: 'ABT 1476'` til jubilæumstesten ved linje 238; personen får intet kort.

- [ ] **Step 2: Kør, og se dem fejle.** `npm run test -w @daa/core -- fields aarSpaend` og `npm run test -w @daa/feed -- pool`.

- [ ] **Step 3: Implementér.** `kortLivsdato` kører `visDato` på teksten først. `FORBEHOLD` får `abt|aft|bef|omkring|circa`, og `FORBEHOLD_SOM` oversætter dem samt `o.` og `omkr.` til `ca.`, `efter` og `før`. `fmtVisningsAar` kører `visDato` på fødsel, død og floruit, før linjen sættes sammen.

- [ ] **Step 4: Opdatér gamle forventninger.** `o. 1500` → `ca. 1500` i `fields.test.ts` og `collapseSameAs.test.ts`. Andre ændringer følger reglen i Task 2, Step 6.

- [ ] **Step 5: Kør samtidigt** test for core, feed, web og mobil samt `npm run typecheck -w @daa/core`, `npm run typecheck -w @daa/feed` og `npx tsc --noEmit -p mobile`. Forventet: alt grønt.

- [ ] **Step 6: Commit** `feat(core): leveår viser datoer ens og beholder ca., efter og før`

---

### Task 4: Måling på prod-data, e2e og beslutning

**Files:**
- Create: `tools/maal-ensartede-datoer/maal.ts` (efter mønster fra `tools/maal-541-rest/maal.ts`), `tools/maal-ensartede-datoer/tjek.ts`, `tools/maal-ensartede-datoer/tjek.test.ts`
- Modify: `web/e2e/person-facts.spec.ts` (forventninger), `docs/decisions.md`, `docs/changelog.md`

**Interfaces:**
- Consumes: `factValue(r, del, 'kilde' | 'vist')`, `byggUdgaveFakta`, `fmtVisningsAar`, `fmtYears`.
- Produces: fra `web/` med `VITE_SUPABASE_URL` og `VITE_SUPABASE_ANON_KEY` i miljøet: `npx vite-node ../tools/maal-ensartede-datoer/maal.ts -- --hent <fil>` og `… -- --data <fil> --foer <mappe med gammel core> --ud <mappe>`; `tjekVist(kilde: string, vist: string): string[]` (tjek.ts, tom liste = i orden).

Den lokale prod-kopi har ingen `ABT`/`AFT`-datoer (målt 2026-12-21) og dækker derfor ikke TNG. Målingen læser i stedet prod som anon, altså de samme offentlige data som webben. RLS holder nulevende ude.

- [ ] **Step 1: `--hent`.** Brug `loadModel` og `fetchPersonDetail` som i `tools/maal-541-rest/maal.ts`, så sideinddeling, citater, steder og postmarkeringer kommer med præcis som på personsiden. Tag **alle** afdøde, ikke kun sammenlagte, med 6 opslag ad gangen. Gem pr. person hele input til `byggUdgaveFakta` (som i `web/src/components/personVisning.tsx`), `years`, `foedtTekst`, `doedTekst`, `floruit`, og om personen er sammenlagt. Stands, hvis en person har `levende` forskellig fra `false`, eller et opslag fejler. Data hentes én gang; senere kørsler læser filen. Kun læsning. Alle stier i repoet afvises.

- [ ] **Step 2: Før/efter.** »Efter« er grenens kode. »Før« er `packages/core` fra `git merge-base origin/main HEAD`, udpakket med `git archive` i scratchpad. Kør `byggUdgaveFakta` for hver udgave og uden valgt udgave samt leveårslinjen med begge versioner over samme datafil. Skriv alle forskelle til `--ud`.

- [ ] **Step 3: Uafhængigt tjek, `tjekVist`.** Tjekket har sin egen datolæsning og importerer hverken `visDato`, `maanedNummer` eller `ocrKvalitet`. Det sammenligner **kilde → vist for hver påstand**, `factValue(r, undefined, 'kilde')` mod `factValue(r)`, altså uden opløsning af relative datoer. Mængden af årstal, måneder, dage, forbehold (ca./efter/før/senest/tidligst) og antallet af `?` skal være ens, og der må ikke komme flere datoer eller årstal. Leveårslinjen tjekkes kun, når den er ændret fra før til efter, og kilden er `foedtTekst`, `doedTekst` og `floruit`; for sammenlagte personer sammenlignes kun årstal og forbehold. En afvigelse giver exit 1.

```ts
it.each([
  ['ABT 1767', '1767'], ['3 Juni 1977', '4. juni 1977'], ['1475?', '1475'],
  ['X 1712 (25. marts)', 'X 1712 (25. marts), 25. marts 1712'],
])('fanger %j → %j', (kilde, vist) => expect(tjekVist(kilde, vist)).not.toEqual([]));
it.each([['ABT 1767', 'ca. 1767'], ['03 JUN 1977', '3. juni 1977'], ['1712 (25. marts)', '25. marts 1712']])(
  'godtager %j → %j', (kilde, vist) => expect(tjekVist(kilde, vist)).toEqual([]));
```

  Kør fra roden: `npx vitest run --root tools/maal-ensartede-datoer`. Forventet: grøn.

- [ ] **Step 4: Kør målingen.** Stdout viser kun tal og id'er:
  - Påstande tjekket, ændret og afvigende. Krav: 0 afvigende.
  - Linjer, ✓, »skriver« og »Kun i …« før og efter. Sammenlign pr. fact-id via linjens `noegle`, ikke kun antal, for to linjer med ✓ kan blive til én. Krav: intet faktum mister sit ✓, og der kommer ingen nye linjer, »skriver« eller »Kun i …«, bortset fra følger af relative datoer.
  - Relative datoer for sig: nye opløste og ikke længere opløste. Hver af dem gennemgås; de er tilsigtede, når referencen er henholdsvis en parentesdato eller `ABT`/`AFT`/`BEF`.
  - Datoer med en genkendelig måned, der stadig vises ordret.

  Gennemgå listen »kilde → vist« i `--ud`. Ret koden ved fejl, med en opdigtet test først.

- [ ] **Step 5: e2e.** Opdatér forventningerne i `person-facts.spec.ts` (fx »4 Maj 1730« → »4. maj 1730«), og kør fra `web/`: `PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx playwright test`. Notér resultatet til PR'en.

- [ ] **Step 6: Dokumentér.** Skriv beslutningen øverst i `docs/decisions.md`: reglen, de fem godkendte valg, og at den ændrer trin 6e's ordrette noter. Skriv en linje i `docs/changelog.md`. Kun tal, ingen prod-værdier.

- [ ] **Step 7: Commit** måleværktøj og test for sig (`test(core): måling af ensartede datoer på offentlige data`) og docs for sig (`docs: beslutning om ensartede datoer`).

---

## Afslutning

Slutreview af hele grenen (Opus). Derefter en draft-PR efter skabelonen med linjen »mobil: følger med her (nyt telefonbyg efter merge)«, målingens tal og e2e-resultatet. Merge kræver projektejerens ja.
