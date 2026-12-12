import { Suspense } from "react";
import { redirect } from "next/navigation";
import { getUser } from "@/lib/supabase/server";

async function respond(form: FormData) {
  "use server";
  const token = String(form.get("token"));
  const { supabase } = await getUser();
  if (form.get("answer") === "decline") {
    const { error } = await supabase.rpc("decline_invite", { p_token: token });
    if (error) redirect(`/invite/${token}?error=${encodeURIComponent(error.message)}`);
    redirect(`/invite/${token}?declined=1`);
  }
  const { data: space, error } = await supabase.rpc("accept_invite", { p_token: token });
  if (error) redirect(`/invite/${token}?error=${encodeURIComponent(error.message)}`);
  redirect(`/tree/${space}`);
}

async function InvitePageContent({ params, searchParams }: PageProps<"/invite/[token]">) {
  const { token } = await params;
  const { error, declined } = await searchParams;
  const { supabase, user } = await getUser();
  const { data } = await supabase.rpc("invite_preview", { p_token: token });
  const invite = data?.[0];

  if (declined) return <p className="panel">You declined. Your name will not be shown in this tree.</p>;
  if (!invite || invite.expired) return <p className="panel">This invite is no longer valid.</p>;

  if (user) {
    const { data: consents } = await supabase.rpc("my_consents");
    if ((consents ?? []).length < 2) redirect(`/consent?next=/invite/${token}`);
  }

  return (
    <div className="mx-auto max-w-md space-y-4">
      <h1 className="text-xl font-semibold">You are invited to {invite.space_name}</h1>
      <p className="text-stone-600">
        {invite.role === "guest"
          ? "You are invited as a guest contributor. You can add relatives who have died, and the owner approves what you add."
          : `A relative added you to this family tree as ${invite.person_given_names}. Join to claim your record and decide what is shared about you.`}
      </p>
      {typeof error === "string" && <p className="error">{error}</p>}
      {user ? (
        <form action={respond} className="flex gap-2">
          <input type="hidden" name="token" value={token} />
          <button name="answer" value="accept" className="btn">Join</button>
          <button name="answer" value="decline" className="btn-secondary">No thanks</button>
        </form>
      ) : (
        <a href={`/sign-in?next=/invite/${token}`} className="btn">Sign in with the phone that got the SMS</a>
      )}
    </div>
  );
}

// Wrapping in Suspense lets the page shell render at once while the data streams in.
export default function InvitePage(props: PageProps<"/invite/[token]">) {
  return (
    <Suspense fallback={<p className="text-stone-500">Loading…</p>}>
      <InvitePageContent {...props} />
    </Suspense>
  );
}
