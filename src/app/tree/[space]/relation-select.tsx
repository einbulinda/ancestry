// The relationship choices, as "relation:subtype" values. Used when adding a relative and when
// correcting a link.
export function RelationSelect({ id, name, defaultValue, withSiblings = false }: {
  id: string; name: string; defaultValue?: string; withSiblings?: boolean;
}) {
  return (
    <select id={id} name={name} className="field" defaultValue={defaultValue ?? "parent:biological"}>
      {withSiblings && (
        <optgroup label="Sibling of">
          <option value="sibling:full">Brother or sister (same parents)</option>
          <option value="sibling:half">Half-brother or half-sister (one shared parent)</option>
        </optgroup>
      )}
      <optgroup label="Parent of">
        <option value="parent:biological">Parent</option>
        <option value="parent:adoptive">Adoptive parent</option>
        <option value="parent:step">Step-parent</option>
        <option value="parent:foster">Foster parent</option>
        <option value="parent:unknown">Parent (type unknown)</option>
      </optgroup>
      <optgroup label="Child of">
        <option value="child:biological">Child</option>
        <option value="child:adoptive">Adopted child</option>
        <option value="child:step">Stepchild</option>
        <option value="child:foster">Foster child</option>
        <option value="child:unknown">Child (type unknown)</option>
      </optgroup>
      <optgroup label="Partner of">
        <option value="partner:married">Spouse (civil or religious marriage)</option>
        <option value="partner:customary">Spouse (customary marriage)</option>
        <option value="partner:civil">Civil partner</option>
        <option value="partner:partner">Partner</option>
      </optgroup>
    </select>
  );
}

export type Person = { id: string; given_names: string; family_name: string | null };

export function personName(p: Person | undefined) {
  return p ? [p.given_names, p.family_name].filter(Boolean).join(" ") : "Someone";
}

export function PersonSelect({ id, name, people, defaultValue }: {
  id: string; name: string; people: Person[]; defaultValue?: string;
}) {
  const sorted = [...people].sort((a, b) => personName(a).localeCompare(personName(b)));
  return (
    <select id={id} name={name} className="field" defaultValue={defaultValue}>
      {sorted.map((p) => (
        <option key={p.id} value={p.id}>{personName(p)}</option>
      ))}
    </select>
  );
}

const SUBTYPE_WORDS: Record<string, string> = {
  biological: "", adoptive: "adoptive ", step: "step-", foster: "foster ", unknown: "",
  married: "spouse", customary: "customary spouse", civil: "civil partner", partner: "partner",
};

// "Peter is the adoptive father of Amani", "Ruth is the spouse of Peter". The parent word follows
// the parent's gender when it is known.
export function describeLink(
  from: string, to: string, kind: string, subtype: string | null, fromGender?: string | null,
) {
  const parent = fromGender === "male" ? "father" : fromGender === "female" ? "mother" : "parent";
  if (kind === "parent_of") return `${from} is the ${SUBTYPE_WORDS[subtype ?? ""] ?? ""}${parent} of ${to}`;
  return `${from} is the ${SUBTYPE_WORDS[subtype ?? "partner"] ?? "partner"} of ${to}`;
}

export function GenderSelect({ id, name, defaultValue }: { id: string; name: string; defaultValue?: string | null }) {
  return (
    <select id={id} name={name} className="field" defaultValue={defaultValue ?? ""}>
      <option value="">Not given</option>
      <option value="female">Female</option>
      <option value="male">Male</option>
    </select>
  );
}
