# 7b L1b, PR 1: krydstjekkets måling på de 93 placeringer (2026-12-07)

Kun tal. Kørt mod den lokale kopi `ie_l1a_kopibevis3` (L1a's kopi 3, import `434f852d…`), kun læsning. Placeringerne
kommer fra kopiens S4-preview (fase 1), som ved porten i en frisk kørsel; klausuler og S3-navne fra databasen efter S3
(`foraeldre_par_eksport.sql`, importtilstand). Mellemfilerne ligger uden for repoet.

## De 93 nye placeringer (Walstorp, Muggele, Revenfeld)

| Mål | Antal |
|---|---|
| Placeringer i previewen | 93 |
| Børneklausuler fundet i postteksten | 25 (22 læsbare for `relation_child_ref`) |
| Par fra klausul | 58 |
| Par fra S3-navne (ud over klausulerne) | 2 |
| Par med konfidens `sandsynlig` | 0 |
| **Testet** (`ok`, barnets slægtled = forælderens + 1) | **60** |
| **Afviger** | **0** |
| **Utestet** (intet par) | 33, heraf 7 på slægtled 1 |

Uparrede pr. grund: `ingen_match` 13, `flere_match` 7, `klausul_ulaeselig` 3, `foraelder_uden_placering` 1.

Klausulsiden svarer præcis til den uafhængige måling 7/12 (58 par, 58 børn, 0 afvigere; kønsfordeling 32 uden køn,
18 mand, 8 kvinde). Den ekstra klausul står i en post uden placering.

Ingen afvigere → intet kort, kæden går videre til S4. De 33 utestede stopper ikke kæden (⚑2) og står i
kørselsrapporten.

## Reventlow-regressionen (`tools/krydstjek_reventlow.sh`, samme kopi)

| Mål | Antal |
|---|---|
| 5c-1's records (legacy-eksport) | 591 |
| Afvigere | 11 |
| — heraf blandt de 580 placerede | **0** |
| — heraf blandt de uplacerede | **11** (de records, 5c-1 lod stå `unresolved`) |
| `ok` / utestet | 555 / 25 |

Parkilden (børneklausul + S3-navne) målt på Reventlows egen tekst mod 5c-1's 591 kendte par:

| Genfundet | Forkert | Tvetydig | Nye |
|---|---|---|---|
| 251 | **0** | 1 | 0 |

Uparrede: `antal_afviger` 41, `klausul_ulaeselig` 21, `ingen_match` 10, `sektion_uenig` 2, `flere_match` 1 (efter
slutreviewets strengere klausulregler; genfundet og forkert er uændrede). Afvigersættet er lig sættet af 5c-1-records
uden placering, og den placerede population er 580. Parkilden
er altså forsigtig: den finder færre par end 5c-1's facit, men intet forkert.
