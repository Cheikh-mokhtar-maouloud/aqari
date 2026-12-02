import type { PropertyFilters } from '@aqari/shared';
import { useSyncExternalStore } from 'react';

// مخزن بسيط للفلاتر مشترك بين شاشة البحث وشاشة التصفية
let filters: PropertyFilters = {};
const listeners = new Set<() => void>();

export function setFilters(next: PropertyFilters) {
  filters = next;
  listeners.forEach((l) => l());
}

export function useFilters(): PropertyFilters {
  return useSyncExternalStore(
    (l) => {
      listeners.add(l);
      return () => listeners.delete(l);
    },
    () => filters,
  );
}

export function activeFilterCount(f: PropertyFilters): number {
  return Object.entries(f).filter(([k, v]) => k !== 'search' && v !== undefined && v !== '' && v !== false).length;
}
