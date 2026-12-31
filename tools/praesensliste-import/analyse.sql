-- Frisk statistik før prøven og udgivelsen (docs/runbooks/2026-12-26-tillaegskerne-ddl.md, afsnit 7). Uden den kan udgivelsen ramme tidsgrænsen.
ANALYZE private.interpretation, private.interpretation_promotion, private.source_persona_identity, private.creation_import_write,
  private.creation_import_batch, public.fact, public.assertion, public.conclusion, public.citation, public.family, public.family_member;
