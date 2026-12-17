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
import { STORE_URLS } from "@/components/landing/StoreBadge";

const CONTEXT = "https://schema.org";

const cuesoft = { "@type": "Organization", name: "Cuesoft", url: CUESOFT_URL };

// No offers block: the page quotes no price for the app. A store is named only once it has a listing URL: the Play
// listing today, the App Store when STORE_URLS.appStore is set.
function commercialProduct() {
  const stores = [
    STORE_URLS.googlePlay && { os: "Android", url: STORE_URLS.googlePlay },
    STORE_URLS.appStore && { os: "iOS", url: STORE_URLS.appStore },
  ].filter((store): store is { os: string; url: string } => Boolean(store));
  return {
    "@context": CONTEXT,
    "@type": "MobileApplication",
    name: SITE_NAME,
    applicationCategory: "SocialNetworkingApplication",
    operatingSystem: stores.map((store) => store.os).join(", "),
    url: siteUrl(),
    installUrl: stores.map((store) => store.url),
    description: SITE_DESCRIPTION,
    softwareHelp: "https://cuesoft.gitbook.io/apparule",
    publisher: cuesoft,
  };
}

// No SearchAction: the public site has no search of its own.
function website() {
  return {
    "@context": CONTEXT,
    "@type": "WebSite",
    name: SITE_NAME,
    url: siteUrl(),
    description: SITE_DESCRIPTION,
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
    website(),
    organization(),
  ];
}
