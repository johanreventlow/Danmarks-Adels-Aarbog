# Fortryd og steder (steder fase 3, blok `steder-navneform`)

Note til den, der fortryder et ændringssæt med `red_fortryd_change_set(<sæt>, <force>)`, efter at steder er lagt
sammen, flyttet eller slettet (fase 4 sletter ca. 119 steder). Spec: `docs/superpowers/specs/2026-12-10-steder-navneform-design.md`
(»Fortryd efter sletning«). Test: `tests/sql/test-steder-navneform.sql`, afsnit 17 (`fortryd`), og forløb 4–5 i
`tests/sql/test-steder-struktur-samtidig.sh`.

## Hvad fortrydelsen gør med steder

- **Strukturlåsen:** rører sættet `place`, `place_navneform` eller `fact_stedform`, tager fortrydelsen
  `daa-steder-struktur` eksklusivt lige efter fortryd/slet-låsen. Stedwriterne (`red_ret_sted`, `red_sammenlaeg_sted`,
  `red_flyt_fakta_sted`, kortredaktøren …) venter imens. Et sæt uden de tre tabeller tager ikke låsen.
- **Døde stedhenvisninger afvises, også med `force`:** en fortrydelse, der ville genskabe en henvisning til et sted, som
  ikke findes mere, afvises med `FORTRYD_DOED_LINK: place <id>`. Det gælder klikbare mærker `[[place:<id>|…]]` i
  fortællinger, noter, beskrivelser og narrativer, de polymorfe par i `private.place_henvisning_par()` (fx en note med
  `target_type = 'place'`), `fact.sted_id`, `estate.sted_id`/`godssted_id` og `place.parent_id`. Kun henvisninger, som
  fortrydelsen selv indfører, tjekkes; et dødt link, der allerede stod der, må blive stående.
- **Ældre sted-`INSERT` efter navneformer:** fortryd af et sæt, der oprettede et sted, som siden har fået navneformer,
  afvises af fremmednøglen fra `place_navneform` (23503); stedet og formerne står.

## `force` efter en sammenlægning (Review Focus 2)

Uden `force` afvises fortrydelsen af et ældre sæt, der rørte et sted, som siden er lagt sammen eller slettet
(»FEJL: nyere ændring rører place/… — afvist (brug force)«). **Det er det sikre standardvalg: intet sted genopstår
stille.**

**Med `force` genskaber en UPDATE-inverse det slettede sted** som et tomt sted med sættets før-billede (fx navn og type
uden punkt, når sættet satte punktet): uden fakta, godser, børn og navneformer — de ligger fortsat på målet for
sammenlægningen. Divergensen tælles i svaret (`divergenser`) og i sættets resumé (»[n divergenser tvunget]«). Brug derfor
**ikke** `force` på kort_spor2- eller kortredaktør-sæt efter fase 4. Er det sket, så slet det genopståede, tomme sted
igen (eller læg det sammen i målet med `red_sammenlaeg_sted`).

## Kendt begrænsning

Et sæt, der slettede en forælder **før** dens barn (kun muligt uden om writerne, fordi `trg_place_slet_i_brug` først
kører ved commit), kan ikke fortrydes: fortrydelsen spiller baglæns og genskaber barnet, før forælderen findes, og
afviser med `FORTRYD_DOED_LINK: place <forælder>`. Ingen writer skriver den rækkefølge (sammenlægningen flytter børnene
før kilden slettes). Fortryd i stedet de to rækker i hånden i den rigtige rækkefølge.
