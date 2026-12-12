import { Suspense } from "react";
import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { getUser } from "@/lib/supabase/server";
import {
  eraseMyRecord, inviteGuest, leaveTree, removeMember, restoreMember, setGuestApprover, transferOwnership,
} from "../actions";

async function MembersPageContent({ params, searchParams }: PageProps<"/tree/[space]/members">) {
  const { space } = await params;
  const { error, msg } = await searchParams;
  const { supabase, user } = await getUser();
  if (!user) redirect(`/sign-in?next=/tree/${space}/members`);

  const { data: spaces } = await supabase.rpc("my_spaces");
  const me = spaces?.find((s) => s.space_id === space);
  if (!me) notFound();
  const [{ data: members }, { data: removed }] = await Promise.all([
    supabase.rpc("space_members", { p_space: space }),
    supabase.rpc("removed_members", { p_space: space }),
  ]);
  const isOwner = me.role === "owner";

  return (
    <div className="space-y-6">
      <Link href={`/tree/${space}`} className="text-sm text-green-800">← Back to the tree</Link>
      <h1 className="text-xl font-semibold">Members</h1>
      {typeof error === "string" && <p className="error">{error}</p>}
      {typeof msg === "string" && <p className="rounded-md bg-green-50 px-3 py-2 text-sm text-green-900">{msg}</p>}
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
            {me.is_admin && m.role !== "owner" && m.user_id !== user.id && (isOwner || !m.is_admin) && (
              <details className="w-full">
                <summary className="cursor-pointer text-xs text-red-800">Remove access</summary>
                <form action={removeMember} className="mt-2 flex flex-wrap gap-2">
                  <input type="hidden" name="space" value={space} />
                  <input type="hidden" name="user" value={m.user_id} />
                  <input name="reason" className="field flex-1" placeholder="Reason, kept in the audit log" required />
                  <button className="btn-secondary text-xs">Remove</button>
                </form>
                <p className="mt-1 text-xs text-stone-500">
                  They lose access at once. Their record stays in the tree.
                </p>
              </details>
            )}
            {isOwner && m.role === "member" && (
              <form action={transferOwnership}>
                <input type="hidden" name="space" value={space} />
                <input type="hidden" name="user" value={m.user_id} />
                <button className="text-xs text-stone-600 underline">Make them the owner</button>
              </form>
            )}
          </li>
        ))}
      </ul>

      {(removed ?? []).length > 0 && (
        <section className="space-y-2">
          <h2 className="font-semibold">Removed</h2>
          {(removed ?? []).map((r) => (
            <div key={r.user_id} className="panel flex items-center justify-between gap-2">
              <span>{r.display_name}</span>
              {isOwner && (
                <form action={restoreMember}>
                  <input type="hidden" name="space" value={space} />
                  <input type="hidden" name="user" value={r.user_id} />
                  <button className="btn-secondary text-xs">Restore access</button>
                </form>
              )}
            </div>
          ))}
        </section>
      )}

      <section className="panel max-w-md space-y-3">
        <h2 className="font-semibold">Your record</h2>
        {!isOwner && (
          <form action={leaveTree}>
            <input type="hidden" name="space" value={space} />
            <button className="btn-secondary">Leave this tree</button>
            <p className="mt-1 text-xs text-stone-500">Your record stays; you lose access.</p>
          </form>
        )}
        <form action={eraseMyRecord} className="space-y-2">
          <input type="hidden" name="space" value={space} />
          <p className="text-sm text-stone-600">
            Erasing wipes your name, dates and gender from every tree, ends your membership and
            deletes your sign-in account. Your place in the tree stays as &ldquo;Unnamed
            relative&rdquo; so your relatives&apos; links do not break. This cannot be undone.
            {isOwner && " As the owner, make another member the owner first."}
          </p>
          <input name="confirm" className="field" placeholder="Type ERASE to confirm" />
          <button className="btn-secondary text-red-800">Erase my record</button>
        </form>
      </section>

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
