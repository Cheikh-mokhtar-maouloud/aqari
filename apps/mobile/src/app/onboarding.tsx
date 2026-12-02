import { TERMS_VERSION, type UserRole } from '@aqari/shared';
import { Ionicons } from '@expo/vector-icons';
import { Link } from 'expo-router';
import { useState } from 'react';
import { Pressable, Text, View } from 'react-native';
import { Button, Card, Field, Input, Muted, Screen, type IconName } from '@/components/ui';
import { useAuth } from '@/lib/auth';
import { errorMessage, supabase } from '@/lib/supabase';
import { colors } from '@/lib/theme';

const ROLE_OPTIONS: { role: Exclude<UserRole, 'admin'>; title: string; hint: string; icon: IconName }[] = [
  { role: 'client', title: 'أبحث عن عقار', hint: 'أريد أن أشتري أو أستأجر منزلاً أو أرضاً', icon: 'search' },
  { role: 'owner', title: 'مالك', hint: 'أريد أن أعرض منزلي أو أرضي للبيع أو الكراء', icon: 'home' },
  { role: 'agent', title: 'سمسار / وكيل عقاري', hint: 'أعرض عقارات نيابة عن ملاكها', icon: 'briefcase' },
];

export default function Onboarding() {
  const { session, refreshProfile } = useAuth();
  const [role, setRole] = useState<Exclude<UserRole, 'admin'>>('client');
  const [name, setName] = useState('');
  const [agency, setAgency] = useState('');
  const [accepted, setAccepted] = useState(false);
  const [error, setError] = useState<string>();
  const [loading, setLoading] = useState(false);

  const lists = role !== 'client';

  async function save() {
    if (name.trim().length < 3) return setError('اكتب اسمك الكامل');
    if (lists && !accepted) return setError('يجب قبول الشروط واتفاقية العمولة لعرض العقارات');
    setLoading(true);
    const { error } = await supabase
      .from('profiles')
      .update({
        full_name: name.trim(),
        role,
        agency_name: role === 'agent' ? agency.trim() || null : null,
        terms_accepted_at: accepted ? new Date().toISOString() : null,
        terms_version: accepted ? TERMS_VERSION : null,
      })
      .eq('id', session!.user.id);
    setLoading(false);
    if (error) return setError(errorMessage(error));
    await refreshProfile();
  }

  return (
    <Screen>
      <Field label="الاسم الكامل" required>
        <Input value={name} onChangeText={setName} placeholder="مثال: محمد ولد أحمد" />
      </Field>

      <Text style={{ fontWeight: '800', fontSize: 16 }}>ماذا تريد أن تفعل؟</Text>
      {ROLE_OPTIONS.map((o) => (
        <Pressable key={o.role} onPress={() => setRole(o.role)}>
          <Card style={role === o.role && { borderColor: colors.primary, borderWidth: 2, backgroundColor: colors.primarySoft }}>
            <View style={{ flexDirection: 'row', gap: 12, alignItems: 'center' }}>
              <Ionicons name={o.icon} size={26} color={colors.primary} />
              <View style={{ flex: 1 }}>
                <Text style={{ fontWeight: '800', fontSize: 15 }}>{o.title}</Text>
                <Muted>{o.hint}</Muted>
              </View>
              {role === o.role && <Ionicons name="checkmark-circle" size={22} color={colors.primary} />}
            </View>
          </Card>
        </Pressable>
      ))}

      {role === 'agent' && (
        <Field label="اسم الوكالة (اختياري)">
          <Input value={agency} onChangeText={setAgency} />
        </Field>
      )}

      {lists && (
        <Pressable onPress={() => setAccepted(!accepted)} style={{ flexDirection: 'row', gap: 10, alignItems: 'flex-start' }}>
          <Ionicons name={accepted ? 'checkbox' : 'square-outline'} size={24} color={colors.primary} />
          <Text style={{ flex: 1, lineHeight: 22 }}>
            أوافق على{' '}
            <Link href="/terms" style={{ color: colors.primary, fontWeight: '700', textDecorationLine: 'underline' }}>
              شروط الاستخدام واتفاقية العمولة
            </Link>
            ، وأتعهد بأن المعلومات والوثائق التي أقدمها صحيحة.
          </Text>
        </Pressable>
      )}

      {!!error && <Text style={{ color: colors.danger }}>{error}</Text>}
      <Button title="متابعة" onPress={save} loading={loading} />
    </Screen>
  );
}
