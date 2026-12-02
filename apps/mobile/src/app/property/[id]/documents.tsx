import { DOCUMENT_TYPES, STORAGE_BUCKETS, type DocumentType, type Property, type PropertyDocument } from '@aqari/shared';
import { Ionicons } from '@expo/vector-icons';
import * as ImagePicker from 'expo-image-picker';
import { Image } from 'expo-image';
import { useLocalSearchParams } from 'expo-router';
import { useCallback, useEffect, useState } from 'react';
import { Alert, Text, View } from 'react-native';
import { Button, Card, ChipGroup, Field, Input, Muted, Screen, SectionTitle } from '@/components/ui';
import { useAuth } from '@/lib/auth';
import { uploadFile } from '@/lib/media';
import { errorMessage, supabase } from '@/lib/supabase';
import { colors } from '@/lib/theme';

const STATUS = {
  pending: { label: 'قيد المراجعة', color: colors.accent },
  approved: { label: 'مقبولة ✓', color: colors.success },
  rejected: { label: 'مرفوضة', color: colors.danger },
};

/** رفع وثيقة الملكية أو الوكالة — لا يراها إلا صاحبها وفريق المراجعة */
export default function Documents() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const { session } = useAuth();
  const [docs, setDocs] = useState<PropertyDocument[]>([]);
  const [property, setProperty] = useState<Property | null>(null);
  const [type, setType] = useState<DocumentType>('title');
  const [number, setNumber] = useState('');
  const [image, setImage] = useState<ImagePicker.ImagePickerAsset | null>(null);
  const [saving, setSaving] = useState(false);

  const load = useCallback(async () => {
    const [{ data: d }, { data: p }] = await Promise.all([
      supabase.from('property_documents').select('*').eq('property_id', id).order('created_at'),
      supabase.from('properties').select('*').eq('id', id).single(),
    ]);
    setDocs((d as PropertyDocument[]) ?? []);
    setProperty(p as Property);
  }, [id]);

  useEffect(() => {
    load();
  }, [load]);

  async function pick(camera: boolean) {
    const opts: ImagePicker.ImagePickerOptions = { mediaTypes: ['images'], quality: 0.8 };
    const res = camera ? await ImagePicker.launchCameraAsync(opts) : await ImagePicker.launchImageLibraryAsync(opts);
    if (!res.canceled) setImage(res.assets[0]);
  }

  async function submit() {
    if (!image) return Alert.alert('', 'صوّر الوثيقة أولاً');
    if (type === 'title' && number.trim().length < 2) return Alert.alert('', 'اكتب رقم الوثيقة كما هو مكتوب عليها');
    setSaving(true);
    try {
      const path = await uploadFile({
        bucket: STORAGE_BUCKETS.docs,
        folder: `${session!.user.id}/properties/${id}`,
        uri: image.uri,
        mimeType: image.mimeType ?? 'image/jpeg',
      });
      const { error } = await supabase.from('property_documents').insert({
        property_id: id,
        doc_type: type,
        path,
        title_number: number.trim() || null,
      });
      if (error) throw error;
      setImage(null);
      setNumber('');
      await load();
      Alert.alert('تم الرفع', 'سيراجع فريقنا الوثيقة. عند قبولها يحصل إعلانك على شارة «وثائق مُراجَعة».');
    } catch (e) {
      Alert.alert('خطأ', errorMessage(e));
    } finally {
      setSaving(false);
    }
  }

  const needsMandate = property && !property.is_owner_listing;

  return (
    <Screen>
      <Card style={{ backgroundColor: colors.primarySoft, borderColor: colors.primary }}>
        <Text style={{ fontWeight: '800' }}>لماذا نطلب الوثائق؟</Text>
        <Muted>
          لحماية الزبائن من الإعلانات المزيفة. وثائقك خاصة ولا تظهر في الإعلان، يراها فريق المراجعة فقط. نتحقق من أن الاسم
          على الوثيقة يطابق هويتك، ومن أن رقم الوثيقة لم يُستعمل في إعلان آخر.
        </Muted>
        {needsMandate && <Text style={{ color: colors.danger, fontWeight: '700' }}>بما أنك لست المالك، ارفع أيضاً الوكالة الموقّعة من المالك.</Text>}
      </Card>

      {docs.length > 0 && (
        <Card>
          <SectionTitle>الوثائق المرفوعة</SectionTitle>
          {docs.map((d) => (
            <View key={d.id} style={{ flexDirection: 'row', alignItems: 'center', gap: 10 }}>
              <Ionicons name="document-text" size={22} color={colors.primary} />
              <View style={{ flex: 1 }}>
                <Text style={{ fontWeight: '700' }}>
                  {DOCUMENT_TYPES[d.doc_type]} {d.title_number ? `— ${d.title_number}` : ''}
                </Text>
                {d.reviewer_note && <Text style={{ color: colors.muted, fontSize: 12 }}>{d.reviewer_note}</Text>}
              </View>
              <Text style={{ color: STATUS[d.status].color, fontWeight: '800', fontSize: 12 }}>{STATUS[d.status].label}</Text>
            </View>
          ))}
        </Card>
      )}

      <Card>
        <SectionTitle>رفع وثيقة جديدة</SectionTitle>
        <Field label="نوع الوثيقة">
          <ChipGroup options={DOCUMENT_TYPES} value={type} onChange={setType} />
        </Field>
        <Field label="رقم الوثيقة (رقم الرسم العقاري أو الرخصة)" required={type === 'title'}>
          <Input value={number} onChangeText={setNumber} placeholder="مثال: TF 12345" autoCapitalize="characters" />
        </Field>
        {image && <Image source={image.uri} style={{ width: '100%', aspectRatio: 3 / 4, borderRadius: 12 }} contentFit="contain" />}
        <View style={{ flexDirection: 'row', gap: 8 }}>
          <Button title="تصوير" icon="camera-outline" variant="outline" style={{ flex: 1 }} onPress={() => pick(true)} />
          <Button title="من المعرض" icon="images-outline" variant="outline" style={{ flex: 1 }} onPress={() => pick(false)} />
        </View>
        <Button title="رفع الوثيقة" onPress={submit} loading={saving} disabled={!image} />
      </Card>
    </Screen>
  );
}
