# Slægtens og linjernes våben — indstilles ét sted, i redaktionen

> Projektejeren (PE) 7/12: slægtens våben og linjernes våben skal indstilles ét sted, ikke afhænge af rækkefølge.
> Markering: **(PE)** = projektejerens afgørelse, **(D)** = mit valg, som PE kan rette.

## Hvorfor

Siden gætter i dag, hvilket våben der er slægtens:

- Web's forside og de små brune mærker (slægtsbjælke, HomeView-register, PersonSide) er faste filer i koden
  (`web/src/data/nav.ts`, `web/public/vaaben/reventlow-krone*.png`, #654).
- Mobilens slægtsside og Hjem er faste filer i appen (`mobile/src/data/slaegter.ts`, `mobile/assets/vaaben/`, #657).
- »Våben«-siden på web (`web/src/components/ArmsView.tsx`, `main = arms[0]`) og mobil (`mobile/src/data/vaaben.ts`,
  `hoved = alle[0]`) tager databasens **første** `coat_of_arms` i id-orden. Det er den lensgrevelige linjes våben
  (lineage 4, kode IV, præsens-linje I) — ikke slægtens.

Linjerne har allerede en eksplicit kobling: `relation lineage(4,5) →[vaaben]→ coat_of_arms(1,2)` (runbook
`docs/superpowers/plans/2026-07-24-praesensliste-vaaben-data-runbook.md`; vocab i `db-migrations.sql`). Slægten findes
i prod (`slaegt` id 1, slug `reventlow`, 7 linjer), men har ingen kobling. Det mangler.

## Afgørelser

1. **(PE)** Indstillingen ligger i redaktionen (data), ikke i koden.
2. **(PE)** Alt følger den: Våben-siden, slægtens forside og de små brune mærker, web og mobil. Filerne i koden udgår.
3. **(PE)** Tilgang A: koblinger i den generiske relation (invariant 2).
4. **(PE)** Et våben **må deles**: samme våben kan være slægtens og en eller flere linjers.
5. **(PE)** Slægtens nye våbenpost oprettes **uden blasonering og note** for nu; ingen writer til våbentekster.

### Fravalgte tilgange

- **Felt på slægt og linje** (`slaegt.coat_of_arms_id`, `lineage.coat_of_arms_id`): enklest at læse og håndhæver ét
  pr. ejer af sig selv, men bryder invariant 2, og linjernes våben ville ligge to steder.
- **Én indstilling i koden** (`packages/core`): ingen databaseændring, men et skift kræver en PR og kan ikke ske fra
  redaktionen (fravalgt af PE).
- **Brunt mærke lavet automatisk** (CSS-filter): kan ikke på mobil, og ligner ikke den håndtegnede sepia.

## Mål

- Slægtens og hver linjes våben bestemmes af en eksplicit kobling; højst ét pr. slægt og pr. linje.
- Redaktøren skifter det i web-redaktionen; web og mobil viser det samme.
- Intet valg af våben afhænger af id-orden.
- Et våben kan have et farvebillede og et valgfrit mærke (brunt). Mærket er et flag `{"maerke":true}` på billedets
  `afbildet`-kobling til våbnet, som portrætvalgets `primaer`. Mangler mærket, vises farvebilledet.

## Ikke-mål

- Oprette eller slette våbenposter fra UI'et (ingen `red_*` opretter `coat_of_arms` i dag).
- Rette blasonering og note fra UI'et (afgørelse 5).
- Mobil-redaktion af koblingen (følger i issue).
- Flere slægter i UI'et. Datamodellen kan det; UI'et må ikke låse sig til Reventlow.

## Anti-mål

- At et linjevåben igen vises som slægtens.
- Fordi deling er tilladt (afgørelse 4), håndteres »kronevåbnet koblet til en linje ved et uheld« som en advarsel i
  redaktionen, ikke som en databaseregel.

## Design

### Data (PR 1, prod-DDL som navngiven blok)

- **(D)** Mærket er flaget `kvalifikator.maerke` på `afbildet`-relationen media → coat_of_arms — samme mønster som
  portrætvalget (`kvalifikator.primaer`, `red_saet_portraet`). Ingen ny rolle: billedet har kun én kobling til våbnet,
  og læserne, der allerede henter `kvalifikator`, får mærket med.
- **Højst én `vaaben` pr. ejer** (`subjekt_type IN ('slaegt','lineage') AND rolle='vaaben'`) og **højst ét mærke
  pr. våben** (`subjekt_type='media' AND objekt_type='coat_of_arms' AND rolle='afbildet' AND kvalifikator ? 'maerke'`) som `DEFERRABLE INITIALLY DEFERRED` exclusion constraints — samme mønster som
  `relation_hoejst_et_primaert_portraet`. **(D)** Et partielt unikt indeks ville bryde `red_fortryd_change_set`, der
  genskaber rækker én ad gangen.
- `red_saet_vaaben(p_ejer_type text, p_ejer_id bigint, p_vaaben_id bigint)`: `p_ejer_type ∈ {slaegt, lineage}`,
  `NULL` = fjern. Erstatter ejerens `vaaben`-relation i ét change_set.
- `red_saet_vaabenmaerke(p_vaaben_id bigint, p_media_id bigint)`: `NULL` = fjern. Rydder flaget på våbnets øvrige
  billeder og sætter det på mediets `afbildet`-kobling; mediet skal allerede være koblet (upload via `red_upload_media`
  laver koblingen).
- Begge efter `red_saet_portraet`-mønstret: SECURITY DEFINER, redaktion-vagt, `begin_change_set`, og de tre lister
  (`db-rls.sql`, `db-verify.sql`, ACL-blokken i `db-migrations.sql`). Ingen anon-grant, ingen ny tabel eller kolonne.
  RLS er uændret: anon læser relationen, når begge ender er offentlige (`entitet_offentlig`).
- Mål `change_event`-snapshots, før de nye constraints valideres, så fortryd ikke kan genskabe en ulovlig tilstand.
- **(D)** Datablok: opret slægtens `coat_of_arms`-post (blasonering og note NULL) og kobl `slaegt(slug reventlow)
  →[vaaben]→` den. Billederne uploades bagefter af PE i redaktionen.

### Fælles udvælgelse (`packages/core`)

En ren funktion, brugt af begge apps og præsenslisterne:

```ts
vaabenOversigt({ vaaben, relationer, medier, linjer, slaegtId }) => {
  slaegt: VaabenVisning | null;
  linjer: { linje; vaaben: VaabenVisning }[];
  oevrige: VaabenVisning[];
}
type VaabenVisning = { vaaben; farve; maerke };
```

- `farve` er det `afbildet`-billede, der ikke er mærket. **(D)**
- `maerke` falder tilbage til `farve`.
- Et delt våben må stå både som slægtens og under linjer.
- `oevrige` er våben uden ejer.
- Mærker vises aldrig i »Øvrige gengivelser« eller bogens galleri. **(D)**

### Redaktion (web, PR 2)

- Våben-sektionen (`web/src/Redaktion.tsx`, nøgle `arms`) får pr. våben et felt **»Våben for:«** med afkrydsning af
  slægten og hver linje → `red_saet_vaaben`.
- Linjerne står med `lineage.navn` og `kode`, aldrig præsens-numre. **(D)** De koblede linjer er kode IV og V; under
  `kode` er »Linje I« den uddøde holstenske linje.
- Har ejeren allerede et andet våben, vises »Erstatter <linjens navn>s nuværende våben« før gem.
- Krydses både slægten og en linje af på samme våben, vises »Samme våben vises som slægtens og linjens«.
- Hvert billede på et våben får **»Brug som mærke«** → `red_saet_vaabenmaerke`. Mærket vises med en etiket.

### Læsere (web og mobil, PR 3)

- **Web:** hent `coat_of_arms` + `vaaben`-relationer + media (`afbildet`, med `kvalifikator.maerke`) én gang pr. session. Slægtens id slås
  op fra `slaegt` via slug (ingen hardkodet 1). **(D)** `AboutView`, `SlaegtsMaerke` (bjælke, HomeView, PersonSide) og
  `ArmsView` bruger `vaabenOversigt`. Monogrammet vises, mens der hentes, og ved fejl. `nav.ts` mister `vaaben`, og
  `web/public/vaaben/` fjernes.
- **Mobil:** `load.ts`/`buildAux` henter det samme. Slægtssiden, Hjem og `vaaben.tsx` bruger `vaabenOversigt`.
  `mobile/assets/vaaben/` og `slaegter.ts.vaaben` fjernes.
- **Våben-siden (begge):** slægtens våben øverst → »Linjernes våben« med linjens navn → »Øvrige gengivelser« → bogens
  galleri.
- `presensLinjer.ts` (web og mobil) bruger samme farve-valg, så mærket aldrig vises der. **(D)**
- Paritetstesten (`packages/core/src/__tests__/paritet.test.ts`) dækker de nye kald.
- Feedets våbenkort (`packages/feed/src/pool.ts`) er uændret; det valgte aldrig det første våben.

## Rækkefølge

1. **PR 1 (DB):** lokal migrationssti og opgraderingstest fra prods commit → prod-ceremoni efter PE's ja → merge.
2. **PR 2 (redaktion):** merges, når PR 1 er i prod.
3. **PE i redaktionen:** upload farvebillede og mærke på slægtens våben, markér mærket.
4. **PR 3 (læsere):** merges først, når trin 3 er gjort (ellers viser siden monogrammet).

## Verifikation

- **DB:** `db-verify.sql`-asserts for begge writere: ikke-redaktør afvises; højst én pr. ejer og pr. mærke; fortryd
  genskaber den forrige kobling. Anon kan læse slaegt→vaaben (0 levende lækket). `get_advisors` efter prod-DDL.
- **Core:** tests for `vaabenOversigt`: ingen slægtskobling → `slaegt: null` (aldrig det første våben); mærke-fallback;
  delt våben i begge lister; mærket ude af øvrige og galleri.
- **Web:** vitest for ArmsView, AboutView, SlaegtsMaerke og presensLinjer med koblings-fixtures; e2e lokalt
  (9 kendte fejl på main 7/12).
- **Mobil:** jest og `tsc --noEmit`.
- **Manuelt** i Vercel-preview efter trin 3: forside, personside og Våben-side viser kronevåbnet; linje IV og V står
  under »Linjernes våben«.
