import { WEEKDAYS, type AvailabilitySlot } from '@aqari/shared';

const DAYS_AHEAD = 14;
const DEFAULT_SLOTS = [
  { start: '10:00', end: '13:00' },
  { start: '16:00', end: '19:00' },
];

/** يولّد الأوقات المتاحة (كل ساعة) خلال الأيام القادمة حسب أوقات المالك */
export function buildSlots(slots: Pick<AvailabilitySlot, 'weekday' | 'start_time' | 'end_time'>[]) {
  const days: { date: Date; times: Date[] }[] = [];
  const now = new Date();
  for (let d = 0; d < DAYS_AHEAD; d++) {
    const day = new Date(now.getFullYear(), now.getMonth(), now.getDate() + d);
    const windows = slots.length
      ? slots.filter((s) => s.weekday === day.getDay()).map((s) => ({ start: s.start_time, end: s.end_time }))
      : day.getDay() === 5
        ? []
        : DEFAULT_SLOTS;
    const times: Date[] = [];
    for (const w of windows) {
      const [sh] = w.start.split(':').map(Number);
      const [eh] = w.end.split(':').map(Number);
      for (let h = sh; h < eh; h++) {
        const t = new Date(day);
        t.setHours(h, 0, 0, 0);
        if (t.getTime() > now.getTime() + 2 * 3600_000) times.push(t);
      }
    }
    if (times.length) days.push({ date: day, times });
  }
  return days;
}

export const fmtDay = (d: Date) => `${WEEKDAYS[d.getDay()]} ${d.getDate()}/${d.getMonth() + 1}`;
export const fmtTime = (d: Date) => `${String(d.getHours()).padStart(2, '0')}:00`;


export function fmtDateTime(iso: string) {
  const d = new Date(iso);
  const m = String(d.getMinutes()).padStart(2, '0');
  return `${fmtDay(d)} — ${String(d.getHours()).padStart(2, '0')}:${m}`;
}
