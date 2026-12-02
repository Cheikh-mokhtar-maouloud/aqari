import { CURRENCY_LABEL, RENT_PERIODS, formatPrice, type Property } from "@aqari/shared";

export function priceLabel(p: Pick<Property, "price" | "listing_type" | "rent_period">) {
  const base = `${formatPrice(p.price)} ${CURRENCY_LABEL}`;
  return p.listing_type === "rent" && p.rent_period ? `${base} / ${RENT_PERIODS[p.rent_period]}` : base;
}

export function fmtDate(iso: string | null | undefined) {
  if (!iso) return "—";
  return new Intl.DateTimeFormat("ar-MR", { dateStyle: "medium", timeStyle: "short" }).format(new Date(iso));
}
