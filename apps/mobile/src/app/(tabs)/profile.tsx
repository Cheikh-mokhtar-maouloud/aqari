import { IDENTITY_STATUSES, TERMS_VERSION, USER_ROLES } from '@aqari/shared';
import { Ionicons } from '@expo/vector-icons';
import { router } from 'expo-router';
import { Alert, Linking, Pressable, Text, View } from 'react-native';
import { Button, Card, Empty, Screen, type IconName } from '@/components/ui';
import { useAuth } from '@/lib/auth';
import { supabase } from '@/lib/supabase';
import { colors, space } from '@/lib/theme';

export default function ProfileTab() {
  const { session, profile, signOut, refreshProfile } = useAuth();

  if (!session || !profile) {
    return (
      <Empty
        icon="person-circle-outline"
        title="مرحباً بك في عقاري"
        hint="سجّل الدخول برقم هاتفك لحفظ العقارات، والمراسلة، وحجز المواعيد، وعرض عقاراتك."
        action={<Button title="تسجيل الدخول" onPress={() => router.push('/login')} />}
      />
    );
  }

  function becomeLister() {
    Alert.alert('عرض عقار', 'هل تريد عرض عقاراتك كمالك أم كوكيل عقاري؟', [
      { text: 'مالك', onPress: () => switchRole('owner') },
      { text: 'وكيل عقاري', onPress: () => switchRole('agent') },
      { text: 'إلغاء', style: 'cancel' },
    ]);
  }

  async function switchRole(role: 'owner' | 'agent') {
    if (!profile!.terms_accepted_at) {
      Alert.alert('الشروط واتفاقية العمولة', 'لعرض العقارات يجب الموافقة على شروط الاستخدام واتفاقية العمولة.', [
        { text: 'قراءة الشروط', onPress: () => router.push('/terms') },
        { text: 'أوافق', onPress: () => applyRole(role, true) },
        { text: 'إلغاء', style: 'cancel' },
      ]);
      return;
    }
    applyRole(role, false);
  }

  async function applyRole(role: 'owner' | 'agent', accept: boolean) {
    await supabase
      .from('profiles')
      .update({ role, ...(accept ? { terms_accepted_at: new Date().toISOString(), terms_version: TERMS_VERSION } : {}) })
      .eq('id', profile!.id);
    await refreshProfile();
    router.navigate('/my-listings');
  }

  return (
    <Screen>
      <Card style={{ alignItems: 'center' }}>
        <Ionicons name="person-circle" size={72} color={colors.primary} />
        <Text style={{ fontSize: 20, fontWeight: '900' }}>{profile.full_name}</Text>
        {profile.agency_name && <Text style={{ color: colors.muted }}>{profile.agency_name}</Text>}
        <Text style={{ color: colors.muted }}>{session.user.phone ? `+${session.user.phone.replace('+', '')}` : ''}</Text>
        <View style={{ flexDirection: 'row', gap: space(2) }}>
          <Tag text={USER_ROLES[profile.role]} />
          <Tag text={IDENTITY_STATUSES[profile.identity_status]} color={profile.identity_status === 'verified' ? colors.success : colors.muted} />
        </View>
      </Card>

      <Card style={{ padding: 0, gap: 0 }}>
        {profile.identity_status !== 'verified' && <Row icon="shield-checkmark-outline" label="توثيق الهوية" onPress={() => router.push('/verify-identity')} />}
        {profile.role === 'client' && <Row icon="home-outline" label="أريد عرض عقار" onPress={becomeLister} />}
        <Row icon="document-text-outline" label="الشروط واتفاقية العمولة" onPress={() => router.push('/terms')} />
        <Row icon="logo-whatsapp" label="تواصل مع الدعم" onPress={() => Linking.openURL(`https://wa.me/${process.env.EXPO_PUBLIC_SUPPORT_WHATSAPP}`)} />
      </Card>

      <Button title="تسجيل الخروج" variant="ghost" icon="log-out-outline" onPress={signOut} />
    </Screen>
  );
}

function Tag({ text, color = colors.primary }: { text: string; color?: string }) {
  return (
    <View style={{ borderWidth: 1, borderColor: color, borderRadius: 99, paddingHorizontal: 10, paddingVertical: 3 }}>
      <Text style={{ color, fontSize: 12, fontWeight: '700' }}>{text}</Text>
    </View>
  );
}

function Row({ icon, label, onPress }: { icon: IconName; label: string; onPress: () => void }) {
  return (
    <Pressable onPress={onPress} style={{ flexDirection: 'row', alignItems: 'center', gap: 12, padding: space(4), borderBottomWidth: 1, borderBottomColor: colors.border }}>
      <Ionicons name={icon} size={22} color={colors.primary} />
      <Text style={{ flex: 1, fontWeight: '700' }}>{label}</Text>
      <Ionicons name="chevron-back" size={18} color={colors.muted} />
    </Pressable>
  );
}
