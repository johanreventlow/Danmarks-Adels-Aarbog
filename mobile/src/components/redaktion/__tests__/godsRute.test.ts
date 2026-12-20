import { godsRuteMedForvalg } from '../godsRute';

const fs = require('fs') as typeof import('fs');
const path = require('path') as typeof import('path');

describe('godsRuteMedForvalg (#749)', () => {
  it('giver godsets skærm med personen forvalgt', () => {
    expect(godsRuteMedForvalg('7', { objektId: '3', navn: 'Testgård' })).toEqual({
      pathname: '/redaktion/entitet/materiale',
      params: { type: 'gods', id: '3', navn: 'Testgård', forvalgtPersonId: '7' },
    });
  });

  it('personsiden bruger ruten og skriver ikke længere tilfoejRelation for estate', () => {
    const kilde = fs.readFileSync(path.join(__dirname, '../../../app/redaktion/person/[id].tsx'), 'utf8');
    expect(kilde).toContain('godsRuteMedForvalg');
    // vælgeren lukkes først, navigationen venter på interaktioner (én Modal ad gangen på iOS)
    expect(kilde).toMatch(/v\.objektType === 'estate'\) \{\s*setPickerType\(null\);\s*InteractionManager\.runAfterInteractions\(\(\) => router\.push\(godsRuteMedForvalg/);
    // tilfoejRelation sendes kun fra RelTilfoejSheet (organisation), aldrig direkte for estate
    expect(kilde).not.toMatch(/tilfoejRelation[^\n]*estate/);
  });
});
