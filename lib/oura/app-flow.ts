/**
 * Pure helpers for connecting Oura from the iPhone app. The app starts the
 * flow with the Edge Function's `POST connect` (bearer token), opens the returned URL
 * in a web authentication session, and the callback sends the browser back to
 * `specimen://oura?status=…` instead of showing a page. The flow remembers that
 * it came from the app in its `state`, which Oura passes back unchanged.
 */

/** The prefix of an OAuth `state` made for the app. */
export const APP_STATE_PREFIX = "app.";

/** The URL the callback sends the app back to. */
export const APP_CALLBACK_URL = "specimen://oura";

/** Whether this OAuth state was started from the app. */
export const isAppState = (state: string | null | undefined): boolean =>
  typeof state === "string" && state.startsWith(APP_STATE_PREFIX);

/** What the app is told when the flow ends. */
export type AppOuraStatus = "connected" | "sync_failed" | "error";

/**
 * `specimen://oura?status=<status>` plus `&message=<text>` when there is one.
 * Never carries a token or a code.
 */
export function appRedirectUrl(status: AppOuraStatus, message?: string | null): string {
  const q = new URLSearchParams({ status });
  if (message) q.set("message", message);
  return `${APP_CALLBACK_URL}?${q.toString()}`;
}
