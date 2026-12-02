import type { AvailabilitySlot } from '@aqari/shared';
import { router, useLocalSearchParams } from 'expo-router';
import { useEffect, useMemo, useState } from 'react';
import { Alert, ScrollView, Text, View } from 'react-native';
import { Button, Chip, Field, Input, Muted, Screen } from '@/components/ui';
import { useAuth } from '@/lib/auth';
import { buildSlots, fmtDay, fmtTime } from '@/lib/dates';
import { errorMessage, supabase } from '@/lib/supabase';
import { space } from '@/lib/theme';

export default function Book() {
  const { id } = useLocalSearchParams<{ id: string }>();
  const { session } = useAuth();
  const [slots, setSlots] = useState<AvailabilitySlot[] | null>(null);
  const [dayIdx, setDayIdx] = useState(0);
  const [time, setTime] = useState<Date | null>(null);
  const [note, setNote] = useState('');
  const [loading, setLoading] = useState(false);

  useEffect(() => {
    supabase
      .from('availability_slots')
      .select('*')
      .eq('property_id', id)
      .then(({ data }) => setSlots((data as AvailabilitySlot[]) ?? []));
  }, [id]);

  const days = useMemo(() => buildSlots(slots ?? []), [slots]);
  const day = days[dayIdx];

  async function book() {
    if (!time) return;
    setLoading(true);
    const { error } = await supabase.from('appointments').insert({
      property_id: id,
      client_id: session!.user.id,
      owner_id: session!.user.id, // تستبدله قاعدة البيانات بالمالك الحقيقي
      scheduled_at: time.toISOString(),
      note: note.trim() || null,
    });
    setLoading(false);
    if (error) return Alert.alert('تعذر الحجز', errorMessage(error));
    Alert.alert('تم إرسال الطلب', 'سيصلك إشعار عندما يؤكد صاحب العقار الموعد.', [
      { text: 'حسناً', onPress: () => router.replace('/appointments') },
    ]);
  }

  if (slots === null) return null;

  return (
    <Screen>
      {slots.length === 0 && <Muted>صاحب العقار لم يحدد أوقاتاً بعد. اختر وقتاً مناسباً وسيؤكده أو يقترح وقتاً آخر.</Muted>}
      <Field label="اختر اليوم">
        <ScrollView horizontal showsHorizontalScrollIndicator={false} contentContainerStyle={{ gap: space(2) }}>
          {days.map((d, i) => (
            <Chip key={i} label={fmtDay(d.date)} selected={i === dayIdx} onPress={() => { setDayIdx(i); setTime(null); }} />
          ))}
        </ScrollView>
      </Field>
      {day && (
        <Field label="اختر الساعة">
          <View style={{ flexDirection: 'row', flexWrap: 'wrap', gap: space(2) }}>
            {day.times.map((t) => (
              <Chip key={t.toISOString()} label={fmtTime(t)} selected={time?.getTime() === t.getTime()} onPress={() => setTime(t)} />
            ))}
          </View>
        </Field>
      )}
      <Field label="ملاحظة لصاحب العقار (اختياري)">
        <Input value={note} onChangeText={setNote} multiline placeholder="مثال: سأحضر مع زوجتي" />
      </Field>
      {time && (
        <Text style={{ fontWeight: '800', textAlign: 'center' }}>
          الموعد: {fmtDay(time)} الساعة {fmtTime(time)}
        </Text>
      )}
      <Button title="إرسال طلب الموعد" onPress={book} loading={loading} disabled={!time} />
    </Screen>
  );
}
