// Console des licences ALOA PDF, installée sur le serveur d'ALOA.
// Sert la page (index.html) et relaie ses demandes à Supabase avec la clé secrète, qui ne quitte pas ce serveur.
// Ne répond qu'aux adresses du réseau local, et demande un identifiant et un mot de passe.
//
// Variables d'environnement :
//   SUPABASE_URL           https://<projet>.supabase.co                       (obligatoire)
//   SUPABASE_SECRET_KEY    clé secrète du projet (sb_secret_…)                (obligatoire)
//   CONSOLE_MOT_DE_PASSE   mot de passe de la console                         (obligatoire)
//   CONSOLE_UTILISATEUR    identifiant de la console                          (défaut : aloa)
//   PORT                   port d'écoute dans le conteneur                    (défaut : 8080)
import { createServer } from "node:http";
import { readFileSync } from "node:fs";
import { timingSafeEqual, createHash } from "node:crypto";
import { BlockList, isIP } from "node:net";

const env = (n, defaut) => {
  const v = process.env[n] ?? defaut;
  if (v === undefined || v === "") { console.error(`Variable ${n} manquante.`); process.exit(1); }
  return v;
};
const SUPABASE_URL = env("SUPABASE_URL").replace(/\/+$/, "");
const CLE = env("SUPABASE_SECRET_KEY");
const UTILISATEUR = env("CONSOLE_UTILISATEUR", "aloa");
const MOT_DE_PASSE = env("CONSOLE_MOT_DE_PASSE");
const PORT = Number(env("PORT", "8080"));
const PAGE = readFileSync(new URL("./index.html", import.meta.url));

// Réseaux locaux : RFC 1918, boucle locale, IPv6 locales.
const locaux = new BlockList();
for (const [a, n] of [["10.0.0.0", 8], ["172.16.0.0", 12], ["192.168.0.0", 16], ["127.0.0.0", 8], ["169.254.0.0", 16]]) locaux.addSubnet(a, n, "ipv4");
for (const [a, n] of [["::1", 128], ["fc00::", 7], ["fe80::", 10]]) locaux.addSubnet(a, n, "ipv6");
const estLocale = (ip) => {
  ip = (ip || "").trim().replace(/^::ffff:(?=\d+\.)/, "");
  const t = isIP(ip);
  return t !== 0 && locaux.check(ip, t === 4 ? "ipv4" : "ipv6");
};
// Derrière Caddy (lui-même sur le réseau local), l'adresse du navigateur est dans X-Forwarded-For : toutes doivent être locales.
const toutesLocales = (req) =>
  estLocale(req.socket.remoteAddress) && (req.headers["x-forwarded-for"] || "").split(",").filter((x) => x.trim()).every(estLocale);

const empreinte = (t) => createHash("sha256").update(t).digest();
const ATTENDU = empreinte(`${UTILISATEUR}:${MOT_DE_PASSE}`);
const autorise = (req) => {
  const m = /^Basic\s+(.+)$/i.exec(req.headers.authorization || "");
  return !!m && timingSafeEqual(empreinte(Buffer.from(m[1], "base64").toString("utf8")), ATTENDU);
};

const ENTETES = {
  "X-Content-Type-Options": "nosniff",
  "X-Frame-Options": "DENY",
  "Referrer-Policy": "no-referrer",
  "Cache-Control": "no-store",
};
const repondre = (res, statut, corps, type = "application/json; charset=utf-8") => {
  res.writeHead(statut, { ...ENTETES, "Content-Type": type });
  res.end(typeof corps === "string" || Buffer.isBuffer(corps) ? corps : JSON.stringify(corps));
};

async function lireCorps(req, max = 65536) {
  let taille = 0; const morceaux = [];
  for await (const m of req) { taille += m.length; if (taille > max) throw new Error("trop gros"); morceaux.push(m); }
  return JSON.parse(Buffer.concat(morceaux).toString("utf8") || "null");
}

async function appelerBase(action) {
  const entetes = { apikey: CLE, "Content-Type": "application/json" };
  if (CLE.startsWith("eyJ")) entetes.Authorization = `Bearer ${CLE}`; // ancienne clé service_role (JWT)
  const r = await fetch(`${SUPABASE_URL}/rest/v1/rpc/aloa_console`, { method: "POST", headers: entetes, body: JSON.stringify({ p: action }), signal: AbortSignal.timeout(20000) });
  const corps = await r.json().catch(() => null);
  if (!r.ok) {
    const e = new Error((corps && (corps.message || corps.hint)) || `Supabase a répondu ${r.status}`);
    e.statut = r.status >= 500 || r.status === 401 || r.status === 403 ? 502 : 400;
    throw e;
  }
  return corps;
}

createServer(async (req, res) => {
  try {
    const chemin = new URL(req.url, "http://x").pathname;
    if (chemin === "/sante") return repondre(res, 200, { ok: true });
    if (!toutesLocales(req)) return repondre(res, 403, { message: "Console accessible uniquement depuis le réseau local d'ALOA." });
    if (!autorise(req)) {
      res.writeHead(401, { ...ENTETES, "WWW-Authenticate": 'Basic realm="Licences ALOA PDF", charset="UTF-8"', "Content-Type": "text/plain; charset=utf-8" });
      return res.end("Identifiant requis.");
    }
    if (req.method === "GET" && (chemin === "/" || chemin === "/index.html")) return repondre(res, 200, PAGE, "text/html; charset=utf-8");
    if (req.method === "POST" && chemin === "/api") {
      let action;
      try { action = await lireCorps(req); } catch { return repondre(res, 400, { message: "Requête invalide." }); }
      if (!action || typeof action !== "object" || typeof action.action !== "string") return repondre(res, 400, { message: "Requête invalide." });
      try { return repondre(res, 200, await appelerBase(action)); }
      catch (e) { console.error(new Date().toISOString(), action.action, e.message); return repondre(res, e.statut || 502, { message: e.message }); }
    }
    return repondre(res, 404, { message: "Introuvable." });
  } catch (e) {
    console.error(e);
    if (!res.headersSent) repondre(res, 500, { message: "Erreur du serveur de la console." });
  }
}).listen(PORT, () => console.log(`Console des licences ALOA PDF sur le port ${PORT}`));
