import Link from "next/link";
import { Suspense } from "react";
import { redirect } from "next/navigation";
import { getUser } from "@/lib/supabase/server";
import { reattach } from "../actions";
import { PersonSelect, RelationSelect, personName } from "../relation-select";

async function DetachedPageContent({ params, searchParams }: PageProps<"/tree/[space]/detached">) {
  const { space } = await params;
  const { msg, error } = await searchParams;
  const { supabase, user } = await getUser();
  if (!user) redirect(`/sign-in?next=/tree/${space}/detached`);

  const [{ data: detached }, { data: people }] = await Promise.all([
    supabase.rpc("detached_people", { p_space: space }),
    supabase.rpc("tree_people", { p_space: space }),
  ]);

  return (
    <div className="space-y-4">
      <Link href={`/tree/${space}`} className="text-sm text-green-800">← Back to the tree</Link>
      <h1 className="text-xl font-semibold">Detached records</h1>
      <p className="text-stone-600">
        These records lost their last link into the tree, after a correction or an erasure. Attach
        each one to someone in the tree. The people on the new link approve it, as for any link.
      </p>
      {typeof msg === "string" && <p className="rounded-md bg-green-50 px-3 py-2 text-sm text-green-900">{msg}</p>}
      {typeof error === "string" && <p className="error">{error}</p>}
      {(detached ?? []).length === 0 && <p className="text-stone-600">Nothing is detached.</p>}
      {(detached ?? []).map((d) => (
        <form key={d.id} action={reattach} className="panel space-y-2">
          <input type="hidden" name="space" value={space} />
          <input type="hidden" name="person" value={d.id} />
          <p className="font-medium">
            {personName(d)} <span className="text-sm font-normal text-stone-500">
              ({d.is_living ? "living" : "died"})</span>
          </p>
          <div className="grid gap-2 md:grid-cols-2">
            <div>
              <label className="label" htmlFor={`rel-${d.id}`}>is the</label>
              <RelationSelect id={`rel-${d.id}`} name="relation" />
            </div>
            <div>
              <label className="label" htmlFor={`anc-${d.id}`}>of</label>
              <PersonSelect id={`anc-${d.id}`} name="anchor" people={people ?? []} />
            </div>
          </div>
          <button className="btn-secondary">Reattach</button>
        </form>
      ))}
    </div>
  );
}

export default function DetachedPage(props: PageProps<"/tree/[space]/detached">) {
  return (
    <Suspense fallback={<p className="text-stone-500">Loading…</p>}>
      <DetachedPageContent {...props} />
    </Suspense>
  );
}
