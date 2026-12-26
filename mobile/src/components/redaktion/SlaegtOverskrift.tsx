// Overskriften over en slægts linjer i Redaktionens lister og vælgere.
import type { LaeserSlaegt } from '@daa/core';
import { View } from 'react-native';
import { IkkeUdgivet } from '../IkkeUdgivet';
import { Serif } from '../Typography';

export const SlaegtOverskrift = ({ slaegt }: { slaegt: LaeserSlaegt }) => (
  <View style={{ flexDirection: 'row', alignItems: 'center', gap: 8, paddingTop: 12, paddingBottom: 6 }}>
    <Serif size={18} accessibilityRole="header">{slaegt.navn}</Serif>
    {slaegt.ikkeUdgivet ? <IkkeUdgivet /> : null}
  </View>
);
