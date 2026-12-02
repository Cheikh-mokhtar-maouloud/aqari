import { VERIFICATION_LEVELS, type VerificationLevel } from '@aqari/shared';
import { Ionicons } from '@expo/vector-icons';
import type { ComponentProps, ReactNode } from 'react';
import {
  ActivityIndicator,
  Pressable,
  ScrollView,
  StyleSheet,
  Text,
  TextInput,
  View,
  type StyleProp,
  type TextInputProps,
  type ViewStyle,
} from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { colors, radius, space } from '@/lib/theme';

export type IconName = ComponentProps<typeof Ionicons>['name'];

export function Screen({ children, scroll = true, padded = true }: { children: ReactNode; scroll?: boolean; padded?: boolean }) {
  const inner = <View style={[{ gap: space(4) }, padded && { padding: space(4) }]}>{children}</View>;
  return (
    <SafeAreaView style={{ flex: 1, backgroundColor: colors.bg }} edges={['bottom']}>
      {scroll ? (
        <ScrollView keyboardShouldPersistTaps="handled" contentContainerStyle={{ paddingBottom: space(10) }}>
          {inner}
        </ScrollView>
      ) : (
        <View style={[{ flex: 1 }, padded && { padding: space(4) }]}>{children}</View>
      )}
    </SafeAreaView>
  );
}

export function Button({
  title,
  onPress,
  variant = 'primary',
  loading,
  disabled,
  icon,
  style,
}: {
  title: string;
  onPress?: () => void;
  variant?: 'primary' | 'outline' | 'ghost' | 'danger';
  loading?: boolean;
  disabled?: boolean;
  icon?: IconName;
  style?: StyleProp<ViewStyle>;
}) {
  const bg = { primary: colors.primary, outline: 'transparent', ghost: 'transparent', danger: colors.danger }[variant];
  const fg = variant === 'primary' || variant === 'danger' ? '#fff' : colors.primary;
  return (
    <Pressable
      onPress={onPress}
      disabled={disabled || loading}
      style={({ pressed }) => [
        styles.button,
        { backgroundColor: bg, opacity: disabled ? 0.5 : pressed ? 0.85 : 1 },
        variant === 'outline' && { borderWidth: 1.5, borderColor: colors.primary },
        style,
      ]}
    >
      {loading ? (
        <ActivityIndicator color={fg} />
      ) : (
        <>
          {icon && <Ionicons name={icon} size={18} color={fg} />}
          <Text style={[styles.buttonText, { color: fg }]}>{title}</Text>
        </>
      )}
    </Pressable>
  );
}

export function Field({ label, error, required, children }: { label: string; error?: string; required?: boolean; children: ReactNode }) {
  return (
    <View style={{ gap: space(1.5) }}>
      <Text style={styles.label}>
        {label}
        {required && <Text style={{ color: colors.danger }}> *</Text>}
      </Text>
      {children}
      {!!error && <Text style={styles.error}>{error}</Text>}
    </View>
  );
}

export function Input(props: TextInputProps & { invalid?: boolean }) {
  const { invalid, style, ...rest } = props;
  return (
    <TextInput
      placeholderTextColor={colors.muted}
      {...rest}
      style={[styles.input, invalid && { borderColor: colors.danger }, props.multiline && { minHeight: 110, textAlignVertical: 'top' }, style]}
    />
  );
}

export function NumberInput({ value, onChange, placeholder, invalid }: { value: number | null | undefined; onChange: (v: number | null) => void; placeholder?: string; invalid?: boolean }) {
  return (
    <Input
      keyboardType="numeric"
      value={value == null ? '' : String(value)}
      placeholder={placeholder}
      invalid={invalid}
      onChangeText={(t) => {
        const clean = t.replace(/[^\d.]/g, '');
        onChange(clean === '' ? null : Number(clean));
      }}
    />
  );
}

export function Chip({ label, selected, onPress, icon }: { label: string; selected?: boolean; onPress?: () => void; icon?: IconName }) {
  return (
    <Pressable onPress={onPress} style={[styles.chip, selected && { backgroundColor: colors.primary, borderColor: colors.primary }]}>
      {icon && <Ionicons name={icon} size={14} color={selected ? '#fff' : colors.text} />}
      <Text style={{ color: selected ? '#fff' : colors.text, fontWeight: '600', fontSize: 13 }}>{label}</Text>
    </Pressable>
  );
}

export function ChipGroup<T extends string>({ options, value, onChange }: { options: Record<T, string>; value: T | null | undefined; onChange: (v: T) => void }) {
  return (
    <View style={styles.wrap}>
      {(Object.keys(options) as T[]).map((k) => (
        <Chip key={k} label={options[k]} selected={value === k} onPress={() => onChange(k)} />
      ))}
    </View>
  );
}

export function YesNo({ value, onChange }: { value: boolean | null | undefined; onChange: (v: boolean) => void }) {
  return (
    <View style={styles.wrap}>
      <Chip label="نعم" selected={value === true} onPress={() => onChange(true)} />
      <Chip label="لا" selected={value === false} onPress={() => onChange(false)} />
    </View>
  );
}

export function Stepper({ value, onChange, invalid }: { value: number | null | undefined; onChange: (v: number) => void; invalid?: boolean }) {
  const v = value ?? 0;
  return (
    <View style={[styles.stepper, invalid && { borderColor: colors.danger }]}>
      <Pressable hitSlop={8} onPress={() => onChange(Math.max(0, v - 1))}>
        <Ionicons name="remove-circle-outline" size={28} color={colors.primary} />
      </Pressable>
      <Text style={{ fontSize: 18, fontWeight: '700', minWidth: 28, textAlign: 'center' }}>{value == null ? '—' : v}</Text>
      <Pressable hitSlop={8} onPress={() => onChange(v + 1)}>
        <Ionicons name="add-circle-outline" size={28} color={colors.primary} />
      </Pressable>
    </View>
  );
}

export function Card({ children, style }: { children: ReactNode; style?: StyleProp<ViewStyle> }) {
  return <View style={[styles.card, style]}>{children}</View>;
}

export function SectionTitle({ children }: { children: ReactNode }) {
  return <Text style={styles.sectionTitle}>{children}</Text>;
}

export function Muted({ children }: { children: ReactNode }) {
  return <Text style={{ color: colors.muted, lineHeight: 20 }}>{children}</Text>;
}

export function VerificationBadge({ level, compact }: { level: VerificationLevel; compact?: boolean }) {
  if (level === 0) return null;
  const color = level === 3 ? colors.success : level === 2 ? colors.primary : colors.info;
  return (
    <View style={[styles.badge, { backgroundColor: color }]}>
      <Ionicons name={level === 3 ? 'shield-checkmark' : 'checkmark-circle'} size={12} color="#fff" />
      {!compact && <Text style={styles.badgeText}>{VERIFICATION_LEVELS[level]}</Text>}
    </View>
  );
}

export function Empty({ icon, title, hint, action }: { icon: IconName; title: string; hint?: string; action?: ReactNode }) {
  return (
    <View style={{ alignItems: 'center', padding: space(10), gap: space(3) }}>
      <Ionicons name={icon} size={48} color={colors.border} />
      <Text style={{ fontSize: 16, fontWeight: '700', color: colors.text }}>{title}</Text>
      {hint && <Text style={{ color: colors.muted, textAlign: 'center' }}>{hint}</Text>}
      {action}
    </View>
  );
}

export function Loading() {
  return (
    <View style={{ flex: 1, alignItems: 'center', justifyContent: 'center', padding: space(10) }}>
      <ActivityIndicator color={colors.primary} size="large" />
    </View>
  );
}

export function InfoRow({ icon, label, value }: { icon: IconName; label: string; value: ReactNode }) {
  return (
    <View style={styles.infoRow}>
      <Ionicons name={icon} size={18} color={colors.primary} />
      <Text style={{ color: colors.muted, flex: 1 }}>{label}</Text>
      <Text style={{ fontWeight: '700', color: colors.text }}>{value}</Text>
    </View>
  );
}

export const styles = StyleSheet.create({
  button: {
    minHeight: 50,
    borderRadius: radius.md,
    paddingHorizontal: space(5),
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'center',
    gap: space(2),
  },
  buttonText: { fontSize: 16, fontWeight: '700' },
  label: { fontSize: 14, fontWeight: '700', color: colors.text },
  error: { color: colors.danger, fontSize: 12 },
  input: {
    backgroundColor: '#fff',
    borderWidth: 1,
    borderColor: colors.border,
    borderRadius: radius.md,
    paddingHorizontal: space(3.5),
    paddingVertical: space(3),
    fontSize: 15,
    color: colors.text,
  },
  chip: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: 4,
    paddingHorizontal: space(3.5),
    paddingVertical: space(2),
    borderRadius: radius.pill,
    borderWidth: 1,
    borderColor: colors.border,
    backgroundColor: '#fff',
  },
  wrap: { flexDirection: 'row', flexWrap: 'wrap', gap: space(2) },
  stepper: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    borderWidth: 1,
    borderColor: colors.border,
    borderRadius: radius.md,
    backgroundColor: '#fff',
    paddingHorizontal: space(3),
    paddingVertical: space(2),
    width: 150,
  },
  card: { backgroundColor: colors.card, borderRadius: radius.lg, padding: space(4), gap: space(3), borderWidth: 1, borderColor: colors.border },
  sectionTitle: { fontSize: 17, fontWeight: '800', color: colors.text },
  badge: { flexDirection: 'row', alignItems: 'center', gap: 4, paddingHorizontal: 8, paddingVertical: 3, borderRadius: radius.pill, alignSelf: 'flex-start' },
  badgeText: { color: '#fff', fontSize: 11, fontWeight: '700' },
  infoRow: { flexDirection: 'row', alignItems: 'center', gap: space(2.5), paddingVertical: space(2), borderBottomWidth: 1, borderBottomColor: colors.border },
});
