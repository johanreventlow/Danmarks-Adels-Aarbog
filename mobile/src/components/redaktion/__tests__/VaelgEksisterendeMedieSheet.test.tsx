import { fireEvent, render, screen } from '@testing-library/react-native';
import { VaelgEksisterendeMedieSheet } from '../VaelgEksisterendeMedieSheet';
import type { MediaBibliotekPost } from '../../../data/redaktionRead';

const mockFetchMediaBibliotek = jest.fn();
jest.mock('../../../data/redaktionRead', () => ({
  fetchMediaBibliotek: () => mockFetchMediaBibliotek(),
}));
jest.mock('../../../lib/media', () => ({
  useMediaAndThumbUris: () => ({ uris: {}, thumbUris: {} }),
}));

function medie(id: string, titel: string, slags = 'våben'): MediaBibliotekPost {
  return {
    id, slags, titel, storagePath: `${id}.jpg`, kunstner: null, datering: null, rettighederStatus: 'ukendt',
    mimeType: 'image/jpeg', byteSize: 100, bredde: 10, hoejde: 20, originalFilnavn: `${id}.jpg`,
    uploadStatus: 'klar', maaPubliceres: true, createdAt: null, thumbStoragePath: null, primaer: false,
    antalAfbildet: 1, antalMentions: 0, koeer: [],
  };
}

test('viser billeder, subjektet ikke har, og sender tilknytMedia for det valgte', async () => {
  mockFetchMediaBibliotek.mockResolvedValue([
    medie('11', 'Allerede tilknyttet'), medie('12', 'Skjold i farver'), medie('13', 'Gammelt portræt', 'portræt'),
  ]);
  const onVaelg = jest.fn();
  render(<VaelgEksisterendeMedieSheet maalType="coat_of_arms" maalId="3" harAllerede={['11']}
    onVaelg={onVaelg} onClose={jest.fn()} />);

  await screen.findByText('Skjold i farver');
  expect(screen.queryByText('Allerede tilknyttet')).toBeNull();

  fireEvent.changeText(screen.getByPlaceholderText(/Søg/), 'skjold');
  expect(screen.queryByText('Gammelt portræt')).toBeNull();

  fireEvent.press(screen.getByTestId('vaelg-eksisterende-12'));
  expect(onVaelg).toHaveBeenCalledWith({
    art: 'tilknytMedia', subjektType: 'media', subjektId: '12', mediaId: '12',
    payload: { maalType: 'coat_of_arms', maalId: '3' },
  });
}, 20000); // første test i en kold jest-kørsel transformerer hele modultræet

test('siger til, når billederne ikke kan hentes', async () => {
  mockFetchMediaBibliotek.mockRejectedValue(new Error('net'));
  render(<VaelgEksisterendeMedieSheet maalType="estate" maalId="5" harAllerede={[]} onVaelg={jest.fn()} onClose={jest.fn()} />);
  await screen.findByText('Kunne ikke hente billederne.');
});
