"use client";

import { useEffect, useRef } from "react";
import { useRouter } from "next/navigation";
import * as f3 from "family-chart";
import "family-chart/styles/family-chart.css";

export type TreePerson = {
  id: string;
  given_names: string;
  family_name: string | null;
  is_living: boolean;
  is_member: boolean;
  is_me: boolean;
  gender: "female" | "male" | null;
};
export type TreeLink = {
  from_person_id: string;
  to_person_id: string;
  kind: "parent_of" | "partner_of";
};

// family-chart colours cards and orders parents by gender. Gender is optional in AncestryTree, so a
// person without one gets a neutral card (see globals.css).
function toChartData(people: TreePerson[], links: TreeLink[]): f3.Data {
  const byId = new Map<string, f3.Datum>(
    people.map((p) => [
      p.id,
      {
        id: p.id,
        data: {
          gender: (p.gender === "female" ? "F" : p.gender === "male" ? "M" : "U") as "M" | "F",
          name: [p.given_names, p.family_name].filter(Boolean).join(" "),
          note: p.is_me ? "You" : p.is_living ? (p.is_member ? "Member" : "Living") : "",
        },
        rels: { parents: [], spouses: [], children: [] },
      },
    ]),
  );
  for (const l of links) {
    const from = byId.get(l.from_person_id);
    const to = byId.get(l.to_person_id);
    if (!from || !to) continue;
    if (l.kind === "parent_of") {
      from.rels.children.push(to.id);
      to.rels.parents.push(from.id);
    } else {
      from.rels.spouses.push(to.id);
      to.rels.spouses.push(from.id);
    }
  }
  return [...byId.values()];
}

export function TreeView({
  people,
  links,
  mainId,
}: {
  people: TreePerson[];
  links: TreeLink[];
  mainId: string;
}) {
  const container = useRef<HTMLDivElement>(null);
  const router = useRouter();

  useEffect(() => {
    if (!container.current) return;
    container.current.innerHTML = "";
    const chart = f3
      .createChart(container.current, toChartData(people, links))
      .setTransitionTime(300)
      .setCardXSpacing(220)
      .setCardYSpacing(120)
      .setSingleParentEmptyCard(false)
      .setShowSiblingsOfMain(true);
    chart
      .setCardHtml()
      .setCardDisplay([["name"], ["note"]])
      .setOnCardClick((_e: Event, d: { data: { id: string } }) => {
        router.push(`?person=${d.data.id}`, { scroll: false });
      });
    chart.updateMainId(mainId);
    chart.updateTree({ initial: true });
  }, [people, links, mainId, router]);

  return <div ref={container} className="f3 h-[60vh] w-full rounded-lg bg-stone-800" />;
}
