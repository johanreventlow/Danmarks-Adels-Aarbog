// Folgesvend-testene henter alle sider først (#622), så en side gengives i første omgang, og en gemt side i én test ikke
// afgør den næste.
import { hentSide } from '../components/Side';
import { SIDER } from '../sider';

export const hentAlleSider = () => Promise.all(Object.values(SIDER).map(hentSide));
