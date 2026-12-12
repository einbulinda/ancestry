// The consent wording shown at sign-up. Change CONSENT_VERSION whenever the wording changes, so
// each stored consent records exactly what the person agreed to.
export const CONSENT_VERSION = "v2-2026-12-draft";

export const CONSENT_TEXT = {
  sensitive_family_data:
    "I agree that AncestryTree stores my name, my family relationships, my gender if I choose to " +
    "give it, and the family details I add, and shows them to members of this family tree as the " +
    "privacy rules describe. Kenyan law treats family details, marital status and sex as sensitive " +
    "personal data.",
  cross_border_transfer:
    "I agree that this data is stored on servers outside Kenya, with safeguards, while " +
    "AncestryTree is in its pilot.",
} as const;
