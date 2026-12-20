# red_opret_foraeldrefamilie Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Redaktionen kan oprette en forældrefamilie med netop én kendt forælder, i et ændringssæt der kan fortrydes.

**Architecture:** Én ny `SECURITY DEFINER`-funktion i samme mønster som `red_opret_union` (`schema.sql` ~l.10925). Den kommer i `schema.sql` og som navngiven blok sidst i `db-migrations.sql`. Funktionen står på de tre adgangslister, i det genererede låseinventar og i en verify-enhed. Ingen klientkode.

**Tech Stack:** PostgreSQL/plpgsql, Supabase, repoets lokale CI-kørsel (`tools/ci-lokalt/ci_lokalt.py`).

**Spec:** `docs/superpowers/specs/2026-12-20-red-opret-foraeldrefamilie-design.md`

## Global Constraints
- Signatur præcis: `public.red_opret_foraeldrefamilie(p_foraelder bigint) RETURNS bigint`, `LANGUAGE plpgsql SECURITY DEFINER SET search_path=public`.
- Fejltekster præcis: `'Kun redaktion'`, `'Person % findes ikke'`.
- Ændringssæt: `begin_change_set('red_opret_foraeldrefamilie', format('Oprettede forældrefamilie med %s som eneste kendte forælder', p_foraelder), 'person', p_foraelder)`.
- Rækkefølgen er som i `red_opret_union`: rolletjek → `begin_change_set` → eksistenstjek → `INSERT INTO family(type) VALUES ('union')` → `INSERT INTO family_member(family_id, person_id, rolle, ordinal, konfidens) VALUES (v_fam, p_foraelder, 'partner', NULL, NULL)` → `RETURN v_fam`.
- EXECUTE kun til `authenticated`, aldrig anon. Ingen ny anon-grant.
- Eksempeldata i tests er opdigtede navne. Repoet er offentligt.
- Rør ikke `red_opret_union`, `red_tilfoej_partner`, `red_tilfoej_foraeldre_paastand`.
- Ingen Claude-attribution i commits.

## Review Focus
1. **Ikke-redaktør (anon, authenticated uden redaktionsrolle):** skal afvises med `Kun redaktion`, og der må ikke være skrevet noget (ingen family-række).
2. **Ukendt person-id:** skal give `Person % findes ikke`, og der må ikke være skrevet noget.
3. **Barn koblet til familien med én forælder:** `red_tilfoej_foraeldre_paastand` + `red_vaelg_foraeldre` skal virke, og barnet får én `barn`-række i familien.
4. **Fortryd af sættet:** `red_fortryd_change_set(<sæt>)` skal fjerne family og family_member igen (0 tilbage).
5. **Partnerloftet:** `red_tilfoej_partner` på den nye familie skal give 2 partnere. Et tredje kald skal afvises af den eksisterende regel.

---

### Task 1: Funktionen, listerne, inventaret og verify-enheden

**Files:**
- Modify: `schema.sql`, med funktionen lige efter `red_opret_union` (~l.10925–10940).
- Modify: `db-migrations.sql`, med en ny blok sidst i filen: `-- BEGIN red-opret-foraeldrefamilie` … `-- END red-opret-foraeldrefamilie`. Den indeholder `CREATE OR REPLACE FUNCTION` samt `REVOKE ALL … FROM PUBLIC,anon,authenticated,service_role; GRANT EXECUTE … TO authenticated;`. Brug mønstret fra slutningen af blokken `import-fortryd-l1b` (`SET LOCAL lock_timeout/statement_timeout`).
- Modify: `db-migrations.sql` `$public_red_revoke$`-blokken (`v_authenticated`, ~l.18915). Brug `to_regprocedure('public.red_opret_foraeldrefamilie(bigint)')`, fordi funktionen først oprettes sidst i filen.
- Modify: `db-rls.sql` red_allow_list (~l.780, alfabetisk ved `red_opret_union`): `'public.red_opret_foraeldrefamilie(bigint)',`.
- Modify: `db-verify.sql` authenticated-liste (~l.3163): `'public.red_opret_foraeldrefamilie(bigint)'::regprocedure,`.
- Modify: `db-verify.sql`, med en ny verify-enhed `red-opret-foraeldrefamilie` efter enheden »union-redigering« (~l.11844). Brug samme fixture-/impersonationsmønster som den (redaktør-uid fra `fixtures/kalder-matrix.sql`-mønstret, ikke kun `SET ROLE`).
- Regenerate: `tests/sql/person-purge-lock-inventory.tsv` via `python3 tests/sql/person-purge-lock-inventory.py` fra repo-roden (følg scriptets egen brug). Commit kun den nye funktions linje(r). Ændrer andre linjer sig, så stop og rapportér.

- [ ] **Step 1: Verify-enheden først** (i `db-verify.sql`; opdigtede personer, fx »Testmor Eksempel« og »Testbarn Eksempel«). Asserts:
  - (a) Den returnerede familie har `type='union'` og præcis 1 `family_member` med `rolle='partner'`, `person_id=<mor>`.
  - (b) `red_tilfoej_foraeldre_paastand(p_barn_id=><barn>, p_family_id=><fam>, p_kilde_fritekst=>'test')` + `red_vaelg_foraeldre(<assertion_id fra svaret>)` giver præcis 1 `barn`-række for barnet i `<fam>`.
  - (c) `red_tilfoej_partner(<fam>, <far>)` giver 2 partnere, og et tredje forsøg afvises (eksisterende fejl).
  - (d) Ukendt id `-1` giver `Person -1 findes ikke`, og antallet af family-rækker er uændret.
  - (e) Uden redaktionsrolle (impersonér en ikke-redaktør som i kalder-matrix) giver `Kun redaktion`.
  - (f) `red_fortryd_change_set(<sættet fra oprettelsen>)` i et separat sæt fjerner familien og dens medlemmer (0 tilbage).
  Hver fejl skal give `RAISE EXCEPTION 'FEJL: red-opret-foraeldrefamilie …'` med det, der fejlede.
- [ ] **Step 2: Kør og se den fejle:** byg en lokal base efter CI-rækkefølgen (som i `.github/workflows/ci.yml`) og kør enheden. Forventet: fejl, fordi funktionen ikke findes.
- [ ] **Step 3: Implementér funktionen** i `schema.sql` og blokken i `db-migrations.sql`, plus de tre lister. Kør inventar-scriptet.
- [ ] **Step 4: Kør hele PostgreSQL-delen af CI lokalt:** `python3 tools/ci-lokalt/ci_lokalt.py --jobs alle` (eller mindst alle PostgreSQL-jobs + python, se `--liste`). Forventet: exit 0. Tjek især `review37 c1 S9`, `EVIDENCE_PUBLIC_RED_ACL_UNCLASSIFIED` og migrationsstierne (schema→rls→migrations×2 og bootstrap→…→db-verify).
- [ ] **Step 5: Commit** `feat(db): red_opret_foraeldrefamilie – forældrefamilie med én kendt forælder`. Stage kun de ændrede filer.

### Task 2: Dokumentation og PR-tekst

**Files:** Modify `docs/changelog.md` (dateret linje), `docs/decisions.md` (én linje: hvorfor en ny funktion og ikke en NULL-partner i `red_opret_union`, med henvisning til spec'en).
- [ ] **Step 1:** Skriv linjerne. Ingen rigtige navne.
- [ ] **Step 2: Commit** `docs: red_opret_foraeldrefamilie i changelog og decisions`.
- [ ] **Step 3:** PR (draft) med titel `[MERGE IKKE – prod-DDL først] feat(db): red_opret_foraeldrefamilie`, efter `docs/pull_request_template.md`, med linjen `mobil: ikke relevant, fordi ingen klient kalder funktionen endnu`. Push og PR først efter PE's stående ja til push af feature-grenen. Merge kun efter prod-DDL.

### Task 3: Prod-DDL (PE's ja)
- [ ] **Step 1:** Efter grøn CI: tjek, at `origin/main` ikke har nye DB-ændringer siden grenens base (ellers merge main ind og kør CI igen).
- [ ] **Step 2:** Kør kun blokken `red-opret-foraeldrefamilie` mod prod (`supabase-write` eller PE's shell), med `lock_timeout`. Efterkontrol: funktionen findes, ACL er kun `authenticated` + ejer, og `get_advisors(security)` giver ingen nye fund.
- [ ] **Step 3:** Notér det i `docs/database-current-state.md` (ny §), commit, og så må PR'en merges (PE).

(Kørslen for de fire børn sker bagefter i det private repo og er ikke en del af denne plan.)
