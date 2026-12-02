# Aqari — Real Estate Platform (Phase 1)

Aqari (Arabic for "my property") is a verified real-estate marketplace for Mauritania: houses, apartments, villas, land and shops for sale or rent, with photos, videos and visit scheduling. The app interface is in Arabic (RTL).

This monorepo contains:

| Folder | What it contains | Stack |
|---|---|---|
| `apps/mobile` | Mobile app for clients, owners and brokers (Android + iOS) | React Native + Expo SDK 58 + Expo Router |
| `apps/web` | Admin dashboard, landing page, and public listing page for shared links | Next.js 16 + Tailwind |
| `packages/shared` | Shared types, constants (cities, districts…) and validation rules | TypeScript + Zod |
| `supabase/migrations` | Database schema, security policies and storage | Supabase (PostgreSQL) |

---

## Screenshots

> Illustrative screens with sample data.

### Mobile app

<p align="center">
  <img src="docs/screenshots/mobile-search.png" width="260" alt="Search and filters" />
  <img src="docs/screenshots/mobile-property.png" width="260" alt="Property details" />
  <img src="docs/screenshots/mobile-appointments.png" width="260" alt="Visit appointments" />
</p>
<p align="center"><sub>Search &amp; filters · Property details · Visit appointments</sub></p>

### Admin dashboard

**Dashboard overview**

![Dashboard overview](docs/screenshots/admin-dashboard.png)

**Deals & commissions** — rows highlighted in red need follow-up

![Deals and commissions](docs/screenshots/admin-deals.png)

---

## Features

**Mobile app**
- Sign in with a phone number and SMS code (no password), then choose an account type: client, owner, or broker.
- Visitors can browse listings without an account; sign-in is only required to message or book a visit.
- Search and filters: sale or rent, property type, city, district, price, number of rooms, and verified listings only.
- Property page: zoomable photos, video, full details, map, advertiser info and rating, and link sharing.
- Create a listing:
  - Required fields change by type (house, apartment, villa, land, shop).
  - At least 5 photos and up to 3 videos.
  - Location set via GPS or by tapping the map.
  - Save as a draft or submit for review.
- Upload a title deed or power of attorney, and verify identity (NNI number with ID card photo and selfie).
- Owners set visiting hours and clients book an appointment. The owner accepts, rejects, or proposes another time, then marks it "visited" or "no-show", after which each party rates the other.
- Real-time in-app chat with image sharing.
- When a listing is closed, the owner is asked whether the client came through the app, and clients who contacted them are asked whether they bought or rented.

**Database-level protections (cannot be bypassed from the app)**
- No listing is published without admin approval, and advertisers cannot grant themselves a verification badge or featured status.
- If the same land registry number is used in another person's listing, both listings are flagged and sent back for review.
- Phone numbers and WhatsApp links are automatically masked in messages until an appointment is confirmed.
- A phone number is only shown to both parties after the appointment is confirmed.
- Booking requires a verified phone number, with a maximum of 5 open appointments per account, to prevent fake bookings.
- Identity and ownership documents are kept in private storage, visible only to their owner and admins.

**Admin dashboard (web)** at `/admin`
- Dashboard: pending reviews, duplicate listings, and deals.
- Listing review: photos, video, details and documents, then a decision: publish, reject with a reason, set the verification level, feature the listing for a period, or archive it.
- Identity verification, with an alert if the national ID number is already used by another account.
- **Deals & commissions**: deals the owner says closed outside the app are highlighted in red when there is evidence the client came through the app.
- Users: change role, suspend account.
- A public page per listing at `/p/<id>` that shows the cover image when shared on WhatsApp.

---

## Getting started

### 1) Supabase
1. Create a project at [supabase.com](https://supabase.com).
2. Open the **SQL Editor** and run the migrations in order:
   - `supabase/migrations/20261201000000_init.sql`
   - `supabase/migrations/20261201010000_security_hardening.sql`
   - `supabase/migrations/20261201020000_security_round2.sql`
   - `supabase/migrations/20261201030000_security_round3.sql`

   Enable the **pg_cron** extension from Database → Extensions before running the last two files.

   Or use the CLI: `supabase db push`.
3. Enable phone sign-in: **Authentication → Providers → Phone**, and connect an SMS provider such as Twilio, MessageBird or Vonage. During testing you can add test numbers with a fixed code on the same page, without sending real SMS.
4. Create the admin account:
   - In **Authentication → Users → Add user**, add an email and password.
   - Then run in the SQL Editor:
     ```sql
     update public.profiles set role = 'admin', full_name = 'Admin' where id = (select id from auth.users where email = 'you@example.com');
     ```

### 2) Mobile app
```bash
pnpm install                      # from the repo root
cd apps/mobile
cp .env.example .env              # set the Supabase URL and public anon key
npx expo start                    # scan the QR code with Expo Go on your phone
```
- For maps on Android in production builds, put your Google Maps key in `app.json` in place of `YOUR_GOOGLE_MAPS_ANDROID_KEY`.
- To build the app for the store: `npx eas build -p android`.

### 3) Admin dashboard and website
```bash
cd apps/web
cp .env.example .env.local        # same Supabase URL and key
pnpm dev                          # then open http://localhost:3000/admin
```
It can be deployed to Vercel for free to start with.

---

## Phase 2 (proposed)
1. **Local payments** via Bankily, Masrvi or Sedad, used for:
   - Broker subscriptions.
   - Featured listings.
   - On-site inspection fees.
   - Escrow deposits.
2. **Push notifications:** new appointment, new message, listing approved. The `push_tokens` table is already in place to store notification tokens privately.
3. **Broker plans:** a number of free listings, with a subscription beyond that.
4. **Voice messages** in chat, and **French language** support.
5. **Web dashboard for large agencies.**
6. **Monthly rental management:** rent collection through the app for a percentage fee.

## Security
See **`SECURITY.md`** for penetration test results and the Supabase settings that must be enabled before launch.

To re-run the penetration tests: `bash supabase/tests/run.sh`

> ⚠️ The terms of service and commission agreement in `apps/mobile/src/app/terms.tsx` are a draft and must be reviewed by a lawyer or notary in Mauritania before launch.
