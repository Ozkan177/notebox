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
        <App />
      </MsalProvider>
    </StrictMode>,
  );
}

void start();
