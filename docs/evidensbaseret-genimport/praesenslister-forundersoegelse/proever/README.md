# Prøver til tillægget (2026-12-25)

Kun opdigtede data. Kør dem fra repo-roden mod en engangsdatabase på en lokal socket, aldrig mod prod. Hver prøve rulles tilbage.
De er ikke en del af CI; de første tests i planens databasedel bygges af dem.

**Opsætning:** en tom base med `tests/sql/evidence-promotion-bootstrap.sql`, `schema.sql` og `db-rls.sql`. `nyt-barn-synlighed.sql` kræver
også `tests/sql/reimport-writer-v2-bootstrap.sql`, kørt og committet i en transaktion.

```bash
psql -X -d <base> -v forlaas=true -v samtidig=true -f docs/evidensbaseret-genimport/praesenslister-forundersoegelse/proever/udgivelse-en-transaktion.sql
```

| Prøve | Resultat |
|---|---|
| `udgivelse-en-transaktion.sql`, `forlaas=false samtidig=false` | Går igennem, med og uden nye personer. Aktiveringens tilladelse er udstedt, før status er `skrevet`. En gæst ser intet til den nye person, før aktiveringen er kørt |
| samme, `forlaas=true samtidig=true` | Går igennem; den anden session venter |
| samme, `forlaas=false samtidig=true` | Baglås (`40P01`) |
| `nyt-barn-synlighed.sql` | Levende barn i en kendt familie: familien lukkes, og dens kilder forsvinder for gæster. Et barn, der kun er `staged`, gør det samme. Levende barn i et nyt ægteskab: gæsten ser den afdødes tomme familie, og den gamle families kilde på børneflokken forsvinder. Bindingen kan fornyes i det første tilfælde, men afvises i det sidste |
| `fortryd-fra-udgivet.sql` | Skjul og fortrydelse i samme transaktion, som designet vælger: ingen personer eller familie er tilbage, og de udskudte kontroller går igennem. Fortrydelse direkte fra udgivet virker også, men kun med en ændret startstatus |

**Grænser.** Fixturen er en 7b-import, der kun har skrevet sine egne personer; påstande på kendte personer er ikke prøvet. Prøverne kalder databasens funktioner direkte, ikke gennem importprogrammet (`apply_reimport.R`). Fixturen har ingen klausuler, så hullet »klausuler« i
dækningen lukkes kunstigt i den første prøve. Session B er et låsemønster, ikke et rigtigt kald af `red_fortryd_change_set`.
