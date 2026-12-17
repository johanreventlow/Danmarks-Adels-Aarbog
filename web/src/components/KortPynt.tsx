// Kortpynt ovenpå kortfladen: kompasrose altid, kartouche (titelskilt) kun når der er en titel.
import './kortPynt.css';

const KOMPAS = `<svg viewBox="-50 -50 100 100" width="70" height="70"><g fill="none" stroke="#3d382f" stroke-width="0.8"><circle r="30"/><circle r="27"/></g><g fill="#221f1a"><path d="M0,-44 L5,0 L0,6 L-5,0Z"/><path d="M0,44 L5,0 L0,-6 L-5,0Z" fill="#f8f3e6" stroke="#221f1a" stroke-width="0.8"/><path d="M-36,0 L0,4 L4,0 L0,-4Z" fill="#f8f3e6" stroke="#221f1a" stroke-width="0.8"/><path d="M36,0 L0,4 L-4,0 L0,-4Z"/></g><text y="-46" text-anchor="middle" font-family="Cormorant Garamond,serif" font-size="13" font-weight="600" fill="#221f1a">N</text></svg>`;

export function KortPynt({ kartouche, underFiltre = false }: { kartouche?: string; underFiltre?: boolean }) {
  return (
    <>
      {kartouche && (
        <div className={underFiltre ? 'kartouche kartouche-under-filtre' : 'kartouche'}>
          <div className="k-indre">
            <div className="k-lille">Danmarks Adels Aarbog</div>
            <div className="k-titel">{kartouche}</div>
            <div className="k-lille">over Steder og Herregaarde</div>
          </div>
        </div>
      )}
      <div className={underFiltre ? 'kompas kompas-oppe' : 'kompas'} data-testid="kompasrose" aria-hidden="true" dangerouslySetInnerHTML={{ __html: KOMPAS }} />
    </>
  );
}
