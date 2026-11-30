// نظام الشركة — إعدادات النشرة دي (Tuya Suez).
// The ONLY code file that differs between deployments of this system (AIX, Tuya Suez, …):
// which Supabase project it talks to, the company, the branding and the quotation PDF template.
// Also per deployment (static files a config cannot drive): manifest.webmanifest, icon-192.png, icon-512.png.
// No secrets here: the key below is the public (publishable) key, the same one site/tuya-suez/crm.html uses.
self.SYS_CONFIG = {
  supabaseUrl: "https://snrsfpprlynixotjipmo.supabase.co",
  supabaseKey: "sb_publishable_Q9zcnd6bo1cM4VDRysyjbA_XBr6lhds",

  company: { id: "tuya-suez", name: "Tuya Suez" },
  // Sent with database requests only. This project is shared with Jaguar: the owner works in both companies and
  // the header tells the database he is in Tuya Suez here (migration 106). It changes nothing for anybody else.
  requestHeaders: { "x-company": "tuya-suez" },
  signupApp: "tuya-suez-system",        // saved on new accounts, so the admin screen only lists this system's sign-ups
  pushFn: "/api/sys-push",              // Cloudflare Pages Function (functions/api/sys-push.js)
  storagePrefix: "tuyasuez",            // prefix of this app's localStorage keys
  buckets: { photos: "install-photos", products: "ts-product-images" },

  brand: {
    title: "نظام Tuya Suez",
    logo: "../logo.png",                // header + login
    logoRadius: "8px",
    themeColor: "#000000",
    // CSS variables of the app (index.html :root). The names are historical: --lime is simply the accent colour.
    css: { "--lime": "#F25802", "--lime-dark": "#c24600", "--lime-soft": "#FEF5E7", "--lime-soft-line": "#f6d3b8" }
  },

  crm: {
    // leads.status values this database accepts (check constraint of the shared leads table)
    leadStatuses: [["new", "جديد"], ["contacted", "اتكلمنا"], ["site_visit", "زيارة موقع"],
                   ["quotation_sent", "عرض سعر اتبعت"], ["negotiation", "تفاوض"], ["won", "اتقفل ✓"], ["lost", "خسرناه"]],
    discounts: [0, 10, 20, 30, 40],
    discountApprovalAbove: 30         // % — an overall discount above this needs approval (must match the SQL script)
  },

  // Quotation PDF — the Tuya Suez template of site/tuya-suez/crm.html
  quote: {
    lang: "ar",                         // "ar" | "en"
    logo: "../logo.png",
    productImages: false,
    company: { tagline: "Tuya Suez | Smart living starts here", email: "tuyasuez@gmail.com", phone: "+20 15 57777587",
               address: ["Suez", "Egypt"], addressAr: ["السويس", "مصر"], contact: "Tuya Suez" },
    defaultTerms: ["The quoted price includes installation and configuration fees.", "Brands : Tuya",
      "Payment Terms : 50% DP , 40% on Delivery - 10% After Installation And Configuration",
      "Delivery : 1-2 weeks from PO & DP", "Warranty : 1 Year", "Thank you for your business!"],
    css: { "--pdf-accent": "#e05200", "--pdf-title": "#e05200", "--pdf-label": "#e05200", "--pdf-band": "#fef5e7",
           "--pdf-info": "#fdf1e2", "--pdf-room": "#fef8f0", "--pdf-logo-h": "84px", "--pdf-logo-radius": "12px" }
  }
};

// branding on the page (not in the service worker, which loads this file too)
if (self.document) {
  const C = self.SYS_CONFIG, root = document.documentElement;
  for (const [k, v] of Object.entries({ ...C.brand.css, ...C.quote.css, "--logo-radius": C.brand.logoRadius || "0" })) root.style.setProperty(k, v);
  document.title = C.brand.title;
  document.addEventListener("DOMContentLoaded", () => {
    document.querySelectorAll("[data-brand-logo]").forEach(i => { i.src = C.brand.logo; i.alt = C.company.name; });
    document.querySelectorAll("[data-brand-name]").forEach(e => { e.textContent = C.company.name; });
    document.querySelector('meta[name="theme-color"]')?.setAttribute("content", C.brand.themeColor);
  });
}
