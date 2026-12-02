import type { Property } from '@aqari/shared';
import { router, useFocusEffect } from 'expo-router';
import { useCallback, useState } from 'react';
import { FlatList, Text, View } from 'react-native';
import { PropertyCard } from '@/components/PropertyCard';
import { Button, Card, Empty, Muted } from '@/components/ui';
import { useAuth } from '@/lib/auth';
import { supabase } from '@/lib/supabase';
import { colors, space } from '@/lib/theme';

export default function MyListings() {
  const { session, profile } = useAuth();
  const [items, setItems] = useState<Property[]>([]);

  useFocusEffect(
    useCallback(() => {
      if (!session) return;
      supabase
        .from('properties')
        .select('*')
        .eq('owner_id', session.user.id)
        .order('updated_at', { ascending: false })
        .then(({ data }) => setItems((data as Property[]) ?? []));
    }, [session]),
  );

  const published = items.filter((p) => p.status === 'published').length;
  const views = items.reduce((s, p) => s + p.views_count, 0);

  return (
    <FlatList
      data={items}
      keyExtractor={(p) => p.id}
      contentContainerStyle={{ padding: space(4), gap: space(4) }}
      ListHeaderComponent={
        <View style={{ gap: space(3) }}>
          <Button title="إضافة عقار جديد" icon="add-circle" onPress={() => router.push('/property/form')} />
          {profile?.identity_status !== 'verified' && (
            <Card style={{ backgroundColor: '#FFF8E6', borderColor: colors.accent }}>
              <Text style={{ fontWeight: '800' }}>وثّق هويتك</Text>
              <Muted>الإعلانات من حسابات موثّقة تحصل على مشاهدات وثقة أكبر.</Muted>
              <Button title="توثيق الهوية" variant="outline" style={{ minHeight: 40 }} onPress={() => router.push('/verify-identity')} />
            </Card>
          )}
          {items.length > 0 && (
            <View style={{ flexDirection: 'row', gap: space(3) }}>
              <Stat label="إعلانات منشورة" value={published} />
              <Stat label="مجموع المشاهدات" value={views} />
            </View>
          )}
        </View>
      }
      renderItem={({ item }) => <PropertyCard property={item} showStatus />}
      ListEmptyComponent={<Empty icon="home-outline" title="لم تضف أي عقار بعد" />}
    />
  );
}

function Stat({ label, value }: { label: string; value: number }) {
  return (
    <Card style={{ flex: 1, alignItems: 'center', gap: 2 }}>
      <Text style={{ fontSize: 22, fontWeight: '900', color: colors.primary }}>{value}</Text>
      <Text style={{ color: colors.muted, fontSize: 12 }}>{label}</Text>
    </Card>
  );
}
