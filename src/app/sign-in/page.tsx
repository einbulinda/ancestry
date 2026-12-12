import { Suspense } from "react";
import { SignInForm } from "./sign-in-form";

async function SignInPageContent({ searchParams }: PageProps<"/sign-in">) {
  const { next } = await searchParams;
  return (
    <div className="mx-auto max-w-sm space-y-4 py-6">
      <h1 className="text-xl font-semibold">Sign in</h1>
      <SignInForm next={typeof next === "string" ? next : "/"} />
    </div>
  );
}

// Wrapping in Suspense lets the page shell render at once while the data streams in.
export default function SignInPage(props: PageProps<"/sign-in">) {
  return (
    <Suspense fallback={<p className="text-stone-500">Loading…</p>}>
      <SignInPageContent {...props} />
    </Suspense>
  );
}
