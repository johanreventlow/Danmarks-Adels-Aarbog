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
    // navigationen sker først i onLukket, når vælgerens Modal faktisk er lukket
    expect(kilde).toMatch(/onLukket=\{\(\) => \{[\s\S]*?setPickerType\(null\);[\s\S]*?router\.push\(godsRuteMedForvalg\(id!, v\)/);
    expect(kilde).not.toMatch(/InteractionManager/);
    // tilfoejRelation sendes kun fra RelTilfoejSheet (organisation), aldrig direkte for estate
    expect(kilde).not.toMatch(/tilfoejRelation[^\n]*estate/);
  });
});
