import { useMemo } from "react";
import { useIsAuthenticated, useMsal } from "@azure/msal-react";
import { InteractionStatus } from "@azure/msal-browser";
import { httpApi, mockApi, type Api } from "./api";
import { getAccessToken, loginRequest } from "./auth";
import { Notes } from "./Notes";

export function App({ mock = false, authError = null }: { mock?: boolean; authError?: string | null }) {
  return mock ? <MockApp /> : <EntraApp authError={authError} />;
}

function MockApp() {
  const api = useMemo(() => mockApi(), []);
  return (
    <Layout userName="Demo User" badge="mock API">
      <Notes api={api} />
    </Layout>
  );
}

function EntraApp({ authError }: { authError: string | null }) {
  const { instance, accounts, inProgress } = useMsal();
  const isAuthenticated = useIsAuthenticated();
  const account = instance.getActiveAccount() ?? accounts[0] ?? null;

  const api: Api | null = useMemo(
    () => (account ? httpApi(() => getAccessToken(account)) : null),
    [account],
  );

  if (!isAuthenticated || !account || !api) {
    const busy = inProgress !== InteractionStatus.None;
    return (
      <Layout>
        <section className="card signin">
          <h2>Share lecture notes with your class</h2>
          <p>Sign in with your Microsoft account to upload PDFs and download notes from others.</p>
          {authError && <p className="error auth-error">Sign-in failed: {authError}</p>}
          <button className="primary" disabled={busy} onClick={() => instance.loginRedirect(loginRequest)}>
            {busy ? "Signing in…" : "Sign in with Microsoft"}
          </button>
        </section>
      </Layout>
    );
  }

  return (
    <Layout
      userName={account.name ?? account.username}
      onSignOut={() => instance.logoutRedirect({ account })}
    >
      <Notes api={api} />
    </Layout>
  );
}

function Layout({
  children,
  userName,
  badge,
  onSignOut,
}: {
  children: React.ReactNode;
  userName?: string;
  badge?: string;
  onSignOut?: () => void;
}) {
  return (
    <div className="page">
      <header className="topbar">
        <div className="brand">
          <span className="logo" aria-hidden>
            ▤
          </span>
          NoteBox
          {badge && <span className="pill muted">{badge}</span>}
        </div>
        {userName && (
          <div className="user">
            <span>{userName}</span>
            {onSignOut && (
              <button className="link" onClick={onSignOut}>
                Sign out
              </button>
            )}
          </div>
        )}
      </header>
      <main>{children}</main>
      <footer>Front end on AWS CloudFront · API on Google Cloud Run · Sign-in with Microsoft Entra ID</footer>
    </div>
  );
}
