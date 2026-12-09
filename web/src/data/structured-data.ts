// The schema.org nodes the root layout publishes: the product, or the open-source code, and the company behind it.
import {
  CUELABS_URL,
  CUESOFT_PROFILES,
  CUESOFT_URL,
  LICENSE_URL,
  REPOSITORY_URL,
  SITE_DESCRIPTION,
  SITE_NAME,
} from "@/data/seo";
import { isOpenSourceEdition } from "@/lib/edition";
import { siteUrl } from "@/lib/site";

const CONTEXT = "https://schema.org";

const cuesoft = { "@type": "Organization", name: "Cuesoft", url: CUESOFT_URL };

// No offers block: the page quotes no price for the app.
function commercialProduct() {
  return {
    "@context": CONTEXT,
    "@type": "SoftwareApplication",
    name: SITE_NAME,
    applicationCategory: "SocialNetworkingApplication",
    operatingSystem: "iOS, Android, Web",
    url: siteUrl(),
    description: SITE_DESCRIPTION,
    softwareHelp: "https://cuesoft.gitbook.io/apparule",
    publisher: cuesoft,
  };
}

function openSourceCode() {
  return {
    "@context": CONTEXT,
    "@type": "SoftwareSourceCode",
    name: SITE_NAME,
    description: SITE_DESCRIPTION,
    url: siteUrl(),
    codeRepository: REPOSITORY_URL,
    license: LICENSE_URL,
    author: {
      "@type": "Organization",
      name: "CueLABS™",
      url: CUELABS_URL,
      parentOrganization: cuesoft,
    },
    publisher: cuesoft,
  };
}

function organization() {
  return {
    "@context": CONTEXT,
    ...cuesoft,
    alternateName: ["Cuesoft Inc."],
    foundingDate: "2017",
    knowsAbout: [
      "Artificial intelligence",
      "Custom software development",
      "Open-source software",
    ],
    sameAs: [...CUESOFT_PROFILES],
  };
}

export function structuredData(): Record<string, unknown>[] {
  return [
    isOpenSourceEdition() ? openSourceCode() : commercialProduct(),
    organization(),
  ];
}
