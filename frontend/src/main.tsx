import { StrictMode } from "react";
import { createRoot } from "react-dom/client";
import { MsalProvider } from "@azure/msal-react";
import { EventType, type AuthenticationResult } from "@azure/msal-browser";
import { App } from "./App";
import { msal } from "./auth";
import { config } from "./config";
import { initAnalytics } from "./analytics";
import "./styles.css";

async function start() {
  initAnalytics();
  const root = createRoot(document.getElementById("root")!);

  if (config.useMock) {
    root.render(
      <StrictMode>
        <App mock />
      </StrictMode>,
    );
    return;
  }

  await msal.initialize();
  // Surface sign-in errors (e.g. AADSTS codes) instead of silently returning to the sign-in page.
  let authError: string | null = null;
  try {
    const result = await msal.handleRedirectPromise();
    if (result?.account) msal.setActiveAccount(result.account);
  } catch (err) {
    authError = err instanceof Error ? err.message : String(err);
    console.error("Sign-in failed", err);
  }
  const accounts = msal.getAllAccounts();
  if (!msal.getActiveAccount() && accounts.length > 0) msal.setActiveAccount(accounts[0]);
  msal.addEventCallback((event) => {
    if (event.eventType === EventType.LOGIN_SUCCESS && event.payload) {
      msal.setActiveAccount((event.payload as AuthenticationResult).account);
    }
  });

  root.render(
    <StrictMode>
      <MsalProvider instance={msal}>
        <App authError={authError} />
      </MsalProvider>
    </StrictMode>,
  );
}

void start();
