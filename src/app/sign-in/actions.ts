"use server";

import { redirect } from "next/navigation";
import { createClient } from "@/lib/supabase/server";
import { toE164Kenya } from "@/lib/sms";

export type SignInState = { step: "phone" | "code"; phone?: string; error?: string };

function safeNext(next: FormDataEntryValue | null): string {
  const value = typeof next === "string" ? next : "/";
  return value.startsWith("/") && !value.startsWith("//") ? value : "/";
}

export async function sendCode(_prev: SignInState, form: FormData): Promise<SignInState> {
  const phone = toE164Kenya(String(form.get("phone") ?? ""));
  if (!phone) return { step: "phone", error: "Enter a Kenyan mobile number, like 0712 345 678." };

  const supabase = await createClient();
  const { error } = await supabase.auth.signInWithOtp({ phone });
  if (error) return { step: "phone", error: "We could not send a code. Wait a minute and try again." };
  return { step: "code", phone };
}

export async function verifyCode(_prev: SignInState, form: FormData): Promise<SignInState> {
  const token = String(form.get("code") ?? "").replace(/\D/g, "");
  const phone = toE164Kenya(String(form.get("phone") ?? ""));
  if (!phone) return { step: "phone", error: "Enter your phone number again." };
  if (token.length !== 6) return { step: "code", phone, error: "Enter the 6-digit code." };

  const supabase = await createClient();
  const { error } = await supabase.auth.verifyOtp({ phone, token, type: "sms" });
  if (error) return { step: "code", phone, error: "That code is wrong or has expired." };
  redirect(safeNext(form.get("next")));
}
