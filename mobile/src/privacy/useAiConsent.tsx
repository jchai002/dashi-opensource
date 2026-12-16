import { useCallback, useRef, useState } from 'react';
import { AiConsentSheet } from '@/components/AiConsentSheet';
import { hasAiConsent, saveAiConsent } from './aiConsentStore';

export function useAiConsent() {
  const pendingActionRef = useRef<(() => void | Promise<void>) | null>(null);
  const [visible, setVisible] = useState(false);

  const requestAiConsent = useCallback(async (action: () => void | Promise<void>) => {
    if (await hasAiConsent()) {
      void action();
      return;
    }

    pendingActionRef.current = action;
    setVisible(true);
  }, []);

  const acceptAiConsent = useCallback(async () => {
    await saveAiConsent();
    setVisible(false);

    const action = pendingActionRef.current;
    pendingActionRef.current = null;
    void action?.();
  }, []);

  const cancelAiConsent = useCallback(() => {
    pendingActionRef.current = null;
    setVisible(false);
  }, []);

  return {
    requestAiConsent,
    aiConsentSheet: (
      <AiConsentSheet
        visible={visible}
        onAccept={() => void acceptAiConsent()}
        onCancel={cancelAiConsent}
      />
    ),
  };
}
