import { IDENTITY_STATUSES, STORAGE_BUCKETS, nniSchema, type IdentityVerification } from '@aqari/shared';
import { Ionicons } from '@expo/vector-icons';
import { Image } from 'expo-image';
import * as ImagePicker from 'expo-image-picker';
import { router } from 'expo-router';
import { useEffect, useState } from 'react';
import { Alert, Pressable, Text, View } from 'react-native';
import { Button, Card, Field, Input, Muted, Screen } from '@/components/ui';
import { useAuth } from '@/lib/auth';
import { uploadFile } from '@/lib/media';
import { errorMessage, supabase } from '@/lib/supabase';
import { colors, radius } from '@/lib/theme';

type Slot = 'front' | 'back' | 'selfie';
const LABELS: Record<Slot, string> = {
  front: 'وجه بطاقة التعريف',
  back: 'ظهر بطاقة التعريف',
  selfie: 'صورة سيلفي وأنت تمسك البطاقة',
};

export default function VerifyIdentity() {
  const { session, profile, refreshProfile } = useAuth();
  const [nni, setNni] = useState('');
  const [shots, setShots] = useState<Partial<Record<Slot, ImagePicker.ImagePickerAsset>>>({});
  const [last, setLast] = useState<IdentityVerification | null>(null);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    supabase
      .from('identity_verifications')
      .select('*')
      .eq('user_id', session!.user.id)
      .order('created_at', { ascending: false })
      .limit(1)
      .maybeSingle()
      .then(({ data }) => setLast(data as IdentityVerification | null));
  }, [session]);

  async function take(slot: Slot) {
    const perm = await ImagePicker.requestCameraPermissionsAsync();
    if (!perm.granted) return;
    const res = await ImagePicker.launchCameraAsync({
      mediaTypes: ['images'],
      quality: 0.7,
      cameraType: slot === 'selfie' ? ImagePicker.CameraType.front : ImagePicker.CameraType.back,
    });
    if (!res.canceled) setShots((s) => ({ ...s, [slot]: res.assets[0] }));
  }

  async function submit() {
    const parsed = nniSchema.safeParse(nni.trim());
    if (!parsed.success) return Alert.alert('', parsed.error.issues[0].message);
    if (!shots.front || !shots.selfie) return Alert.alert('', 'صوّر وجه البطاقة والسيلفي');
    setSaving(true);
    try {
      const folder = `${session!.user.id}/identity`;
      const up = (a?: ImagePicker.ImagePickerAsset) =>
        a ? uploadFile({ bucket: STORAGE_BUCKETS.docs, folder, uri: a.uri, mimeType: a.mimeType ?? 'image/jpeg' }) : Promise.resolve(null);
      const [front, back, selfie] = await Promise.all([up(shots.front), up(shots.back), up(shots.selfie)]);
      const { error } = await supabase.from('identity_verifications').insert({
        user_id: session!.user.id,
        nni: parsed.data,
        id_front_path: front,
        id_back_path: back,
        selfie_path: selfie,
      });
      if (error) throw error;
      await refreshProfile();
      Alert.alert('تم الإرسال', 'سنراجع هويتك خلال 24 ساعة.', [{ text: 'حسناً', onPress: () => router.back() }]);
    } catch (e) {
      Alert.alert('خطأ', errorMessage(e));
    } finally {
      setSaving(false);
    }
  }

  const status = profile?.identity_status ?? 'none';
  if (status === 'verified' || status === 'pending') {
    return (
      <Screen>
        <Card style={{ alignItems: 'center' }}>
          <Ionicons name={status === 'verified' ? 'shield-checkmark' : 'hourglass-outline'} size={56} color={colors.primary} />
          <Text style={{ fontSize: 18, fontWeight: '800' }}>{IDENTITY_STATUSES[status]}</Text>
          <Muted>{status === 'verified' ? 'هويتك موثّقة وتظهر الشارة في إعلاناتك.' : 'طلبك قيد المراجعة.'}</Muted>
        </Card>
      </Screen>
    );
  }

  return (
    <Screen>
      <Muted>الحسابات الموثّقة تحصل على ثقة أكبر من الزبائن. صورك خاصة ولا يراها إلا فريق المراجعة.</Muted>
      {status === 'rejected' && last?.reviewer_note && (
        <Card style={{ backgroundColor: colors.dangerSoft, borderColor: colors.danger }}>
          <Text style={{ color: colors.danger, fontWeight: '700' }}>رُفض الطلب السابق: {last.reviewer_note}</Text>
        </Card>
      )}
      <Field label="رقم التعريف الوطني (NNI)" required>
        <Input value={nni} onChangeText={setNni} keyboardType="number-pad" maxLength={10} placeholder="10 أرقام" />
      </Field>
      {(Object.keys(LABELS) as Slot[]).map((slot) => (
        <Pressable key={slot} onPress={() => take(slot)}>
          <View style={{ borderWidth: 1.5, borderStyle: 'dashed', borderColor: colors.primary, borderRadius: radius.md, padding: 12, flexDirection: 'row', alignItems: 'center', gap: 12, backgroundColor: '#fff' }}>
            {shots[slot] ? (
              <Image source={shots[slot]!.uri} style={{ width: 64, height: 64, borderRadius: 8 }} />
            ) : (
              <Ionicons name={slot === 'selfie' ? 'person-circle-outline' : 'card-outline'} size={40} color={colors.primary} />
            )}
            <Text style={{ flex: 1, fontWeight: '700' }}>
              {LABELS[slot]}
              {slot !== 'back' && <Text style={{ color: colors.danger }}> *</Text>}
            </Text>
            <Ionicons name="camera" size={22} color={colors.primary} />
          </View>
        </Pressable>
      ))}
      <Button title="إرسال للتوثيق" onPress={submit} loading={saving} />
    </Screen>
  );
}
