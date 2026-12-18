// Console des licences ALOA PDF, installée sur un serveur Windows d'ALOA (aloa-console-licences.exe).
// Sert la page (index.html) et relaie ses demandes à Supabase avec la clé secrète, qui ne quitte pas ce serveur.
// Ne répond qu'aux adresses du réseau local, et demande un identifiant et un mot de passe.
//
// Réglages : C:\ProgramData\ALOA\Console licences\config.json (écrit par installer.ps1), ou variables d'environnement :
//   { "supabase_url": "https://<projet>.supabase.co", "supabase_secret_key": "sb_secret_…",
//     "utilisateur": "aloa", "mot_de_passe": "…", "port": 8085 }
"use strict";
const http = require("node:http");
const fs = require("node:fs");
const path = require("node:path");
const { timingSafeEqual, createHash } = require("node:crypto");
const { BlockList, isIP } = require("node:net");

const DOSSIER = process.env.ALOA_CONSOLE_DOSSIER
  || path.join(process.env.ProgramData || process.env.PROGRAMDATA || "C:\\ProgramData", "ALOA", "Console licences");
const JOURNAL = path.join(DOSSIER, "console.log");
function noter(...m) {
  const ligne = `${new Date().toISOString()} ${m.join(" ")}`;
  console.log(ligne);
  try {
    if (fs.existsSync(JOURNAL) && fs.statSync(JOURNAL).size > 5e6) fs.renameSync(JOURNAL, JOURNAL + ".1");
    fs.appendFileSync(JOURNAL, ligne + "\r\n");
  } catch { /* dossier absent : journal à l'écran seulement */ }
}

let fichier = {};
try { fichier = JSON.parse(fs.readFileSync(path.join(DOSSIER, "config.json"), "utf8").replace(/^\uFEFF/, "")); }
catch (e) { if (e.code !== "ENOENT") { noter("config.json illisible :", e.message); process.exit(1); } }
const reglage = (cle, env, defaut) => {
  const v = process.env[env] ?? fichier[cle] ?? defaut;
  if (v === undefined || v === "") { noter(`Réglage manquant : ${cle} (config.json) ou ${env}.`); process.exit(1); }
  return String(v);
};
const SUPABASE_URL = reglage("supabase_url", "SUPABASE_URL", "https://jueydqsdhcjofoclrjjw.supabase.co").replace(/\/+$/, "");
const CLE = reglage("supabase_secret_key", "SUPABASE_SECRET_KEY");
const UTILISATEUR = reglage("utilisateur", "CONSOLE_UTILISATEUR", "aloa");
const MOT_DE_PASSE = reglage("mot_de_passe", "CONSOLE_MOT_DE_PASSE");
const PORT = Number(reglage("port", "PORT", 8085));

function page() {
  try { const sea = require("node:sea"); if (sea.isSea()) return Buffer.from(sea.getAsset("index.html")); } catch { /* lancé avec node */ }
  return fs.readFileSync(path.join(__dirname, "index.html"));
}
const PAGE = page();

// Réseaux locaux : RFC 1918, boucle locale, liens locaux, IPv6 locales.
const locaux = new BlockList();
for (const [a, n] of [["10.0.0.0", 8], ["172.16.0.0", 12], ["192.168.0.0", 16], ["127.0.0.0", 8], ["169.254.0.0", 16]]) locaux.addSubnet(a, n, "ipv4");
for (const [a, n] of [["::1", 128], ["fc00::", 7], ["fe80::", 10]]) locaux.addSubnet(a, n, "ipv6");
const estLocale = (ip) => {
  ip = (ip || "").trim().replace(/^::ffff:(?=\d+\.)/, "").replace(/%.*$/, "");
  const t = isIP(ip);
  return t !== 0 && locaux.check(ip, t === 4 ? "ipv4" : "ipv6");
};
// Derrière un proxy du réseau local (IIS…), l'adresse du navigateur est dans X-Forwarded-For : toutes doivent être locales.
const toutesLocales = (req) =>
  estLocale(req.socket.remoteAddress) && (req.headers["x-forwarded-for"] || "").split(",").filter((x) => x.trim()).every(estLocale);

const empreinte = (t) => createHash("sha256").update(t).digest();
const ATTENDU = empreinte(`${UTILISATEUR}:${MOT_DE_PASSE}`);
const autorise = (req) => {
  const m = /^Basic\s+(.+)$/i.exec(req.headers.authorization || "");
  return !!m && timingSafeEqual(empreinte(Buffer.from(m[1], "base64").toString("utf8")), ATTENDU);
};

const ENTETES = { "X-Content-Type-Options": "nosniff", "X-Frame-Options": "DENY", "Referrer-Policy": "no-referrer", "Cache-Control": "no-store" };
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

const serveur = http.createServer(async (req, res) => {
  try {
    const chemin = new URL(req.url, "http://x").pathname;
    if (chemin === "/sante") return repondre(res, 200, { ok: true });
    if (!toutesLocales(req)) { noter("refusé (hors réseau local)", req.socket.remoteAddress); return repondre(res, 403, { message: "Console accessible uniquement depuis le réseau local d'ALOA." }); }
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
      catch (e) { noter("erreur", action.action, e.message); return repondre(res, e.statut || 502, { message: e.message }); }
    }
    return repondre(res, 404, { message: "Introuvable." });
  } catch (e) {
    noter("erreur", e && e.stack || e);
    if (!res.headersSent) repondre(res, 500, { message: "Erreur du serveur de la console." });
  }
});
serveur.on("error", (e) => { noter("Impossible d'écouter sur le port", PORT, ":", e.message); process.exit(1); });
serveur.listen(PORT, () => noter(`Console des licences ALOA PDF démarrée sur le port ${PORT}`));
