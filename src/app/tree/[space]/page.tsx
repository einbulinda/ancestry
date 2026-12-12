import { Suspense } from "react";
import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { getUser } from "@/lib/supabase/server";
import { TreeView, type TreeLink, type TreePerson } from "./tree-view";
import { addRelative, correctRelationship, eraseRecord, inviteRelative, setGender } from "./actions";
import { GenderSelect, PersonSelect, RelationSelect, describeLink, personName } from "./relation-select";

async function TreePageContent({ params, searchParams }: PageProps<"/tree/[space]">) {
  const { space } = await params;
  const sp = await searchParams;
  const { supabase, user } = await getUser();
  if (!user) redirect(`/sign-in?next=/tree/${space}`);

  const { data: spaces } = await supabase.rpc("my_spaces");
  const me = spaces?.find((s) => s.space_id === space);
  if (!me) notFound();

  const [{ data: people }, { data: links }, { data: pending }, { data: detached }] = await Promise.all([
    supabase.rpc("tree_people", { p_space: space }),
    supabase.rpc("tree_links", { p_space: space }),
    supabase.rpc("pending_approvals", { p_space: space }),
    supabase.rpc("detached_people", { p_space: space }),
  ]);
  const persons = (people ?? []) as TreePerson[];
  const selectedId = typeof sp.person === "string" ? sp.person : (me.person_id ?? persons[0]?.id);
  const selected = (people ?? []).find((p) => p.id === selectedId);
  const isGuest = me.role === "guest";
  const allLinks = (links ?? []) as (TreeLink & { id: string; subtype: string | null; status: string })[];
  const myLinks = allLinks.filter((l) => l.from_person_id === selectedId || l.to_person_id === selectedId);
  const name = (id: string) => personName(persons.find((p) => p.id === id));
  // Siblings are derived: people who share a parent. Full siblings share every parent.
  const parentsOf = (id: string) =>
    allLinks.filter((l) => l.kind === "parent_of" && l.to_person_id === id).map((l) => l.from_person_id).sort();
  const parentsOfSelected = selectedId ? parentsOf(selectedId) : [];
  const siblings = persons
    .filter((p) => p.id !== selectedId && parentsOf(p.id).some((x) => parentsOfSelected.includes(x)))
    .map((p) => ({
      person: p,
      full: parentsOf(p.id).join() === parentsOfSelected.join(),
    }));

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">{me.name}</h1>
        <nav className="flex gap-2 text-sm">
          <Link href={`/tree/${space}/approvals`} className="btn-secondary">
            Approvals{pending && pending.length > 0 ? ` (${pending.length})` : ""}
          </Link>
          {detached && detached.length > 0 && (
            <Link href={`/tree/${space}/detached`} className="btn-secondary">
              Detached ({detached.length})
            </Link>
          )}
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
            {selected.gender && <p className="text-sm">Gender: {selected.gender}</p>}

            {(selected.is_me || selected.is_guardian || !selected.is_living) && (
              <form key={`g-${selected.id}-${sp.msg ?? ""}`} action={setGender} className="flex items-end gap-2 pt-3">
                <input type="hidden" name="space" value={space} />
                <input type="hidden" name="person" value={selected.id} />
                <div className="flex-1">
                  <label className="label" htmlFor="set-gender">Gender (optional)</label>
                  <GenderSelect id="set-gender" name="gender" defaultValue={selected.gender} />
                </div>
                <button className="btn-secondary">Save</button>
              </form>
            )}

            {selected.is_me && (
              <p className="pt-3 text-sm">
                <Link href={`/tree/${space}/members`} className="text-green-800">
                  Leave this tree or erase your record
                </Link>
              </p>
            )}

            {!selected.is_me && !selected.is_member && (
              <details className="pt-3">
                <summary className="cursor-pointer text-sm text-red-800">Erase this record</summary>
                <form action={eraseRecord} className="mt-2 space-y-2">
                  <input type="hidden" name="space" value={space} />
                  <input type="hidden" name="person" value={selected.id} />
                  <textarea name="reason" className="field" rows={2} required
                    placeholder="Why should this record be erased?" />
                  <p className="text-xs text-stone-500">
                    Erasing deletes the record and its links. Relatives linked to this person approve
                    it first. Anyone left without a link appears under Detached, ready to reattach.
                  </p>
                  <button className="btn-secondary">Ask to erase</button>
                </form>
              </details>
            )}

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
            <h2 className="font-semibold">Add a relative</h2>
            <input type="hidden" name="space" value={space} />
            <div>
              <label className="label" htmlFor="anchor">1. Who is the new relative connected to?</label>
              <PersonSelect id="anchor" name="anchor" people={persons} defaultValue={selected.id} />
            </div>
            <div>
              <label className="label" htmlFor="relation">2. The new relative is their</label>
              <RelationSelect id="relation" name="relation" withSiblings />
            </div>
            {parentsOfSelected.length > 0 && (
              <div>
                <label className="label" htmlFor="shared_parent">Shared parent (half siblings only)</label>
                <PersonSelect id="shared_parent" name="shared_parent"
                  people={persons.filter((p) => parentsOfSelected.includes(p.id))} />
              </div>
            )}
            <p className="text-xs text-stone-500">
              A sibling is added as a child of the same parents. If no parent is on record yet, an
              &ldquo;Unknown parent&rdquo; is added, to rename when you know them.
            </p>
            <label className="flex items-center gap-2 text-sm">
              <input type="checkbox" name="subtype_private" /> Keep the relationship type private
            </label>
            <p className="label pt-1">3. About the new relative</p>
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
            <div>
              <label className="label" htmlFor="gender">Gender (optional)</label>
              <GenderSelect id="gender" name="gender" />
            </div>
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
              For a living relative who has not joined, add only their name. Dates and gender are
              allowed only for relatives who have died, and for your own children under 18. Living
              relatives add their own when they join.
            </p>
            <button className="btn">{isGuest ? "Send for approval" : "Add"}</button>
          </form>

          <div className="panel space-y-3 md:col-span-2">
            <h2 className="font-semibold">Relationships of {selected.given_names}</h2>
            {siblings.length > 0 && (
              <p className="text-sm">
                <span className="font-medium">Siblings: </span>
                {siblings.map(({ person: sib, full }, i) => (
                  <span key={sib.id}>
                    {i > 0 && ", "}
                    <Link href={`?person=${sib.id}`} className="text-green-800">{personName(sib)}</Link>
                    {!full && " (half)"}
                  </span>
                ))}
              </p>
            )}
            {myLinks.length === 0 && <p className="text-sm text-stone-600">No relationships yet.</p>}
            <ul className="space-y-2">
              {myLinks.map((l) => {
                const relationValue =
                  l.kind === "partner_of" ? `partner:${l.subtype ?? "partner"}` : `parent:${l.subtype ?? "biological"}`;
                return (
                  <li key={l.id} className="rounded-md border border-stone-200 p-3">
                    <p className="text-sm">
                      {describeLink(name(l.from_person_id), name(l.to_person_id), l.kind, l.subtype,
                        persons.find((p) => p.id === l.from_person_id)?.gender)}
                      {l.status === "disputed" && (
                        <span className="ml-2 rounded bg-amber-50 px-2 py-0.5 text-xs text-amber-900">
                          paused: a correction is waiting for approval
                        </span>
                      )}
                    </p>
                    {l.status === "confirmed" && (
                      <details className="mt-2">
                        <summary className="cursor-pointer text-sm text-green-800">This is wrong</summary>
                        <form action={correctRelationship} className="mt-2 space-y-2">
                          <input type="hidden" name="space" value={space} />
                          <input type="hidden" name="person" value={selected.id} />
                          <input type="hidden" name="relationship" value={l.id} />
                          <fieldset className="flex gap-4 text-sm">
                            <label className="flex items-center gap-1">
                              <input type="radio" name="action" value="change" defaultChecked /> Correct it
                            </label>
                            <label className="flex items-center gap-1">
                              <input type="radio" name="action" value="remove" /> Remove it
                            </label>
                          </fieldset>
                          <p className="text-xs text-stone-500">If correcting, it should say:</p>
                          <div className="grid gap-2 md:grid-cols-3">
                            <PersonSelect id={`a-${l.id}`} name="a" people={persons} defaultValue={l.from_person_id} />
                            <RelationSelect id={`r-${l.id}`} name="relation" defaultValue={relationValue} />
                            <PersonSelect id={`b-${l.id}`} name="b" people={persons} defaultValue={l.to_person_id} />
                          </div>
                          <textarea name="reason" className="field" rows={2} required
                            placeholder="Why is it wrong? Relatives who approve will see this." />
                          <p className="text-xs text-stone-500">
                            The people on both links, or their stewards, approve corrections. Until
                            then a link that would move or disappear is paused.
                          </p>
                          <button className="btn-secondary">Send correction</button>
                        </form>
                      </details>
                    )}
                  </li>
                );
              })}
            </ul>
          </div>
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
