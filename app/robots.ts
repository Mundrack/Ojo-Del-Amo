import type { MetadataRoute } from "next";
import { buildRobots } from "@/lib/seo";

/** /robots.txt (H02, docs/21): todo lo público se rastrea y se declara el sitemap. */
export default function robots(): MetadataRoute.Robots {
  return buildRobots();
}
