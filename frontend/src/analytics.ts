import { config } from "./config";

declare global {
  interface Window {
    dataLayer: unknown[];
    gtag?: (...args: unknown[]) => void;
  }
}

/** Loads gtag.js once. Does nothing when no measurement ID is configured. */
export function initAnalytics(): void {
  const id = config.gaMeasurementId;
  if (!id || window.gtag) return;

  window.dataLayer = window.dataLayer || [];
  // gtag.js expects the arguments object itself, not an array copy.
  const gtag = function gtag() {
    // eslint-disable-next-line prefer-rest-params
    window.dataLayer.push(arguments);
  } as (...args: unknown[]) => void;
  window.gtag = gtag;
  gtag("js", new Date());
  gtag("config", id);

  const script = document.createElement("script");
  script.async = true;
  script.src = `https://www.googletagmanager.com/gtag/js?id=${encodeURIComponent(id)}`;
  document.head.appendChild(script);
}

/** Custom GA4 event, e.g. trackEvent("upload_note", { course: "CSE 415", size_kb: 512 }). */
export function trackEvent(name: string, params: Record<string, string | number> = {}): void {
  if (window.gtag) window.gtag("event", name, params);
}
