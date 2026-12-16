import { createContext, PropsWithChildren, useCallback, useContext, useEffect, useMemo, useState } from 'react';
import type { SupportedLocale } from './index';
import { currentLocale, setCurrentLocale, subscribeLocale } from './index';
import { getStoredLocale, saveStoredLocale } from './localeStore';

type I18nContextValue = {
  locale: SupportedLocale;
  setLocale: (locale: SupportedLocale) => Promise<void>;
};

const I18nContext = createContext<I18nContextValue | null>(null);

export function I18nProvider({ children }: PropsWithChildren) {
  const [locale, setLocaleState] = useState<SupportedLocale>(currentLocale);

  useEffect(() => {
    const unsubscribe = subscribeLocale(setLocaleState);

    void getStoredLocale().then((storedLocale) => {
      if (storedLocale) setCurrentLocale(storedLocale);
    });

    return unsubscribe;
  }, []);

  const setLocale = useCallback(async (nextLocale: SupportedLocale) => {
    setCurrentLocale(nextLocale);
    await saveStoredLocale(nextLocale);
  }, []);

  const value = useMemo(() => ({ locale, setLocale }), [locale, setLocale]);

  return <I18nContext.Provider value={value}>{children}</I18nContext.Provider>;
}

export function useAppLocale() {
  const context = useContext(I18nContext);

  if (!context) {
    throw new Error('useAppLocale must be used inside I18nProvider');
  }

  return context;
}
