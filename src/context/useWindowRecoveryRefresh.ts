import { useEffect, useRef } from 'react';

export function useWindowRecoveryRefresh(refresh: () => void, enabled = true): void {
  const refreshRef = useRef(refresh);
  refreshRef.current = refresh;
  useEffect(() => {
    if (!enabled) return;
    const refreshOnFocus = () => refreshRef.current();
    const refreshOnVisibility = () => {
      if (typeof document === 'undefined' || document.visibilityState === 'visible') refreshRef.current();
    };
    window.addEventListener('focus', refreshOnFocus);
    document.addEventListener('visibilitychange', refreshOnVisibility);
    return () => {
      window.removeEventListener('focus', refreshOnFocus);
      document.removeEventListener('visibilitychange', refreshOnVisibility);
    };
  }, [enabled]);
}
