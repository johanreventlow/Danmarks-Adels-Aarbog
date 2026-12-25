# Hvilke personsider ændrer etape 2c? (#552)

Fra etape 2c ser læserne redaktionens oplysninger med mærket »Redaktionens oplysning«. Kilden ses kun, når den er valgt på
kildelisten; redaktørens noter vises ikke, heller ikke i listen her. Denne kommando viser, hvilke sider det
rammer, før det lægges på hjemmesiden. Den sammenligner siderne, som de er nu, med de nye.

**Kun projektejeren kører kommandoen og læser listen.** Listen har navne og oplysninger om personerne. Indsæt den ikke i en chat, og læg den ikke i repoet.
Tallene på skærmen må gerne deles.

```sh
zsh tools/maal-redaktionens-oplysninger/koer.zsh
```

Kommandoen køres fra grenens mappe (indtil den er merget: `.claude/worktrees/redaktion-samlet-design`). Den læser kun, og kun det, en gæst på
hjemmesiden også kan se. Den tager nogle minutter. Til sidst står antallene og den linje, der åbner listen i browseren.

## Det skal du se efter

1. **Tallene:** højst 116 oplysninger med nyt mærke, og ingen linje, der begynder med »FEJL«.
2. **»Linjen viser noget andet end før«** står øverst i listen. Læs dem alle: står bogens ord stadig øverst, og passer teksten?
3. **Ens kilder** er samlet, så de kan læses på én gang. Tryk på linjen for at se personerne. Se især på titlerne: er mærket en hjælp for
   læseren eller støj?
4. **Kilderne** er dem fra kildelisten. »ingen registreret« betyder, at læserne kun ser mærket.
5. **»Noter, sted eller andre udsagn er ændret«:** en kilde, der står dér, er ny for læserne.
6. **Datoer med »s.å.«** vises nu, som redaktionen har skrevet dem. Ser du en, så skriv hele datoen i Redaktionen.

Begynder en linje med »FEJL« eller »STOP«, så send kun den linje videre. Selve fejlen kan stå i
`~/.private/redaktionens-oplysninger/fejl.txt`. Den fil må heller ikke deles.

Slet `~/.private/redaktionens-oplysninger/`, når gennemsynet er færdigt.

## For udviklere

- Værktøjets tests: `npx vitest run --root tools/maal-redaktionens-oplysninger` fra roden (kører ikke i CI).
- `koer.zsh` uden netværk på opdigtede data: `OPLYSNINGER_TEST=<mappe>`; se toppen af filen.
- Data hentes af `tools/maal-ensartede-datoer/maal.ts --hent`. Den stopper, hvis en gæst kan se en person, der ikke er registreret som afdød.
