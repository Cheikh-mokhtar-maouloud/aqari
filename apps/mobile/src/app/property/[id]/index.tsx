import {
  PROPERTY_CONDITIONS,
  LAND_DOCUMENT_TYPES,
  LAND_USES,
  PROPERTY_STATUSES,
  PROPERTY_TYPES,
  formatPrice,
  type ClosedVia,
  type Profile,
  type Property,
  type PropertyMedia,
} from '@aqari/shared';
import { Ionicons } from '@expo/vector-icons';
import { router, Stack, useFocusEffect, useLocalSearchParams } from 'expo-router';
import { useCallback, useEffect, useState } from 'react';
import { Alert, Linking, Pressable, ScrollView, Share, Text, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { StaticMap } from '@/components/LocationPicker';
import { MediaGallery } from '@/components/MediaGallery';
import { priceLabel } from '@/components/PropertyCard';
import { Button, Card, InfoRow, Loading, Muted, SectionTitle, VerificationBadge } from '@/components/ui';
import { useAuth } from '@/lib/auth';
import { requireAuth } from '@/lib/requireAuth';
import { errorMessage, supabase } from '@/lib/supabase';
import { colors, space } from '@/lib/theme';

const yesNo = (v: boolean | null) => (v == null ? '—' : v ? 'نعم' : 'لا');

export default function PropertyDetail() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const { session } = useAuth();
  const [p, setP] = useState<Property | null>(null);
  const [media, setMedia] = useState<PropertyMedia[]>([]);
  const [owner, setOwner] = useState<Profile | null>(null);
  const [fav, setFav] = useState(false);
  const [busy, setBusy] = useState(false);

  const isOwner = !!session && p?.owner_id === session.user.id;

  const load = useCallback(async () => {
    const { data } = await supabase.from('properties').select('*').eq('id', id).single();
    if (!data) return;
    setP(data as Property);
    const [{ data: m }, { data: o }] = await Promise.all([
      supabase.from('property_media').select('*').eq('property_id', id).order('kind').order('position'),
      supabase.from('profiles').select('*').eq('id', data.owner_id).single(),
    ]);
    setMedia((m as PropertyMedia[]) ?? []);
    setOwner(o as Profile);
    if (session) {
      const { data: f } = await supabase.from('favorites').select('property_id').eq('property_id', id).eq('user_id', session.user.id).maybeSingle();
      setFav(!!f);
    }
  }, [id, session]);

  useFocusEffect(useCallback(() => { load(); }, [load]));
  useEffect(() => {
    // تُحسب المشاهدة مرة واحدة في اليوم لكل مستخدم مسجّل
    if (session) supabase.rpc('increment_views', { pid: id });
  }, [id, session]);

  if (!p) return <Loading />;

  async function toggleFav() {
    if (!requireAuth(session)) return;
    if (fav) await supabase.from('favorites').delete().eq('property_id', id).eq('user_id', session!.user.id);
    else await supabase.from('favorites').insert({ property_id: id, user_id: session!.user.id });
    setFav(!fav);
  }

  async function openChat() {
    if (!requireAuth(session)) return;
    setBusy(true);
    try {
      const { data: existing } = await supabase.from('conversations').select('id').eq('property_id', id).eq('client_id', session!.user.id).maybeSingle();
      let cid = existing?.id as string | undefined;
      if (!cid) {
        const { data, error } = await supabase
          .from('conversations')
          .insert({ property_id: id, client_id: session!.user.id, owner_id: p!.owner_id })
          .select('id')
          .single();
        if (error) throw error;
        cid = data.id;
      }
      router.push(`/chat/${cid}`);
    } catch (e) {
      Alert.alert('خطأ', errorMessage(e));
    } finally {
      setBusy(false);
    }
  }

  function share() {
    const url = `${process.env.EXPO_PUBLIC_WEB_URL}/p/${p!.id}`;
    Share.share({ message: `${p!.title} — ${priceLabel(p!)}\n${url}` });
  }

  function closeDeal(status: 'sold' | 'rented') {
    const ask = (closed_via: ClosedVia) => async () => {
      const { error } = await supabase.from('properties').update({ status, closed_via }).eq('id', p!.id);
      if (error) Alert.alert('خطأ', errorMessage(error));
      else load();
    };
    Alert.alert('كيف تمت الصفقة؟', 'هل الزبون جاء عن طريق التطبيق؟', [
      { text: 'نعم، عن طريق التطبيق', onPress: ask('app') },
      { text: 'لا، من خارج التطبيق', onPress: ask('outside') },
      { text: 'إلغاء', style: 'cancel' },
    ]);
  }

  const isLand = p.property_type === 'land';

  return (
    <SafeAreaView style={{ flex: 1, backgroundColor: colors.bg }} edges={['bottom']}>
      <Stack.Screen
        options={{
          headerRight: () => (
            <View style={{ flexDirection: 'row', gap: 16 }}>
              <Pressable onPress={share} hitSlop={8}>
                <Ionicons name="share-social-outline" size={22} color={colors.text} />
              </Pressable>
              <Pressable onPress={toggleFav} hitSlop={8}>
                <Ionicons name={fav ? 'heart' : 'heart-outline'} size={22} color={fav ? colors.danger : colors.text} />
              </Pressable>
            </View>
          ),
        }}
      />
      <ScrollView contentContainerStyle={{ paddingBottom: space(6) }}>
        <MediaGallery media={media} />
        <View style={{ padding: space(4), gap: space(4) }}>
          {isOwner && (
            <Card style={{ backgroundColor: colors.primarySoft, borderColor: colors.primary }}>
              <Text style={{ fontWeight: '800' }}>حالة الإعلان: {PROPERTY_STATUSES[p.status]}</Text>
              {p.status === 'rejected' && p.rejection_reason && <Text style={{ color: colors.danger }}>سبب الرفض: {p.rejection_reason}</Text>}
              {p.duplicate_flag && <Text style={{ color: colors.danger }}>تم اكتشاف إعلان آخر بنفس رقم الوثيقة. فريقنا يراجع الأمر.</Text>}
              <Muted>المشاهدات: {p.views_count}</Muted>
              <View style={{ flexDirection: 'row', flexWrap: 'wrap', gap: 8 }}>
                <Button title="تعديل" icon="create-outline" variant="outline" style={{ minHeight: 40 }} onPress={() => router.push({ pathname: '/property/form', params: { id: p.id } })} />
                <Button title="الوثائق" icon="document-text-outline" variant="outline" style={{ minHeight: 40 }} onPress={() => router.push(`/property/${p.id}/documents`)} />
                <Button title="أوقات الزيارة" icon="time-outline" variant="outline" style={{ minHeight: 40 }} onPress={() => router.push(`/property/${p.id}/availability`)} />
              </View>
              {p.status === 'published' && (
                <Button
                  title={p.listing_type === 'sale' ? 'تم البيع' : 'تم الكراء'}
                  icon="checkmark-done"
                  onPress={() => closeDeal(p.listing_type === 'sale' ? 'sold' : 'rented')}
                />
              )}
            </Card>
          )}

          <View style={{ gap: space(1.5) }}>
            <Text style={{ fontSize: 24, fontWeight: '900', color: colors.primaryDark }}>{priceLabel(p)}</Text>
            {p.negotiable && <Text style={{ color: colors.success, fontWeight: '700' }}>السعر قابل للتفاوض</Text>}
            <Text style={{ fontSize: 18, fontWeight: '800' }}>{p.title}</Text>
            <View style={{ flexDirection: 'row', alignItems: 'center', gap: 4 }}>
              <Ionicons name="location" size={16} color={colors.primary} />
              <Text style={{ color: colors.muted, flexShrink: 1 }}>
                {[p.neighborhood, p.district, p.city].filter(Boolean).join('، ')}
                {p.landmark ? ` — قرب ${p.landmark}` : ''}
              </Text>
            </View>
            <VerificationBadge level={p.verification_level} />
          </View>

          <Card>
            <SectionTitle>التفاصيل</SectionTitle>
            <InfoRow icon="home-outline" label="نوع العقار" value={PROPERTY_TYPES[p.property_type]} />
            {p.land_area != null && <InfoRow icon="resize-outline" label="مساحة الأرض" value={`${p.land_area} م²`} />}
            {p.built_area != null && <InfoRow icon="cube-outline" label="المساحة المبنية" value={`${p.built_area} م²`} />}
            {!isLand && (
              <>
                {p.bedrooms != null && <InfoRow icon="bed-outline" label="الغرف" value={p.bedrooms} />}
                {p.living_rooms != null && <InfoRow icon="tv-outline" label="الصالونات" value={p.living_rooms} />}
                {p.bathrooms != null && <InfoRow icon="water-outline" label="الحمامات" value={p.bathrooms} />}
                {p.floors != null && <InfoRow icon="layers-outline" label="الطوابق" value={p.floors} />}
                <InfoRow icon="restaurant-outline" label="مطبخ" value={yesNo(p.has_kitchen)} />
                <InfoRow icon="leaf-outline" label="حوش" value={yesNo(p.has_yard)} />
                <InfoRow icon="car-outline" label="مرآب" value={yesNo(p.has_garage)} />
                <InfoRow icon="water" label="الماء" value={yesNo(p.has_water)} />
                <InfoRow icon="flash-outline" label="الكهرباء" value={yesNo(p.has_electricity)} />
                <InfoRow icon="bed" label="مفروش" value={yesNo(p.furnished)} />
                {p.condition && <InfoRow icon="construct-outline" label="الحالة" value={PROPERTY_CONDITIONS[p.condition]} />}
              </>
            )}
            {isLand && (
              <>
                {p.land_use && <InfoRow icon="map-outline" label="الاستعمال" value={LAND_USES[p.land_use]} />}
                <InfoRow icon="git-merge-outline" label="في زاوية" value={yesNo(p.is_corner)} />
                {p.street_width != null && <InfoRow icon="swap-horizontal" label="عرض الشارع" value={`${p.street_width} م`} />}
              </>
            )}
            {p.land_document_type && <InfoRow icon="document-text-outline" label="وثيقة الملكية" value={LAND_DOCUMENT_TYPES[p.land_document_type]} />}
            {p.deposit != null && <InfoRow icon="cash-outline" label="الضمان" value={formatPrice(p.deposit)} />}
          </Card>

          <Card>
            <SectionTitle>الوصف</SectionTitle>
            <Text style={{ lineHeight: 24 }}>{p.description}</Text>
          </Card>

          <Card>
            <SectionTitle>الموقع</SectionTitle>
            <StaticMap latitude={p.latitude} longitude={p.longitude} />
            <Button
              title="فتح في الخرائط"
              icon="navigate-outline"
              variant="outline"
              onPress={() => Linking.openURL(`https://www.google.com/maps/search/?api=1&query=${p.latitude},${p.longitude}`)}
            />
          </Card>

          {owner && (
            <Card>
              <SectionTitle>{p.is_owner_listing ? 'المالك' : 'الوكيل العقاري'}</SectionTitle>
              <View style={{ flexDirection: 'row', alignItems: 'center', gap: 10 }}>
                <Ionicons name="person-circle" size={44} color={colors.primary} />
                <View style={{ flex: 1, gap: 2 }}>
                  <Text style={{ fontWeight: '800' }}>{owner.agency_name || owner.full_name}</Text>
                  {owner.identity_status === 'verified' && <Text style={{ color: colors.success, fontSize: 12, fontWeight: '700' }}>✓ هوية موثّقة</Text>}
                  {owner.rating_count > 0 && (
                    <Text style={{ color: colors.muted, fontSize: 12 }}>
                      ⭐ {Number(owner.rating_avg).toFixed(1)} ({owner.rating_count} تقييم)
                    </Text>
                  )}
                </View>
              </View>
              <Muted>رقم الهاتف يظهر بعد تأكيد موعد الزيارة.</Muted>
            </Card>
          )}
        </View>
      </ScrollView>

      {!isOwner && p.status === 'published' && (
        <View style={{ flexDirection: 'row', gap: space(3), padding: space(4), borderTopWidth: 1, borderTopColor: colors.border, backgroundColor: colors.card }}>
          <Button title="مراسلة" icon="chatbubble-outline" variant="outline" style={{ flex: 1 }} onPress={openChat} loading={busy} />
          <Button
            title="حجز زيارة"
            icon="calendar"
            style={{ flex: 1 }}
            onPress={() => requireAuth(session) && router.push(`/property/${p.id}/book`)}
          />
        </View>
      )}
    </SafeAreaView>
  );
}
