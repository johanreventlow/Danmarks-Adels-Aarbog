// Mærket på en slægt, der kun ses af redaktører, til den er udgivet (importens aktivering).
import { radius } from '@daa/theme';
import { T } from '../theme';

export function IkkeUdgivet({ navn }: { navn?: string }) {
  return (
    <span style={{ flex: 'none', fontFamily: T.sans, fontSize: 12, lineHeight: '16px', fontWeight: 600, padding: '3px 8px', borderRadius: radius.badge, border: `1px solid ${T.bordeaux}`, color: T.bordeaux, background: T.bordeauxTint, letterSpacing: 0, textTransform: 'none', whiteSpace: 'nowrap' }}>
      {navn ? `${navn}: ikke udgivet` : 'Ikke udgivet'}
    </span>
  );
}
