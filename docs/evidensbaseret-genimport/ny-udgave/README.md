# Databaseudkast til ældre udgaver

Udkast til de databaseændringer, som import af en ældre, klassisk opstillet stamtavle kræver
(spec: `docs/superpowers/specs/2026-12-24-ny-udgave-bardenfleth-design.md`, plan B samme dato).

**Intet her er indført.** Udkastet køres kun i en engangsklynge, som prøveprogrammet selv opretter og sletter:

```bash
python3 tools/ny-udgave/proev_udkast.py
```

Med `--fuld` køres også CI's importtests, `db-verify.sql`, udvælgerne og hele kæden gennem driveren, både før og efter udkastet
(kræver npm og R). `--pinliste` skriver tabellen nedenfor.

- `udkast-klassisk.sql`: ændringerne. En bestående funktion rettes kun, hvis den gamle tekst findes præcis én gang.
- `tools/ny-udgave/opret-kilde.sql`: opretter en ny udgave som selvstændig kilde.
- `tests/sql/test-ny-udgave-klassisk.sql`: egne tests med opdigtede data. Uden de nye profilvalg skal alt være uændret.

## Pinliste

Bestående funktioner, som udkastet ændrer. Ved indførelsen skal deres md5 skiftes i `db-verify.sql` og i de tests, der pinner dem.

| Funktion | Før | Efter |
|---|---|---|
| `private.validate_reimport_writer_config(jsonb)` | `3f55d47412a203c076812c7048a5ef9a` | `2ac03a32c28e773ca7d5deea1b06be26` |
