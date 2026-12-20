# Dataaudit

Skrivebeskyttet kvalitetskontrol af slægtsdatabasen. Kør den efter hver import:

```
tools/dataaudit/audit.zsh                 # alle kontroller mod prod (projektejerens shell)
tools/dataaudit/audit.zsh --kun K1-05,K4-02
python3 tools/dataaudit/audit.py --tjek   # kun filernes form, ingen database
bash tests/sql/test-dataaudit.sh          # lokal test på en syntetisk base (kører også i CI)
```

Fund skrives til `~/.private/dataaudit/<tid>/<kontrol>.csv`, aldrig til repoet. Skærmen viser kun antal.

- **Exit 0:** intet nyt i de pålidelige kontroller. **1:** nye træf dér. **2:** kørslen fejlede.
- **Pålidelig kontrol** (`paalidelig: ja`): et træf er en umulighed eller fejl, der kræver en afgørelse.
- **Kandidatliste** (`paalidelig: nej`): kræver øjne og påvirker ikke exit-koden. Træf fra forrige kørsel tælles som »set«.

| Fil | Indhold |
|---|---|
| `port.sql` | Fælles GDPR-port. Levende, mulige levende, private og staged personer vises aldrig. |
| `kontroller/*.sql` | Én SELECT pr. fil, sat efter porten. K1 kronologi, K2 relationer, K3 udgaver, K4 tilskrivning, K5 OCR. |
| `undtagelser.json` | Træf, der er bevidste eller rigtige i bogen, med grund og reference. |
| `kendte-fund.json` | Kendte fejl, der endnu ikke er rettet. Fjern posten, når fejlen er rettet. |
| `rettelser/` | Wrapper til runbooken 2026-12-20. Kræver projektejerens ja. |

**Ny kontrol:** læg en fil i `kontroller/` med hovedet `id`, `titel`, `omraade`, `alvor`, `paalidelig` og kolonnerne
`noegle, person_id, andre_ids, vaerdi_a, vaerdi_b, kilde, detalje` i den rækkefølge. Slå enhver vist person op i `aaben`. Er den pålidelig,
skal `tests/sql/fixtures/dataaudit-plantet.sql` have en opdigtet fejl til den, ellers fejler testen. `kilde` angiver 1939's PDF-side, ikke den trykte.
