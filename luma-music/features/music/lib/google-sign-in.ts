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
        callback: (response: { access_token?: string; error?: string; error_description?: string }) => void;
      error_callback?: (error: GoogleClientError) => void;
      }) => GoogleTokenClient;
    };
  };
};

export type GoogleAccessGrant = { email: string; accessToken: string };

const SCRIPT_SRC = "https://accounts.google.com/gsi/client";
const GOOGLE_CLIENT_ID_PATTERN = /^\d+-[a-z0-9-]+\.apps\.googleusercontent\.com$/;

export const googleClientId = () => (process.env.NEXT_PUBLIC_GOOGLE_CLIENT_ID || "").trim();

export const googleSignInAvailable = () => GOOGLE_CLIENT_ID_PATTERN.test(googleClientId());

export const googleSignInErrorMessage = (error: unknown) => {
  const detail = error instanceof Error ? error.message : String(error || "");
  const normalized = detail.toLowerCase();
  if (normalized.includes("access_denied") || normalized.includes("403") || normalized.includes("test user") || normalized.includes("testing")) {
    return "Google blocked this Luma app (403). In Google Cloud, open Google Auth Platform → Audience and add the exact Google account as a test user. To allow other accounts, publish the app and complete Google's verification for YouTube access. Then try again.";
  }
  if (normalized.includes("invalid_client")) return "Google rejected this Client ID. Create a Web application Client ID, replace it in .env, and rebuild Luma.";
  if (normalized.includes("origin") || normalized.includes("redirect")) return "Google does not recognize this Luma address. Add this exact address to Authorized JavaScript origins in Google Cloud.";
  if (normalized.includes("popup_closed") || normalized.includes("popup closed") || normalized.includes("popup")) {
    return "The Google window closed before access was granted. If it showed a 403 page, add that exact Google account in Google Cloud → Google Auth Platform → Audience → Test users; reconnecting alone cannot bypass that block.";
  }
  return detail || "Google could not connect this account.";
};

let googleScriptPromise: Promise<GoogleAccounts> | null = null;

const loadGoogleScript = () => {
  const existing = window as Window & { google?: GoogleAccounts };
  if (existing.google?.accounts?.oauth2) {
    return Promise.resolve(existing.google);
  }
  if (!googleScriptPromise) {
    googleScriptPromise = new Promise<GoogleAccounts>((resolve, reject) => {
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
    }).catch((error: unknown) => {
      googleScriptPromise = null;
      throw error;
    });
  }
  return googleScriptPromise;
};

/** Load GIS before a user clicks, so opening the consent popup stays in the click gesture. */
export const preloadGoogleSignIn = async () => {
  if (!googleSignInAvailable()) throw new Error("Google likes import is not configured: add a valid NEXT_PUBLIC_GOOGLE_CLIENT_ID to the web app.");
  await loadGoogleScript();
};

const requestGoogleAccessToken = async (scope: string, prompt: string): Promise<string> => {
  const clientId = googleClientId();
  if (!googleSignInAvailable()) throw new Error("Add a valid NEXT_PUBLIC_GOOGLE_CLIENT_ID to connect Google.");
  const existing = window as Window & { google?: GoogleAccounts };
  const google = existing.google?.accounts?.oauth2 ? existing.google : await loadGoogleScript();
  return new Promise((resolve, reject) => {
    const client = google.accounts.oauth2.initTokenClient({
      client_id: clientId,
      scope,
      callback: (response) => {
        const accessToken = response.access_token;
        if (!accessToken) {
          reject(new Error([response.error, response.error_description].filter(Boolean).join(": ") || "Google sign-in was cancelled."));
          return;
        }
        resolve(accessToken);
      },
      error_callback: (error) => reject(new Error(error.message || error.type || "Google sign-in failed.")),
    });
    client.requestAccessToken({ prompt });
  });
};

const verifyGoogleAccessToken = async (accessToken: string): Promise<GoogleProfile> => {
  const response = await fetch("/api/auth/google", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ accessToken }),
    cache: "no-store",
  });
  const result = await response.json() as { user?: { sub?: string; name?: string; email?: string; picture?: string }; profileId?: string | null; error?: string };
  if (!response.ok) throw new Error(result.error || "Google could not verify this account.");
  const profile = result.user;
  if (!profile?.sub || !profile.email) throw new Error("Google did not return a complete account profile.");
  return {
    sub: profile.sub,
    name: (profile.name || profile.email).slice(0, 60),
    email: profile.email,
    picture: profile.picture || "",
    accessToken,
    profileId: result.profileId || undefined,
  };
};

export const signInWithGoogle = async (): Promise<GoogleProfile> => {
  const accessToken = await requestGoogleAccessToken("openid email profile", "select_account");
  return verifyGoogleAccessToken(accessToken);
};

export const requestYouTubeMusicReadAccess = async (expectedEmail = ""): Promise<GoogleAccessGrant> => {
  const accessToken = await requestGoogleAccessToken(
    "openid email profile https://www.googleapis.com/auth/youtube.readonly",
    "consent select_account",
  );
  const profile = await verifyGoogleAccessToken(accessToken);
  if (expectedEmail && profile.email.toLocaleLowerCase() !== expectedEmail.trim().toLocaleLowerCase()) {
    throw new Error(`Google selected ${profile.email}, but this Luma listener is linked to ${expectedEmail}. No songs were imported.`);
  }
  return { email: profile.email, accessToken };
};
