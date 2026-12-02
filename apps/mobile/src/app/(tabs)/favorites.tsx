import type { Property } from '@aqari/shared';
import { router, useFocusEffect } from 'expo-router';
import { useCallback, useState } from 'react';
import { FlatList } from 'react-native';
import { PropertyCard } from '@/components/PropertyCard';
import { Button, Empty } from '@/components/ui';
import { useAuth } from '@/lib/auth';
import { supabase } from '@/lib/supabase';
import { space } from '@/lib/theme';

export default function Favorites() {
  const { session } = useAuth();
  const [items, setItems] = useState<Property[]>([]);

  useFocusEffect(
    useCallback(() => {
      if (!session) return;
      supabase
        .from('favorites')
        .select('properties(*)')
        .eq('user_id', session.user.id)
        .order('created_at', { ascending: false })
        .then(({ data }) => setItems(((data ?? []) as unknown as { properties: Property | null }[]).map((r) => r.properties).filter((p): p is Property => !!p)));
    }, [session]),
  );

  if (!session) return <Empty icon="heart-outline" title="سجّل الدخول لحفظ العقارات" action={<Button title="تسجيل الدخول" onPress={() => router.push('/login')} />} />;

  return (
    <FlatList
      data={items}
      keyExtractor={(p) => p.id}
      contentContainerStyle={{ padding: space(4), gap: space(4) }}
      renderItem={({ item }) => <PropertyCard property={item} />}
      ListEmptyComponent={<Empty icon="heart-outline" title="لا توجد عقارات محفوظة" hint="اضغط على ♥ في أي عقار لحفظه هنا" />}
    />
  );
}
