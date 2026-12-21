# Runbook: publiceringsgatens opslag i prod (#422 vej 1)

Blok: `publiceringsgate-opslag` (sidst i `db-migrations.sql`). Spec:
`docs/superpowers/specs/2026-11-30-publiceringsgate-opslag-design.md`. Ændrer kun to views i `private`
(`source_record_placement_current`, `source_persona_placement_current`); ingen data, grants eller RLS.

## Forudsætninger

1. `git fetch`; `git diff <prods-commit> origin/main -- schema.sql db-migrations.sql db-rls.sql db-verify.sql` er tom
   for alt andet end denne PR's blok. Er der kommet en anden DB-blok på main (fx godsernes fase 2), skal denne blok
   stå sidst, og `tests/sql/test-publiceringsgate-opslag-upgrade.sh` køres igen fra prods nye commit.
2. CI grøn på PR'en; projektejerens ja til prod-DDL.
3. Wrapperen og fortrydelsen ligger i `~/.private/422-gate/` (`prod.zsh`, `fortryd.sql`). Wrapperen er bundet til
   blokkens sha256; ændres blokken, opdateres `BLOK_SHA` efter ny gennemgang.

## Forløb (projektejerens shell)

```zsh
zsh ~/.private/422-gate/prod.zsh                    # tør: forhåndstjek + prøve (rulles tilbage)
zsh ~/.private/422-gate/prod.zsh --jeg-mener-det    # backup, anvend, efterkontrol, måling
```

Wrapperen:

- **Forhåndstjek (læse-kun):** viewene har DISTINCT ON-formen (`0,2`), kolonnelisterne er de forventede, og begge er
  `security_invoker`. Allerede anvendt (`2,0`) eller ukendt form → stop.
- **Prøve:** blok + verify-enhed i én transaktion, der rulles tilbage; kræver `OK: publiceringsgate-opslag`. Prøven
  ændrer intet, men tager **de samme låse** som anvendelsen (`ACCESS EXCLUSIVE` på begge views, med samme 2 s-loft):
  kør på et roligt tidspunkt; en gæst kan få ét afbrudt kald.
- **Backup:** `pg_dump -Fc` til `~/.private/422-gate/` (chmod 600; rummer levende persondata, aldrig i repoet).
- **Anvend:** blokken alene med `psql -1`. Blokken sætter `lock_timeout = 2s` og `statement_timeout = 30s`. Fejler
  den på låsen, er alt rullet tilbage — prøv igen senere (øvet lokalt 30/11: opgiver efter 2 s; læseren påvirkes ikke).
- **Efterkontrol:** LATERAL-formen (`2,0`), uændrede kolonner, `security_invoker`, verify-enheden grøn.
- **Måling:** `tests/sql/maal-publiceringsgate.sql` med `-v intern=0` (læse-kun).

Bagefter: `get_advisors` (security og performance) uden nye fund (memory »kør get_advisors efter DDL«).

## Fortrydelse

```zsh
psql -X -q -1 -v ON_ERROR_STOP=1 -f ~/.private/422-gate/fortryd.sql   # med prods forbindelse som i wrapperen
```

De to gamle `CREATE OR REPLACE VIEW` med DISTINCT ON (ordret som #150 trin 5c-1). Ingen data at gendanne. Øvet lokalt
30/11: fortryd → verify-enheden grøn → blokken igen → grøn. Indholdet af `fortryd.sql` (ingen persondata):

```sql
SET LOCAL lock_timeout = '2s';
SET LOCAL statement_timeout = '30s';
CREATE OR REPLACE VIEW private.source_record_placement_current
WITH (security_invoker=true) AS
SELECT placement.*,decision.version,decision.decision_status,decision.evidence,
 decision.decision_origin,decision.decided_by,decision.decided_by_name,decision.decided_at
FROM private.source_record_placement placement JOIN
 (SELECT DISTINCT ON(placement_id) * FROM private.source_record_placement_decision
  ORDER BY placement_id,version DESC) decision ON decision.placement_id=placement.id;
CREATE OR REPLACE VIEW private.source_persona_placement_current
WITH (security_invoker=true) AS
SELECT placement.*,decision.version,decision.decision_status,decision.evidence,
 decision.decision_origin,decision.decided_by,decision.decided_by_name,decision.decided_at
FROM private.source_persona_placement placement JOIN
 (SELECT DISTINCT ON(placement_id) * FROM private.source_persona_placement_decision
  ORDER BY placement_id,version DESC) decision ON decision.placement_id=placement.id;
```

## Øvelse (30/11, lokal prod-kopi fra dump 20261130074734Z)

| Måling (EXPLAIN ANALYZE, 3 gentagelser pr. kørsel; alle efter-kørsler) | Før | Efter |
|---|---|---|
| gaten, alle 1.094 publicerede narrativer | 2.464-2.749 ms | 409-1.250 ms (én kørsel 1.250 under maskinens load 24; ellers 409-488) |
| anon: bio_v2, alle synlige personer | 2.611-2.759 ms | 536-606 ms |
| anon: bio_v2, 50 personer med narrativ | 327-344 ms | 134-186 ms |
| anon: hændelsesfeed, første side | 392-613 ms | 99-123 ms |
| anon: person_facts, 50 personer | 175-201 ms | 44-56 ms |
| membership_set, kilde 1 / 3 | 2.450-2.972 / 2.237-2.362 ms | 235-251 / 358-660 ms |
| redaktør: source_persona_detail | 7-41 ms | 5-28 ms |
| headerkontrol kilde 3 / 1 (A/B skiftevis, samme belastning) | 10,1-12,3 / 24,6-27,4 s | 10,2-10,5 / 24,2-26,7 s |
| anon: koordinater (A/B skiftevis) | 132-144 ms | 128-136 ms |

Uden A/B gav første efter-kørsel af headerkontrollen 13,8-54,6 s og koordinaterne 54-109 ms (maskinen var
belastet af andre sessioner); A/B skiftevis på samme base viste ingen forskel.

Gatens svar og publiceringstilstandens sha256 var byte-ens for alle 1.166 narrativer før og efter. Den lokale maskine
er hurtigere end prod (gaten 2,5 s lokalt mod 6,5 s i prod 30/11); forholdet før/efter er det, der tæller.

## Efter prod

`docs/database-current-state.md` (næste ledige §), `docs/changelog.md`, kommentar på #422 med prods før/efter-tal, og
efter en uge: antal `57014` på biografi- og hændelseskald i `edge_logs` (som 30/11: 50 + 20 på 24 t) → afgør vej 2.
