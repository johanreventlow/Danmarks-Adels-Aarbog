# Tredjepartskode og inspiration

## godot-money-engraving-shader

[Godot Money Engraving Shader](https://github.com/sjvnnings/godot-money-engraving-shader)
af sjvnnings. `get_sin_fill` er omsat til en sinusmoduleret linjefase
i output-pixels. `get_ripple_coord` og `rotate_vector` er omsat til en
afstandsstyret rotation af linjefeltet om et justerbart centrum.
Princippet fra `hard_mix` (tærskel på mønster og gråtone) er omsat til
antialiaseret sammenligning af en foldet savtak og en toneafhængig bredde.
Det findes i `methods/engraving.ts`, `gl/engraving-shader.ts` og den
fælles stregdækning i `methods/line-math.ts` og `gl/line-shader.ts`.

```text
MIT License

Copyright (c) 2021 sjvnnings

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

```

## sketch

[sketch](https://github.com/spite/sketch) af thespite (Jaume Sanchez).
`aastep.js` inspirerer smoothstep over et faseafledt pixelfodaftryk i
`methods/line-math.ts` og `gl/line-shader.ts`. Her kombineres de to
stregkanters bidrag og bruger ens differenser på CPU og WebGL.
Den radiusafhængige spiral i `lines.js` indgår som en del af den
radiale rotation i kobberstik. `sobel.js` og `luma.js` inspirerer
henholdsvis Sobel-kernen og det vægtede RGB-produkt i forbehandlingen.
Luminansen bruger laboratoriets eksisterende Rec. 709-vægte fra
`color.ts`.

```text
MIT License

Copyright (c) 2020 thespite

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

```
