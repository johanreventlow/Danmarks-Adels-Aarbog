// Et gentaget gem efter et udeblevet svar kan blive afvist, fordi det første nåede frem: sig det på dansk.
jest.mock('../../lib/supabase', () => ({ supabase: null }));
import { oversaetFejl } from '../redaktionWrite';

it('oversætter en forældet biografitilstand', () => {
  expect(oversaetFejl('NARRATIVE_RECORD_STATE_STALE'))
    .toBe('Teksten er ændret, siden du hentede den, måske af dit eget gem. Luk, og se efter, før du gemmer igen.');
});
