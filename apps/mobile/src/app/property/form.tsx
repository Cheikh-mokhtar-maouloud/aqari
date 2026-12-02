import {
  BUILT_TYPES,
  CITIES,
  LAND_DOCUMENT_TYPES,
  LAND_USES,
  LISTING_TYPES,
  MAX_IMAGES,
  MAX_VIDEOS,
  MAX_VIDEO_SECONDS,
  NOUAKCHOTT_DISTRICTS,
  PROPERTY_CONDITIONS,
  PROPERTY_TYPES,
  RENT_PERIODS,
  STORAGE_BUCKETS,
  propertySchema,
  validateMediaCount,
  type PropertyInput,
  type PropertyMedia,
} from '@aqari/shared';
import { Ionicons } from '@expo/vector-icons';
import { Image } from 'expo-image';
import * as ImagePicker from 'expo-image-picker';
import { router, useLocalSearchParams } from 'expo-router';
import { useEffect, useState } from 'react';
import { Alert, Pressable, ScrollView, Text, View } from 'react-native';
import { LocationPicker } from '@/components/LocationPicker';
import { Button, Card, Chip, ChipGroup, Field, Input, Loading, Muted, NumberInput, Screen, SectionTitle, Stepper, YesNo, styles } from '@/components/ui';
import { useAuth } from '@/lib/auth';
import { publicMediaUrl, uploadFile } from '@/lib/media';
import { errorMessage, supabase } from '@/lib/supabase';
import { colors, radius, space } from '@/lib/theme';

type Form = Partial<PropertyInput>;
type LocalMedia = { key: string; kind: 'image' | 'video'; uri: string; mime?: string | null; existing?: PropertyMedia };

const EMPTY: Form = { negotiable: false, is_owner_listing: true, city: 'نواكشوط' };

export default function PropertyForm() {
  const { id } = useLocalSearchParams<{ id?: string }>();
  const { session, profile } = useAuth();
  const [form, setForm] = useState<Form>(EMPTY);
  const [media, setMedia] = useState<LocalMedia[]>([]);
  const [removed, setRemoved] = useState<PropertyMedia[]>([]);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [loading, setLoading] = useState(!!id);
  const [saving, setSaving] = useState<'draft' | 'submit' | null>(null);
  const [progress, setProgress] = useState('');

  useEffect(() => {
    if (!id) {
      if (profile?.role === 'agent') setForm((f) => ({ ...f, is_owner_listing: false }));
      return;
    }
    (async () => {
      const [{ data: p }, { data: m }] = await Promise.all([
        supabase.from('properties').select('*').eq('id', id).single(),
        supabase.from('property_media').select('*').eq('property_id', id).order('position'),
      ]);
      if (p) setForm(p as Form);
      setMedia(((m as PropertyMedia[]) ?? []).map((x) => ({ key: x.id, kind: x.kind, uri: publicMediaUrl(x.path)!, existing: x })));
      setLoading(false);
    })();
  }, [id, profile?.role]);

  const set = (patch: Form) => {
    setForm((f) => ({ ...f, ...patch }));
    setErrors((e) => {
      const next = { ...e };
      Object.keys(patch).forEach((k) => delete next[k]);
      return next;
    });
  };

  const images = media.filter((m) => m.kind === 'image');
  const videos = media.filter((m) => m.kind === 'video');
  const built = !!form.property_type && BUILT_TYPES.includes(form.property_type);
  const isLand = form.property_type === 'land';
  const err = (k: keyof PropertyInput) => errors[k];

  async function pick(kind: 'image' | 'video', camera = false) {
    const perm = camera ? await ImagePicker.requestCameraPermissionsAsync() : await ImagePicker.requestMediaLibraryPermissionsAsync();
    if (!perm.granted) return Alert.alert('', 'يجب السماح بالوصول');
    const opts: ImagePicker.ImagePickerOptions = {
      mediaTypes: kind === 'image' ? ['images'] : ['videos'],
      quality: 0.7,
      allowsMultipleSelection: !camera && kind === 'image',
      selectionLimit: kind === 'image' ? MAX_IMAGES - images.length : 1,
      videoMaxDuration: MAX_VIDEO_SECONDS,
      videoQuality: ImagePicker.UIImagePickerControllerQualityType.Medium,
    };
    const res = camera ? await ImagePicker.launchCameraAsync(opts) : await ImagePicker.launchImageLibraryAsync(opts);
    if (res.canceled) return;
    const tooLong = res.assets.find((a) => a.type === 'video' && (a.duration ?? 0) > MAX_VIDEO_SECONDS * 1000 + 500);
    if (tooLong) return Alert.alert('الفيديو طويل', `الحد الأقصى ${MAX_VIDEO_SECONDS} ثانية`);
    setMedia((m) => [
      ...m,
      ...res.assets.map((a) => ({ key: a.uri, kind, uri: a.uri, mime: a.mimeType ?? (kind === 'video' ? 'video/mp4' : 'image/jpeg') })),
    ]);
  }

  function removeMedia(item: LocalMedia) {
    setMedia((m) => m.filter((x) => x.key !== item.key));
    if (item.existing) setRemoved((r) => [...r, item.existing!]);
  }

  function makeCover(item: LocalMedia) {
    setMedia((m) => [item, ...m.filter((x) => x.key !== item.key)]);
  }

  async function save(mode: 'draft' | 'submit') {
    let payload: Form = form;
    if (mode === 'submit') {
      const parsed = propertySchema.safeParse(form);
      const mediaErr = validateMediaCount(images.length);
      if (!parsed.success || mediaErr) {
        const e: Record<string, string> = {};
        parsed.error?.issues.forEach((i) => (e[String(i.path[0])] = i.message));
        if (mediaErr) e.media = mediaErr;
        setErrors(e);
        return Alert.alert('معلومات ناقصة', 'أكمل الحقول المعلّمة باللون الأحمر.\n\n' + Object.values(e).slice(0, 5).join('\n'));
      }
      payload = parsed.data;
    } else if (!form.title || !form.property_type || !form.listing_type) {
      return Alert.alert('', 'لحفظ المسودة اكتب العنوان واختر نوع العقار والعملية على الأقل');
    }

    setSaving(mode);
    try {
      const uid = session!.user.id;
      // الحقول التي يتحكم فيها المدير فقط لا تُرسل
      const {
        id: _id, owner_id: _o, status: _s, verification_level: _v, is_featured: _f, views_count: _vc,
        created_at: _c, updated_at: _u, duplicate_flag: _d, rejection_reason: _r, featured_until: _fu, cover_path: _cp,
        closed_at: _ca, closed_via: _cv,
        ...clean
      } = payload as Record<string, unknown>;
      const row = {
        ...clean,
        rent_period: payload.listing_type === 'rent' ? payload.rent_period : null,
        price: payload.price ?? 1,
        latitude: payload.latitude ?? 0,
        longitude: payload.longitude ?? 0,
        description: payload.description ?? '',
        neighborhood: payload.neighborhood ?? '',
      };

      let propertyId = id;
      if (propertyId) {
        const { error } = await supabase.from('properties').update(row).eq('id', propertyId);
        if (error) throw error;
      } else {
        const { data, error } = await supabase.from('properties').insert({ ...row, owner_id: uid, status: 'draft' }).select('id').single();
        if (error) throw error;
        propertyId = data.id as string;
      }

      // حذف الوسائط المزالة
      if (removed.length) {
        await supabase.from('property_media').delete().in('id', removed.map((r) => r.id));
        await supabase.storage.from(STORAGE_BUCKETS.media).remove(removed.map((r) => r.path));
      }

      // رفع الوسائط الجديدة وترتيبها
      const ordered = [...images, ...videos];
      const paths: string[] = [];
      for (let i = 0; i < ordered.length; i++) {
        const m = ordered[i];
        if (m.existing) {
          paths.push(m.existing.path);
          if (m.existing.position !== i) await supabase.from('property_media').update({ position: i }).eq('id', m.existing.id);
          continue;
        }
        setProgress(`جارٍ رفع ${i + 1} من ${ordered.length}...`);
        const path = await uploadFile({ bucket: STORAGE_BUCKETS.media, folder: `${uid}/${propertyId}`, uri: m.uri, mimeType: m.mime });
        const { error } = await supabase.from('property_media').insert({ property_id: propertyId, kind: m.kind, path, position: i });
        if (error) throw error;
        paths.push(path);
      }
      setProgress('');

      const cover = images.length ? paths[0] : null;
      const update: Record<string, unknown> = { cover_path: cover };
      if (mode === 'submit') update.status = 'pending_review';
      const { error } = await supabase.from('properties').update(update).eq('id', propertyId);
      if (error) throw error;

      if (mode === 'submit') {
        const { count } = await supabase.from('property_documents').select('id', { count: 'exact', head: true }).eq('property_id', propertyId);
        Alert.alert(
          'أُرسل الإعلان للمراجعة',
          count ? 'سيُنشر بعد أن يراجعه فريقنا.' : 'ارفع الآن وثيقة الملكية (أو الوكالة) حتى نراجع الإعلان بسرعة ويحصل على شارة التوثيق.',
          [{ text: 'حسناً', onPress: () => router.replace(count ? `/property/${propertyId}` : `/property/${propertyId}/documents`) }],
        );
      } else {
        router.replace(`/property/${propertyId}`);
      }
    } catch (e) {
      Alert.alert('خطأ', errorMessage(e));
    } finally {
      setSaving(null);
      setProgress('');
    }
  }

  if (loading) return <Loading />;

  return (
    <Screen>
      {(form as { status?: string }).status === 'published' && (
        <Card style={{ backgroundColor: '#FFF8E6', borderColor: colors.accent }}>
          <Muted>يمكنك تغيير السعر بحرية. أي تعديل آخر (الصور، الموقع، التفاصيل) سيُعيد الإعلان للمراجعة قبل ظهوره من جديد.</Muted>
        </Card>
      )}
      {/* 1. الأساسيات */}
      <Card>
        <SectionTitle>1. نوع الإعلان</SectionTitle>
        <Field label="العملية" required error={err('listing_type')}>
          <ChipGroup options={LISTING_TYPES} value={form.listing_type} onChange={(v) => set({ listing_type: v })} />
        </Field>
        {form.listing_type === 'rent' && (
          <Field label="مدة الكراء" required error={err('rent_period')}>
            <ChipGroup options={RENT_PERIODS} value={form.rent_period} onChange={(v) => set({ rent_period: v })} />
          </Field>
        )}
        <Field label="نوع العقار" required error={err('property_type')}>
          <ChipGroup options={PROPERTY_TYPES} value={form.property_type} onChange={(v) => set({ property_type: v })} />
        </Field>
        {profile?.role === 'agent' && (
          <Field label="هل أنت المالك؟">
            <View style={styles.wrap}>
              <Chip label="أنا المالك" selected={form.is_owner_listing} onPress={() => set({ is_owner_listing: true })} />
              <Chip label="أعرضه نيابة عن المالك (وكالة)" selected={!form.is_owner_listing} onPress={() => set({ is_owner_listing: false })} />
            </View>
          </Field>
        )}
        <Field label="عنوان الإعلان" required error={err('title')}>
          <Input value={form.title ?? ''} onChangeText={(t) => set({ title: t })} placeholder="مثال: منزل 4 غرف قرب سوق كابيتال" invalid={!!err('title')} maxLength={120} />
        </Field>
        <Field label="الوصف" required error={err('description')}>
          <Input value={form.description ?? ''} onChangeText={(t) => set({ description: t })} multiline placeholder="صف العقار: الواجهة، الجيران، الطريق، المدارس القريبة..." invalid={!!err('description')} />
        </Field>
      </Card>

      {/* 2. الموقع */}
      <Card>
        <SectionTitle>2. الموقع</SectionTitle>
        <Field label="المدينة" required error={err('city')}>
          <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{ gap: 8 }}>
            {CITIES.map((c) => (
              <Chip key={c} label={c} selected={form.city === c} onPress={() => set({ city: c, district: null })} />
            ))}
          </ScrollView>
        </Field>
        {form.city === 'نواكشوط' && (
          <Field label="المقاطعة">
            <View style={styles.wrap}>
              {NOUAKCHOTT_DISTRICTS.map((d) => (
                <Chip key={d} label={d} selected={form.district === d} onPress={() => set({ district: d })} />
              ))}
            </View>
          </Field>
        )}
        <Field label="الحي" required error={err('neighborhood')}>
          <Input value={form.neighborhood ?? ''} onChangeText={(t) => set({ neighborhood: t })} placeholder="مثال: سوكوجيم بي إس" invalid={!!err('neighborhood')} />
        </Field>
        <Field label="معلم قريب">
          <Input value={form.landmark ?? ''} onChangeText={(t) => set({ landmark: t })} placeholder="مثال: مسجد، صيدلية، مدرسة" />
        </Field>
        <Field label="المكان على الخريطة" required error={err('latitude')}>
          <LocationPicker latitude={form.latitude} longitude={form.longitude} onChange={(latitude, longitude) => set({ latitude, longitude })} />
        </Field>
      </Card>

      {/* 3. التفاصيل */}
      {form.property_type && (
        <Card>
          <SectionTitle>3. التفاصيل</SectionTitle>
          {(isLand || form.property_type === 'house' || form.property_type === 'villa') && (
            <Field label="مساحة الأرض (م²)" required error={err('land_area')}>
              <NumberInput value={form.land_area} onChange={(v) => set({ land_area: v })} invalid={!!err('land_area')} />
            </Field>
          )}
          {built && (
            <>
              <Field label="المساحة المبنية (م²)" required error={err('built_area')}>
                <NumberInput value={form.built_area} onChange={(v) => set({ built_area: v })} invalid={!!err('built_area')} />
              </Field>
              {form.property_type !== 'shop' && (
                <View style={{ flexDirection: 'row', flexWrap: 'wrap', gap: 16 }}>
                  <Field label="الغرف" required error={err('bedrooms')}>
                    <Stepper value={form.bedrooms} onChange={(v) => set({ bedrooms: v })} invalid={!!err('bedrooms')} />
                  </Field>
                  <Field label="الصالونات" required error={err('living_rooms')}>
                    <Stepper value={form.living_rooms} onChange={(v) => set({ living_rooms: v })} invalid={!!err('living_rooms')} />
                  </Field>
                </View>
              )}
              <View style={{ flexDirection: 'row', flexWrap: 'wrap', gap: 16 }}>
                <Field label="الحمامات" required error={err('bathrooms')}>
                  <Stepper value={form.bathrooms} onChange={(v) => set({ bathrooms: v })} invalid={!!err('bathrooms')} />
                </Field>
                {(form.property_type === 'house' || form.property_type === 'villa') && (
                  <Field label="الطوابق" required error={err('floors')}>
                    <Stepper value={form.floors} onChange={(v) => set({ floors: v })} invalid={!!err('floors')} />
                  </Field>
                )}
              </View>
              <Field label="الحالة" required error={err('condition')}>
                <ChipGroup options={PROPERTY_CONDITIONS} value={form.condition} onChange={(v) => set({ condition: v })} />
              </Field>
              <BoolRow label="يوجد ماء" required value={form.has_water} onChange={(v) => set({ has_water: v })} error={err('has_water')} />
              <BoolRow label="توجد كهرباء" required value={form.has_electricity} onChange={(v) => set({ has_electricity: v })} error={err('has_electricity')} />
              <BoolRow label="مطبخ" value={form.has_kitchen} onChange={(v) => set({ has_kitchen: v })} />
              <BoolRow label="حوش" value={form.has_yard} onChange={(v) => set({ has_yard: v })} />
              <BoolRow label="مرآب" value={form.has_garage} onChange={(v) => set({ has_garage: v })} />
              <BoolRow label="مفروش" value={form.furnished} onChange={(v) => set({ furnished: v })} />
            </>
          )}
          {isLand && (
            <>
              <Field label="استعمال الأرض" required error={err('land_use')}>
                <ChipGroup options={LAND_USES} value={form.land_use} onChange={(v) => set({ land_use: v })} />
              </Field>
              <BoolRow label="الأرض في زاوية (كوانة)" required value={form.is_corner} onChange={(v) => set({ is_corner: v })} error={err('is_corner')} />
              <Field label="عرض الشارع (متر)">
                <NumberInput value={form.street_width} onChange={(v) => set({ street_width: v })} />
              </Field>
            </>
          )}
          {form.listing_type === 'sale' && (
            <Field label="نوع وثيقة الملكية" required error={err('land_document_type')}>
              <ChipGroup options={LAND_DOCUMENT_TYPES} value={form.land_document_type} onChange={(v) => set({ land_document_type: v })} />
            </Field>
          )}
        </Card>
      )}

      {/* 4. السعر */}
      <Card>
        <SectionTitle>4. السعر</SectionTitle>
        <Field label={form.listing_type === 'rent' ? 'مبلغ الكراء (أوقية جديدة)' : 'السعر (أوقية جديدة)'} required error={err('price')}>
          <NumberInput value={form.price} onChange={(v) => set({ price: v ?? undefined })} invalid={!!err('price')} />
        </Field>
        <BoolRow label="السعر قابل للتفاوض" value={form.negotiable} onChange={(v) => set({ negotiable: v })} />
        {form.listing_type === 'rent' && (
          <Field label="الضمان / العربون">
            <NumberInput value={form.deposit} onChange={(v) => set({ deposit: v })} />
          </Field>
        )}
      </Card>

      {/* 5. الصور والفيديو */}
      <Card>
        <SectionTitle>5. الصور والفيديو</SectionTitle>
        <Muted>5 صور على الأقل (الواجهة، الغرف، المطبخ، الحمام، الشارع). أول صورة هي صورة الغلاف. فيديو حتى {MAX_VIDEO_SECONDS} ثانية.</Muted>
        {!!errors.media && <Text style={{ color: colors.danger }}>{errors.media}</Text>}
        <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{ gap: 8 }}>
          {[...images, ...videos].map((m, i) => (
            <View key={m.key} style={{ width: 110, height: 110, borderRadius: radius.md, overflow: 'hidden', backgroundColor: '#000' }}>
              {m.kind === 'image' ? (
                <Pressable onLongPress={() => makeCover(m)}>
                  <Image source={m.uri} style={{ width: 110, height: 110 }} contentFit="cover" />
                </Pressable>
              ) : (
                <View style={{ flex: 1, alignItems: 'center', justifyContent: 'center' }}>
                  <Ionicons name="videocam" size={32} color="#fff" />
                </View>
              )}
              {i === 0 && m.kind === 'image' && (
                <View style={{ position: 'absolute', bottom: 0, start: 0, end: 0, backgroundColor: colors.primary, padding: 2 }}>
                  <Text style={{ color: '#fff', fontSize: 10, textAlign: 'center', fontWeight: '700' }}>الغلاف</Text>
                </View>
              )}
              <Pressable onPress={() => removeMedia(m)} style={{ position: 'absolute', top: 4, end: 4 }} hitSlop={8}>
                <Ionicons name="close-circle" size={24} color="#fff" />
              </Pressable>
            </View>
          ))}
        </ScrollView>
        <Muted>اضغط مطوّلاً على صورة لجعلها الغلاف.</Muted>
        <View style={{ flexDirection: 'row', gap: 8, flexWrap: 'wrap' }}>
          <Button title="من المعرض" icon="images-outline" variant="outline" style={{ flex: 1, minHeight: 44 }} onPress={() => pick('image')} disabled={images.length >= MAX_IMAGES} />
          <Button title="الكاميرا" icon="camera-outline" variant="outline" style={{ flex: 1, minHeight: 44 }} onPress={() => pick('image', true)} disabled={images.length >= MAX_IMAGES} />
        </View>
        <Button title={`إضافة فيديو (${videos.length}/${MAX_VIDEOS})`} icon="videocam-outline" variant="outline" style={{ minHeight: 44 }} onPress={() => pick('video')} disabled={videos.length >= MAX_VIDEOS} />
      </Card>

      {!!progress && <Text style={{ textAlign: 'center', color: colors.primary, fontWeight: '700' }}>{progress}</Text>}
      <Button title="إرسال للمراجعة والنشر" icon="send" onPress={() => save('submit')} loading={saving === 'submit'} disabled={!!saving} />
      <Button title="حفظ كمسودة" variant="ghost" onPress={() => save('draft')} loading={saving === 'draft'} disabled={!!saving} />
    </Screen>
  );
}

function BoolRow({ label, value, onChange, required, error }: { label: string; value: boolean | null | undefined; onChange: (v: boolean) => void; required?: boolean; error?: string }) {
  return (
    <View style={{ flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between', gap: space(2) }}>
      <Text style={{ fontWeight: '700', flex: 1, color: error ? colors.danger : colors.text }}>
        {label}
        {required && <Text style={{ color: colors.danger }}> *</Text>}
      </Text>
      <YesNo value={value} onChange={onChange} />
    </View>
  );
}
