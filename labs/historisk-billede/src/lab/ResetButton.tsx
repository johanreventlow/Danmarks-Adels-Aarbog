export function ResetButton({ label, ariaLabel, disabled, onClick }: {
  label: string; ariaLabel: string; disabled: boolean; onClick: () => void;
}) {
  return (
    <button type="button" className="reset-button" disabled={disabled} aria-label={ariaLabel} onClick={onClick}>
      {label}
    </button>
  );
}

export const StandardReset = ({ name, disabled, onClick }: { name: string; disabled: boolean; onClick: () => void }) => (
  <ResetButton label="Nulstil til standard" ariaLabel={`Nulstil ${name} til standard`} disabled={disabled} onClick={onClick} />
);
