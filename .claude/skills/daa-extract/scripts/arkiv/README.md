# Arkiv: Reventlows 1939-import (`1939_v50`)

62 engangsprogrammer, som rettede og udgav Reventlow fra DAA 1939 i august 2026, og deres tests er taget ud af mappen
2026-12-30. De er bundet til netop de data med faste antal og kontrolsummer og kan ikke bruges til en anden slægt, som de er.
En ny stamtavle, også fra 1939-bogen, går gennem `tools/ny-udgave/`.

## Hent dem frem

Sidste version med alle filerne er commit `28808be39`
([se mappen på GitHub](https://github.com/johanreventlow/Danmarks-Adels-Aarbog/tree/28808be39/.claude/skills/daa-extract/scripts)).

```
git show 28808be39:.claude/skills/daa-extract/scripts/<fil>            # læs én fil
git restore --source=28808be39 -- .claude/skills/daa-extract/scripts/<fil>   # læg den tilbage
git worktree add ../daa-1939 28808be39                                  # alt fra dengang i en mappe for sig
```

Kommandoerne, de blev kørt med, står i `.claude/skills/daa-extract/SKILL.md` i samme commit under »1939 v50 import-preview«.
Planerne ligger i `docs/superpowers/plans/2026-08-*-1939-v50-*.md`. Dokumenter fra før 2026-12-30 kan nævne de gamle stier.

## Hvad de gjorde

Alle navne har `_1939_v50` til sidst. En R-fil har som regel en `_helpers`-fil ved siden af.

| Trin | Programmer |
|---|---|
| Sammenligning med databasen før import, kun læsning | `prepare_reimport`, `preview_reimport` |
| Hvem er samme person (41 nye poster, 543 kendte) | `profile_identity_review`, `build_identity_review`, `build_mapped_identity_review`, `build_death_year_identity_review`, `build_remaining_identity_review`, `materialize_identity_decisions`, `materialize_remaining_identity_decisions`, `materialize_source_personas`, `materialize_remaining_source_personas` |
| Kildehenvisninger og det samlede skrivemanifest | `profile_provenance_review`, `build_provenance_review`, `materialize_provenance_decisions`, `build_production_write_manifest`, `build_name_completion_manifest`, `preview_narrative_publication` |
| Fase A: bogens poster som kilde | `build_phase_a_anchor_manifest`, `apply_phase_a` |
| Fase B: 551 biografier erstattet med den rensede tekst | `export_narrative_old_sha`, `convert_narrative_decisions`, `build_narrative_replacement_manifest`, `apply_narrative_replacement` |
| Fase C0: poster koblet til personer | `export_c0_narrative_state`, `match_c0_records`, `build_c0_record_linkage`, `convert_c0_linkage_decisions`, `export_c0_followup_selection`, `build_c0_followup_flags`, `build_c0_followup_review`, `convert_c0_followup_decisions`, `build_c0_followup_manifest`, `apply_c0_followup` |
| Fase C3: fem svære identitetssager | `build_c3_selection`, `build_c3_review`, `build_c3_html_review`, `convert_c3_decisions`, `build_c3_apply_candidate`, `export_c3_current_state`, `export_c3_apply_preview`, `convert_c3_apply_approvals`, `finalize_c3_apply_manifest`, `apply_c3` |
| Fase D: udgivelse af personer og ægtefæller | `export_d1_staged_selection`, `convert_d1_publication_decisions`, `export_d2_spouse_selection`, `apply_d2_spouses` |

## Hvad der blev

- `apply_reimport_1939_v50*.R`, `apply_name_completion_1939_v50*.R`, `apply_c3_1939_v50_helpers.R` og `c3_export_shared_1939_v50_helpers.R`:
  CI bruger dem til at prøve databasens 1939-funktioner, som stadig findes.
- `normalize_narrative_1939_v50.py`: bruges af `build_legacy_migration_manifest.py`.
- De øvrige 1939-værktøjer uden `v50` i navnet, bl.a. `segment_1939.py`, `convert_1939_stamtavle.py`, `sidekort_1939.json` og 1939-profilerne.
