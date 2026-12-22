// @vitest-environment jsdom
import { act, render, screen } from '@testing-library/react';
import { ErrorBoundary } from '../ErrorBoundary';

function Boom(): never {
  throw new Error('kaboom');
}

describe('ErrorBoundary', () => {
  it('renderer børn normalt når intet fejler', () => {
    render(<ErrorBoundary><div>hej</div></ErrorBoundary>);
    expect(screen.getByText('hej')).toBeTruthy();
  });

  it('viser fallback-UI når et barn kaster', () => {
    const spy = vi.spyOn(console, 'error').mockImplementation(() => {});
    render(<ErrorBoundary><Boom /></ErrorBoundary>);
    expect(screen.getByText('Noget gik galt.')).toBeTruthy();
    expect(screen.getByText('Genindlæs siden')).toBeTruthy();
    spy.mockRestore();
  });

  it('Tilbage fører væk fra fejlen (#820, R38-01)', () => {
    const spy = vi.spyOn(console, 'error').mockImplementation(() => {});
    let fejler = true;
    const Side = () => { if (fejler) throw new Error('kaboom'); return <div>forrige side</div>; };
    render(<ErrorBoundary><Side /></ErrorBoundary>);
    fejler = false;
    act(() => { window.dispatchEvent(new PopStateEvent('popstate')); });
    expect(screen.getByText('forrige side')).toBeTruthy();
    spy.mockRestore();
  });
});
