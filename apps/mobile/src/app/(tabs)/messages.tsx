import type { Conversation, Profile, Property } from '@aqari/shared';
import { Ionicons } from '@expo/vector-icons';
import { Image } from 'expo-image';
import { router, useFocusEffect } from 'expo-router';
import { useCallback, useEffect, useState } from 'react';
import { FlatList, Pressable, Text, View } from 'react-native';
import { Button, Empty } from '@/components/ui';
import { useAuth } from '@/lib/auth';
import { publicMediaUrl } from '@/lib/media';
import { supabase } from '@/lib/supabase';
import { colors, space } from '@/lib/theme';

type Row = Conversation & {
  properties: Pick<Property, 'title' | 'cover_path'> | null;
  client: Pick<Profile, 'full_name'> | null;
  owner: Pick<Profile, 'full_name' | 'agency_name'> | null;
};

export default function Messages() {
  const { session } = useAuth();
  const [rows, setRows] = useState<Row[]>([]);

  const load = useCallback(async () => {
    if (!session) return;
    const { data } = await supabase
      .from('conversations')
      .select('*, properties(title, cover_path), client:profiles!conversations_client_id_fkey(full_name), owner:profiles!conversations_owner_id_fkey(full_name, agency_name)')
      .order('last_message_at', { ascending: false, nullsFirst: false });
    setRows((data as unknown as Row[]) ?? []);
  }, [session]);

  useFocusEffect(useCallback(() => { load(); }, [load]));

  // تحديث فوري عند وصول رسالة جديدة
  useEffect(() => {
    if (!session) return;
    const ch = supabase
      .channel('conversations-list')
      .on('postgres_changes', { event: 'UPDATE', schema: 'public', table: 'conversations' }, load)
      .subscribe();
    return () => {
      supabase.removeChannel(ch);
    };
  }, [session, load]);

  if (!session) return <Empty icon="chatbubbles-outline" title="سجّل الدخول لمراسلة أصحاب العقارات" action={<Button title="تسجيل الدخول" onPress={() => router.push('/login')} />} />;

  return (
    <FlatList
      data={rows}
      keyExtractor={(r) => r.id}
      ItemSeparatorComponent={() => <View style={{ height: 1, backgroundColor: colors.border }} />}
      renderItem={({ item }) => {
        const iAmOwner = item.owner_id === session.user.id;
        const other = iAmOwner ? item.client?.full_name : item.owner?.agency_name || item.owner?.full_name;
        return (
          <Pressable onPress={() => router.push(`/chat/${item.id}`)} style={{ flexDirection: 'row', gap: space(3), padding: space(4), backgroundColor: colors.card, alignItems: 'center' }}>
            {item.properties?.cover_path ? (
              <Image source={publicMediaUrl(item.properties.cover_path)} style={{ width: 54, height: 54, borderRadius: 10 }} />
            ) : (
              <Ionicons name="home" size={40} color={colors.primary} />
            )}
            <View style={{ flex: 1, gap: 2 }}>
              <Text style={{ fontWeight: '800' }} numberOfLines={1}>
                {other ?? '—'} {iAmOwner && <Text style={{ color: colors.accent, fontSize: 11 }}> (زبون)</Text>}
              </Text>
              <Text style={{ color: colors.muted, fontSize: 12 }} numberOfLines={1}>
                {item.properties?.title}
              </Text>
              <Text style={{ color: colors.text, fontSize: 13 }} numberOfLines={1}>
                {item.last_message ?? 'ابدأ المحادثة'}
              </Text>
            </View>
          </Pressable>
        );
      }}
      ListEmptyComponent={<Empty icon="chatbubbles-outline" title="لا توجد محادثات" hint="اضغط «مراسلة» في صفحة أي عقار" />}
    />
  );
}
