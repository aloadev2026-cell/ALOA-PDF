// ALOA PDF : activation et contrôle des licences, et lien de mise à jour pour les licences valides.
// POST {action: "activer"|"controler", cle, poste, nom, systeme, version}
//   -> {ok: true, jeton, maj?} | {ok: false, code, message}
// GET  -> {cle_publique} (clé Ed25519 publique, à mettre dans aloa/serveur.json)
// Le jeton est « base64url(JSON) . base64url(signature Ed25519 de la partie avant le point) ».
import postgres from "npm:postgres@3.4.5";

const sql = postgres(Deno.env.get("SUPABASE_DB_URL")!, { prepare: false, max: 2, idle_timeout: 20 });
const URL_PROJET = Deno.env.get("SUPABASE_URL")!;
const CLE_SERVICE = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const b64url = (b: Uint8Array) => btoa(String.fromCharCode(...b)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const utf8 = (s: string) => new TextEncoder().encode(s);

let cles: Promise<{ privee: CryptoKey; publique: string }> | null = null;
function chargerCles() {
  cles ??= (async () => {
    const [{ graine }] = await sql`select aloa.graine() as graine`;
    const seed = Uint8Array.from(atob(graine), (c) => c.charCodeAt(0));
    if (seed.length !== 32) throw new Error("graine invalide");
    const pkcs8 = new Uint8Array([0x30, 0x2e, 0x02, 0x01, 0x00, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70, 0x04, 0x22, 0x04, 0x20, ...seed]);
    const privee = await crypto.subtle.importKey("pkcs8", pkcs8, { name: "Ed25519" }, true, ["sign"]);
    const jwk = await crypto.subtle.exportKey("jwk", privee);
    // jwk.x : la clé publique en base64url ; l'application l'attend en base64 standard.
    const publique = btoa(atob(jwk.x!.replace(/-/g, "+").replace(/_/g, "/")));
    return { privee, publique };
  })().catch((e) => { cles = null; throw e; });
  return cles;
}

async function signer(texte: string) {
  const { privee } = await chargerCles();
  return b64url(new Uint8Array(await crypto.subtle.sign({ name: "Ed25519" }, privee, utf8(texte))));
}

async function lienTelechargement(fichier: string) {
  // Installeur publié sur GitHub (dépôt public) : lien direct, l'intégrité est garantie par le SHA-256 signé.
  if (/^https:\/\//.test(fichier)) return fichier;
  const r = await fetch(`${URL_PROJET}/storage/v1/object/sign/versions/${fichier.split("/").map(encodeURIComponent).join("/")}`, {
    method: "POST",
    headers: { Authorization: `Bearer ${CLE_SERVICE}`, apikey: CLE_SERVICE, "Content-Type": "application/json" },
    body: JSON.stringify({ expiresIn: 3600 }),
  });
  if (!r.ok) throw new Error(`stockage ${r.status}`);
  const { signedURL } = await r.json();
  return `${URL_PROJET}/storage/v1${signedURL}`;
}

const json = (corps: unknown, statut = 200) =>
  new Response(JSON.stringify(corps), { status: statut, headers: { "Content-Type": "application/json; charset=utf-8" } });

const texte = (v: unknown, max: number) => (typeof v === "string" ? v.slice(0, max) : null);

Deno.serve(async (req) => {
  try {
    if (req.method === "GET") return json({ cle_publique: (await chargerCles()).publique });
    if (req.method !== "POST") return json({ ok: false, code: "methode", message: "Méthode non prise en charge." }, 405);
    let c: Record<string, unknown>;
    try { c = await req.json(); } catch { return json({ ok: false, code: "requete", message: "Requête invalide." }, 400); }
    const ip = (req.headers.get("x-forwarded-for") ?? "").split(",")[0].trim().slice(0, 64) || null;
    const [{ r }] = await sql`select aloa.controle(${texte(c.action, 20)}, ${texte(c.cle, 64)}, ${texte(c.poste, 64)},
      ${texte(c.nom, 120)}, ${texte(c.systeme, 120)}, ${texte(c.version, 32)}, ${ip}) as r`;
    if (!r.ok) return json(r);
    const charge = b64url(utf8(JSON.stringify(r.jeton)));
    const reponse: Record<string, unknown> = { ok: true, jeton: `${charge}.${await signer(charge)}` };
    if (r.maj) {
      try {
        reponse.maj = {
          version: r.maj.version, sha256: r.maj.sha256, taille: r.maj.taille, notes: r.maj.notes,
          url: await lienTelechargement(r.maj.fichier),
          signature: await signer(`aloa-pdf-maj:${r.maj.version}:${r.maj.sha256}`),
        };
      } catch (e) { console.error("maj", e); }
    }
    return json(reponse);
  } catch (e) {
    console.error(e);
    return json({ ok: false, code: "serveur", message: "Le serveur de licences ne répond pas correctement. Réessayez plus tard." }, 503);
  }
});
