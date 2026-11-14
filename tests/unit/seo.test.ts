import { describe, expect, it } from "vitest";
import {
  buildRestaurantJsonLd,
  buildRobots,
  buildSitemap,
  ogLocale,
  pageMetadata,
  privateMetadata,
  serializeJsonLd,
  SHARE_IMAGE_APPROVED,
  SITEMAP_ROUTES,
} from "@/lib/seo";
import { absoluteUrl, SITE_URL, toSiteOrigin } from "@/lib/site";
import { BUSINESS, PRIVACY_VERSION } from "@/lib/legal";
import { parseBusiness } from "@/lib/business-pure";

describe("SEO: dirección del sitio (H02)", () => {
  it("es absoluta, https y sin barra final", () => {
    expect(SITE_URL).toMatch(/^https:\/\/[^/]+$/);
    expect(absoluteUrl("/menu")).toBe(`${SITE_URL}/menu`);
    expect(absoluteUrl("menu")).toBe(`${SITE_URL}/menu`);
  });
});

describe("SEO: sitemap.xml", () => {
  it("lista solo las páginas públicas, con URLs absolutas", () => {
    const urls = buildSitemap().map((e) => e.url);
    expect(urls).toEqual(SITEMAP_ROUTES.map((p) => `${SITE_URL}${p}`));
    for (const url of urls) {
      expect(url).not.toMatch(/\/admin|\/login|\/registro|\/mis-pedidos|contrasena|\?/);
      expect(url).not.toMatch(/\/pedido\/./);
    }
  });

  it("pone lastmod solo donde la fecha es real (los textos legales)", () => {
    const byPath = new Map(buildSitemap().map((e) => [e.url.replace(SITE_URL, ""), e]));
    const legalDate = new Date(`${PRIVACY_VERSION}T00:00:00-05:00`).valueOf();
    expect(byPath.get("/privacidad")?.lastModified?.valueOf()).toBe(legalDate);
    expect(byPath.get("/terminos")?.lastModified?.valueOf()).toBe(legalDate);
    for (const path of ["/", "/menu", "/pedido"]) {
      expect(byPath.get(path)?.lastModified).toBeUndefined();
    }
  });
});

describe("SEO: dominio configurado", () => {
  it("completa el https y descarta valores que romperían metadataBase", () => {
    expect(toSiteOrigin("elojodelamo.com")).toBe("https://elojodelamo.com");
    expect(toSiteOrigin(" https://ojo-del-amo.vercel.app/ ")).toBe(
      "https://ojo-del-amo.vercel.app"
    );
    expect(toSiteOrigin("http://inseguro.example")).toBeNull();
    expect(toSiteOrigin("no es un dominio")).toBeNull();
    expect(toSiteOrigin("")).toBeNull();
    expect(toSiteOrigin(undefined)).toBeNull();
  });
});

describe("SEO: robots.txt", () => {
  it("permite todo lo público, declara el sitemap y no usa Disallow", () => {
    const robots = buildRobots();
    expect(robots.sitemap).toBe(`${SITE_URL}/sitemap.xml`);
    const rules = Array.isArray(robots.rules) ? robots.rules : [robots.rules];
    expect(rules).toEqual([{ userAgent: "*", allow: "/" }]);
  });
});

describe("SEO: metadata por página", () => {
  it("una página pública lleva canonical sin parámetros, Open Graph e imagen", () => {
    const meta = pageMetadata({
      title: "Menú | El Ojo del Amo",
      description: "Carta",
      path: "/pedido",
      locale: "es",
      imageAlt: "El Ojo del Amo",
    });
    expect(meta.alternates?.canonical).toBe("/pedido");
    expect(meta.openGraph).toMatchObject({
      url: "/pedido",
      locale: "es_EC",
      siteName: BUSINESS.name,
    });
    expect(JSON.stringify(meta.openGraph)).toContain("/og-default.jpg");
    expect(meta.twitter).toMatchObject({ card: "summary_large_image" });
  });

  it("las páginas privadas quedan fuera de Google", () => {
    expect(privateMetadata("Mis pedidos").robots).toEqual({ index: false, follow: true });
    expect(privateMetadata("Seguimiento", { follow: false }).robots).toEqual({
      index: false,
      follow: false,
    });
  });

  it("el idioma de Open Graph sigue al idioma servido y cae al español", () => {
    expect(ogLocale("es")).toBe("es_EC");
    expect(ogLocale("en")).toBe("en_US");
    expect(ogLocale("fr")).toBe("fr_FR");
    expect(ogLocale("zh")).toBe("zh_CN");
    expect(ogLocale("ru")).toBe("es_EC");
  });
});

describe("SEO: datos estructurados del restaurante", () => {
  // Lo que da la base (H07); el respaldo mínimo tiene su propia prueba (DR43).
  const socials = {
    facebook: "https://facebook.com/x",
    instagram: "https://instagram.com/x",
  };
  const business = parseBusiness({
    trade_name: BUSINESS.name,
    address: {
      line1: "Calle de prueba 1",
      city: "Quito",
      country: "Ecuador",
      country_code: "EC",
    },
    phones: ["0991234567"],
    socials,
    hours_confirmed: false,
  });
  const data = buildRestaurantJsonLd({
    description: "Cordero",
    cuisines: ["Cordero"],
    business,
  });

  it("es un Restaurant con dirección, menú y redes, sin inventar datos", () => {
    expect(data["@type"]).toBe("Restaurant");
    expect(data.url).toBe(`${SITE_URL}/`);
    expect(data.hasMenu).toBe(`${SITE_URL}/menu`);
    expect(data.telephone).toBe("0991234567");
    expect(data.address).toMatchObject({
      streetAddress: "Calle de prueba 1",
      addressLocality: "Quito",
      addressCountry: "EC",
    });
    expect(data.sameAs).toEqual(Object.values(socials));
    // Lo que el dueño no ha confirmado no se publica.
    for (const key of [
      "geo",
      "priceRange",
      "aggregateRating",
      "review",
      "logo",
      "email",
    ]) {
      expect(data).not.toHaveProperty(key);
    }
    // El horario solo se publica confirmado, y la razón social solo si existe.
    expect(data).not.toHaveProperty("openingHoursSpecification");
    expect("image" in data).toBe(SHARE_IMAGE_APPROVED);
    expect(data).not.toHaveProperty("legalName");
  });

  it("si la base no responde, solo el nombre: sin dirección, teléfono, redes ni horario (DR43)", () => {
    const minimal = buildRestaurantJsonLd({
      description: "Cordero",
      cuisines: ["Cordero"],
    });
    expect(minimal.name).toBe(BUSINESS.name);
    for (const key of [
      "address",
      "telephone",
      "sameAs",
      "openingHoursSpecification",
      "legalName",
    ]) {
      expect(minimal).not.toHaveProperty(key);
    }
  });

  it("se serializa sin poder cerrar la etiqueta <script>", () => {
    const json = serializeJsonLd({ name: "</script><script>alert(1)</script>" });
    expect(json).not.toContain("<");
    expect(JSON.parse(json).name).toBe("</script><script>alert(1)</script>");
  });
});
