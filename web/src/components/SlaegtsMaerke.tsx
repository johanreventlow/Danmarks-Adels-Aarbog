// Slægtens lille mærke (slægtsbjælken, slægtsregistret, personsidens slægtskort).
// Dekorativt: navnet står altid ved siden af, så billedet har tom alt og aria-hidden.
// På personsiden får mærket personens linjer med og viser personens eget våben, ellers linjens (personensVaaben i @daa/core).
// Farve, hvor slægten er emnet; blæk (aarbogstone) i slægtsbjælken og ved navnet på forsidens personkort (decisions 2027-01-01).
// Med årbogstone tegnes det gennem årbogsfiltret, så ét farvebillede kan være både våben og mærke; hvert mærke
// definerer da sit eget filter (eller bruger faellesFilterId, som siden selv har monteret), fordi et url(#…) til et filter, der ikke findes, kan få billedet til at forsvinde.
import { useId, type ReactNode } from 'react';
import { personensVaaben } from '@daa/core';
import type { Slaegt } from '../data/nav';
import { useSlaegtsVaaben } from '../data/useSlaegtsVaaben';
import { SignedImg } from './SignedImg';
import { AarbogsfotoFilter } from './feed/AarbogsfotoFilter';

export const MAERKE_I_AARBOGSTONE = false;

const INGEN_LINJER: readonly string[] = [];

export function SlaegtsMaerke({ slaegt, linjeIder = INGEN_LINJER, personIder, size, monogram, aarbogstone = MAERKE_I_AARBOGSTONE, faellesFilterId }: {
  slaegt: Slaegt; linjeIder?: readonly string[]; personIder?: readonly string[]; size: number; monogram: ReactNode; aarbogstone?: boolean; faellesFilterId?: string;
}) {
  const egetId = `daa-maerke-${useId().replace(/[^a-zA-Z0-9_-]/g, '')}`;
  const filterId = faellesFilterId ?? egetId;
  const oversigt = useSlaegtsVaaben(slaegt.slug);
  const maerke = oversigt ? personensVaaben(oversigt, linjeIder, personIder)?.maerke : null;
  // Mærket er 32-56 px: den lille billedudgave rækker (thumbUrl falder selv tilbage til url).
  const src = maerke?.thumbUrl ?? maerke?.url;
  if (!src) return <>{monogram}</>;
  return (
    <>
      {aarbogstone && !faellesFilterId && <AarbogsfotoFilter id={filterId} vaaben />}
      <SignedImg src={src} alt="" aria-hidden="true" width={size} height={size}
        style={{ display: 'block', width: size, height: size, objectFit: 'contain', flex: 'none', ...(aarbogstone ? { filter: `url(#${filterId})` } : {}) }} />
    </>
  );
}
