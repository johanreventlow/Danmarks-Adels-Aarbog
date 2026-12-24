# Kildetekster til gennemsyn (#552, etape 2c)

Fra etape 2c ser læserne redaktionens oplysninger med kilde. Derfor skal de kildetekster, redaktionen har skrevet, læses igennem først:
ingen af dem må nævne nulevende eller andet, der ikke skal være offentligt.

**Kun projektejeren kører kommandoen og læser listen.** Indsæt den ikke i en chat, og læg den ikke i repoet.

```sh
zsh tools/redaktion-kildetekster/hent.zsh
```

Kommandoen læser kun. Skærmen viser et antal og den linje, der åbner listen i browseren. Listen har én række pr. forskellig tekst, med hvor
mange oplysninger den står på, hvor mange af dem gæster kan se, og op til fem fakta- og person-id'er.

- **Teksten er i orden:** gør ingenting.
- **Teksten skal ændres:** åbn personen i Redaktionen (`/redaktion/person/<person-id>`), tryk »Ret« ved oplysningen, og skriv en ny kildetekst.
  Kør kommandoen igen bagefter, og se, at den gamle tekst er væk.

Slet `~/.private/redaktion-kildetekster/`, når gennemsynet er færdigt.
