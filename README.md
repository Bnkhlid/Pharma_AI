# Pharma AI

Pharma AI is a bilingual (Arabic RTL / English LTR) pharmacy and medication-management app with two roles: **Pharmacist** and **Patient**. It helps patients track medicines, doses, reminders, and adherence, while pharmacists follow linked patients, send alerts, chat with them, and review adherence reports. An AI assistant answers medicine questions, checks interactions, and reads prescription images.

## Features

### Patient
- My Medications list with a 202-medicine Egyptian catalog (15 categories)
- Daily schedule with Mark Taken / Skip and remaining-quantity tracking
- Reminders that fire with the app closed and announce the medicine by name
- One-tap reminder-reliability setup in Settings
- Prescription scanning with an instant AI reading (unverified), saved to History
- AI Assistant: ask about any medicine from its details page, interaction checker
- Care chat with the linked pharmacist (sent / delivered / read ticks)
- Notifications with delete and clear-all
- Offline-first: changes save locally and sync automatically when back online
- Adherence tracking shared with the pharmacist report

### Pharmacist
- Dashboard with linked patients and active-medication counts
- Patient report: medications, adherence (7/30 days), missed doses, today's progress
- Link patients by single-use invite code or QR code
- Care chat and alerts to linked patients
- Medicine catalog and details with prescription-safety labels
- AI Assistant and interaction checker

### Shared
- Arabic RTL and English LTR, light and dark themes
- Glassmorphism UI: petrol primary, white glass, light mint
- Email/password and Google Sign-In
- AI History: saved conversations, interaction checks, and prescription readings

## Tech Stack

- **Flutter** (Dart) — Android app, package `com.pharmaai.pharma_ai`
- **Firebase** — Auth + Firestore (Spark plan), owner/linked-pair security rules
- **Cloudflare Worker** (`pharma-ai-api`) — AI gateway with Firebase ID-token verification and per-user rate limiting
- **AI providers with automatic failover** — Google Gemini → Cloudflare Workers AI → Groq (last resort)
- Local notifications with exact alarms, offline outbox with idempotent sync

## Project Structure

- `lib/` — app code (screens, services, models, localization)
- `lib/services/firestore_service.dart` — Firestore data layer
- `lib/services/offline_outbox_service.dart` — offline-first queue and tombstones
- `firestore.rules` — security rules (owner/linked-pair scoped)
- `android/` — Android project, signing config via `android/key.properties` (not committed)

## Getting Started

Requirements: Flutter SDK, Android SDK, a Firebase project.

1. Clone the repository and run `flutter pub get`.
2. Add your Firebase `google-services.json` to `android/app/`.
3. Deploy the rules: `firebase deploy --only firestore:rules`
4. Deploy the AI Worker and set its secrets (Gemini/Groq API keys) as Worker secrets — never commit keys.
5. Run: `flutter run`
6. Release build: `flutter build apk --release --split-per-abi` or `flutter build appbundle --release`

## Notes

- Prescription images are processed for AI reading and kept local-only; they are not uploaded to cloud storage.
- AI answers are informational only and are not a diagnosis or a substitute for a doctor or pharmacist. Prescription medicines require a prescription and medical supervision.
- The backend runs on free tiers (Firebase Spark + Cloudflare Workers); daily quotas apply.
- Push notifications while the app is fully killed (FCM) are not enabled in this version; in-app alerts and local reminders work fully.

## Testing

- `flutter analyze` — static analysis
- `flutter test` — unit and widget tests
