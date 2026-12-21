# Publiceringsgatens opslag gøres billige (#422, vej 1 af 3)

**Status:** design, godkendt retning 2026-11-30 (projektejeren valgte vej 3: vej 1 først, mål, vej 2 kun hvis tallene
kræver det). Issue: #422 (målingen står i kommentaren 30/11).

## Hvorfor

Gæster mister biografier og hændelser uden at se en fejl. Målt i prod 30/11 (sidste 24 timer, `edge_logs` koblet til
`postgres_logs`): 70 kald ramte gæsteloftet på 3 s (`57014`), 50 på `public_person_bio_source_versions_v2` og 20 på
`public_haendelse_feed`. Hændelsesfeedet fejler i 22 % af forsidefunktionens kald og 42 % af browserkaldene.

Begge læsere betaler publiceringsgaten `public.person_daa_narrative_publication_allowed(narrative_id)` pr. narrativ,
og gaten er også RLS-politikken på `public.narrative` for `anon` og `authenticated` (`db-rls.sql`, `anon_read` og
`auth_read`). Gaten koster ca. 5,9 ms pr. narrativ; heraf går ca. 5,4 ms til
`private.narrative_publication_state(...)`, som genopbygger publiceringstilstanden (målt: 1.094 publicerede
narrativer, 6,5 s for gaten, 5,9 s for tilstanden alene). Sha256 og `EXCEPTION`-blokken er småting.

Tilstanden slår op i fire `*_current`-views. To af dem er dyre, fordi de er bygget med `DISTINCT ON` over hele
beslutningstabellen, og et filter på posten når ikke ned i den del:

| Opslag i `narrative_publication_state` for én post | Målt | Plan |
|---|---|---|
| `private.source_record_anchor_current` (filter `source_record_id`) | ~2 ms kold, indeks | indeksscan; filteret skubbes ned (kolonnen er i `DISTINCT ON`-nøglen) |
| `private.source_record_placement_current` (filter `source_record_id`) | ~1 ms | Sort + Unique over alle 1.110 beslutninger |
| `private.source_persona_placement_current` ⋈ `source_record_placement_current` | 2-11 ms | to fulde sorteringer + løkke over 1.106 rækker |
| `private.source_record_revision_current` (filter `predecessor OR successor`) | <0,1 ms | BitmapOr på to indekser |
| `private.narrative_record_labels(record_id)` (læser anchor-viewet igen og kalder `narrative_record_wanted_labels_ex`, schema.sql ~16417) | ikke målt | — |

Vej 1 rører kun de to placement-views. Anchor-opslaget og etiket-stien bliver tilbage, så gaten ender sandsynligvis
over 1 ms pr. narrativ (builder-check 30/11: skøn 2-3 ms; ikke målt).

Tidligere besluttet: biografilæserens optimering blev udskudt »til før projektets afslutning« (decisions 2026-11-10).
Køreplanen har intet aktivt programmål (status.md 2026-11-22). Ændringen rører ikke kædens led eller semantik, kun hvor
hurtigt den læses, og opretter ingen ny editionsnavngiven overflade.

## Mål

- Gatens pris pr. narrativ falder markant (måltal nedenfor), uden at nogen læser, gate eller writer ændrer svar.
- Færre afbrudte gæstekald på biografier og hændelser.

## Ikke-mål

- Ingen forudberegnet gate-tabel her. Det er vej 2 og kun en betinget fortsættelse (afsnit »Vej 2«).
- Ingen ændring af `narrative_publication_state`, gaten, RLS eller klienterne.
- Ingen ændring af forsidens CDN-cache (`web/api/forside-data.ts`).

## Anti-mål (ville være en fiasko, selv om det er hurtigere)

- En view-række, der afviger fra i dag (en anden beslutningsversion, en manglende eller ekstra placement). Det ville
  ændre publiceringstilstandens fingeraftryk og skjule eller vise biografier forkert.
- At gatens integritetskontrol svækkes (den skal fortsat genberegne og sammenligne ved hver læsning).
- At en anden bruger af views'ene (fuld scanning i fx koordinat- og medlemskabsfunktionerne) bliver mærkbart
  langsommere.

## Tilgange (overvejet)

1. **Billige opslag (valgt som første skridt).** De to placement-views omskrives fra `DISTINCT ON` til `JOIN LATERAL …
   ORDER BY version DESC LIMIT 1`. Beslutningstabellerne har allerede `UNIQUE (placement_id, version)`
   (`source_record_placement_decision_placement_id_version_key`, `source_persona_placement_decision_placement_id_version_key`),
   så den nyeste række er entydig, og opslaget kan bruge indekset baglæns. Samme svar, ingen ny tabel, intet at holde
   synkront, og gatens kontrol er uændret. Gevinst ukendt før prøven (gæt: 5 → 1-2 ms pr. narrativ, ikke målt).
2. **Forudberegnet gate-tabel.** Næsten 0 ms pr. narrativ, men tilstanden afhænger af ca. 12 tabeller (poster, kilder,
   personer, ankre, forekomster, renditioner, placements, persona-placements, identiteter, revisioner, etiketter,
   bindinger), og en glemt skrivevej kan vise en tekst, der burde være skjult. Gaten ville ikke længere fange en
   ændring uden om skrivevejene (direkte SQL, gendannet backup) ved læsningen.
3. **1 først, mål, 2 kun hvis nødvendigt** — projektejerens valg 2026-11-30.

## Design (vej 1)

### Ændringen

To views, samme kolonner i samme rækkefølge, samme `security_invoker=true`:

```sql
CREATE OR REPLACE VIEW private.source_record_placement_current
WITH (security_invoker=true) AS
SELECT placement.*,decision.version,decision.decision_status,decision.evidence,
       decision.decision_origin,decision.decided_by,decision.decided_by_name,decision.decided_at
  FROM private.source_record_placement placement
  JOIN LATERAL (
    SELECT d.version,d.decision_status,d.evidence,d.decision_origin,d.decided_by,d.decided_by_name,d.decided_at
      FROM private.source_record_placement_decision d
     WHERE d.placement_id=placement.id
     ORDER BY d.version DESC
     LIMIT 1
  ) decision ON true;
```

`private.source_persona_placement_current` tilsvarende over `source_persona_placement` /
`source_persona_placement_decision`.

**Hvorfor samme svar:** `DISTINCT ON (placement_id) … ORDER BY placement_id,version DESC` vælger pr. placement rækken
med højeste version; `placement_id` og `version` er `NOT NULL`, `UNIQUE (placement_id, version)` gør den entydig
(schema.sql ~2275-2297), og `LATERAL … ORDER BY version DESC LIMIT 1` vælger den samme. Publiceringstilstandens
`jsonb_agg` sorterer entydigt (`entry.sort_order,placement.id` og identiteterne til og med `persona_placement_id`,
schema.sql ~16576-16621), så en anden fysisk rækkefølge ændrer hverken arrays eller sha256 (Codex 30/11).

**Kendt undtagelse (uden for scope):** `red_source_persona_detail` (schema.sql ~12630) bygger sit `placements`-array
med `jsonb_agg` **uden** `ORDER BY`. Rækkefølgen var heller ikke garanteret før; en ny plan kan ændre den for en
persona med flere accepterede placements. Det berører kun redaktørens visning, ikke publiceringen. *(Min vurdering:
dokumenteres her og som punkt i #424; ingen ændring af funktionen i denne leverance.)* Det indre `JOIN` blev til `JOIN LATERAL … ON true`: en placement uden beslutning falder ud i begge
(LATERAL uden række giver ingen række ved `JOIN`). Backfill-vagten `$placement_backfill_verify$` kræver i øvrigt
version 1 for hver placement.

**`CREATE OR REPLACE VIEW`** kræver samme kolonnenavne og -typer i samme rækkefølge. `placement.*` udvides ved
oprettelsen; kolonnelisten skal derfor sammenlignes før/efter (se Bevis).

### Hvor det skal stå

- `schema.sql` (source of truth): de to `CREATE VIEW` ved linje ~2301 og ~2311 får den nye krop.
- `db-migrations.sql`: en ny navngiven, idempotent blok (fx `publiceringsgate-opslag`) med `CREATE OR REPLACE VIEW`
  for begge, placeret efter den sidst tilføjede blok på main. Den ældre `CREATE OR REPLACE VIEW` ved linje ~6981
  bliver stående (historisk forløb); blokken nederst giver den endelige krop.
- `db-verify.sql`: en ny verify-enhed (se Bevis), så semantikken er bevogtet fremover.
- Ingen ændring af `db-rls.sql` (views'ene er `private` og har ingen grants til klienter).

### Bevis

**Merge-krav** er punkt 1-4 (samme svar, samme kolonner, upgrade-test grøn) og punkt 5's stopregel: ingen af de målte
kald må blive langsommere ud over den almindelige variation mellem de tre gentagelser, og gaten pr. narrativ skal være
målbart lavere end 5,9 ms. Måltallene i punkt 5 (fx ≤ 2 ms) er **ikke** merge-krav; de er grundlaget for
beslutningen om vej 2 (afsnit »Vej 2«). *(Afgjort ud fra projektejerens valg af vej 3 2026-11-30: vej 1 sættes i
drift, derefter måles.)*

1. **Ækvivalens (verify-enhed i `db-verify.sql`):** for begge views er rækkemængden identisk med en reference-forespørgsel
   skrevet med den gamle `DISTINCT ON`-form — `EXCEPT ALL` begge veje giver 0 rækker (`ALL`, så også en gentaget
   identisk række fanges). Kører i CI på frisk schema med
   fixtures, der har en placement med flere beslutningsversioner (fx 1 `proposed`, 2 `accepted`, 3 `superseded`) og
   en placement med kun version 1.
2. **Kolonneliste:** `pg_attribute` for begge views før og efter er ens (navn, type, rækkefølge); `reloptions`
   rummer stadig `security_invoker=true`.
3. **Gatens svar uændret på en prod-kopi:** for alle narrativer er `person_daa_narrative_publication_allowed(id)`
   ens før og efter, og `narrative_publication_state(...)` giver byte-ens jsonb (sammenlign sha256 af `::text`
   sorteret pr. narrativ; bemærk memory »rækketekst-hash afhænger af locale« — sammenlign på samme maskine).
4. **Upgrade-test fra prods commit:** byg fra den commit, prod svarer til, når blokken deployes (i dag `303025a1`,
   men godsernes fase 2 lægger en blok før; se Prod), kør blokken, og kør db-verify.
5. **Måling (samme metode som 30/11, skrivebeskyttet som `anon`, ny forbindelse pr. måling, 3 gentagelser):**
   - gaten pr. narrativ (de 1.094 publicerede): mål ≤ 2 ms (fra 5,9);
   - `public_person_bio_source_versions_v2` med alle synlige personer: fra 7,7 s;
   - én bid à 50 personer med narrativ: fra 0,7-1,2 s;
   - `public_haendelse_feed` første side;
   - `public_person_source_coordinates_samlet` og `public_person_facts` må ikke blive langsommere (fra 0,35-0,40 s);
   - de interne brugere, der gennemløber hele viewet, må heller ikke: mindst `private.placement_membership_set(source_id)`
     (medlemskabs-preview og promotion, schema.sql ~3001) og headerkontrollen (schema.sql ~2609) for begge DAA-kilder,
     samt `red_source_persona_detail` for en persona med flere placements. Byggeren laver en dækningsliste over alle
     direkte brugere af de to views (grep i schema.sql) og måler de tunge.
   Gaten måles som ét kald over hele det faste narrativsæt i samme session (ikke enkeltopslag på viewet; dem kun som
   diagnostik). Først på en lokal prod-kopi (før merge), derefter i prod efter DDL.
6. **Efter en uge i prod:** antal `57014` på de to RPC'er i `edge_logs` sammenlignet med 70/24 t.

### Hvad rammer prod

- **DDL:** to `CREATE OR REPLACE VIEW` i `private`. Ingen data ændres, ingen grants, ingen RLS. Kun grenens blok
  køres, aldrig hele `db-rls.sql` (memory »hele db-rls i deploy låser læsere«).
- **Låse:** `CREATE OR REPLACE VIEW` tager `ACCESS EXCLUSIVE` på viewet og holder den til transaktionens slutning. En
  igangværende læsetransaktion kan forsinke DDL'en, og mens den venter, køer nye læsere bag den. Derfor: begge views i
  **én** transaktion med `SET LOCAL lock_timeout = '2s'` og `SET LOCAL statement_timeout` sat før første
  `CREATE OR REPLACE`, og straks `COMMIT`. Ved timeout rulles hele forsøget tilbage, og det prøves igen senere.
  Ventetiden er belastningsafhængig, ikke »sekunder« per definition (Codex 30/11).
- **Forhåndstjek:** før blokken sammenlignes begge views' kolonneliste i prod (`pg_attribute`: navn, type, rækkefølge)
  med den forventede (målt 30/11: tabellens kolonner + 7 beslutningskolonner). Afviger den, stoppes ceremonien. Et
  ændret kolonnesæt ville give en DDL-fejl, ikke en tavs ændring, men tjekket gør fejlen forudsigelig.
- **Rækkefølge:** prod-DDL før merge (memory »merge før prod-DDL lægger siden ned« gælder mindre her, fordi
  klienterne ikke ændres, men proceduren følges). Godsernes fase 2 (`feat/471-godser-fase2`, anden session) lægger
  også en blok i `db-migrations.sql`. Den, der merges sidst, placerer sin blok efter den andens og kører upgrade-testen
  fra prods dengang aktuelle commit (memory »parallel DB-ændring ugyldiggør generalprøve«).
- **Skrivevej:** via projektejerens shell med `--jeg-mener-det`-wrapper (memory »prod-skrivning via brugerens shell«),
  med `get_advisors` bagefter.

### Fortrydelse

Fortryd-SQL er de to gamle `CREATE OR REPLACE VIEW` med `DISTINCT ON` (præcis som i `db-migrations.sql` ~6981-6993).
Ingen data at gendanne. Prøves lokalt: blok → fortryd → db-verify grøn.

### Mobil

Ikke relevant: ingen klientændring. Web og mobil kalder de samme RPC'er og får de samme svar.

## Vej 2 (betinget fortsættelse, ikke en del af denne leverance)

Tages kun op, hvis målingen efter vej 1 viser én af: gaten > 2 ms pr. narrativ, biografikaldet med alle personer
> 3 s, eller fortsatte `57014` på biografier/hændelser efter en uge.

**Før vej 2 (min anbefaling, ikke besluttet):** se først på de resterende opslag i tilstanden (anchor-viewet og
`narrative_record_labels`) som en ny, lille leverance i samme ånd som vej 1 — samme svar, intet at holde synkront.
Først hvis heller ikke det er nok, skrives en egen spec for en forudberegnet gate med disse krav:

- Live-delen bevares i læsningen: narrativ findes, ikke `privat`, `entitet_offentlig(person)` (GDPR, invariant 8).
- Den dyre integritetsdel caches pr. narrativ og opdateres i samme transaktion af alle skriveveje, der ændrer
  tilstandens ca. 12 kildetabeller.
- En manglende eller ugyldig cache-række falder altid tilbage til den fulde live-gate (fail-closed).
- En verify-enhed og et tjek efter hver ceremoni sammenligner hele cachen med den live gate; afvigelse er en fejl.
- Kræver beslutning i `docs/decisions.md` (ny permanent mekanisme).

## Overladt til den, der bygger

- Vej 1 omfatter **kun** de to placement-views. Viser den lokale måling, at gaten stadig er høj, merges vej 1
  alligevel (hvis merge-kravene holder), og fundet meldes tilbage — andre opslag omskrives ikke i samme leverance.
- Stopreglens »almindelige variation«: forskellen skal ligge uden for spændet mellem de tre gentagelser.

- Bloknavn, verify-enhedens navn og fixtures' detaljer.
- Om ækvivalens-referencen skrives som CTE i verify-enheden eller som hjælpefunktion (ikke en ny public-funktion).
- Hvordan prod-kopien til bevis 3 og 5 skaffes (lokal restore efter gældende procedure; dumps rummer levende
  persondata og bor i `~/.private`, aldrig i repoet).
