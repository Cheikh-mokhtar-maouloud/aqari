import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  metadataBase: new URL(process.env.NEXT_PUBLIC_SITE_URL ?? "http://localhost:3000"),
  title: { default: "عقاري — منازل وأراضٍ للبيع والكراء", template: "%s | عقاري" },
  description: "منصة عقارية موثّقة: منازل وشقق وأراضٍ للبيع والكراء في موريتانيا، مع صور وفيديوهات ومواعيد زيارة.",
};

export default function RootLayout({ children }: LayoutProps<"/">) {
  return (
    <html lang="ar" dir="rtl" className="h-full antialiased">
      <body className="min-h-full flex flex-col">{children}</body>
    </html>
  );
}
