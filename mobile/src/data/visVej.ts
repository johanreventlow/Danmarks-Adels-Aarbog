export type VisVejValg = { etiket: 'Apple Maps' | 'Google Maps' | 'Kortapp'; url: string };

export function visVejValg(sted: { lat: number; lon: number; navn: string }, platform: 'ios' | 'android'): VisVejValg[] {
  const koordinat = `${sted.lat},${sted.lon}`;
  if (platform === 'ios') {
    return [
      { etiket: 'Apple Maps', url: `https://maps.apple.com/?daddr=${koordinat}` },
      { etiket: 'Google Maps', url: `https://www.google.com/maps/dir/?api=1&destination=${koordinat}` },
    ];
  }
  // Parenteserne uden om navnet hører til geo-formatet.
  const navn = encodeURIComponent(sted.navn).replace(/\(/g, '%28').replace(/\)/g, '%29');
  return [{ etiket: 'Kortapp', url: `geo:${koordinat}?q=${koordinat}(${navn})` }];
}
