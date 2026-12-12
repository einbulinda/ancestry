import "server-only";

// Sends an SMS through Africa's Talking. Returns false when SMS is not configured, so development
// can show the invite link on screen instead.
export async function sendSms(phoneE164: string, message: string): Promise<boolean> {
  const username = process.env.AT_USERNAME;
  const apiKey = process.env.AT_API_KEY;
  if (!username || !apiKey) return false;

  const host = username === "sandbox" ? "api.sandbox.africastalking.com" : "api.africastalking.com";
  const body = new URLSearchParams({ username, to: phoneE164, message });
  if (process.env.AT_SENDER_ID) body.set("from", process.env.AT_SENDER_ID);

  const res = await fetch(`https://${host}/version1/messaging`, {
    method: "POST",
    headers: {
      apiKey,
      Accept: "application/json",
      "Content-Type": "application/x-www-form-urlencoded",
    },
    body,
  });
  if (!res.ok) throw new Error(`SMS provider returned ${res.status}`);
  return true;
}

// Kenyan mobile numbers only: 07XXXXXXXX, 01XXXXXXXX or +254XXXXXXXXX.
export function toE164Kenya(input: string): string | null {
  let digits = input.replace(/\D/g, "");
  if (/^0[17]\d{8}$/.test(digits)) digits = "254" + digits.slice(1);
  return /^254[17]\d{8}$/.test(digits) ? "+" + digits : null;
}
