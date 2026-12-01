# Kortskrift: EB Garamond som MapLibre-glyphs

Kortet bruger EB Garamond til stednavne. MapLibre henter skrift som færdige glyph-filer (`.pbf`, 256 tegn pr. fil),
som ligger statisk i `web/public/kortfiler/glyphs-v1/{fontstack}/{start}-{slut}.pbf` og serveres fra
`/kortfiler/glyphs-v1/{fontstack}/{range}.pbf`. Mappenavnene er de tre fontstack-navne i `KORT_SKRIFTER`
(`packages/map-style`): `eb_garamond_regular`, `eb_garamond_italic`, `eb_garamond_semibold`.

## Kilde

- Skrift: EB Garamond 12, statiske TTF'er `EBGaramond-Regular.ttf`, `EBGaramond-Italic.ttf`, `EBGaramond-SemiBold.ttf`
  fra https://github.com/octaviopardo/EBGaramond12 (`fonts/ttf/`, master ved commit `106a4a6d377987459ae5e68673a4570f13b957fb`,
  hentet 2026-12-02). Google Fonts-kopien (`google/fonts`, `ofl/ebgaramond`) har kun variable fonte, som ikke bruges.
- SHA-256 af de hentede filer:
  - Regular `2028dc06d3c130b4761693481436a32a8e35ed500bf58c25c53de004106125b8`
  - Italic `d4ad1d0a9390d26d6d3f176117a1d121441edb8c8632bfca52cfad084b9059cb`
  - SemiBold `ebf827a102983972abb2a1a3964afd5a7b79ca04f2ddd9e53917ce623cefdf2c`
- Licens: SIL Open Font License 1.1 (copyright The EB Garamond Project Authors). Glyph-filerne er afledte
  værker af skriften; TTF'erne ligger ikke i repoet.

## Sådan er filerne bygget

Værktøj: npm-pakken `fontnik` (Mapbox/MapLibres egen glyph-generator; `cargo install build_pbf_glyphs` er et
alternativ, men Rust var ikke installeret). Fra en scratch-mappe uden for repoet:

```
npm install fontnik
node bygg.js <mappe-med-ttf> web/public/kortfiler/glyphs-v1
```

`bygg.js` indlæser hver TTF med `fontnik.load`, finder de 256-ranges der rummer mindst ét tegn i fonten, og skriver
`fontnik.range({ font, start, end })` til `<fontstack-navn>/<start>-<slut>.pbf` (kun ikke-tomme ranges; de to
nødvendige, `0-255` og `8192-8447`, er altid med). Resultat: 29/28/29 ranges, ca. 2,7 MB i alt.
Mappenavnet vælges af os; fontens interne navn (fx »EB Garamond SemiBold«) i filen bruges ikke af MapLibre.

## Ny version (`glyphs-v2`)

Filerne er cachet uforanderligt (`max-age=31536000, immutable`, se `web/vercel.json`). Ændres skrift eller tegnsæt,
må en ændret fil derfor aldrig overskrive `glyphs-v1`: byg til `web/public/kortfiler/glyphs-v2/`, og ret
glyph-URL'en i kortstilen (`packages/map-style`) fra `glyphs-v1` til `glyphs-v2`.
