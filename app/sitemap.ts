import type { MetadataRoute } from "next";
import { buildSitemap } from "@/lib/seo";

/** /sitemap.xml (H02, docs/21): las páginas públicas que se quieren en Google. */
export default function sitemap(): MetadataRoute.Sitemap {
  return buildSitemap();
}
