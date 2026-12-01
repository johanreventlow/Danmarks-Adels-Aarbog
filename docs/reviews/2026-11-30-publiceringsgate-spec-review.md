# Review: spec for publiceringsgatens opslag (#422, vej 1) — 2026-11-30

Genstand: `docs/superpowers/specs/2026-11-30-publiceringsgate-opslag-design.md` (commits 510061a0, f525e1ef).
Fase 1: Claude (Opus) egen gennemgang + builder-check (Opus, uafhængig). Fase 3: Codex adversarial (nedenfor, når kørt).

Målinger i prod er skrevebeskyttede (`begin read only`), som `anon` eller ejer, ny forbindelse pr. måling.

## M1 [MEDIUM] — `placement.*` i `CREATE OR REPLACE VIEW` kræver kolonne-forhåndstjek mod prod
**Lokation:** spec afsnit »Ændringen«; schema.sql ~2301/2311; db-migrations.sql ~6981/6988.
**Symptom:** `placement.*` udvides, når viewet oprettes. Har prods tabel fået en kolonne efter viewets oprettelse,
lægger det nye view kolonnen før `decision.version`, og `CREATE OR REPLACE VIEW` fejler (»cannot change name of view
column«). *(Oprindelig påstand »eller lykkes tavst« trukket tilbage efter Codex: `CREATE OR REPLACE VIEW` tillader ikke
ændrede eksisterende kolonner. Alvor nedjusteret til LOW.)*
**Verifikation (prod 30/11):** viewenes kolonner = tabellens kolonner + 7 beslutningskolonner for begge views
(`source_record_placement_current`: 13 + 7; `source_persona_placement_current`: 7 + 7). Ingen drift i dag.
**Konsekvens:** latent; upgrade-testen bygger fra repoet og ville ikke se en prod-drift (memory »live-base kan mangle
manuelle ALTER-kolonner«).
**Foreslået fix:** gør bevis 2 til et forhåndstjek i ceremonien: sammenlign `pg_attribute` for begge views i prod med
den forventede liste, før blokken køres; stop ved afvigelse.

## M2 [MEDIUM] — gevinsten skal måles gennem gaten, ikke kun ved direkte view-opslag
**Lokation:** spec »Bevis« punkt 5.
**Symptom:** tilstandsfunktionen er plpgsql; dens forespørgsler bruger cached planer, og efter 5 kald kan Postgres
vælge en generisk plan (memory »plpgsql generisk plan ved = ANY(array)«). Et direkte opslag på viewet med en konstant
kan vise indeksbrug, mens gaten inde i plpgsql bruger en anden plan.
**Foreslået fix:** mål punkt 5 via `person_daa_narrative_publication_allowed` over alle 1.094 publicerede narrativer
i ét kald (som 30/11), ikke kun enkeltopslag. Spec'en gør det allerede for gaten; præcisér at måling af views alene
ikke tæller.

## L1 [LOW] — reference-forespørgslen i verify-enheden skal være den gamle form ordret
**Lokation:** spec »Bevis« punkt 1.
**Symptom:** hvis referencen skrives med `LATERAL` »for nemheds skyld«, sammenligner enheden den nye form med sig selv.
**Foreslået fix:** referencen skal være `DISTINCT ON (placement_id) … ORDER BY placement_id,version DESC`, som i
db-migrations.sql ~6981-6993.

## Bekræftet uden fund
- `UNIQUE (placement_id, version)` på begge beslutningstabeller i prod (indeksnavne i spec'en) → `LIMIT 1` er entydig.
- `security_invoker=true` på begge views i prod; ingen views afhænger af dem; `db-verify.sql` tjekker kun, at de
  findes (`$slaegt_verify$` ~3564).
- Anchor- og revision-opslagene bruger allerede indeks (målt); kun de to placement-views sorterer hele tabellen.
- Builder-check: merge-krav vs. vej 2-måltal var uklart → rettet i f525e1ef.

## Codex adversarial-review konsekvens (2026-11-30)

Codex `gpt-6.1-sol`, høj indsats, statisk review af spec, denne review, `schema.sql`, `db-verify.sql` og
view-udsnittet af `db-migrations.sql` (ingen DB). Verdict: **needs-attention** — omskrivningen er semantisk forsvarlig;
ingen ny vej til forkert offentliggørelse eller ændrede publiceringsfingeraftryk.

**Bekræftet (verified, efterprøvet i koden af Claude):**
- N1 [MEDIUM]: stopreglen dækkede ikke interne brugere, der gennemløber hele viewet. `private.placement_membership_set`
  (schema.sql:3001-3010) læser `source_persona_placement_current` for en hel kilde og kalder `membership_state` pr.
  række; headerkontrollen læser `source_record_placement_current` (schema.sql:2609). → Spec bevis 5 udvidet med disse
  og en dækningsliste over alle direkte brugere.
- N2 [MEDIUM]: spec'en lovede »sekunder« for `ACCESS EXCLUSIVE` uden ventegrænse. Låsen holdes til transaktionens
  slutning, og en ventende lås køer nye læsere. → Spec: én transaktion, `SET LOCAL lock_timeout`/`statement_timeout`,
  straks commit, rul tilbage ved timeout.
- N3 [LOW]: `red_source_persona_detail` (schema.sql:12630-12636) aggregerer placements uden `ORDER BY`; rækkefølgen kan
  skifte med en ny plan. Kun redaktørvisning. → Dokumenteret som kendt undtagelse uden for scope; punkt i #424.
- N4 [LOW]: `EXCEPT` fanger ikke gentagne identiske rækker. → `EXCEPT ALL` begge veje.

**Recalibreret:**
- M1: MEDIUM → LOW; påstanden om tavs kolonneændring trukket tilbage. Forhåndstjekket bevares i ceremonien.

**Dismissed (spec'en dækkede det allerede):**
- M2: måling gennem gaten var allerede påkrævet; præciseret til ét kald over hele narrativsættet i samme session.
- L1: reference i `DISTINCT ON`-form var allerede kravet.

**Ækvivalensen** (Codex' hovedspørgsmål): `NOT NULL` + `UNIQUE (placement_id, version)` og entydige `jsonb_agg`-
sorteringer i `narrative_publication_state` → samme rækker og byte-ens fingeraftryk. Tilføjet til spec'ens
begrundelse. Prod-kopi-beviset (bevis 3) bevares som empirisk kontrol.

**Impact-buckets:** hard runtime-crash 0 · silent-corruption 0 · process guard 3 (N1, N2, N4) · cleanup/dokumentation 1 (N3).

**Læring:** et view, der skifter fra mængdebehandling til opslag pr. række, kan gøre hel-scan-brugere langsommere,
selv om enkeltopslag bliver hurtigere — dæk begge slags brugere i stopreglen.
