// Ved læsning og login siger tabt forbindelse ikke noget om at gemme (#552). Opdigtede data.
import { fireEvent, render, screen } from '@testing-library/react-native';

const mockFejl = () => Promise.reject(new Error('Error: fetch failed: The network connection was lost.'));
jest.mock('expo-router', () => ({ useLocalSearchParams: () => ({ id: '900001' }), useRouter: () => ({ back: jest.fn() }) }));
jest.mock('../../TopBar', () => ({ TopBar: () => null }));
jest.mock('../SkrivePreviewSheet', () => ({ SkrivePreviewSheet: () => null }));
jest.mock('../../../data/redaktionRead', () => ({
  fetchSletPreview: () => mockFejl(), fetchRedaktionPersoner: () => mockFejl(),
  fetchHistorik: () => mockFejl(), fetchDoedeLinks: () => mockFejl(),
}));
jest.mock('../../../store/useStore', () => ({
  useStore: (sel: (s: unknown) => unknown) => sel({ dryRun: false, model: null, session: { user: { id: 'u1' } }, doSignIn: () => mockFejl() }),
}));
jest.mock('../../../lib/supabase', () => ({ supabase: null }));
jest.mock('../../SignedImage', () => ({ SignedImage: () => null }));
jest.mock('../../../lib/mediaUpload', () => ({
  pickImage: () => Promise.resolve({ uri: 'file:///eksempel.jpg', fileName: 'eksempel.jpg' }),
  buildVariants: () => Promise.resolve({ thumb: {}, medium: {}, large: {}, sha256: 'opdigtet' }),
}));
jest.mock('../../../data/mediaDedup', () => ({ fetchExistingMediaBySha: () => mockFejl() }));

import HistorikSkaerm from '../../../app/redaktion/historik/[id]';
import { LoginSheet } from '../LoginSheet';
import { MediaUploadSheet } from '../MediaUploadSheet';
import { MentionPicker } from '../MentionPicker';
import { SletBekraeftSheet } from '../SletBekraeftSheet';

const LAES = /Ingen forbindelse\. Prøv igen\./;

test('login', async () => {
  await render(<LoginSheet visible onClose={jest.fn()} />);
  await fireEvent.press(screen.getAllByText('Log ind').at(-1)!);
  expect(await screen.findByText(LAES)).toBeTruthy();
});

test('sletning: forhåndsvisningen hentes', async () => {
  await render(<SletBekraeftSheet personId="900001" onClose={jest.fn()} onDeleted={jest.fn()} onUafklaret={jest.fn()} />);
  expect(await screen.findByText(LAES)).toBeTruthy();
});

test('personvælger i teksten', async () => {
  await render(<MentionPicker onVælg={jest.fn()} onClose={jest.fn()} />);
  expect(await screen.findByText(LAES)).toBeTruthy();
});

test('ændringshistorik', async () => {
  await render(<HistorikSkaerm />);
  expect(await screen.findByText(LAES)).toBeTruthy();
});

test('billedupload: opslaget efter samme billede, før noget er sendt', async () => {
  const onGem = jest.fn();
  await render(<MediaUploadSheet target={{ afbildetPersonId: '900001' }} onClose={jest.fn()} onGem={onGem} />);
  await fireEvent.press(screen.getByText('Vælg billede fra bibliotek'));
  await fireEvent.press(await screen.findByText('Gem'));
  expect(await screen.findByText(LAES)).toBeTruthy();
  expect(onGem).not.toHaveBeenCalled();
});
