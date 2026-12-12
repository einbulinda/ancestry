import { Suspense } from "react";
import Link from "next/link";
import { redirect } from "next/navigation";
import { getUser } from "@/lib/supabase/server";

async function HomeContent() {
  const { supabase, user } = await getUser();

  if (!user) {
    return (
      <div className="mx-auto max-w-md space-y-4 py-10">
        <h1 className="text-2xl font-semibold">Your family tree, kept in the family</h1>
        <p className="text-stone-600">
          Trace your ancestry with your relatives. Every addition about someone else is checked by
          the person closest to it, and living relatives decide what is shared about them.
        </p>
        <Link href="/sign-in" className="btn">
          Sign in with your phone
        </Link>
      </div>
    );
  }

  const { data: consents } = await supabase.rpc("my_consents");
  if ((consents ?? []).length < 2) redirect("/consent");

  const { data: spaces } = await supabase.rpc("my_spaces");
  if (spaces && spaces.length === 1) redirect(`/tree/${spaces[0].space_id}`);
  if (!spaces || spaces.length === 0) redirect("/start");

  return (
    <div className="space-y-3">
      <h1 className="text-xl font-semibold">Your family trees</h1>
      {spaces.map((s) => (
        <Link key={s.space_id} href={`/tree/${s.space_id}`} className="panel block hover:bg-stone-50">
          {s.name} <span className="text-sm text-stone-500">({s.role})</span>
        </Link>
      ))}
    </div>
  );
}

export default function Home() {
  return (
    <Suspense fallback={<p className="text-stone-500">Loading…</p>}>
      <HomeContent />
    </Suspense>
  );
}
