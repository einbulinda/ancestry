import { Suspense } from "react";
import { redirect } from "next/navigation";
import { getUser } from "@/lib/supabase/server";
import { GenderSelect } from "@/app/tree/[space]/relation-select";

async function createTree(form: FormData) {
  "use server";
  const { supabase } = await getUser();
  const birth = String(form.get("birth_date") ?? "");
  const { data, error } = await supabase.rpc("create_family_space", {
    p_name: String(form.get("name") ?? "").trim(),
    p_given_names: String(form.get("given_names") ?? "").trim(),
    p_family_name: String(form.get("family_name") ?? "").trim() || undefined,
    p_birth_date: birth || undefined,
  });
  if (error) redirect(`/start?error=${encodeURIComponent(error.message)}`);
  const gender = String(form.get("gender") ?? "");
  if (gender) {
    const { data: spaces } = await supabase.rpc("my_spaces");
    const me = spaces?.find((s) => s.space_id === data);
    if (me?.person_id) {
      await supabase.rpc("propose_person_update", { p_space: data, p_person: me.person_id, p_changes: { gender } });
    }
  }
  redirect(`/tree/${data}`);
}

async function StartPageContent({ searchParams }: PageProps<"/start">) {
  const { user } = await getUser();
  if (!user) redirect("/sign-in?next=/start");
  const { error } = await searchParams;

  return (
    <form action={createTree} className="mx-auto max-w-md space-y-4">
      <h1 className="text-xl font-semibold">Start your family tree</h1>
      <p className="text-stone-600">
        You start the tree with yourself. Then add parents and grandparents, and invite relatives
        to add what they know.
      </p>
      <div>
        <label className="label" htmlFor="name">Tree name</label>
        <input id="name" name="name" className="field" placeholder="The Wafula family" required />
      </div>
      <div>
        <label className="label" htmlFor="given_names">Your first names</label>
        <input id="given_names" name="given_names" className="field" required />
      </div>
      <div>
        <label className="label" htmlFor="family_name">Your family name</label>
        <input id="family_name" name="family_name" className="field" />
      </div>
      <div>
        <label className="label" htmlFor="birth_date">Your date of birth (only you will see it)</label>
        <input id="birth_date" name="birth_date" type="date" className="field" />
      </div>
      <div>
        <label className="label" htmlFor="gender">Your gender (optional)</label>
        <GenderSelect id="gender" name="gender" />
        <p className="mt-1 text-xs text-stone-500">Shows you as father or mother rather than parent.</p>
      </div>
      {typeof error === "string" && <p className="error">{error}</p>}
      <button className="btn w-full">Create tree</button>
    </form>
  );
}

// Wrapping in Suspense lets the page shell render at once while the data streams in.
export default function StartPage(props: PageProps<"/start">) {
  return (
    <Suspense fallback={<p className="text-stone-500">Loading…</p>}>
      <StartPageContent {...props} />
    </Suspense>
  );
}
