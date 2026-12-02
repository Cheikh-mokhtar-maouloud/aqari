import { APPOINTMENT_STATUSES, type Appointment, type AppointmentStatus, type Profile, type Property } from '@aqari/shared';
import { Ionicons } from '@expo/vector-icons';
import { router, useFocusEffect } from 'expo-router';
import { useCallback, useMemo, useState } from 'react';
import { Alert, FlatList, Linking, Modal, Pressable, ScrollView, Text, View } from 'react-native';
import { Button, Card, Chip, Empty, Input, Muted, styles } from '@/components/ui';
import { useAuth } from '@/lib/auth';
import { buildSlots, fmtDateTime, fmtDay, fmtTime } from '@/lib/dates';
import { errorMessage, supabase } from '@/lib/supabase';
import { colors, space } from '@/lib/theme';

type Row = Appointment & {
  properties: Pick<Property, 'id' | 'title' | 'neighborhood'> | null;
  client: Pick<Profile, 'full_name'> | null;
  owner: Pick<Profile, 'full_name' | 'agency_name'> | null;
};

const STATUS_COLOR: Record<AppointmentStatus, string> = {
  pending: colors.accent,
  confirmed: colors.success,
  rescheduled: colors.info,
  rejected: colors.danger,
  cancelled: colors.muted,
  completed: colors.primary,
  no_show: colors.danger,
};

export default function Appointments() {
  const { session } = useAuth();
  const [rows, setRows] = useState<Row[]>([]);
  const [tab, setTab] = useState<'mine' | 'incoming'>('mine');
  const [proposeFor, setProposeFor] = useState<Row | null>(null);
  const [reviewFor, setReviewFor] = useState<Row | null>(null);

  const load = useCallback(async () => {
    if (!session) return;
    const { data } = await supabase
      .from('appointments')
      .select('*, properties(id, title, neighborhood), client:profiles!appointments_client_id_fkey(full_name), owner:profiles!appointments_owner_id_fkey(full_name, agency_name)')
      .order('scheduled_at', { ascending: false });
    const list = (data as unknown as Row[]) ?? [];
    setRows(list);
    if (list.some((r) => r.owner_id === session.user.id) && !list.some((r) => r.client_id === session.user.id)) setTab('incoming');
  }, [session]);

  useFocusEffect(useCallback(() => { load(); }, [load]));

  const visible = useMemo(
    () => rows.filter((r) => (tab === 'mine' ? r.client_id === session?.user.id : r.owner_id === session?.user.id)),
    [rows, tab, session],
  );

  if (!session) return <Empty icon="calendar-outline" title="سجّل الدخول لحجز مواعيد الزيارة" action={<Button title="تسجيل الدخول" onPress={() => router.push('/login')} />} />;

  async function update(r: Row, patch: Partial<Appointment>) {
    const { error } = await supabase.from('appointments').update(patch).eq('id', r.id);
    if (error) Alert.alert('خطأ', errorMessage(error));
    load();
  }

  async function contact(r: Row) {
    const { data } = await supabase.rpc('get_contact_phone', { appointment_id: r.id });
    if (!data) return Alert.alert('', 'الرقم غير متاح');
    const phone = String(data).replace('+', '');
    Alert.alert('رقم الهاتف', `+${phone}`, [
      { text: 'اتصال', onPress: () => Linking.openURL(`tel:+${phone}`) },
      { text: 'واتساب', onPress: () => Linking.openURL(`https://wa.me/${phone}`) },
      { text: 'إغلاق', style: 'cancel' },
    ]);
  }

  return (
    <View style={{ flex: 1 }}>
      <View style={{ flexDirection: 'row', gap: space(2), padding: space(4), paddingBottom: 0 }}>
        <Chip label="مواعيدي (زيارات)" selected={tab === 'mine'} onPress={() => setTab('mine')} />
        <Chip label="طلبات على عقاراتي" selected={tab === 'incoming'} onPress={() => setTab('incoming')} />
      </View>
      <FlatList
        data={visible}
        keyExtractor={(r) => r.id}
        contentContainerStyle={{ padding: space(4), gap: space(3) }}
        ListEmptyComponent={<Empty icon="calendar-outline" title="لا توجد مواعيد" />}
        renderItem={({ item: r }) => {
          const isOwner = r.owner_id === session.user.id;
          const past = new Date(r.scheduled_at).getTime() < Date.now();
          const other = isOwner ? r.client?.full_name : r.owner?.agency_name || r.owner?.full_name;
          return (
            <Card>
              <View style={{ flexDirection: 'row', justifyContent: 'space-between', alignItems: 'center' }}>
                <Text style={{ fontWeight: '800', flex: 1 }} numberOfLines={1} onPress={() => r.properties && router.push(`/property/${r.properties.id}`)}>
                  {r.properties?.title}
                </Text>
                <Text style={{ color: STATUS_COLOR[r.status], fontWeight: '800', fontSize: 12 }}>{APPOINTMENT_STATUSES[r.status]}</Text>
              </View>
              <View style={{ flexDirection: 'row', alignItems: 'center', gap: 6 }}>
                <Ionicons name="time-outline" size={16} color={colors.primary} />
                <Text style={{ fontWeight: '700' }}>{fmtDateTime(r.scheduled_at)}</Text>
              </View>
              {r.status === 'rescheduled' && r.proposed_at && (
                <Text style={{ color: colors.info, fontWeight: '700' }}>الوقت المقترح: {fmtDateTime(r.proposed_at)}</Text>
              )}
              <Muted>
                {isOwner ? 'الزبون' : 'صاحب العقار'}: {other ?? '—'}
              </Muted>
              {!!r.note && <Muted>ملاحظة: {r.note}</Muted>}

              <View style={styles.wrap}>
                {isOwner && r.status === 'pending' && (
                  <>
                    <Button title="قبول" icon="checkmark" style={{ minHeight: 40 }} onPress={() => update(r, { status: 'confirmed' })} />
                    <Button title="اقتراح وقت آخر" variant="outline" style={{ minHeight: 40 }} onPress={() => setProposeFor(r)} />
                    <Button title="رفض" variant="ghost" style={{ minHeight: 40 }} onPress={() => update(r, { status: 'rejected' })} />
                  </>
                )}
                {!isOwner && r.status === 'rescheduled' && (
                  <Button title="قبول الوقت المقترح" icon="checkmark" style={{ minHeight: 40 }} onPress={() => update(r, { status: 'confirmed' })} />
                )}
                {r.status === 'confirmed' && !past && (
                  <Button title="عرض رقم الهاتف" icon="call-outline" variant="outline" style={{ minHeight: 40 }} onPress={() => contact(r)} />
                )}
                {isOwner && r.status === 'confirmed' && past && (
                  <>
                    <Button title="تمت الزيارة" icon="checkmark-done" style={{ minHeight: 40 }} onPress={() => update(r, { status: 'completed' })} />
                    <Button title="لم يحضر" variant="ghost" style={{ minHeight: 40 }} onPress={() => update(r, { status: 'no_show' })} />
                  </>
                )}
                {['pending', 'confirmed', 'rescheduled'].includes(r.status) && !past && (
                  <Button title="إلغاء" variant="ghost" style={{ minHeight: 40 }} onPress={() => update(r, { status: 'cancelled' })} />
                )}
                {['completed', 'no_show'].includes(r.status) && (
                  <Button title="تقييم" icon="star-outline" variant="outline" style={{ minHeight: 40 }} onPress={() => setReviewFor(r)} />
                )}
              </View>
            </Card>
          );
        }}
      />

      <ProposeModal
        row={proposeFor}
        onClose={() => setProposeFor(null)}
        onPick={async (d) => {
          if (proposeFor) await update(proposeFor, { status: 'rescheduled', proposed_at: d.toISOString() });
          setProposeFor(null);
        }}
      />
      <ReviewModal row={reviewFor} onClose={() => setReviewFor(null)} />
    </View>
  );
}

function ProposeModal({ row, onClose, onPick }: { row: Row | null; onClose: () => void; onPick: (d: Date) => void }) {
  const days = useMemo(() => buildSlots([]), []);
  const [dayIdx, setDayIdx] = useState(0);
  return (
    <Modal visible={!!row} animationType="slide" presentationStyle="pageSheet" onRequestClose={onClose}>
      <View style={{ padding: space(4), gap: space(3), flex: 1 }}>
        <Text style={{ fontSize: 18, fontWeight: '800' }}>اقترح وقتاً آخر</Text>
        <ScrollView horizontal style={{ flexGrow: 0 }} contentContainerStyle={{ gap: 8 }}>
          {days.map((d, i) => (
            <Chip key={i} label={fmtDay(d.date)} selected={i === dayIdx} onPress={() => setDayIdx(i)} />
          ))}
        </ScrollView>
        <View style={styles.wrap}>
          {days[dayIdx]?.times.map((t) => (
            <Chip key={t.toISOString()} label={fmtTime(t)} onPress={() => onPick(t)} />
          ))}
        </View>
        <Button title="إغلاق" variant="ghost" onPress={onClose} />
      </View>
    </Modal>
  );
}

function ReviewModal({ row, onClose }: { row: Row | null; onClose: () => void }) {
  const [rating, setRating] = useState(5);
  const [comment, setComment] = useState('');
  async function submit() {
    const { error } = await supabase.from('reviews').insert({ appointment_id: row!.id, rating, comment: comment.trim() || null, reviewer_id: row!.client_id, reviewee_id: row!.owner_id });
    if (error) Alert.alert('', error.code === '23505' ? 'لقد قيّمت هذا الموعد من قبل' : errorMessage(error));
    else Alert.alert('شكراً', 'تم حفظ تقييمك');
    onClose();
  }
  return (
    <Modal visible={!!row} animationType="slide" presentationStyle="pageSheet" onRequestClose={onClose}>
      <View style={{ padding: space(4), gap: space(4) }}>
        <Text style={{ fontSize: 18, fontWeight: '800' }}>كيف كانت التجربة؟</Text>
        <View style={{ flexDirection: 'row', gap: 8, justifyContent: 'center' }}>
          {[1, 2, 3, 4, 5].map((n) => (
            <Pressable key={n} onPress={() => setRating(n)}>
              <Ionicons name={n <= rating ? 'star' : 'star-outline'} size={36} color={colors.accent} />
            </Pressable>
          ))}
        </View>
        <Input value={comment} onChangeText={setComment} multiline placeholder="تعليق (اختياري)" />
        <Button title="إرسال التقييم" onPress={submit} />
        <Button title="إلغاء" variant="ghost" onPress={onClose} />
      </View>
    </Modal>
  );
}
