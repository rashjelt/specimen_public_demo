# Oura setup (one time)

Specimen reads sleep, readiness, activity and HRV from the Oura API v2 over
OAuth2, signing in through the Supabase Edge Function `oura` (how it
works: `docs/architecture.md` "The Oura Edge Function", "The phone's Oura
fetch"). Personal access tokens no
longer work, so you register your own Oura API application; Oura limits
personal apps to 10 users, which is fine here.

## 1. Register an Oura API application
1. Sign in at **https://cloud.ouraring.com/oauth/applications** and create
   an application.
2. Fill in:
   - **Redirect URI:** `https://<project>.supabase.co/functions/v1/oura/callback`
     (your Supabase project's address, exactly).
   - **Scopes:** **personal**, **daily**, **heartrate**, **workout**,
     **tag**, **session**, **spo2** and **heart_health** (all but email:
     the app saves everything Oura sends).
   - Name, description and website can be anything.
3. Copy the **Client ID** and **Client Secret**.

## 2. The function's secrets
Set them in Supabase → Edge Functions → Secrets, or:
`npx supabase secrets set OURA_CLIENT_ID=… OURA_CLIENT_SECRET=…`.
The tokens' encryption key, made on the spot and never shown:
`npx supabase secrets set "OURA_TOKEN_KEY=$(openssl rand -base64 32)"`
(a new key means connecting Oura again). Names: `.env.example`.
Deploy: `npx supabase functions deploy oura --use-api`.

## 3. Connect
1. Sign in to an account in Specimen: the function keeps the Oura sign-in,
   so Oura needs one (without an account Settings offers the sign-in instead).
2. **Settings → Devices and Apple Health → Oura → Connect Oura**, then
   approve on Oura's page; Specimen comes back by itself.
3. After that the phone fetches Oura itself, with an access token the
   function hands it: when the app opens, when you come back to it and
   every minute while open; nothing in the background. **Sync now** fetches
   the last 14 days on demand. Once, it also downloads every Oura record
   back to the ring's first day ("All Oura data saved").

Sleep only reaches Oura's servers after the Oura app on your phone has
synced, so open the Oura app in the morning first.

## Troubleshooting
- **"Oura didn't allow: …":** Oura granted fewer scopes than asked for. The
  sync works without them; those collections just aren't saved. Turn them
  on for your application in the portal, then **Reconnect Oura**.
- **Needs to be reconnected:** the refresh token was rejected (for example,
  access revoked in the Oura app). Tap **Reconnect Oura**.
- **Nothing for last night:** open the Oura app to sync it, then **Sync now**.
- **"OURA_CLIENT_ID … not set":** set the secrets in step 2.
- **Oura says invalid_request:** the redirect URI in the portal doesn't
  exactly match the function's callback address, or a scope isn't enabled.
