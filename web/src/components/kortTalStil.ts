// Tallets farve og halo på kortets segl (kort spor 4). Ren funktion, så reglen kan testes uden kort.
// Et samlet segl har fyldt (bordeaux/grå) bund og hvidt tal i midten; er det hult (papirbund), står tallet i
// bordeaux/grå med papirhalo, som ved enkeltsegl (hvidt på papir ville være usynligt).
import type { ExpressionSpecification } from 'maplibre-gl';

export type TalStil = { farve: ExpressionSpecification; halo: ExpressionSpecification };

export function talStil(farver: { bordeaux: string; inkMuted: string }): TalStil {
  const art: ExpressionSpecification = ['get', 'art'];
  const variant: ExpressionSpecification = ['get', 'variant'];
  const fyldtSamlet: ExpressionSpecification = [
    'all', ['==', art, 'samlet'], ['any', ['==', variant, 'fuld'], ['==', variant, 'graa']],
  ];
  const graa: ExpressionSpecification = ['any', ['==', variant, 'graa'], ['==', variant, 'graa-hul']];
  return {
    farve: ['case', fyldtSamlet, '#fff', graa, farver.inkMuted, farver.bordeaux],
    halo: ['case', fyldtSamlet, 'rgba(0,0,0,0)', 'rgba(248,243,230,0.9)'],
  };
}
