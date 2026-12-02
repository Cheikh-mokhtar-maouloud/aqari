import { LISTING_TYPES, PROPERTY_TYPES, sanitizeSearch, type DealFollowup, type ListingType, type Property, type PropertyType } from '@aqari/shared';
import { Ionicons } from '@expo/vector-icons';
import { router, useFocusEffect } from 'expo-router';
import { useCallback, useEffect, useState } from 'react';
import { FlatList, Pressable, RefreshControl, ScrollView, Text, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { PropertyCard } from '@/components/PropertyCard';
import { Button, Card, Chip, Empty, Input } from '@/components/ui';
import { useAuth } from '@/lib/auth';
import { activeFilterCount, setFilters, useFilters } from '@/lib/filters';
import { supabase } from '@/lib/supabase';
import { colors, radius, space } from '@/lib/theme';

const PAGE = 20;

export default function Search() {
  const filters = useFilters();
  const { session } = useAuth();
  const [items, setItems] = useState<Property[]>([]);
  const [loading, setLoading] = useState(false);
  const [done, setDone] = useState(false);
  const [search, setSearch] = useState(filters.search ?? '');
  const [followups, setFollowups] = useState<(DealFollowup & { properties: Pick<Property, 'title'> })[]>([]);

  const load = useCallback(
    async (reset: boolean) => {
      setLoading(true);
      const from = reset ? 0 : items.length;
      let q = supabase.from('properties').select('*').eq('status', 'published');
      if (filters.listing_type) q = q.eq('listing_type', filters.listing_type);
      if (filters.property_type) q = q.eq('property_type', filters.property_type);
      if (filters.city) q = q.eq('city', filters.city);
      if (filters.district) q = q.eq('district', filters.district);
      if (filters.min_price) q = q.gte('price', filters.min_price);
      if (filters.max_price) q = q.lte('price', filters.max_price);
      if (filters.min_bedrooms) q = q.gte('bedrooms', filters.min_bedrooms);
      if (filters.verified_only) q = q.gte('verification_level', 2);
      const s = sanitizeSearch(filters.search);
      if (s) {
        q = q.or(`title.ilike.%${s}%,neighborhood.ilike.%${s}%,district.ilike.%${s}%,landmark.ilike.%${s}%`);
      }
      const { data } = await q
        .order('is_featured', { ascending: false })
        .order('created_at', { ascending: false })
        .range(from, from + PAGE - 1);
      const rows = (data ?? []) as Property[];
      setItems((prev) => (reset ? rows : [...prev, ...rows]));
      setDone(rows.length < PAGE);
      setLoading(false);
    },
    [filters, items.length],
  );

  useEffect(() => {
    load(true);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [filters]);

  // سؤال الزبون: هل أتممت صفقة على عقار تواصلت بشأنه؟
  useFocusEffect(
    useCallback(() => {
      if (!session) return;
      supabase
        .from('deal_followups')
        .select('*, properties(title)')
        .is('answer', null)
        .eq('client_id', session.user.id)
        .then(({ data }) => setFollowups((data as typeof followups) ?? []));
    }, [session]),
  );

  async function answerFollowup(id: string, answer: 'via_app' | 'no') {
    await supabase.from('deal_followups').update({ answer }).eq('id', id);
    setFollowups((f) => f.filter((x) => x.id !== id));
  }

  const toggle = <K extends 'listing_type' | 'property_type'>(key: K, v: K extends 'listing_type' ? ListingType : PropertyType) =>
    setFilters({ ...filters, [key]: filters[key] === v ? undefined : v });

  const count = activeFilterCount(filters);

  const header = (
    <View style={{ gap: space(3), paddingBottom: space(3) }}>
      <Text style={{ fontSize: 26, fontWeight: '900', color: colors.primary }}>عقاري</Text>
      <View style={{ flexDirection: 'row', gap: space(2) }}>
        <Input
          style={{ flex: 1 }}
          placeholder="ابحث بالحي أو المقاطعة أو معلم قريب"
          value={search}
          onChangeText={setSearch}
          returnKeyType="search"
          onSubmitEditing={() => setFilters({ ...filters, search: search.trim() || undefined })}
        />
        <Pressable
          onPress={() => router.push('/filters')}
          style={{ width: 50, borderRadius: radius.md, backgroundColor: colors.primary, alignItems: 'center', justifyContent: 'center' }}
        >
          <Ionicons name="options" size={22} color="#fff" />
          {count > 0 && (
            <View style={{ position: 'absolute', top: 4, end: 4, backgroundColor: colors.accent, borderRadius: 99, minWidth: 16, alignItems: 'center' }}>
              <Text style={{ color: '#fff', fontSize: 10, fontWeight: '800' }}>{count}</Text>
            </View>
          )}
        </Pressable>
      </View>
      <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{ gap: space(2) }}>
        {(Object.keys(LISTING_TYPES) as ListingType[]).map((k) => (
          <Chip key={k} label={LISTING_TYPES[k]} selected={filters.listing_type === k} onPress={() => toggle('listing_type', k)} />
        ))}
        <View style={{ width: 1, backgroundColor: colors.border }} />
        {(Object.keys(PROPERTY_TYPES) as PropertyType[]).map((k) => (
          <Chip key={k} label={PROPERTY_TYPES[k]} selected={filters.property_type === k} onPress={() => toggle('property_type', k)} />
        ))}
      </ScrollView>

      {followups.map((f) => (
        <Card key={f.id} style={{ backgroundColor: colors.primarySoft, borderColor: colors.primary }}>
          <Text style={{ fontWeight: '800' }}>هل اشتريت أو استأجرت «{f.properties?.title}»؟</Text>
          <Text style={{ color: colors.muted }}>إجابتك تساعدنا على حماية الزبائن وتحسين التطبيق.</Text>
          <View style={{ flexDirection: 'row', gap: space(2) }}>
            <Button title="نعم" style={{ flex: 1, minHeight: 40 }} onPress={() => answerFollowup(f.id, 'via_app')} />
            <Button title="لا" variant="outline" style={{ flex: 1, minHeight: 40 }} onPress={() => answerFollowup(f.id, 'no')} />
          </View>
        </Card>
      ))}
    </View>
  );

  return (
    <SafeAreaView style={{ flex: 1, backgroundColor: colors.bg }} edges={['top']}>
      <FlatList
        data={items}
        keyExtractor={(p) => p.id}
        contentContainerStyle={{ padding: space(4), gap: space(4) }}
        ListHeaderComponent={header}
        renderItem={({ item }) => <PropertyCard property={item} />}
        onEndReached={() => !loading && !done && load(false)}
        onEndReachedThreshold={0.4}
        refreshControl={<RefreshControl refreshing={loading && items.length === 0} onRefresh={() => load(true)} />}
        ListEmptyComponent={
          !loading ? (
            <Empty icon="home-outline" title="لا توجد نتائج" hint="جرّب تغيير الفلاتر أو البحث في حي آخر" action={count > 0 ? <Button title="مسح الفلاتر" variant="outline" onPress={() => setFilters({})} /> : undefined} />
          ) : undefined
        }
      />
    </SafeAreaView>
  );
}
