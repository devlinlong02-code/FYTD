"use server";

import { headers } from "next/headers";
import { after } from "next/server";
import { createClient } from "@/lib/supabase/server";
import { getSession } from "@/lib/dal";

function hasSupabase() {
  return !!(
    process.env.NEXT_PUBLIC_SUPABASE_URL &&
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY &&
    !process.env.NEXT_PUBLIC_SUPABASE_URL.includes("your-project-id")
  );
}

export async function trackView(outfitId: string) {
  if (!hasSupabase()) return;

  // Server actions that revalidate (saving an outfit, for example) re-render the
  // open page in the same request. That is not a new view.
  if ((await headers()).has("next-action")) return;

  const user = await getSession();
  const supabase = await createClient();

  // Runs once the response is sent, so counting a view never slows the page.
  // The session and client are created above because cookies() throws inside after().
  after(async () => {
    const { error } = await supabase.from("outfit_views").insert({
      outfit_id: outfitId,
      user_id: user?.id ?? null,
    });
    if (error) {
      console.error("[trackView] outfit_views INSERT failed:", error.message);
    }
  });
}

export async function getOutfitViews(outfitId: string): Promise<number> {
  if (!hasSupabase()) return 0;
  const supabase = await createClient();
  const { count } = await supabase
    .from("outfit_views")
    .select("*", { count: "exact", head: true })
    .eq("outfit_id", outfitId);
  return count ?? 0;
}
