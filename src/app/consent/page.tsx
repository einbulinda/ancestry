import { Suspense } from "react";
import { redirect } from "next/navigation";
import { CONSENT_TEXT, CONSENT_VERSION } from "@/lib/consent";
import { getUser } from "@/lib/supabase/server";

async function giveConsent(form: FormData) {
  "use server";
  if (form.get("sensitive_family_data") !== "on" || form.get("cross_border_transfer") !== "on") {
    redirect("/consent?missing=1");
  }
  const { supabase } = await getUser();
  for (const kind of ["sensitive_family_data", "cross_border_transfer"] as const) {
    const { error } = await supabase.rpc("give_consent", {
      p_kind: kind,
      p_wording_version: CONSENT_VERSION,
    });
    if (error) throw new Error(error.message);
  }
  const next = String(form.get("next") ?? "/");
  redirect(next.startsWith("/") && !next.startsWith("//") ? next : "/");
}

async function ConsentPageContent({ searchParams }: PageProps<"/consent">) {
  const { user } = await getUser();
  if (!user) redirect("/sign-in?next=/consent");
  const { missing, next } = await searchParams;

  return (
    <form action={giveConsent} className="mx-auto max-w-lg space-y-4">
      <h1 className="text-xl font-semibold">Before you start</h1>
      <p className="text-stone-600">
        A family tree is made of sensitive personal data under Kenya&apos;s Data Protection Act. We
        need your clear agreement to both points below.
      </p>
      <input type="hidden" name="next" value={typeof next === "string" ? next : "/"} />
      {(Object.keys(CONSENT_TEXT) as (keyof typeof CONSENT_TEXT)[]).map((kind) => (
        <label key={kind} className="card flex gap-3">
          <input type="checkbox" name={kind} className="mt-1 h-5 w-5 shrink-0" required />
          <span className="text-sm">{CONSENT_TEXT[kind]}</span>
        </label>
      ))}
      {missing && <p className="error">Both agreements are needed to continue.</p>}
      <button className="btn w-full">I agree</button>
    </form>
  );
}

// Wrapping in Suspense lets the page shell render at once while the data streams in.
export default function ConsentPage(props: PageProps<"/consent">) {
  return (
    <Suspense fallback={<p className="text-stone-500">Loading…</p>}>
      <ConsentPageContent {...props} />
    </Suspense>
  );
}
