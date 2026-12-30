#!/usr/bin/env node
/**
 * Gera games/catalog.json a partir dos próprios arquivos do repositório.
 *
 * O catálogo é consumido pelo hub (ESP console HUB) via raw.githubusercontent.com,
 * sem gastar cota da API do GitHub. Cada push em games/ ou docs/ roda este script
 * pela GitHub Action (.github/workflows/catalog.yml).
 *
 * Regras (espelham a normalização do hub):
 *   - toda pasta em games/ com pelo menos um .lua vira um cartucho;
 *   - game.json é opcional (título/descrição caem para README ou nome da pasta);
 *   - documentação: README.md da pasta -> docs/jogos/<id-ou-slug>.md -> ausente;
 *   - capa: cover.png -> banner.png -> preview.png -> primeira imagem da pasta;
 *   - a saída é determinística (sem data/hora), então rodar de novo sem mudanças
 *     não gera commit.
 */
import { createHash } from "node:crypto";
import { existsSync, readdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");
const GAMES_DIR = "games";
const DOCS_DIR = "docs/jogos";
const CATALOG_FILE = "games/catalog.json";
const SCHEMA_VERSION = 1;

const [OWNER = "AlexaGabriel", REPO = "Games_esp"] = (
  process.env.GITHUB_REPOSITORY || "AlexaGabriel/Games_esp"
).split("/");
const BRANCH = process.env.GITHUB_REF_NAME || "main";

const COVER_PRIORITY = ["cover.png", "banner.png", "preview.png"];
const IMAGE_EXTENSIONS = [".png", ".jpg", ".jpeg", ".webp"];

/* --------------------------------------------------------------------------
   URLs (sempre construídas aqui, nunca lidas de fora)
   -------------------------------------------------------------------------- */

function encodePath(relPath) {
  return String(relPath)
    .split("/")
    .filter(Boolean)
    .map((part) => encodeURIComponent(part))
    .join("/");
}

function rawUrl(relPath) {
  return `https://raw.githubusercontent.com/${OWNER}/${REPO}/${encodeURIComponent(BRANCH)}/${encodePath(relPath)}`;
}

function blobUrl(relPath) {
  return `https://github.com/${OWNER}/${REPO}/blob/${encodeURIComponent(BRANCH)}/${encodePath(relPath)}`;
}

function treeUrl(relPath = "") {
  const suffix = relPath ? `/${encodePath(relPath)}` : "";
  return `https://github.com/${OWNER}/${REPO}/tree/${encodeURIComponent(BRANCH)}${suffix}`;
}

/** SHA-1 no formato de blob do git (o mesmo que a API do GitHub usa). */
function gitBlobSha(buffer) {
  return createHash("sha1")
    .update(`blob ${buffer.length}\0`)
    .update(buffer)
    .digest("hex");
}

/* --------------------------------------------------------------------------
   Helpers de normalização (espelham assets/js/github.js do hub)
   -------------------------------------------------------------------------- */

function isLuaFile(file) {
  return /\.lua$/i.test(file.name);
}

function isImageFile(file) {
  return IMAGE_EXTENSIONS.some((extension) => file.name.toLowerCase().endsWith(extension));
}

function pickCover(files) {
  const images = files.filter(isImageFile);
  for (const preferredName of COVER_PRIORITY) {
    const exact = images.find((file) => file.name.toLowerCase() === preferredName);
    if (exact) return exact;
  }
  return images[0] ?? null;
}

function titleFromSlug(slug) {
  return slug
    .replace(/[-_]+/g, " ")
    .replace(/\b\w/g, (letter) => letter.toUpperCase())
    .trim();
}

function stripInlineMarkdown(text) {
  return String(text)
    .replace(/!\[([^\]]*)\]\([^)]*\)/g, "$1")
    .replace(/\[([^\]]+)\]\([^)]*\)/g, "$1")
    .replace(/[`*_~]/g, "")
    .replace(/\s+/g, " ")
    .trim();
}

function parseReadmeSummary(markdown) {
  if (typeof markdown !== "string" || !markdown.trim()) {
    return { title: null, description: null };
  }

  const lines = markdown.replace(/\r\n?/g, "\n").split("\n");
  let title = null;
  let inFence = false;

  for (let i = 0; i < lines.length; i += 1) {
    const line = lines[i];
    if (/^ {0,3}(```|~~~)/.test(line)) {
      inFence = !inFence;
      continue;
    }
    if (inFence) continue;
    const heading = /^ {0,3}#\s+(.+?)\s*#*\s*$/.exec(line);
    if (heading) {
      title = stripInlineMarkdown(heading[1]).replace(/\.$/, "");
      break;
    }
  }

  let description = null;
  inFence = false;

  for (let i = 0; i < lines.length; i += 1) {
    const line = lines[i];
    if (/^ {0,3}(```|~~~)/.test(line)) {
      inFence = !inFence;
      continue;
    }
    if (inFence) continue;

    const trimmed = line.trim();
    if (!trimmed) continue;

    // Ignora título, seções, listas, tabelas, citações, hr e HTML.
    if (
      /^#{1,6}\s/.test(trimmed) ||
      /^([-*+]|\d+[.)])\s+/.test(trimmed) ||
      trimmed.startsWith("|") ||
      trimmed.startsWith(">") ||
      /^([-*_])(\s*\1){2,}$/.test(trimmed) ||
      trimmed.startsWith("<")
    ) {
      continue;
    }

    const paragraph = [trimmed];
    let j = i + 1;
    while (j < lines.length) {
      const next = lines[j].trim();
      if (
        !next ||
        /^#{1,6}\s/.test(next) ||
        /^([-*+]|\d+[.)])\s+/.test(next) ||
        next.startsWith("|") ||
        next.startsWith(">") ||
        /^ {0,3}(```|~~~)/.test(lines[j])
      ) {
        break;
      }
      paragraph.push(next);
      j += 1;
    }

    description = stripInlineMarkdown(paragraph.join(" "));
    if (description) break;
  }

  return { title, description: description || null };
}

function normalizeStringList(value, max = 12) {
  if (!Array.isArray(value)) return [];
  return value
    .filter((item) => typeof item === "string" && item.trim())
    .map((item) => item.trim())
    .slice(0, max);
}

/** id vira parte de URL de docs; só aceita um segmento simples. */
function safeDocSlug(metaId, slug) {
  const candidate = typeof metaId === "string" ? metaId.trim() : "";
  if (/^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(candidate)) return candidate;
  return slug;
}

function readJsonFile(absPath) {
  try {
    const parsed = JSON.parse(readFileSync(absPath, "utf8").replace(/^\uFEFF/, ""));
    if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) return parsed;
  } catch {
    /* game.json ausente ou inválido: o hub usa os fallbacks */
  }
  return null;
}

/* --------------------------------------------------------------------------
   Documentação
   -------------------------------------------------------------------------- */

function buildDocEntry({ name, relPath, isReadme }) {
  const absPath = path.join(ROOT, relPath);
  if (!existsSync(absPath) || !statSync(absPath).isFile()) return null;

  const buffer = readFileSync(absPath);
  const markdown = buffer.toString("utf8").replace(/^\uFEFF/, "");
  if (!markdown.trim()) return null;

  return {
    name,
    path: relPath,
    rawUrl: rawUrl(relPath),
    htmlUrl: blobUrl(relPath),
    sha: gitBlobSha(buffer),
    isReadme,
    exists: true,
    markdown,
  };
}

function buildDoc(readmeFile, docSlug) {
  if (readmeFile) {
    const fromReadme = buildDocEntry({ name: readmeFile.name, relPath: readmeFile.path, isReadme: true });
    if (fromReadme) return fromReadme;
  }

  const relPath = `${DOCS_DIR}/${docSlug}.md`;
  const fromDocs = buildDocEntry({ name: `${docSlug}.md`, relPath, isReadme: false });
  if (fromDocs) return fromDocs;

  return {
    name: `${docSlug}.md`,
    path: relPath,
    rawUrl: rawUrl(relPath),
    htmlUrl: blobUrl(relPath),
    sha: null,
    isReadme: false,
    exists: false,
    markdown: null,
  };
}

/* --------------------------------------------------------------------------
   Montagem dos cartuchos
   -------------------------------------------------------------------------- */

function buildGame(folderName) {
  const folderRel = `${GAMES_DIR}/${folderName}`;
  const folderAbs = path.join(ROOT, GAMES_DIR, folderName);

  const files = readdirSync(folderAbs, { withFileTypes: true })
    .filter((entry) => entry.isFile() && !entry.name.startsWith("."))
    .map((entry) => ({
      name: entry.name,
      path: `${folderRel}/${entry.name}`,
      size: statSync(path.join(folderAbs, entry.name)).size,
    }));

  const luaFiles = files.filter(isLuaFile);
  if (luaFiles.length === 0) return null;

  const metaFile = files.find((file) => /^game\.json$/i.test(file.name)) || null;
  const readmeFile = files.find((file) => /^readme\.md$/i.test(file.name)) || null;
  const coverFile = pickCover(files);

  const meta = metaFile ? readJsonFile(path.join(ROOT, metaFile.path)) : null;
  const readmeText = readmeFile ? readFileSync(path.join(ROOT, readmeFile.path), "utf8") : null;
  const readmeSummary = parseReadmeSummary(readmeText);

  const slug = String(folderName);

  // Prefere o arquivo declarado em game.json.entry; senão, o primeiro .lua.
  let luaFile = luaFiles[0];
  if (typeof meta?.entry === "string" && meta.entry.trim()) {
    const entryName = meta.entry.split("/").filter(Boolean).pop()?.toLowerCase();
    const preferred = luaFiles.find((file) => file.name.toLowerCase() === entryName);
    if (preferred) luaFile = preferred;
  }

  const title =
    (typeof meta?.name === "string" && meta.name.trim()) || readmeSummary.title || titleFromSlug(slug);

  const description =
    (typeof meta?.description === "string" && meta.description.trim()) ||
    readmeSummary.description ||
    "Cartucho em Lua para o micro-console ESP32.";

  const docSlug = safeDocSlug(meta?.id, slug);

  return {
    id: slug.toLowerCase(),
    slug,
    folderPath: folderRel,
    folderUrl: treeUrl(folderRel),
    title,
    description,
    version: typeof meta?.version === "string" && meta.version.trim() ? meta.version.trim() : null,
    author: typeof meta?.author === "string" && meta.author.trim() ? meta.author.trim() : null,
    tags: normalizeStringList(meta?.tags),
    controls: normalizeStringList(meta?.controls, 16),
    lua: {
      name: luaFile.name,
      path: luaFile.path,
      rawUrl: rawUrl(luaFile.path),
      htmlUrl: blobUrl(luaFile.path),
      size: luaFile.size,
    },
    cover: {
      path: coverFile ? coverFile.path : null,
      remoteUrl: coverFile ? rawUrl(coverFile.path) : null,
    },
    doc: buildDoc(readmeFile, docSlug),
  };
}

/* --------------------------------------------------------------------------
   Main
   -------------------------------------------------------------------------- */

function main() {
  const gamesRoot = path.join(ROOT, GAMES_DIR);
  if (!existsSync(gamesRoot)) {
    throw new Error(`Pasta "${GAMES_DIR}" não encontrada em ${ROOT}.`);
  }

  const folders = readdirSync(gamesRoot, { withFileTypes: true })
    .filter((entry) => entry.isDirectory() && !entry.name.startsWith("."))
    .map((entry) => entry.name)
    .sort((a, b) => a.localeCompare(b, "pt-BR"));

  const games = folders
    .map(buildGame)
    .filter(Boolean)
    .sort((a, b) => a.title.localeCompare(b.title, "pt-BR", { sensitivity: "base", numeric: true }));

  const catalog = {
    schema: SCHEMA_VERSION,
    repo: `${OWNER}/${REPO}`,
    branch: BRANCH,
    games,
  };

  const output = `${JSON.stringify(catalog, null, 2)}\n`;
  writeFileSync(path.join(ROOT, CATALOG_FILE), output, "utf8");

  const bytes = Buffer.byteLength(output, "utf8");
  const kb = (bytes / 1024).toFixed(1).replace(".", ",");
  console.log(`${CATALOG_FILE}: ${games.length} jogo(s), ${kb} KB`);
  for (const game of games) {
    const docLabel = game.doc?.exists ? game.doc.path : "sem documentação";
    const coverLabel = game.cover?.path || "capa procedural";
    console.log(`  - ${game.id}: ${game.title} | ${game.lua.name} (${game.lua.size} B) | ${docLabel} | ${coverLabel}`);
  }
}

main();
