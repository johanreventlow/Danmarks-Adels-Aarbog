# Opgaver til Claude Code i skyen (2026-12-21)

Tre issues uden for 7b, valgt af projektejeren 20/12, som kan bygges uden prod, uden `~/.private`, uden de lokale
arbejdsmapper (`work*/`) og uden iPhone. 7b's opgaver står i `docs/superpowers/plans/7b-l1b/pr4-handoff.md`.

Læs CLAUDE.md først. Én gren og én draft-PR pr. issue; `/ship-issue <nr>` kan bruges, hvis skill'en virker i skyen.

## Fælles regler, som ikke står i CLAUDE.md

- **Codex findes ikke i skyen.** Review med Opus (effort high) pr. opgave og Fable på hele grenen; skriv i PR'en, at
  Codex-reviewet mangler.
- **Prod-DDL kører projektejeren selv på sin Mac** efter grøn CI og en generalprøve på en prod-kopi. En PR med DDL får
  `[MERGE IKKE – prod-DDL først]` forrest i titel og beskrivelse: Vercel deployer main ca. 3 min efter merge, og web
  må ikke kalde funktioner, prod ikke har.
- **Prod tager navngivne blokke:** ny DDL er en navngiven, idempotent blok sidst i `db-migrations.sql` med samme krop
  som i `schema.sql`, en verify-enhed i `db-verify.sql` og en opgraderingstest, der starter fra prods SQL-commit.
  Prods DB-stand er main efter PR #732 (`a76db943`; senere main-commits har ikke rørt DB-filerne pr. 20/12 — tjek
  `git log a76db943..origin/main -- schema.sql db-*.sql` og `docs/database-current-state.md` §100 før du vælger base).
  Deploy kun blokken, aldrig hele `db-rls.sql` (låser læserne).
- **Ny `red_*`-funktion skal på TRE lister:** `db-rls.sql`, `db-verify.sql` og ACL-blokken i `db-migrations.sql`.
- **En signaturændring kræver en opgraderingstest** (CI bygger ellers kun fra frisk schema og fanger det ikke).
- **Kør hele CI-jobbet lokalt**, ikke kun egne tests, hvis sandkassen kan (PostgreSQL 17). Ellers er CI prøven: push
  samlet, når PR'en er færdig (Actions-minutterne er begrænsede).
- **Eksempeldata i tests og docs er opdigtede**; brug aldrig navne eller datoer fra databasen.
- **Én sletteknap, systemet vælger:** UI'et siger, om historik gemmes, og hvordan man får det andet udfald.
- Ret aldrig en tests forventning for at få den grøn uden en kodeændring, der begrunder det.

## 1. #746 — Redaktør: slet ubrugt sted (DB + web)

Issue-teksten har forslag og tjekliste. Gren fx `feat/746-slet-sted`.

- Ny `red_slet_sted(p_id bigint)`: sletter kun et sted uden henvisninger i `private.place_henvisninger`; ellers
  `PLACE_HAR_HENVISNINGER` med listen (mønster: `red_sammenlaeg_sted` i `schema.sql`, fejlkoderne omkring linje 4231).
  Samme låse som søskendefunktionerne, `private.steder_isolation_vagt` og `PLACE_7B_LAAST`.
- **Efter 7b L1b (§100):** steder, som en import har skrevet, kan være låst for kortredaktøren i 14 dage
  (`private.kortred_7b_aaben`). Sørg for, at `red_slet_sted` respekterer det på samme måde som de andre steder-writere.
- **Ny tabel eller afledt kolonne efter 7b L0** kræver klassifikation (CLAUDE.md, Faldgruber). Opgaven bør ikke give
  nogen; gør den, så følg reglen.
- Fortryd: ét ændringssæt (operation `steder`), som `red_fortryd_change_set` genskaber med navneformer.
- Web: knap i kortredaktøren, kun når stedet er ubrugt; vitest. `mobil:` følger i #664.
- Oprydningen af de ca. 63 ubrugte steder sker først efter deploy og kræver måling i prod: ikke en del af PR'en.

## 2. #694 — Fortryd: D-9-kontrollen vokser kvadratisk (SQL)

Lav prioritet; issue-teksten beskriver årsag og rettelse.

- **Mål først**, hvor stor en del af de ca. 6,4 s ved 3000 note-hændelser D-9 står for (opdigtede hændelser i en
  lokal base). Kan sandkassen ikke køre PostgreSQL, så skriv målingen som et testscript og sig det i PR'en.
- Rettelsen følger commit `8dd12123` (»lineær opsamling i fortryds stedkontrol«): kandidaterne samles med
  `jsonb_object_agg`, før-rækkerne læses mængdevis. Adfærden må ikke ændres, kun tiden.
- `red_fortryd_change_set` og dens hjælpere er ændret af mange prod-blokke, senest 7b L1b. Tag den nyeste krop fra
  `schema.sql`, og kontrollér med opgraderingstesten, at ingen tidligere blok genopstår.
- Ny DB-blok og prod-DDL hos projektejeren (se fælles regler).

## 3. #537 — Ingiftes navn: resterne (app-kode + værktøj; data kræver projektejeren)

Visningen (variant B) er merget i #539. Tilbage:

- **Små rester fra #539 (kan laves helt i skyen):** forældet kommentar i `packages/core/src/statuslinje.ts`
  (omkring `foedtISlaegten`, linje ~20) og en mobiltest af `FaktaListe` med »Fornavne«/»Fødenavn«.
- **Udfyldning af fødenavne (kun værktøjet i skyen):** issuet beskriver regel, stikprøve og klik-ark (projektejerens
  valg 2/12). Byg reglen som et rent Python- eller TypeScript-modul med tests på opdigtede navne (partikel inde i
  navnet → efternavn fra første partikel; to ord hvor sidste ord aldrig er et fornavn → sidste ord; resten til
  klik-arket) og et klik-ark, der ikke indeholder data, før projektejeren selv kører det lokalt mod en prod-kopi.
  Selve kørslen, stikprøven og prod-scriptet (mønster `docs/runbooks/2026-11-28-titel-ud-af-navn.sql`,
  `red_upsert_fakta`, kildefritekst »udskilt af bogens navn«) sker på projektejerens Mac. 19 af personerne er
  levende: deres navne må ikke sendes til en model (invariant 8), så klik-arket afgøres af projektejeren.
- Følg #539's afgørelser; sæt en decisions-linje, hvis reglen ændres.
