import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { getUser } from "@/lib/supabase/server";
import { decide } from "../actions";
import { describeLink } from "../relation-select";

type Payload = Record<string, unknown> & {
  person?: { given_names?: string; family_name?: string; is_deceased?: boolean };
  link?: { person_id?: string; relation?: string; subtype?: string };
  changes?: Record<string, unknown>;
};

async function ApprovalsPageContent({ params, searchParams }: PageProps<"/tree/[space]/approvals">) {
  const { space } = await params;
  const { error } = await searchParams;
  const { supabase, user } = await getUser();
  if (!user) redirect(`/sign-in?next=/tree/${space}/approvals`);

  const [{ data: pending }, { data: people }, { data: mine }] = await Promise.all([
    supabase.rpc("pending_approvals", { p_space: space }),
    supabase.rpc("tree_people", { p_space: space }),
    supabase.rpc("my_proposals", { p_space: space }),
  ]);
  const name = (id: unknown) => {
    const p = people?.find((x) => x.id === id);
    return p ? [p.given_names, p.family_name].filter(Boolean).join(" ") : "someone";
  };
  const describe = (kind: string, raw: unknown) => {
    const pl = raw as Payload;
    if (kind === "add_person") {
      const who = [pl.person?.given_names, pl.person?.family_name].filter(Boolean).join(" ");
      return `Add ${who}${pl.person?.is_deceased ? " (died)" : ""} as ${pl.link?.subtype} ${pl.link?.relation} of ${name(pl.link?.person_id)}`;
    }
    if (kind === "correct_relationship") {
      const o = pl.old as { from_person_id: string; to_person_id: string; kind: string; subtype: string };
      const was = describeLink(name(o.from_person_id), name(o.to_person_id), o.kind, o.subtype);
      const now = pl.action === "remove"
        ? "remove it"
        : `change it to: ${describeLink(name(pl.from_person_id), name(pl.to_person_id), String(pl.kind), String(pl.subtype))}`;
      return `Correct "${was}": ${now}. Reason: ${pl.reason}`;
    }
    if (pl.erased) return "A record that has since been erased";
    if (kind === "add_sibling") {
      const who = [pl.person?.given_names, pl.person?.family_name].filter(Boolean).join(" ");
      return `Add ${who} as a ${pl.half ? "half " : ""}sibling of ${name(pl.anchor_person_id)}`;
    }
    if (kind === "erase_person") return `Erase the record of ${name(pl.person_id)}. Reason: ${pl.reason}`;
    if (kind === "add_relationship" && pl.reattach) {
      return `Reattach: ${describeLink(name(pl.from_person_id), name(pl.to_person_id), String(pl.kind), String(pl.subtype))}`;
    }
    if (kind === "add_relationship") {
      return `Link ${name(pl.from_person_id)} as ${pl.kind === "parent_of" ? "parent" : "partner"} of ${name(pl.to_person_id)}`;
    }
    return `Change ${Object.keys(pl.changes ?? {}).join(", ").replaceAll("_", " ")} of ${name(pl.person_id)}`;
  };

  return (
    <div className="space-y-6">
      <Link href={`/tree/${space}`} className="text-sm text-green-800">← Back to the tree</Link>
      <section className="space-y-3">
        <h1 className="text-xl font-semibold">Waiting for you</h1>
        {typeof error === "string" && <p className="error">{error}</p>}
        {(pending ?? []).length === 0 && <p className="text-stone-600">Nothing needs your approval.</p>}
        {(pending ?? []).map((p) => (
          <form key={p.proposal_id} action={decide} className="panel space-y-2">
            <input type="hidden" name="space" value={space} />
            <input type="hidden" name="proposal" value={p.proposal_id} />
            <p>{describe(p.kind, p.payload)}</p>
            {p.from_guest && <p className="text-xs text-amber-800">Proposed by a guest</p>}
            <input name="reason" className="field" placeholder="Reason (optional)" />
            <div className="flex gap-2">
              <button name="decision" value="approve" className="btn">Approve</button>
              <button name="decision" value="reject" className="btn-secondary">Reject</button>
            </div>
          </form>
        ))}
      </section>
      <section className="space-y-2">
        <h2 className="font-semibold">Your proposals</h2>
        {(mine ?? []).map((p) => (
          <div key={p.proposal_id} className="panel flex justify-between gap-2 text-sm">
            <span>{describe(p.kind, p.payload)}</span>
            <span className="text-stone-500">{p.status}</span>
          </div>
        ))}
      </section>
    </div>
  );
}

// Wrapping in Suspense lets the page shell render at once while the data streams in.
export default function ApprovalsPage(props: PageProps<"/tree/[space]/approvals">) {
  return (
    <Suspense fallback={<p className="text-stone-500">Loading…</p>}>
      <ApprovalsPageContent {...props} />
    </Suspense>
  );
}
