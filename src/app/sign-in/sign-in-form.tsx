"use client";

import { useActionState } from "react";
import { sendCode, verifyCode, type SignInState } from "./actions";

export function SignInForm({ next }: { next: string }) {
  const [phoneState, phoneAction, sending] = useActionState<SignInState, FormData>(sendCode, {
    step: "phone",
  });
  const [codeState, codeAction, verifying] = useActionState<SignInState, FormData>(verifyCode, {
    step: "code",
  });

  if (phoneState.step === "phone") {
    return (
      <form action={phoneAction} className="space-y-3">
        <label className="label" htmlFor="phone">
          Phone number
        </label>
        <input id="phone" name="phone" type="tel" inputMode="tel" autoComplete="tel"
          placeholder="0712 345 678" className="field" required />
        {phoneState.error && <p className="error">{phoneState.error}</p>}
        <button className="btn w-full" disabled={sending}>
          {sending ? "Sending…" : "Send me a code"}
        </button>
      </form>
    );
  }

  const state = codeState.phone ? codeState : phoneState;
  return (
    <form action={codeAction} className="space-y-3">
      <input type="hidden" name="next" value={next} />
      <input type="hidden" name="phone" value={state.phone ?? ""} />
      <p className="text-sm text-stone-600">We sent a 6-digit code to {state.phone}.</p>
      <label className="label" htmlFor="code">
        Code
      </label>
      <input id="code" name="code" inputMode="numeric" autoComplete="one-time-code"
        maxLength={6} className="field tracking-widest" required />
      {codeState.error && <p className="error">{codeState.error}</p>}
      <button className="btn w-full" disabled={verifying}>
        {verifying ? "Checking…" : "Sign in"}
      </button>
    </form>
  );
}
