import { describe, expect, it } from 'vitest';
import { bygKortNoegle, kortEtiket, pinStatus } from '../FeedStyring';

describe('kortEtiket (#552)', () => {
  const navn = (id: string) => (id === '7' ? 'Test Testesen' : undefined);
  const titel = (id: string) => (id === '9' ? 'En prøvehistorie' : undefined);
  it('viser navn eller titel for kendte mål', () => {
    expect(kortEtiket('portrait:7', navn, titel)).toBe('Portræt · Test Testesen');
    expect(kortEtiket('story:9', navn, titel)).toBe('Historie · En prøvehistorie');
  });
  it('falder tilbage til den rå nøgle for ukendte mål og andre korttyper', () => {
    expect(kortEtiket('portrait:8', navn, titel)).toBe('portrait:8');
    expect(kortEtiket('story:10', navn, titel)).toBe('story:10');
    expect(kortEtiket('arkiv:3', navn, titel)).toBe('arkiv:3');
  });
});

describe('FeedStyring helpers', () => {
  it('bygger de tre kendte kortnøgler', () => {
    expect(bygKortNoegle('portrait', 7)).toBe('portrait:7');
    expect(bygKortNoegle('story', '9')).toBe('story:9');
    expect(bygKortNoegle('arkiv', 3)).toBe('arkiv:3');
  });

  it('klassificerer kendte og dinglende portrait/story samt ukendt arkiv', () => {
    const persons = new Set(['7']); const stories = new Set(['9']);
    expect(pinStatus('portrait:7', persons, stories)).toBe('ok');
    expect(pinStatus('portrait:8', persons, stories)).toBe('dinglende');
    expect(pinStatus('story:9', persons, stories)).toBe('ok');
    expect(pinStatus('story:10', persons, stories)).toBe('dinglende');
    expect(pinStatus('arkiv:3', persons, stories)).toBe('ukendt');
  });
});
