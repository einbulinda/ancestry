"use server";

import { redirect } from "next/navigation";
import { revalidatePath } from "next/cache";
import { getUser } from "@/lib/supabase/server";
import { sendSms, toE164Kenya } from "@/lib/sms";
import type { Database } from "@/lib/database.types";

type Subtype = Database["public"]["Enums"]["relationship_subtype"];

function back(space: string, params: Record<string, string>) {
  const q = new URLSearchParams(params).toString();
  redirect(`/tree/${space}?${q}`);
}

export async function addRelative(form: FormData) {
  const space = String(form.get("space"));
  // The anchor: the person already in the tree that the new relative is linked to.
  const person = String(form.get("anchor"));
  const [relation, subtype] = String(form.get("relation")).split(":") as [string, Subtype];
  const deceased = form.get("is_deceased") === "on";
  const { supabase } = await getUser();

  // Siblings are not stored as links: a sibling is added as a child of the anchor's parents.
  if (relation === "sibling") {
    const { data, error } = await supabase.rpc("propose_sibling", {
      p_space: space,
      p_anchor: person,
      p_given_names: String(form.get("given_names") ?? ""),
      p_family_name: String(form.get("family_name") ?? "") || undefined,
      p_half_via_parent: (subtype as string) === "half" ? String(form.get("shared_parent") ?? "") || undefined : undefined,
      p_is_deceased: deceased,
      p_birth_date: String(form.get("birth_date") ?? "") || undefined,
      p_death_date: (deceased && String(form.get("death_date") ?? "")) || undefined,
      p_gender: (String(form.get("gender") ?? "") || undefined) as "female" | "male" | undefined,
    });
    if (error) back(space, { person, error: error.message });
    revalidatePath(`/tree/${space}`);
    const r = data?.[0];
    back(space, { person: r?.person_id ?? person, msg: r?.status === "approved" ? "Added to the tree." : "Sent for approval." });
  }

  const { data, error } = await supabase.rpc("propose_person", {
    p_space: space,
    p_link_person: person,
    p_relation: relation,
    p_subtype: subtype,
    p_given_names: String(form.get("given_names") ?? ""),
    p_family_name: String(form.get("family_name") ?? "") || undefined,
    p_is_deceased: deceased,
    p_birth_date: String(form.get("birth_date") ?? "") || undefined,
    p_death_date: (deceased && String(form.get("death_date") ?? "")) || undefined,
    p_subtype_private: form.get("subtype_private") === "on",
    p_gender: (String(form.get("gender") ?? "") || undefined) as "female" | "male" | undefined,
  });
  if (error) back(space, { person, error: error.message });

  revalidatePath(`/tree/${space}`);
  const result = data?.[0];
  back(space, {
    person: result?.person_id ?? person,
    msg: result?.status === "approved" ? "Added to the tree." : "Sent for approval.",
  });
}

async function deliverInvite(space: string, person: string | null, phoneInput: string) {
  const phone = toE164Kenya(phoneInput);
  if (!phone) back(space, { ...(person ? { person } : {}), error: "Enter a Kenyan mobile number." });
  const { supabase } = await getUser();
  const { data: token, error } = await supabase.rpc("create_invite", {
    p_space: space,
    p_phone: phone!,
    p_person: person ?? undefined,
  });
  if (error || !token) back(space, { ...(person ? { person } : {}), error: error?.message ?? "Invite failed." });

  const link = `${process.env.NEXT_PUBLIC_SITE_URL}/invite/${token}`;
  const sent = await sendSms(phone!, `You are invited to a family tree on AncestryTree: ${link}`);
  // The phone number is not stored anywhere after this point.
  if (!sent && process.env.NODE_ENV !== "production") {
    back(space, { ...(person ? { person } : {}), msg: "SMS is not set up. Development invite link:", link });
  }
  back(space, { ...(person ? { person } : {}), msg: sent ? "Invite sent by SMS." : "SMS is not set up." });
}

export async function inviteRelative(form: FormData) {
  await deliverInvite(String(form.get("space")), String(form.get("person")), String(form.get("phone")));
}

export async function inviteGuest(form: FormData) {
  await deliverInvite(String(form.get("space")), null, String(form.get("phone")));
}

export async function decide(form: FormData) {
  const space = String(form.get("space"));
  const { supabase } = await getUser();
  const { error } = await supabase.rpc("decide_proposal", {
    p_proposal: String(form.get("proposal")),
    p_decision: String(form.get("decision")),
    p_reason: String(form.get("reason") ?? "") || undefined,
  });
  revalidatePath(`/tree/${space}`);
  redirect(`/tree/${space}/approvals${error ? `?error=${encodeURIComponent(error.message)}` : ""}`);
}

export async function setGuestApprover(form: FormData) {
  const space = String(form.get("space"));
  const { supabase } = await getUser();
  const { error } = await supabase.rpc("set_guest_approver", {
    p_space: space,
    p_user: String(form.get("user")),
    p_allowed: form.get("allowed") === "true",
  });
  redirect(`/tree/${space}/members${error ? `?error=${encodeURIComponent(error.message)}` : ""}`);
}

// Correct or remove a link entered by mistake. The form says "A is the <relation> of B".
export async function correctRelationship(form: FormData) {
  const space = String(form.get("space"));
  const person = String(form.get("person"));
  const action = String(form.get("action")) === "remove" ? "remove" : "change";
  const a = String(form.get("a"));
  const b = String(form.get("b"));
  const [relation, subtype] = String(form.get("relation")).split(":") as [string, Subtype];
  const [from, to] = relation === "child" ? [b, a] : [a, b];
  const { supabase } = await getUser();

  const { data, error } = await supabase.rpc("propose_relationship_correction", {
    p_space: space,
    p_relationship: String(form.get("relationship")),
    p_action: action,
    p_reason: String(form.get("reason") ?? ""),
    ...(action === "change"
      ? {
          p_from_person: from,
          p_to_person: to,
          p_kind: relation === "partner" ? "partner_of" : "parent_of",
          p_subtype: subtype,
        }
      : {}),
  });
  if (error) back(space, { person, error: error.message });
  revalidatePath(`/tree/${space}`);
  back(space, {
    person,
    msg: data?.[0]?.status === "approved"
      ? "Relationship corrected."
      : "Correction sent for approval. The old link is paused until it is decided.",
  });
}

export async function setGender(form: FormData) {
  const space = String(form.get("space"));
  const person = String(form.get("person"));
  const gender = String(form.get("gender") ?? "");
  const { supabase } = await getUser();
  const { data, error } = await supabase.rpc("propose_person_update", {
    p_space: space,
    p_person: person,
    p_changes: { gender: gender || null },
  });
  if (error) back(space, { person, error: error.message });
  revalidatePath(`/tree/${space}`);
  back(space, { person, msg: data?.[0]?.status === "approved" ? "Gender saved." : "Sent for approval." });
}

export async function eraseRecord(form: FormData) {
  const space = String(form.get("space"));
  const person = String(form.get("person"));
  const { supabase } = await getUser();
  const { data, error } = await supabase.rpc("propose_erase_person", {
    p_space: space,
    p_person: person,
    p_reason: String(form.get("reason") ?? ""),
  });
  if (error) back(space, { person, error: error.message });
  revalidatePath(`/tree/${space}`);
  back(space, { msg: data?.[0]?.status === "approved" ? "Record erased." : "Erasure sent for approval." });
}

export async function reattach(form: FormData) {
  const space = String(form.get("space"));
  const [relation, subtype] = String(form.get("relation")).split(":") as [string, Subtype];
  const { supabase } = await getUser();
  const { data, error } = await supabase.rpc("propose_reattach", {
    p_space: space,
    p_person: String(form.get("person")),
    p_link_person: String(form.get("anchor")),
    p_relation: relation,
    p_subtype: subtype,
  });
  const q = error
    ? `error=${encodeURIComponent(error.message)}`
    : `msg=${encodeURIComponent(data?.[0]?.status === "approved" ? "Reattached." : "Sent for approval.")}`;
  revalidatePath(`/tree/${space}`);
  redirect(`/tree/${space}/detached?${q}`);
}

function toMembers(space: string, q: string) {
  redirect(`/tree/${space}/members?${q}`);
}

export async function removeMember(form: FormData) {
  const space = String(form.get("space"));
  const { supabase } = await getUser();
  const { error } = await supabase.rpc("remove_member", {
    p_space: space, p_user: String(form.get("user")), p_reason: String(form.get("reason") ?? ""),
  });
  toMembers(space, error ? `error=${encodeURIComponent(error.message)}` : "msg=Access+removed.");
}

export async function restoreMember(form: FormData) {
  const space = String(form.get("space"));
  const { supabase } = await getUser();
  const { error } = await supabase.rpc("restore_member", { p_space: space, p_user: String(form.get("user")) });
  toMembers(space, error ? `error=${encodeURIComponent(error.message)}` : "msg=Access+restored.");
}

export async function transferOwnership(form: FormData) {
  const space = String(form.get("space"));
  const { supabase } = await getUser();
  const { error } = await supabase.rpc("transfer_ownership", { p_space: space, p_user: String(form.get("user")) });
  toMembers(space, error ? `error=${encodeURIComponent(error.message)}` : "msg=The+tree+has+a+new+owner.");
}

export async function leaveTree(form: FormData) {
  const space = String(form.get("space"));
  const { supabase } = await getUser();
  const { error } = await supabase.rpc("leave_space", { p_space: space });
  if (error) toMembers(space, `error=${encodeURIComponent(error.message)}`);
  redirect("/");
}

export async function eraseMyRecord(form: FormData) {
  const space = String(form.get("space"));
  if (form.get("confirm") !== "ERASE") toMembers(space, "error=Type+ERASE+to+confirm.");
  const { supabase } = await getUser();
  const { error } = await supabase.rpc("erase_my_record");
  if (error) toMembers(space, `error=${encodeURIComponent(error.message)}`);
  await supabase.auth.signOut();
  redirect("/");
}
