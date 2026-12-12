// Supabase Auth "Send SMS" hook: delivers sign-in codes through Africa's Talking.
//
// Secrets (supabase secrets set ...):
//   SEND_SMS_HOOK_SECRET  the hook secret from the Supabase dashboard, "v1,whsec_..."
//   AT_USERNAME, AT_API_KEY, AT_SENDER_ID (optional, needs a registered sender name)
import { Webhook } from "npm:standardwebhooks@1.0.0";

type HookEvent = { user: { phone: string }; sms: { otp: string } };

Deno.serve(async (req) => {
  const payload = await req.text();
  const secret = Deno.env.get("SEND_SMS_HOOK_SECRET")!.replace("v1,whsec_", "");
  let event: HookEvent;
  try {
    event = new Webhook(secret).verify(payload, Object.fromEntries(req.headers)) as HookEvent;
  } catch {
    return new Response(JSON.stringify({ error: { http_code: 401, message: "Invalid signature" } }), {
      status: 401,
      headers: { "Content-Type": "application/json" },
    });
  }

  const username = Deno.env.get("AT_USERNAME")!;
  const host = username === "sandbox" ? "api.sandbox.africastalking.com" : "api.africastalking.com";
  const body = new URLSearchParams({
    username,
    to: "+" + event.user.phone.replace(/^\+/, ""),
    message: `Your AncestryTree code is ${event.sms.otp}. Do not share it with anyone.`,
  });
  const sender = Deno.env.get("AT_SENDER_ID");
  if (sender) body.set("from", sender);

  const res = await fetch(`https://${host}/version1/messaging`, {
    method: "POST",
    headers: {
      apiKey: Deno.env.get("AT_API_KEY")!,
      Accept: "application/json",
      "Content-Type": "application/x-www-form-urlencoded",
    },
    body,
  });
  if (!res.ok) {
    return new Response(
      JSON.stringify({ error: { http_code: 502, message: `SMS provider returned ${res.status}` } }),
      { status: 502, headers: { "Content-Type": "application/json" } },
    );
  }
  return new Response("{}", { headers: { "Content-Type": "application/json" } });
});
