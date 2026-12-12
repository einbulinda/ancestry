import type { MetadataRoute } from "next";

export default function manifest(): MetadataRoute.Manifest {
  return {
    name: "AncestryTree",
    short_name: "AncestryTree",
    description: "Your family tree, shared only with the relatives you approve.",
    start_url: "/",
    display: "standalone",
    background_color: "#fafaf9",
    theme_color: "#14532d",
    icons: [{ src: "/icon.svg", sizes: "any", type: "image/svg+xml", purpose: "any" }],
  };
}
