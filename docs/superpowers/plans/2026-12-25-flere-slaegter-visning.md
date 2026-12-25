# Plan: vis flere slægter på web og mobil

Design: [2026-12-25-flere-slaegter-visning-design.md](../specs/2026-12-25-flere-slaegter-visning-design.md). Test først, én commit pr. opgave.

## PR 0 — neutrale tekster (egen gren fra `origin/main`)

1. Test, der finder »angivet i bogen/Aarbogen« og beslægtede påstande i læserfladens kode (web, kerne, mobil). Rød.
2. Ret teksterne efter tabellen i designets 2.1 H, og ret de tests, der nævner de gamle, også dem, der kræver fravær.

## PR 1 — kernen og webbens læserflade

1. **Kerne, slægtsregister** (`packages/core/src/slaegter.ts`): rækker fra `slaegt` → synlige slægter for læser/redaktør; tom liste og liste uden
   standardslægten er en fejl; alfabetisk efter sorteringsnavn.
2. **Kerne, tilhør:** personens egne slægter fra linjerne; personerne på en slægts sider (egne medlemmer og familie til og med første medlem af
   en anden slægt); slægtsnavn pr. person; filter på synlige slægter, som også rammer `byPerson`.
3. **Kerne, teknisk linje:** mærke på linjen; ud af listerne og kildehenvisningen, men ikke ud af »født i slægten« og stamtræets start.
4. **Kerne, afgrænset model** til én slægts sider. Med én synlig slægt returneres samme model uændret.
5. **Web, slægtsliste:** ét fælles kald, delt med våbnene; nulstilles ved login/logout; adresser, menu, »senest besøgt« og måling bruger den.
6. **Web, tidlige kald:** slægtslisten fra startfilen; på en ny slægts adresse ventes der på den, før slægtens data hentes. »Om slægten« pr. slægt.
7. **Web, sider:** forside, slægtens forside, stamtræ, besiddelser, våben, kort, præsens, personside, detaljepanel og feed.
8. **Web, på tværs:** grupperede linjevælgere, slægt på søgeresultater, personvælger og bogmærker; »Ikke udgivet«.
9. e2e i tre tilstande med opdigtede slægter; kaldtest med en person med linje; `docs/decisions.md` og `docs/changelog.md`.

## PR 2 (Redaktion) og PR 3 (mobil)

Efter PR 1 og efter #892 og #903. Indhold som i designets afsnit 2.1 G og 7.

## Bevis pr. PR

Typetjek, vitest i web, core og feed, jest i mobil, når kernen er rørt, web-build, og hele e2e lokalt. PR'en er en kladde med `[MERGE IKKE – …]`, til review er kørt.
