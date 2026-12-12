import { Suspense } from "react";
import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { getUser } from "@/lib/supabase/server";
import { TreeView, type TreeLink, type TreePerson } from "./tree-view";
import { addRelative, inviteRelative } from "./actions";

async function TreePageContent({ params, searchParams }: PageProps<"/tree/[space]">) {
  const { space } = await params;
  const sp = await searchParams;
  const { supabase, user } = await getUser();
  if (!user) redirect(`/sign-in?next=/tree/${space}`);

  const { data: spaces } = await supabase.rpc("my_spaces");
  const me = spaces?.find((s) => s.space_id === space);
  if (!me) notFound();

  const [{ data: people }, { data: links }, { data: pending }] = await Promise.all([
    supabase.rpc("tree_people", { p_space: space }),
    supabase.rpc("tree_links", { p_space: space }),
    supabase.rpc("pending_approvals", { p_space: space }),
  ]);
  const persons = (people ?? []) as TreePerson[];
  const selectedId = typeof sp.person === "string" ? sp.person : (me.person_id ?? persons[0]?.id);
  const selected = (people ?? []).find((p) => p.id === selectedId);
  const isGuest = me.role === "guest";

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">{me.name}</h1>
        <nav className="flex gap-2 text-sm">
          <Link href={`/tree/${space}/approvals`} className="btn-secondary">
            Approvals{pending && pending.length > 0 ? ` (${pending.length})` : ""}
          </Link>
          <Link href={`/tree/${space}/members`} className="btn-secondary">Members</Link>
        </nav>
      </div>

      {isGuest && (
        <p className="rounded-md bg-amber-50 px-3 py-2 text-sm text-amber-900">
          You are a guest. You see records of relatives who have died, and the names of living
          members. Everything you add is approved by the tree&apos;s owner.
        </p>
      )}
      {typeof sp.msg === "string" && (
        <p className="rounded-md bg-green-50 px-3 py-2 text-sm text-green-900">
          {sp.msg} {typeof sp.link === "string" && <code className="break-all">{sp.link}</code>}
        </p>
      )}
      {typeof sp.error === "string" && <p className="error">{sp.error}</p>}

      {selectedId && (
        <TreeView people={persons} links={(links ?? []) as TreeLink[]} mainId={selectedId} />
      )}

      {selected && (
        <section className="grid gap-4 md:grid-cols-2">
          <div className="panel space-y-1">
            <h2 className="text-lg font-semibold">
              {[selected.given_names, selected.family_name].filter(Boolean).join(" ")}
            </h2>
            <p className="text-sm text-stone-600">
              {selected.is_me ? "You" : selected.is_living
                ? selected.is_member ? "Living, a member of this tree" : "Living, has not joined"
                : "Died"}
            </p>
            {selected.birth_date && <p className="text-sm">Born {selected.birth_date}</p>}
            {selected.death_date && <p className="text-sm">Died {selected.death_date}</p>}

            {!isGuest && selected.is_living && !selected.is_member && !selected.is_me && (
              <form action={inviteRelative} className="space-y-2 pt-3">
                <input type="hidden" name="space" value={space} />
                <input type="hidden" name="person" value={selected.id} />
                <label className="label" htmlFor="phone">Invite them to claim this record</label>
                <input id="phone" name="phone" type="tel" className="field" placeholder="0712 345 678" required />
                <p className="text-xs text-stone-500">The number is used to send the SMS and is not stored.</p>
                <button className="btn-secondary">Send invite</button>
              </form>
            )}
          </div>

          {/* Keyed so the fields clear after a successful add but keep their values after an error. */}
          <form key={`${selected.id}-${sp.msg ?? ""}`} action={addRelative} className="panel space-y-3">
            <h2 className="font-semibold">Add a relative of {selected.given_names}</h2>
            <input type="hidden" name="space" value={space} />
            <input type="hidden" name="person" value={selected.id} />
            <div>
              <label className="label" htmlFor="relation">Relationship</label>
              <select id="relation" name="relation" className="field" defaultValue="parent:biological">
                <optgroup label="Parent">
                  <option value="parent:biological">Parent</option>
                  <option value="parent:adoptive">Adoptive parent</option>
                  <option value="parent:step">Step-parent</option>
                  <option value="parent:foster">Foster parent</option>
                </optgroup>
                <optgroup label="Child">
                  <option value="child:biological">Child</option>
                  <option value="child:adoptive">Adopted child</option>
                  <option value="child:step">Stepchild</option>
                  <option value="child:foster">Foster child</option>
                </optgroup>
                <optgroup label="Partner">
                  <option value="partner:married">Spouse (civil or religious marriage)</option>
                  <option value="partner:customary">Spouse (customary marriage)</option>
                  <option value="partner:partner">Partner</option>
                </optgroup>
              </select>
            </div>
            <label className="flex items-center gap-2 text-sm">
              <input type="checkbox" name="subtype_private" /> Keep the relationship type private
            </label>
            <div className="grid grid-cols-2 gap-2">
              <div>
                <label className="label" htmlFor="given_names">First names</label>
                <input id="given_names" name="given_names" className="field" required />
              </div>
              <div>
                <label className="label" htmlFor="family_name">Family name</label>
                <input id="family_name" name="family_name" className="field" />
              </div>
            </div>
            <label className="flex items-center gap-2 text-sm">
              <input type="checkbox" name="is_deceased" /> This person has died
            </label>
            <div className="grid grid-cols-2 gap-2">
              <div>
                <label className="label" htmlFor="birth_date">Born</label>
                <input id="birth_date" name="birth_date" type="date" className="field" />
              </div>
              <div>
                <label className="label" htmlFor="death_date">Died</label>
                <input id="death_date" name="death_date" type="date" className="field" />
              </div>
            </div>
            <p className="text-xs text-stone-500">
              For a living relative who has not joined, add only their name. Dates are allowed only
              for relatives who have died, and for your own children under 18.
            </p>
            <button className="btn">{isGuest ? "Send for approval" : "Add"}</button>
          </form>
        </section>
      )}
    </div>
  );
}

// Wrapping in Suspense lets the page shell render at once while the data streams in.
export default function TreePage(props: PageProps<"/tree/[space]">) {
  return (
    <Suspense fallback={<p className="text-stone-500">Loading…</p>}>
      <TreePageContent {...props} />
    </Suspense>
  );
}
