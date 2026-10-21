type GoogleProfile = {
  sub: string;
  name: string;
  email: string;
  picture: string;
  accessToken: string;
  profileId?: string;
};

type GoogleTokenClient = {
  requestAccessToken: (options?: { prompt?: string }) => void;
};

type GoogleClientError = {
  type?: string;
  message?: string;
};

type GoogleAccounts = {
  accounts: {
    oauth2: {
      initTokenClient: (config: {
        client_id: string;
        scope: string;
        callback: (response: { access_token?: string; error?: string }) => void;
      error_callback?: (error: GoogleClientError) => void;
      }) => GoogleTokenClient;
    };
  };
};

const SCRIPT_SRC = "https://accounts.google.com/gsi/client";
const GOOGLE_CLIENT_ID_PATTERN = /^\d+-[a-z0-9-]+\.apps\.googleusercontent\.com$/;

export const googleClientId = () => (process.env.NEXT_PUBLIC_GOOGLE_CLIENT_ID || "").trim();

export const googleSignInAvailable = () => GOOGLE_CLIENT_ID_PATTERN.test(googleClientId());

export const googleSignInErrorMessage = (error: unknown) => {
  const detail = error instanceof Error ? error.message : String(error || "");
  const normalized = detail.toLowerCase();
  if (normalized.includes("invalid_client")) return "Google rejected this Client ID. Create a Web application Client ID, replace it in .env, and rebuild Luma.";
  if (normalized.includes("origin") || normalized.includes("redirect")) return "Google does not recognize this Luma address. Add this exact address to Authorized JavaScript origins in Google Cloud.";
  if (normalized.includes("popup")) return "Google sign-in was closed before it finished. Try Connect again.";
  return detail || "Google could not connect this account.";
};

const loadGoogleScript = () => new Promise<GoogleAccounts>((resolve, reject) => {
  const existing = window as Window & { google?: GoogleAccounts };
  if (existing.google?.accounts?.oauth2) {
    resolve(existing.google);
    return;
  }
  const script = document.createElement("script");
  script.src = SCRIPT_SRC;
  script.async = true;
  script.onload = () => {
    const loaded = window as Window & { google?: GoogleAccounts };
    if (loaded.google?.accounts?.oauth2) resolve(loaded.google);
    else reject(new Error("Google sign-in did not load."));
  };
  script.onerror = () => reject(new Error("Google sign-in could not load."));
  document.head.appendChild(script);
});

export const signInWithGoogle = async (): Promise<GoogleProfile> => {
  const clientId = googleClientId();
  if (!googleSignInAvailable()) throw new Error("Add a valid NEXT_PUBLIC_GOOGLE_CLIENT_ID to connect Google.");
  const google = await loadGoogleScript();
  return new Promise((resolve, reject) => {
    const client = google.accounts.oauth2.initTokenClient({
      client_id: clientId,
      scope: "openid email profile",
      callback: (response) => {
        const accessToken = response.access_token;
        if (!accessToken) {
          reject(new Error(response.error || "Google sign-in was cancelled."));
          return;
        }
        void fetch("/api/auth/google", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ accessToken }),
          cache: "no-store",
        })
          .then(async (payload) => {
            const result = await payload.json() as { user?: { sub?: string; name?: string; email?: string; picture?: string }; profileId?: string | null; error?: string };
            if (!payload.ok) throw new Error(result.error || "Google could not verify this account.");
            const profile = result.user;
            if (!profile?.sub || !profile.email) throw new Error("Google did not return a complete account profile.");
            resolve({
              sub: profile.sub,
              name: (profile.name || profile.email).slice(0, 60),
              email: profile.email,
              picture: profile.picture || "",
              accessToken,
              profileId: result.profileId || undefined,
            });
          })
          .catch((error: unknown) => reject(error instanceof Error ? error : new Error("Google sign-in failed.")));
      },
      error_callback: (error) => reject(new Error(error.message || error.type || "Google sign-in failed.")),
    });
    client.requestAccessToken({ prompt: "select_account" });
  });
};
