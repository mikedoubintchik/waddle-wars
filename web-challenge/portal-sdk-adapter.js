/**
 * Universal zero-dependency HTML5 game portal SDK adapter for Waddle Wars.
 * Supports CrazyGames SDK v3, Poki SDK, GamePix, and standalone fallback.
 * Handles gameplayStart, gameplayStop, happyTime, commercialBreak with audio
 * mute/pause hooks, and safe storage fallback for cookie-blocked portal iframes.
 */

export const SUPPORTED_PROVIDERS = Object.freeze([
  'crazygames',
  'poki',
  'gamepix',
  'standalone',
]);

/**
 * Create a resilient storage facade that falls back to an in-memory Map when
 * localStorage is unavailable or throws SecurityError inside sandboxed iframes.
 *
 * @param {object} [options]
 * @param {Storage|null} [options.storage]
 * @param {string} [options.prefix]
 */
export function createSafeStorage({ storage = null, prefix = 'waddle_wars:' } = {}) {
  const memory = new Map();
  let mode = 'memory';
  let backing = null;

  const candidate =
    storage !== null
      ? storage
      : typeof globalThis !== 'undefined' && 'localStorage' in globalThis
        ? safeReadLocalStorageRef()
        : null;

  if (candidate && typeof candidate.getItem === 'function' && typeof candidate.setItem === 'function') {
    const probeKey = `${prefix}__probe__`;
    try {
      candidate.setItem(probeKey, '1');
      if (typeof candidate.removeItem === 'function') {
        candidate.removeItem(probeKey);
      }
      backing = candidate;
      mode = 'localStorage';
    } catch {
      backing = null;
      mode = 'memory';
    }
  }

  function fullKey(key) {
    return `${prefix}${String(key)}`;
  }

  return {
    get mode() {
      return mode;
    },
    getItem(key) {
      const k = fullKey(key);
      if (backing) {
        try {
          const value = backing.getItem(k);
          return value === undefined ? null : value;
        } catch {
          backing = null;
          mode = 'memory';
        }
      }
      return memory.has(k) ? memory.get(k) : null;
    },
    setItem(key, value) {
      const k = fullKey(key);
      const serialized = String(value);
      memory.set(k, serialized);
      if (backing) {
        try {
          backing.setItem(k, serialized);
          return true;
        } catch {
          backing = null;
          mode = 'memory';
          return false;
        }
      }
      return true;
    },
    removeItem(key) {
      const k = fullKey(key);
      memory.delete(k);
      if (backing) {
        try {
          if (typeof backing.removeItem === 'function') {
            backing.removeItem(k);
          }
        } catch {
          backing = null;
          mode = 'memory';
        }
      }
    },
  };
}

function safeReadLocalStorageRef() {
  try {
    return globalThis.localStorage || null;
  } catch {
    return null;
  }
}

/**
 * Detect which HTML5 portal SDK global is present in the host environment.
 *
 * @param {object} [env]
 * @returns {'crazygames'|'poki'|'gamepix'|'standalone'}
 */
export function detectPortalProvider(env = globalThis) {
  if (!env || typeof env !== 'object') return 'standalone';
  if (env.CrazyGames && env.CrazyGames.SDK) return 'crazygames';
  if (env.PokiSDK) return 'poki';
  if (env.GamePix) return 'gamepix';
  return 'standalone';
}

/**
 * Create a normalized portal SDK adapter for the current runtime.
 *
 * @param {object} [options]
 * @param {object} [options.env] Host global object (defaults to globalThis)
 * @param {Storage|null} [options.storage] Optional explicit Storage instance
 * @param {(muted: boolean) => void} [options.onAudioMuteChange]
 * @param {(paused: boolean) => void} [options.onPauseChange]
 */
export function createPortalAdapter({
  env = globalThis,
  storage = null,
  onAudioMuteChange = () => {},
  onPauseChange = () => {},
} = {}) {
  const provider = detectPortalProvider(env);
  const safeStorage = createSafeStorage({ storage });

  let initialized = false;
  let gameplayActive = false;
  let adActive = false;

  function setSuspended(suspended) {
    adActive = Boolean(suspended);
    try {
      onAudioMuteChange(adActive);
    } catch {
      // Keep ad recovery safe even if host callback fails.
    }
    try {
      onPauseChange(adActive);
    } catch {
      // Keep ad recovery safe even if host callback fails.
    }
  }

  async function init() {
    if (initialized) {
      return { provider, initialized: true, storageMode: safeStorage.mode };
    }

    try {
      if (provider === 'crazygames') {
        const sdk = env.CrazyGames.SDK;
        if (typeof sdk.init === 'function') {
          await sdk.init();
        }
      } else if (provider === 'poki') {
        const sdk = env.PokiSDK;
        if (typeof sdk.init === 'function') {
          await sdk.init();
        }
      } else if (provider === 'gamepix') {
        const sdk = env.GamePix;
        if (typeof sdk.init === 'function') {
          await sdk.init();
        }
      }
      initialized = true;
      return { provider, initialized: true, storageMode: safeStorage.mode };
    } catch (error) {
      initialized = true;
      return {
        provider,
        initialized: false,
        storageMode: safeStorage.mode,
        error: error instanceof Error ? error.message : String(error),
      };
    }
  }

  function gameplayStart() {
    if (gameplayActive) return false;
    gameplayActive = true;

    try {
      if (provider === 'crazygames') {
        env.CrazyGames.SDK.game?.gameplayStart?.();
      } else if (provider === 'poki') {
        env.PokiSDK.gameplayStart?.();
      } else if (provider === 'gamepix') {
        env.GamePix.gameplayStart?.();
      }
    } catch {
      // Never crash gameplay on portal telemetry errors.
    }
    return true;
  }

  function gameplayStop() {
    if (!gameplayActive) return false;
    gameplayActive = false;

    try {
      if (provider === 'crazygames') {
        env.CrazyGames.SDK.game?.gameplayStop?.();
      } else if (provider === 'poki') {
        env.PokiSDK.gameplayStop?.();
      } else if (provider === 'gamepix') {
        env.GamePix.gameplayStop?.();
      }
    } catch {
      // Never crash gameplay on portal telemetry errors.
    }
    return true;
  }

  function happyTime() {
    try {
      if (provider === 'crazygames') {
        env.CrazyGames.SDK.game?.happytime?.();
        return true;
      }
      if (provider === 'poki') {
        if (typeof env.PokiSDK.happyTime === 'function') {
          env.PokiSDK.happyTime();
          return true;
        }
        return false;
      }
      if (provider === 'gamepix') {
        if (typeof env.GamePix.happyMoment === 'function') {
          env.GamePix.happyMoment();
          return true;
        }
        return false;
      }
      return false;
    } catch {
      return false;
    }
  }

  async function commercialBreak({ type = 'midgame' } = {}) {
    if (adActive) {
      return { shown: false, provider, reason: 'ad_in_progress' };
    }

    const adType = type === 'rewarded' ? 'rewarded' : 'midgame';
    const wasPlaying = gameplayActive;
    if (wasPlaying) {
      gameplayStop();
    }

    setSuspended(true);

    try {
      if (provider === 'crazygames') {
        const adApi = env.CrazyGames.SDK.ad;
        if (!adApi || typeof adApi.requestAd !== 'function') {
          return { shown: false, provider, reason: 'unsupported' };
        }
        return await new Promise((resolve) => {
          try {
            adApi.requestAd(adType, {
              adStarted: () => {},
              adFinished: () => resolve({ shown: true, provider }),
              adError: (err) =>
                resolve({
                  shown: false,
                  provider,
                  error: err instanceof Error ? err.message : String(err || 'ad_error'),
                }),
            });
          } catch (err) {
            resolve({
              shown: false,
              provider,
              error: err instanceof Error ? err.message : String(err),
            });
          }
        });
      }

      if (provider === 'poki') {
        const sdk = env.PokiSDK;
        const fn = adType === 'rewarded' ? sdk.rewardedBreak : sdk.commercialBreak;
        if (typeof fn !== 'function') {
          return { shown: false, provider, reason: 'unsupported' };
        }
        const result = await fn.call(sdk, () => {});
        const shown = adType === 'rewarded' ? Boolean(result) : true;
        return { shown, provider };
      }

      if (provider === 'gamepix') {
        const sdk = env.GamePix;
        const fn = adType === 'rewarded' ? sdk.rewardAd : sdk.interstitialAd;
        if (typeof fn !== 'function') {
          return { shown: false, provider, reason: 'unsupported' };
        }
        const res = await fn.call(sdk);
        const shown = res && typeof res === 'object' ? Boolean(res.success) : Boolean(res ?? true);
        return { shown, provider };
      }

      return { shown: false, provider: 'standalone', reason: 'standalone' };
    } catch (error) {
      return {
        shown: false,
        provider,
        error: error instanceof Error ? error.message : String(error),
      };
    } finally {
      setSuspended(false);
    }
  }

  return {
    provider,
    storage: safeStorage,
    get initialized() {
      return initialized;
    },
    get isGameplayActive() {
      return gameplayActive;
    },
    get isAdActive() {
      return adActive;
    },
    init,
    gameplayStart,
    gameplayStop,
    happyTime,
    commercialBreak,
  };
}

if (typeof globalThis !== 'undefined' && typeof globalThis.window !== 'undefined') {
  globalThis.window.WaddlePortalSDK = {
    SUPPORTED_PROVIDERS,
    createSafeStorage,
    detectPortalProvider,
    createPortalAdapter,
  };
}
