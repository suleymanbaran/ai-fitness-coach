import { useEffect, useRef, useState } from "react";
import { isNetworkLikeError, readCache, writeCache } from "./offlineStore";

export function useFetch<T>(fn: () => Promise<T>, deps: unknown[]) {
  const [data, setData] = useState<T | null>(null);
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(true);
  const [nonce, setNonce] = useState(0);

  useEffect(() => {
    let alive = true;
    setLoading(true);
    fn()
      .then((result) => {
        if (alive) {
          setData(result);
          setError("");
        }
      })
      .catch((err: unknown) => {
        if (alive) setError(err instanceof Error ? err.message : String(err));
      })
      .finally(() => {
        if (alive) setLoading(false);
      });
    return () => {
      alive = false;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [...deps, nonce]);

  return { data, error, loading, reload: () => setNonce((n) => n + 1), setData };
}

export function useCachedFetch<T>(cacheKey: string | null, fn: () => Promise<T>, deps: unknown[]) {
  const [data, setData] = useState<T | null>(() => (cacheKey ? readCache<T>(cacheKey) : null));
  const [error, setError] = useState("");
  const [loading, setLoading] = useState<boolean>(() => !(cacheKey && readCache<T>(cacheKey) !== null));
  const [stale, setStale] = useState(false);
  const [nonce, setNonce] = useState(0);
  const prevKeyRef = useRef<string | null>(cacheKey);

  useEffect(() => {
    let alive = true;
    const keyChanged = prevKeyRef.current !== cacheKey;
    prevKeyRef.current = cacheKey;

    const cached = cacheKey ? readCache<T>(cacheKey) : null;
    if (keyChanged) {
      setData(cached);
    }

    const hasLocal = cached !== null || (!keyChanged && data !== null);
    if (!hasLocal) {
      setLoading(true);
    }

    if (typeof navigator !== "undefined" && !navigator.onLine) {
      if (alive) {
        if (cached !== null) {
          setData(cached);
          setStale(true);
          setError("");
        } else {
          setError("Offline — no cached data yet.");
        }
        setLoading(false);
      }
      return () => {
        alive = false;
      };
    }

    fn()
      .then((result) => {
        if (cacheKey) writeCache(cacheKey, result);
        if (alive) {
          setData(result);
          setError("");
          setStale(false);
        }
      })
      .catch((err: unknown) => {
        if (!alive) return;
        const latestCached = cacheKey ? readCache<T>(cacheKey) : null;
        if (latestCached !== null) {
          setData(latestCached);
          setStale(true);
          setError(isNetworkLikeError(err) ? "" : err instanceof Error ? err.message : String(err));
        } else {
          setError(err instanceof Error ? err.message : String(err));
        }
      })
      .finally(() => {
        if (alive) setLoading(false);
      });

    return () => {
      alive = false;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [cacheKey, ...deps, nonce]);

  return { data, error, loading, stale, reload: () => setNonce((n) => n + 1), setData };
}

export function todayISO(): string {
  const now = new Date();
  const month = String(now.getMonth() + 1).padStart(2, "0");
  const day = String(now.getDate()).padStart(2, "0");
  return `${now.getFullYear()}-${month}-${day}`;
}
