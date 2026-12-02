import { STORAGE_BUCKETS, type Conversation, type Message, type Property } from '@aqari/shared';
import { Ionicons } from '@expo/vector-icons';
import { Image } from 'expo-image';
import * as ImagePicker from 'expo-image-picker';
import { router, Stack, useLocalSearchParams } from 'expo-router';
import { useEffect, useRef, useState } from 'react';
import { FlatList, KeyboardAvoidingView, Platform, Pressable, Text, TextInput, View } from 'react-native';
import { SafeAreaView } from 'react-native-safe-area-context';
import { useAuth } from '@/lib/auth';
import { signedUrl, uploadFile } from '@/lib/media';
import { supabase } from '@/lib/supabase';
import { colors, radius, space } from '@/lib/theme';

export default function Chat() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const { session } = useAuth();
  const me = session!.user.id;
  const [conv, setConv] = useState<(Conversation & { properties: Pick<Property, 'id' | 'title'> }) | null>(null);
  const [messages, setMessages] = useState<Message[]>([]);
  const [text, setText] = useState('');
  const [sending, setSending] = useState(false);
  const listRef = useRef<FlatList<Message>>(null);

  useEffect(() => {
    supabase
      .from('conversations')
      .select('*, properties(id, title)')
      .eq('id', id)
      .single()
      .then(({ data }) => setConv(data as typeof conv));
    supabase
      .from('messages')
      .select('*')
      .eq('conversation_id', id)
      .order('created_at', { ascending: false })
      .limit(200)
      .then(({ data }) => setMessages((data as Message[]) ?? []));

    // تعليم الرسائل كمقروءة
    supabase.from('messages').update({ read_at: new Date().toISOString() }).eq('conversation_id', id).neq('sender_id', me).is('read_at', null).then();

    const ch = supabase
      .channel(`chat-${id}`)
      .on('postgres_changes', { event: 'INSERT', schema: 'public', table: 'messages', filter: `conversation_id=eq.${id}` }, (payload) => {
        const m = payload.new as Message;
        setMessages((prev) => (prev.some((x) => x.id === m.id) ? prev : [m, ...prev]));
      })
      .subscribe();
    return () => {
      supabase.removeChannel(ch);
    };
  }, [id, me]);

  async function send(body?: string, mediaPath?: string) {
    if (!body?.trim() && !mediaPath) return;
    setSending(true);
    const { data, error } = await supabase
      .from('messages')
      .insert({ conversation_id: id, sender_id: me, kind: mediaPath ? 'image' : 'text', body: body?.trim() || null, media_path: mediaPath ?? null })
      .select()
      .single();
    setSending(false);
    if (!error && data) {
      setMessages((prev) => (prev.some((x) => x.id === data.id) ? prev : [data as Message, ...prev]));
      setText('');
    }
  }

  async function sendImage() {
    const res = await ImagePicker.launchImageLibraryAsync({ mediaTypes: ['images'], quality: 0.6 });
    if (res.canceled) return;
    setSending(true);
    try {
      const path = await uploadFile({ bucket: STORAGE_BUCKETS.chat, folder: `${id}/${me}`, uri: res.assets[0].uri, mimeType: res.assets[0].mimeType });
      await send(undefined, path);
    } finally {
      setSending(false);
    }
  }

  return (
    <SafeAreaView style={{ flex: 1, backgroundColor: colors.bg }} edges={['bottom']}>
      <Stack.Screen
        options={{
          title: conv?.properties?.title ?? 'محادثة',
          headerRight: () =>
            conv ? (
              <Pressable onPress={() => router.push(`/property/${conv.property_id}`)} hitSlop={8}>
                <Ionicons name="home-outline" size={22} color={colors.primary} />
              </Pressable>
            ) : null,
        }}
      />
      <KeyboardAvoidingView style={{ flex: 1 }} behavior={Platform.OS === 'ios' ? 'padding' : undefined} keyboardVerticalOffset={90}>
        <View style={{ backgroundColor: '#FFF8E6', padding: space(2.5) }}>
          <Text style={{ fontSize: 12, color: colors.muted, textAlign: 'center' }}>
            🔒 أرقام الهواتف تُخفى حتى يتم تأكيد موعد الزيارة. لا تدفع أي مبلغ قبل معاينة العقار.
          </Text>
        </View>
        <FlatList
          ref={listRef}
          data={messages}
          inverted
          keyExtractor={(m) => m.id}
          contentContainerStyle={{ padding: space(3), gap: space(2) }}
          renderItem={({ item }) => <Bubble m={item} mine={item.sender_id === me} />}
        />
        <View style={{ flexDirection: 'row', alignItems: 'flex-end', gap: space(2), padding: space(2.5), backgroundColor: colors.card, borderTopWidth: 1, borderTopColor: colors.border }}>
          <Pressable onPress={sendImage} hitSlop={8} style={{ padding: 6 }}>
            <Ionicons name="image-outline" size={26} color={colors.primary} />
          </Pressable>
          <TextInput
            value={text}
            onChangeText={setText}
            placeholder="اكتب رسالة..."
            placeholderTextColor={colors.muted}
            multiline
            style={{ flex: 1, maxHeight: 120, backgroundColor: colors.bg, borderRadius: radius.lg, paddingHorizontal: 14, paddingVertical: 10, fontSize: 15 }}
          />
          <Pressable onPress={() => send(text)} disabled={sending || !text.trim()} style={{ backgroundColor: colors.primary, borderRadius: 99, padding: 10, opacity: sending || !text.trim() ? 0.5 : 1 }}>
            <Ionicons name="send" size={20} color="#fff" style={{ transform: [{ scaleX: -1 }] }} />
          </Pressable>
        </View>
      </KeyboardAvoidingView>
    </SafeAreaView>
  );
}

function Bubble({ m, mine }: { m: Message; mine: boolean }) {
  const [url, setUrl] = useState<string>();
  useEffect(() => {
    if (m.media_path) signedUrl(STORAGE_BUCKETS.chat, m.media_path).then(setUrl);
  }, [m.media_path]);
  const time = new Date(m.created_at);
  return (
    <View
      style={{
        alignSelf: mine ? 'flex-start' : 'flex-end',
        maxWidth: '80%',
        backgroundColor: mine ? colors.primary : colors.card,
        borderRadius: radius.lg,
        padding: m.media_path ? 4 : 12,
        borderWidth: mine ? 0 : 1,
        borderColor: colors.border,
      }}
    >
      {url && <Image source={url} style={{ width: 220, height: 220, borderRadius: radius.md }} contentFit="cover" />}
      {!!m.body && <Text style={{ color: mine ? '#fff' : colors.text, fontSize: 15, lineHeight: 21 }}>{m.body}</Text>}
      <Text style={{ color: mine ? '#D6F1EA' : colors.muted, fontSize: 10, marginTop: 4, padding: m.media_path ? 4 : 0 }}>
        {String(time.getHours()).padStart(2, '0')}:{String(time.getMinutes()).padStart(2, '0')}
        {mine && m.read_at ? ' ✓✓' : ''}
      </Text>
    </View>
  );
}
