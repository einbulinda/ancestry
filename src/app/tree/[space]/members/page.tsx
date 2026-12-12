import { Suspense } from "react";
import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { getUser } from "@/lib/supabase/server";
import { inviteGuest, setGuestApprover } from "../actions";

async function MembersPageContent({ params, searchParams }: PageProps<"/tree/[space]/members">) {
  const { space } = await params;
  const { error } = await searchParams;
  const { supabase, user } = await getUser();
  if (!user) redirect(`/sign-in?next=/tree/${space}/members`);

  const { data: spaces } = await supabase.rpc("my_spaces");
  const me = spaces?.find((s) => s.space_id === space);
  if (!me) notFound();
  const { data: members } = await supabase.rpc("space_members", { p_space: space });
  const isOwner = me.role === "owner";

  return (
    <div className="space-y-6">
      <Link href={`/tree/${space}`} className="text-sm text-green-800">← Back to the tree</Link>
      <h1 className="text-xl font-semibold">Members</h1>
      {typeof error === "string" && <p className="error">{error}</p>}
      <ul className="space-y-2">
        {(members ?? []).map((m) => (
          <li key={m.user_id} className="panel flex flex-wrap items-center justify-between gap-2">
            <span>
              {m.display_name} <span className="text-sm text-stone-500">({m.role})</span>
              {m.role === "member" && m.can_approve_guests && (
                <span className="ml-2 rounded bg-green-50 px-2 py-0.5 text-xs text-green-900">
                  approves guest additions
                </span>
              )}
            </span>
            {isOwner && m.role === "member" && (
              <form action={setGuestApprover}>
                <input type="hidden" name="space" value={space} />
                <input type="hidden" name="user" value={m.user_id} />
                <input type="hidden" name="allowed" value={String(!m.can_approve_guests)} />
                <button className="btn-secondary text-xs">
                  {m.can_approve_guests ? "Remove guest approval" : "Let them approve guests"}
                </button>
              </form>
            )}
          </li>
        ))}
      </ul>

      {me.is_admin && (
        <form action={inviteGuest} className="panel max-w-md space-y-2">
          <h2 className="font-semibold">Invite a guest</h2>
          <p className="text-sm text-stone-600">
            A guest, such as a family historian, can add relatives who have died. They never see
            living relatives&apos; details, and you approve everything they add.
          </p>
          <input type="hidden" name="space" value={space} />
          <input name="phone" type="tel" className="field" placeholder="0712 345 678" required />
          <button className="btn-secondary">Send guest invite</button>
        </form>
      )}
    </div>
  );
}

// Wrapping in Suspense lets the page shell render at once while the data streams in.
export default function MembersPage(props: PageProps<"/tree/[space]/members">) {
  return (
    <Suspense fallback={<p className="text-stone-500">Loading…</p>}>
      <MembersPageContent {...props} />
    </Suspense>
  );
}
