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
  const person = String(form.get("person"));
  const [relation, subtype] = String(form.get("relation")).split(":") as [string, Subtype];
  const deceased = form.get("is_deceased") === "on";
  const { supabase } = await getUser();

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
