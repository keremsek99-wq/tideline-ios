// Minimal APNs sender (token-based auth, HTTP/2 via fetch).
// Env: APNS_KEY_P8 (contents of AuthKey_XXXX.p8), APNS_KEY_ID, APNS_TEAM_ID, APNS_TOPIC (bundle id).

import { importPKCS8, SignJWT } from "npm:jose@5";

export interface ApnsConfig {
  keyP8: string;
  keyId: string;
  teamId: string;
  topic: string;
}

export function apnsConfigFromEnv(): ApnsConfig | null {
  const keyP8 = Deno.env.get("APNS_KEY_P8");
  const keyId = Deno.env.get("APNS_KEY_ID");
  const teamId = Deno.env.get("APNS_TEAM_ID");
  const topic = Deno.env.get("APNS_TOPIC") ?? "com.keremsekerci.abovewater";
  if (!keyP8 || !keyId || !teamId) return null;
  return { keyP8: keyP8.replace(/\\n/g, "\n"), keyId, teamId, topic };
}

let cached: { token: string; issuedAt: number } | null = null;

async function providerToken(cfg: ApnsConfig): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  // Apple accepts a token for up to an hour; refresh well before that.
  if (cached && now - cached.issuedAt < 40 * 60) return cached.token;
  const key = await importPKCS8(cfg.keyP8, "ES256");
  const token = await new SignJWT({}).setProtectedHeader({ alg: "ES256", kid: cfg.keyId })
    .setIssuer(cfg.teamId).setIssuedAt(now).sign(key);
  cached = { token, issuedAt: now };
  return token;
}

export interface PushResult {
  token: string;
  status: number;
  reason?: string;
}

export async function sendAlert(
  cfg: ApnsConfig,
  deviceToken: string,
  environment: "sandbox" | "production",
  alert: { title: string; body: string },
  data: Record<string, unknown> = {},
): Promise<PushResult> {
  const host = environment === "production" ? "https://api.push.apple.com" : "https://api.sandbox.push.apple.com";
  const res = await fetch(`${host}/3/device/${deviceToken}`, {
    method: "POST",
    headers: {
      authorization: `bearer ${await providerToken(cfg)}`,
      "apns-topic": cfg.topic,
      "apns-push-type": "alert",
      "apns-priority": "10",
      "content-type": "application/json",
    },
    body: JSON.stringify({ aps: { alert, sound: "default" }, ...data }),
  });
  let reason: string | undefined;
  if (!res.ok) {
    try {
      reason = (await res.json()).reason;
    } catch {
      reason = undefined;
    }
  } else {
    await res.body?.cancel();
  }
  return { token: deviceToken, status: res.status, reason };
}
