# NEXMART — setup notes

## Current state
The repository contains the storefront prototype and a Supabase SQL schema. The database is **not live yet**: SQL must be run in a Supabase project owned by you, then the app must be configured with that project's public URL and anon key. GitHub Pages hosts static files only; it does not provide a database or secure server functions.

## Create the database (Supabase)
1. Create a project at https://supabase.com/dashboard (choose the free plan if suitable).
2. Open **SQL Editor → New query**.
3. Copy and run all of `supabase/schema.sql`.
4. In **Project Settings → API**, copy the Project URL and the publishable/anon key. These two values are intended for a browser client; never share the service_role/secret key.
5. Authentication providers (Google, Facebook, phone/SMS) must each be configured in Supabase Auth. OAuth providers also require credentials from Google/Facebook developer consoles; phone login may incur SMS charges.

## Admin access
Admin database policies check the trusted JWT claim `app_metadata.role = admin`. Do not set this from browser-editable user metadata. Assign it only through a trusted Supabase server/admin process after verifying the owner.

## Before accepting real orders or money
A trusted backend/Edge Function must recalculate prices from the database, create orders, verify payment callbacks, and call the coin/recharge supplier. Never trust prices sent by the browser. Keep service-role keys, payment secrets, and supplier API keys in server-side secrets only. Configure storage policies before enabling payment-proof uploads.

## GitHub Pages
The current workflow deploys through GitHub Pages. The GitHub integration could not enable Pages automatically (GitHub returned "Resource not accessible by integration"). In repository **Settings → Pages**, set **Build and deployment → Source** to **GitHub Actions** once. Then the workflow can deploy on pushes to `main`.
