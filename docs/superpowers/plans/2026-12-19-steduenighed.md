# Steduenighed mellem udgaver: implementeringsplan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Kortet viser kun den nyeste udgaves sted for en begivenhed, og personsiden viser, når udgaverne er uenige om stedet.

**Architecture:** Al logik ligger i `packages/core`, så web og mobil får det samme. `buildGeo` udelader aliasers fakta, når den kanoniske post har et sted. `editionFacts` sammenligner steder særskilt fra værdier. Klienterne henter kun lidt mere om stedet og viser den nye tekst.

**Tech Stack:** TypeScript, vitest (core, web), jest (mobil), Playwright, Supabase PostgREST (kun læsning).

**Spec:** `docs/superpowers/specs/2026-12-19-steduenighed-design.md`. Læs hele specen først; »D1.n« og »D2.n« nedenfor er punkterne i Design 1 og 2.

## Global Constraints

- Ingen databaseændring, ingen nye anon-grants, ingen skrivning i prod.
- Uden valgt udgave (`valgt == null`) er visningen uændret. Uden `stedForFakta` er output uændret.
- Opdigtede navne, steder og datoer i alle tests; repoet er offentligt.
- Tekster ordret: »`<udgave>` har samme dato, men angiver stedet: X«, »`<udgave>` angiver stedet: X«, »`<udgave>` skriver: V · X«. Flere steder adskilles med »; «.
- Web og mobil bruger samme select-strenge, låst i `paritet.test.ts`.
- Conventional Commits på dansk, ingen Claude-attribution og ingen session-linje.

- **Kontrolkørslen** (kaldes »fuld kontrol« nedenfor, fra worktreets rod): `npm run typecheck -w @daa/core`, `npm run test -w @daa/core`, `npm run test -w web`, `npm run build -w web`, `npm --workspace web exec -- tsc --noEmit -p tsconfig.test.json`, samme kommando for `mobile`, `npm test` og `npx tsc --noEmit` i `mobile/`. Alt skal være grønt før hver commit af kode.
- Stednavne i `steder` og i udfyldte steder er altid `stedEtiket` (navn og evt. detalje, »Testrup Kirke (koret)«) efter #687's M1-regel. Sammenligningen bruger kun navnet.
- »Står stedet i værdien« afgøres i de nye regler med `navnIndeholder`; `staarCI` i `medSted` er uændret.

## Review Focus

- Netværksfejl i forælderopslaget: siden viser stedet, men ingen falsk uenighed (Task 2 og 4).
- Person med tre poster (én 2018-20, to 1939 med hver sit sted): kortet viser kun 2018-20's (Task 1).
- Cyklus i `parent_id` (sted A under B under A): opslaget stopper, siden hænger ikke (Task 2).
- Stednavn med parentes eller bindestreg (»Prøveholm (Slot)«, »Testrup-Nord«): hele ord findes stadig (Task 2).
- Samme sted med forskellig detalje (koret/kapellet) er ikke en uenighed (Task 3).

---

### Task 0: Arbejdsmappen

- [ ] **Step 1:** `npm ci` fra worktreets rod. Uden egne `node_modules` finder web og mobil hovedmappens core, og testene siger intet om grenen.
- [ ] **Step 2:** `readlink node_modules/@daa/core` peger på `../../packages/core`, og `realpath node_modules/@daa/core` ligger i dette worktree.
- [ ] **Step 3:** Fuld kontrol (Global Constraints) på den urørte gren. Noter fejl, der findes i forvejen. Ingen commit.

### Task 1: Kortet viser kun nyeste udgaves sted

**Files:**
- Modify: `packages/core/src/types.ts:166` (`CollapseResult`), `packages/core/src/collapseSameAs.ts` (beregning før `unions` omskrives, ca. linje 380)
- Modify: `packages/core/src/buildGeo.ts`
- Modify: `web/src/data/model.ts` (kaldet til `buildGeo`), `mobile/src/data/load.ts` (samme)
- Test: `packages/core/src/__tests__/collapseSameAs.test.ts`, `buildGeo.test.ts`, `paritet.test.ts`

**Interfaces:**
- Produces: `collapseSameAs(...)` returnerer også `aeldreFamilier: Set<string>` (union-id'er, »f«+family_id). `BuildGeoInput.aeldreFamilier?: ReadonlySet<string>`.

- [ ] **Step 1: Skriv fejlende tests** i `collapseSameAs.test.ts`:
  - `aeldreFamilier: alias-familie med samme kanoniske par` → indeholder kun den ældre families id; også når p1/p2 er byttet om, og når kun den ene part har et alias.
  - `aeldreFamilier: p2 = null er aldrig et par` → tom mængde.
  - `aeldreFamilier: ingen ren kanonisk familie` (A18+aliasB, aliasA+B18) → tom mængde.
- [ ] **Step 2: Skriv fejlende tests** i `buildGeo.test.ts`. Kanonisk person '10', aliaser '20' og '30', stederne 1 og 2 har punkt, 3 har ikke (importér også typen `Geo`):

```ts
const doed = (id: number, pid: number, sted: number): RawFact => ({ id, subjekt_type: 'person', subjekt_id: pid, faktatype: 'død', sted_id: sted });
const steder = (g: Geo) => (g.byPerson['10'] ?? []).map((p) => p.placeId);
const byg = (facts: RawFact[], o = {}) => buildGeo({ ...base, places, persons: [person('10')], facts, ...o }, { '20': '10', '30': '10' });

test('#731: kun den kanoniske posts sted', () => expect(steder(byg([doed(1, 20, 2), doed(2, 10, 1)]))).toEqual(['1']));
test('#731: tre poster, kun den kanoniske', () => expect(steder(byg([doed(1, 20, 2), doed(2, 30, 2), doed(3, 10, 1)]))).toEqual(['1']));
test('#731: kanonisk uden sted falder tilbage', () => expect(steder(byg([doed(1, 20, 2)]))).toEqual(['2']));
test('#731: kanonisk sted uden punkt giver intet punkt', () => expect(steder(byg([doed(1, 20, 2), doed(2, 10, 3)]))).toEqual([]));
test('#731: flere fakta i den kanoniske post bevares', () => expect(steder(byg([doed(1, 10, 1), doed(2, 10, 2)]))).toEqual(['1', '2']));
```

  Desuden, med samme hjælpere:
  - kanonisk sted af typen `relativ_henvisning` tæller ikke som sted: aliasets sted vises, og den kanoniske række behandles som i dag;
  - anden begivenhedstype hos aliaset røres ikke (kanonisk `død`, alias `fødsel` → begge vises);
  - arv (D1.4): kanonisk begravelse uden dato og alias med dato, samme sted → punktets `aar` og `detalje` er aliasets; ved andet sted → `aar` er `[]`; to aliaser med forskellig dato → `aar` er `[]`;
  - vielse (D1.5): to familier for samme par med `aeldreFamilier` → ét punkt hos begge partnere og ét i `points`; kanonisk vielse uden sted → den ældres vises; uden `aeldreFamilier` → begge som i dag; kanonisk vielse på et sted uden punkt → intet punkt; år og detalje arves kun ved samme sted.
- [ ] **Step 3: Kør** `npm run test -w @daa/core -- buildGeo collapseSameAs`. Forventet: de nye fejler, resten er grønne.
- [ ] **Step 4: Implementér.** Gå `facts` igennem én gang først og saml pr. (kanonisk person, begivenhedstype) og pr. (kanonisk par uden rækkefølge, vielse), om der er et gyldigt sted i en kanonisk række eller familie. Spring derefter de udeladte fakta over. Kanonisk række = `cid(id) === id`. Gyldigt sted afgøres af `stedMap` (navn og type), ikke af `eff`. Arven gælder `aar` (og for vielse `year`) og `detalje`, hver for sig, kun når alle udeladte fakta med samme `sted_id` og en værdi er enige.
- [ ] **Step 5: Send `aeldreFamilier: collapsed.aeldreFamilier`** til `buildGeo` i `model.ts` og `load.ts`. Tilføj en blok i `paritet.test.ts`, der kræver den tekst i begge filer.
- [ ] **Step 6: Fuld kontrol.** Forventet: grønt. Låser en eksisterende test to punkter for samme begivenhed, rettes den kun, hvis den modsiger D1, og det nævnes i rapporten.
- [ ] **Step 7: Commit** `feat(core): kortet viser kun nyeste udgaves sted (#731)`

### Task 2: Forenelige steder og forælderkæden

**Files:**
- Create: `packages/core/src/stedForenelighed.ts`; eksportér fra `index.ts`
- Modify: `packages/core/src/editionFacts.ts` (typerne `StedForFaktum`, `StedRaekke`, funktionen `stedForFaktaFraRaekker`)
- Modify: `web/src/data/public.ts:265-280`, `mobile/src/data/personFakta.ts:62-77`
- Test: `packages/core/src/__tests__/stedForenelighed.test.ts`, `editionFactsSted.test.ts`, `paritet.test.ts`, `web/src/data/__tests__/personDetail.sted.test.ts`, `mobile/src/data/__tests__/personFakta.test.ts`

**Interfaces:**
- Produces:

```ts
// StedForFaktum udvides (alle nye felter valgfri, så eksisterende data virker):
//   faktatype?: string; parentId?: number | null; forfaedre?: number[]; kaedeUkendt?: true
export type ForaeldreRaekke = { id: string | number; parent_id: string | number | null };
export function stederForenelige(a: StedForFaktum, b: StedForFaktum): boolean;
export function navnIndeholder(helhed: string, del: string): boolean; // sammenhængende hele ord, Unicode
export async function medForfaedre(
  kort: StedForFakta,
  hent: (ids: number[]) => Promise<ForaeldreRaekke[] | null>, // null = fejl
): Promise<StedForFakta>;
```

- [ ] **Step 1: Skriv fejlende tests** i `stedForenelighed.test.ts`:
  - `navnIndeholder`: ('Prøveholm Slot','prøveholm') sand; ('Lundø','Lund') falsk; ('Lund','Lund Kirke') falsk; ('Prøveholm (Slot)','Slot') sand; ('Testrup-Nord','Testrup') sand; ('Testrup Gamle Kirke','Testrup Kirke') falsk; ('Lundø Lund','Lund') sand (alle forekomster prøves); tom del falsk.
  - `stederForenelige`: samme `stedId` sand; a i b's `forfaedre` sand, begge veje; navn i navn sand, begge veje; ellers falsk; `kaedeUkendt` på en af dem sand.
  - `medForfaedre`: ét `stedId` pr. type → `hent` kaldes ikke; to forskellige af samme type → `forfaedre` i to led ([sogn, herred]); to forskellige steder af hver sin type → `hent` kaldes ikke; cyklus A→B→A afslutter; højst 5 kald, altså 6 led med `parentId`; nås loftet, bruges de kendte led uden `kaedeUkendt`; `hent` giver null eller kaster → alle får `kaedeUkendt: true` og intet andet ændres.
- [ ] **Step 2: Kør** `npm run test -w @daa/core -- stedForenelighed`. Forventet: FAIL, modulet findes ikke.
- [ ] **Step 3: Implementér modulet.** Ordgrænse: tegnet før og efter fundet må ikke matche `/[\p{L}\p{N}]/u`. Brug ikke `\b`. `parentId` er første led; `hent` får kun id'er, der ikke allerede er slået op. `stedForFaktaFraRaekker` sætter `faktatype` og `parentId`, når rækken har dem.
- [ ] **Step 4: Klienterne.** Begge bruger strengen `id,sted_id,faktatype,place:sted_id(navn,type,parent_id)` og derefter `medForfaedre` med `from('place').select('id,parent_id').in('id', ids)`. Svarfejl → `null`. Den ydre tolerance (`{}` ved fejl i første kald) er uændret. Opdatér #687-blokken i `paritet.test.ts` til den nye streng, tilføj kædeopslaget og kontrollér, at `parent_id` og `faktatype` findes i `schema.sql`.
- [ ] **Step 5: Klienttests** i web og mobil: to steder af samme type giver `forfaedre`; fejl i `place`-kaldet giver stederne med `kaedeUkendt`, ikke `{}`. Select-forventningerne i `personDetail.sted.test.ts:53` og `personFakta.test.ts:158` ændres til den nye streng, og mobilens mock får en gren for `place` (den afviser i dag ukendte tabeller).
- [ ] **Step 6: Fuld kontrol.** Forventet: grønt.
- [ ] **Step 7: Commit** `feat(core): afgør om to steder er forenelige (#731)`

### Task 3: Stednoter, når begge udgaver har en værdi

**Files:**
- Modify: `packages/core/src/editionFacts.ts` (`UdgaveNote`, `KunIUdgave`, `medSted`, `puljer`, `byggUdgaveFakta`)
- Modify: `packages/core/src/faktaVisning.ts` (`udgaveNoteTekst`)
- Modify: `web/src/components/PersonFakta.tsx`, `mobile/src/app/person/[id].tsx` (kun »Kun i …«-linjen)
- Test: `editionFactsSted.test.ts`, `editionFacts.test.ts:953` (kun betingelsen, se Step 5), core-testen for `faktaVisning`, `web/src/components/__tests__/PersonFakta.test.tsx`

**Interfaces:**
- Consumes: `stederForenelige`, `navnIndeholder` (Task 2).
- Produces:

```ts
export type UdgaveNote =
  | { art: 'enig'; udgave: Udgave }
  | { art: 'skriver'; udgave: Udgave; vaerdier: string[]; steder?: (string | null)[] } // steder[i] hører til vaerdier[i]
  | { art: 'sted'; udgave: Udgave; steder: string[]; sammeDato: boolean };
export type KunIUdgave = { udgave: Udgave; faktatype: string; vaerdier: string[]; steder?: (string | null)[] };
export function vaerdierMedSted(vaerdier: string[], steder?: (string | null)[]): string[]; // faktaVisning.ts: »V · X«
```

  `steder` udelades helt, når alle er null, så eksisterende `toEqual`-tests holder.

- [ ] **Step 1: Skriv fejlende tests** med filens hjælpere (`r18`, `r39`, `input`, `linje`; KIRKE og SLOT er uforenelige):

```ts
it('#731: samme dato, modsigende sted → eget sted og stednote', () => {
  const a = r18({ date_raw: '29. juni 1700' }), b = r39({ date_raw: '29 Juni 1700' });
  const l = linje(byggUdgaveFakta(input([a, b], [[a, KIRKE], [b, SLOT]]), '1'), 'begravelse')[0];
  expect(l.sted).toBe('Testrup Kirke');
  expect(l.noter).toEqual([{ art: 'sted', udgave: D39, steder: ['Prøveholm Slot'], sammeDato: true }]);
});
```

  Samme form for hvert af disse tilfælde, med det forventede resultat:
  - valgt 1939 i stedet: sted »Prøveholm Slot«, note fra DAA 2018-20 med »Testrup Kirke«;
  - forenelige steder (fælles forfader i to led; navn i navn; samme sted med forskellig detalje; `kaedeUkendt`) → `enig`, eget sted vises;
  - den ens værdi nævner et af stederne → `enig`;
  - værdien er tekst uden dato → `sammeDato: false`;
  - den anden udgave har to fakta med samme dato, ét foreneligt og ét ikke → `enig`;
  - to forskellige egne steder på linjen → intet `sted` og ingen stednote;
  - redaktørens faktum (uden udgavekilde) er det eneste med sted på linjen → ingen stednote;
  - linjen uden sted, ✓-udgaven med sted → stedet udfyldes (som V2); udgave med anden dato udfylder ikke;
  - anden dato og modsigende sted → `skriver` med `steder: ['Prøveholm Slot']`; foreneligt sted → uden `steder`; stedet står i værdien → uden; usikkert udsagn → uden;
  - bisættelse 12. juli (Slot) i 1939 mod 13. juli (Kirke) → `kunI` med `steder: ['Prøveholm Slot']`;
  - modsigende sted med detalje → `steder: ['Prøveholm Slot (koret)']`;
  - to bisættelser i 1939, hvor kun den ene har samme dato som linjen og et modsigende sted → stednote (N-2);
  - markeret post med andet sted → ingen stednote;
  - `valgt = null` → samme resultat som før ændringen.
- [ ] **Step 2: Tekster.** Test i `faktaVisning`: de tre ordlyde fra Global Constraints ordret; to steder »A; B«; `vaerdierMedSted(['1700','1701'], ['X', null])` giver `['1700 · X','1701']`; navnelinjens »(uden fødenavn)« er uændret.
- [ ] **Step 3: Kør** `npm run test -w @daa/core -- editionFactsSted faktaVisning`. Forventet: de nye fejler.
- [ ] **Step 4: Implementér** D2.1-4, 6 og 7. Stedet sammenlignes efter værdien og kun på de fakta, der giver linjen ✓. Linjernes egne steder beregnes før løkken over de andre udgaver, og stednoterne laves i et trin for sig efter den (Task 4 bygger på trinnet), så en `enig`-note erstattes dér. Et sted, én udgave har udfyldt, er ikke linjens eget og sammenlignes ikke med den næste. `sammeDato = indeholderDato(vaerdi)` fra `relativeDates.ts`. Højst én `sted`-note pr. udgave og linje. Ved `sted`-note kaldes `giverEnig` ikke. `Linje` får et internt felt for de egne fakta (`art === 'egen'`), som fjernes i `offentlig`.
- [ ] **Step 5: Ret de tests, der låser den gamle adfærd** (specens færdigbevis nævner dem: :109, :198 og flerværdi-testen :187) til den nye regel, og nævn dem i commit-teksten. I `editionFacts.test.ts:953` bliver betingelsen `n.art !== 'skriver' ? ens(m.vaerdi) : n.vaerdier.some(ens)`, ellers fejler typecheck. Ingen andre forventninger må ændres.
- [ ] **Step 6: Visning.** Begge apps bruger `vaerdierMedSted(k.vaerdier, k.steder).join('; ')` i »Kun i …«. Noterne vises allerede, fordi kun `enig` skjules. Web-test: noten om stedet står under linjen, og »✓ også« vises ikke. Mobil: en paritetstest kræver `vaerdierMedSted(k.vaerdier, k.steder)` i begge visningsfiler.
- [ ] **Step 7: Fuld kontrol.** Forventet: grønt.
- [ ] **Step 8: Commit** `feat(core): vis når udgaverne er uenige om stedet (#731)`

### Task 4: Udgaver, der kun nævner et sted

**Files:**
- Modify: `packages/core/src/editionFacts.ts` (`faktaRaa`, `puljer`, `linjerFor`, `byggUdgaveFakta`)
- Test: `packages/core/src/__tests__/editionFactsSted.test.ts`

**Interfaces:**
- Consumes: noterne fra Task 3 og `stederForenelige` fra Task 2. Ingen nye offentlige typer.

- [ ] **Step 1: Skriv fejlende tests.** »Dateret« = `date_raw: '3. maj 1700'`; »kun sted« = hverken dato eller tekst:
  - valgt dateret (Kirke), den anden kun sted Kirke → ingen noter og ingen `kunI`;
  - valgt dateret (Kirke), den anden kun sted Slot → `sted`-note med »Prøveholm Slot« og `sammeDato: false`;
  - valgt dateret uden sted, den anden kun sted Slot → linjen får »Prøveholm Slot«, ingen note;
  - valgt kun sted Kirke, den anden dateret (Kirke) → linjens værdi er »Testrup Kirke«; den anden under `kunI` med »3. maj 1700« og `steder: ['Testrup Kirke']`; har den anden intet sted, det samme uden `steder`;
  - valgt kun sted Kirke, den anden dateret (Slot) → `skriver`, `vaerdier: ['3. maj 1700']`, `steder: ['Prøveholm Slot']`;
  - samme som forrige med `kaedeUkendt` → `kunI` med `steder: ['Prøveholm Slot']`, ikke `skriver` (N-4);
  - valgt har to kun-sted-linjer (Kirke, Slot), den anden dateret (Kirke) → datoen står én gang, under `kunI`;
  - den anden har både samme dato med Slot og et kun-sted-faktum med et tredje uforeneligt sted → én `sted`-note med begge steder og `sammeDato: false`; er begge steder ens, nævnes det én gang;
  - en udgave med kun-sted-faktum af en type, en anden har dateret, får en chip (tilsigtet, ellers kan den ikke vælges); `udgaverKunMedStedfakta` rummer den, og standardudgaven er uændret;
  - samme udgave har både en dateret og en kun-sted-række → én linje, og den andens ✓ ødelægges ikke;
  - N-1: valgt har dateret række uden sted og egen kun-sted-række Kirke, den anden samme dato og Slot → linjens sted er »Testrup Kirke« med `sted`-note;
  - N-2: valgt har to linjer (Kirke, Slot), den anden kun sted Kirke → ingen note; den anden kun et tredje, uforeneligt sted → note kun på første linje;
  - rækken med værdi er uden udgave → ingen ekstra linje for den valgte udgaves kun-sted-faktum;
  - begge kun sted, forenelige → `enig`; uforenelige → `skriver` som i dag (M6);
  - kun-sted-død er stadig ikke reference for relative datoer; standardudgaven er uændret; `valgt = null` er uændret.
- [ ] **Step 2: Kør** `npm run test -w @daa/core -- editionFactsSted`. Forventet: de nye fejler.
- [ ] **Step 3: Implementér** D2.5. Faktummet beholdes med flaget `stedSomVaerdi` og et nyt internt flag `udenforSammenligning`, når en anden række har en værdi af typen, og kun når der vises udgaver (`udenUdgaver` er falsk). `puljer` springer flaget over; `linjerFor` laver kun en linje af det, når den valgte udgave og rækker uden udgave ingen værdi har af typen. Stednoterne samles i Task 3's trin; `sammeDato` er kun sand, når alle notens steder kommer fra fakta med ✓-værdi.
- [ ] **Step 4: Ret testen :236** (»har en anden medlemsrække en værdi …«): uændret uden valgt udgave; med valgt kun-sted-udgave gælder ovenstående.
- [ ] **Step 5: Fuld kontrol.** Forventet: grønt.
- [ ] **Step 6: Commit** `feat(core): sammenlign udgaver, der kun nævner et sted (#731)`

### Task 5: e2e, måling, dokumentation og PR

**Files:**
- Modify: `web/e2e/steder-detalje.spec.ts`, `docs/decisions.md`, `docs/changelog.md`
- Create: `docs/reviews/2026-12-19-dobbelte-steder.md`

- [ ] **Step 1: e2e.** Følg mønsteret i `web/e2e/person-facts.spec.ts` (`toUdgaver`, `SAMME_SOM`, `PERSON_9`): to udgaver af samme person, samme dato og to steder med punkt. Det nyeste faktum får detaljen »koret«, for livsrejsens liste vises kun, når et punkt har en detalje (`MapLightbox.tsx:19-22`). Påstå, at faktumlinjen viser det nyeste sted, at noten »har samme dato, men angiver stedet:« står under den, og at livsrejsen kun viser det nyeste sted.
- [ ] **Step 2: Kør** `PLAYWRIGHT_PORT=5293 VITE_SUPABASE_URL=https://e2e.invalid VITE_SUPABASE_ANON_KEY=e2e-dummy npx playwright test` i `web/` og `npm run build -w web`. Forventet: grønt; kendte fejl på main opgøres særskilt med bevis.
- [ ] **Step 3: Mål i prod (læsning, kun afdøde og synlige).** Hent fakta, steder, familier, datoer og `samme_som` som anon med de samme kald som `loadGeo` til jobbets midlertidige mappe, og kør main's og grenens `collapseSameAs` + `buildGeo` på samme udtræk. Tæl på forhånd i SQL, hvor mange punkter der udelades for personbegivenheder og vielser, og sammenlign med forskellen i `geo.points`. Skriv kun antal og stednavne ud; udtrækket slettes bagefter. Afviger tallene, findes årsagen før PR.
- [ ] **Step 4: Liste over dobbelte steder** til projektejeren: de uforenelige par fra målingen med id, navn, antal fakta og forslag til, hvilket der beholdes. Kun stednavne, ingen personnavne.
- [ ] **Step 5: Dokumentation.** Beslutning B1 og B2 i `decisions.md` med dato 2026-12-19, og et indlæg i `changelog.md`.
- [ ] **Step 6: Commit** `docs: kortet følger nyeste udgaves sted (#731)`
- [ ] **Step 7: Opus-slutkontrol af hele grenen,** derefter push og draft-PR med titlen `[MERGE IKKE – afventer stikprøve i preview] feat: uenighed om sted mellem udgaver (#731)`, skabelonen udfyldt, »mobil: følger med her« og e2e-resultatet.
- [ ] **Step 8: Stikprøve i preview:** `/person/819` (Frederiksberg, note om Etelsen, ét dødssted i livsrejsen), `/person/320`, `/person/414`, `/person/237`, `/person/287`.
