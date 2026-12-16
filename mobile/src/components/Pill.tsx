import { StyleSheet, Text, View } from 'react-native';
import { colors, radii, spacing, typography } from '@/theme';

type PillProps = {
  label: string;
  tone?: 'teal' | 'coral' | 'neutral';
};

export function Pill({ label, tone = 'neutral' }: PillProps) {
  return (
    <View style={[styles.pill, styles[tone]]}>
      <Text style={[styles.label, tone === 'neutral' ? styles.neutralLabel : styles.colorLabel]}>{label}</Text>
    </View>
  );
}

const styles = StyleSheet.create({
  pill: {
    alignSelf: 'flex-start',
    borderRadius: radii.pill,
    paddingHorizontal: spacing.md,
    paddingVertical: spacing.xs,
  },
  teal: {
    backgroundColor: colors.primarySoft,
  },
  coral: {
    backgroundColor: colors.accentSoft,
  },
  neutral: {
    backgroundColor: colors.surfaceMuted,
  },
  label: {
    ...typography.small,
    fontWeight: '700',
  },
  colorLabel: {
    color: colors.text,
  },
  neutralLabel: {
    color: colors.textMuted,
  },
});
