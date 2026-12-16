import { Redirect, Tabs, router, useFocusEffect } from 'expo-router';
import { Images, ListChecks, MessageCircle, Settings } from 'lucide-react-native';
import { useCallback, useEffect, useState } from 'react';
import { ActivityIndicator, Pressable, StyleSheet, Text, View } from 'react-native';
import { AiConsentSheet } from '@/components/AiConsentSheet';
import { useSession } from '@/hooks/useSession';
import { t } from '@/i18n';
import { hasAiConsent, saveAiConsent } from '@/privacy/aiConsentStore';
import { colors, radii, shadows, spacing, typography } from '@/theme';

export default function AppLayout() {
  const { profile, status } = useSession();
  const [showAiConsent, setShowAiConsent] = useState(false);
  const showKbBanner = Boolean(
    profile?.business &&
      !profile.business.knowledge_base_present &&
      profile.business.knowledge_base_length === 0,
  );

  useEffect(() => {
    if (status !== 'authenticated') return;

    let active = true;
    hasAiConsent().then((granted) => {
      if (active && !granted) setShowAiConsent(true);
    });

    return () => {
      active = false;
    };
  }, [status]);

  useFocusEffect(
    useCallback(() => {
      if (status !== 'authenticated') return;

      let active = true;
      hasAiConsent().then((granted) => {
        if (active && !granted) setShowAiConsent(true);
      });

      return () => {
        active = false;
      };
    }, [status]),
  );

  if (status === 'loading') {
    return (
      <View style={styles.center}>
        <ActivityIndicator color={colors.primary} />
      </View>
    );
  }

  if (status !== 'authenticated') {
    return <Redirect href="/(auth)/login" />;
  }

  return (
    <>
      <Tabs
        screenOptions={{
          header: showKbBanner ? KnowledgeBaseBanner : undefined,
          headerShown: showKbBanner,
          tabBarActiveTintColor: colors.primaryPressed,
          tabBarInactiveTintColor: colors.textMuted,
          tabBarLabelStyle: styles.tabLabel,
          tabBarStyle: styles.tabBar,
          tabBarItemStyle: styles.tabItem,
        }}
      >
        <Tabs.Screen
          name="index"
          options={{
            title: t('tabs.posts'),
            tabBarIcon: ({ color, size }) => <ListChecks color={color} size={size} />,
          }}
        />
        <Tabs.Screen
          name="generate"
          options={{
            href: null,
          }}
        />
        <Tabs.Screen
          name="posts/index"
          options={{
            href: null,
          }}
        />
        <Tabs.Screen
          name="posts/[id]"
          options={{
            href: null,
          }}
        />
        <Tabs.Screen
          name="onboarding"
          options={{
            title: t('tabs.knowledge'),
            tabBarIcon: ({ color, size }) => <MessageCircle color={color} size={size} />,
          }}
        />
        <Tabs.Screen
          name="media"
          options={{
            title: t('tabs.media'),
            tabBarIcon: ({ color, size }) => <Images color={color} size={size} />,
          }}
        />
        <Tabs.Screen
          name="settings"
          options={{
            title: t('tabs.settings'),
            tabBarIcon: ({ color, size }) => <Settings color={color} size={size} />,
          }}
        />
      </Tabs>
      <AiConsentSheet
        visible={showAiConsent}
        onAccept={() => {
          void saveAiConsent().then(() => setShowAiConsent(false));
        }}
        onCancel={() => setShowAiConsent(false)}
      />
    </>
  );
}

function KnowledgeBaseBanner() {
  return (
    <Pressable accessibilityRole="button" onPress={() => router.push('/(app)/onboarding')} style={styles.kbBanner}>
      <View style={styles.kbIcon}>
        <MessageCircle color={colors.accentPressed} size={20} />
      </View>
      <View style={styles.kbCopy}>
        <Text style={styles.kbTitle}>{t('appBanner.kbEmpty.title')}</Text>
        <Text style={styles.kbBody}>{t('appBanner.kbEmpty.body')}</Text>
      </View>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  center: {
    flex: 1,
    alignItems: 'center',
    justifyContent: 'center',
    backgroundColor: colors.background,
  },
  tabBar: {
    backgroundColor: colors.surface,
    borderTopColor: colors.border,
    borderTopLeftRadius: radii.lg,
    borderTopRightRadius: radii.lg,
    height: 86,
    paddingBottom: 18,
    paddingTop: 10,
  },
  tabItem: {
    borderRadius: radii.md,
  },
  tabLabel: {
    fontSize: 12,
    fontWeight: '700',
  },
  kbBanner: {
    ...shadows.card,
    alignItems: 'center',
    backgroundColor: colors.surface,
    borderBottomColor: colors.border,
    borderBottomWidth: 1,
    flexDirection: 'row',
    gap: spacing.md,
    paddingHorizontal: spacing.lg,
    paddingVertical: spacing.md,
  },
  kbIcon: {
    alignItems: 'center',
    backgroundColor: colors.accentSoft,
    borderRadius: radii.md,
    height: 42,
    justifyContent: 'center',
    width: 42,
  },
  kbCopy: {
    flex: 1,
    gap: spacing.xs,
  },
  kbTitle: {
    ...typography.label,
    color: colors.text,
  },
  kbBody: {
    ...typography.small,
    color: colors.textMuted,
  },
});
