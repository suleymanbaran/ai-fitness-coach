import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { defineConfig, Plugin } from "vite";
import react from "@vitejs/plugin-react";
import tailwindcss from "@tailwindcss/vite";

function collectDistFiles(dir: string, root: string): string[] {
  const out: string[] = [];
  if (!fs.existsSync(dir)) return out;
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      out.push(...collectDistFiles(full, root));
    } else if (entry.isFile() && entry.name !== "sw.js") {
      out.push("/" + path.relative(root, full).split(path.sep).join("/"));
    }
  }
  return out;
}

function offlineServiceWorkerPlugin(): Plugin {
  let outDir = "dist";
  return {
    name: "offline-service-worker",
    apply: "build",
    configResolved(config) {
      outDir = path.resolve(config.root, config.build.outDir);
    },
    closeBundle() {
      const files = Array.from(new Set(["/", "/index.html", ...collectDistFiles(outDir, outDir)])).sort();
      const version = crypto.createHash("sha256").update(files.join("\n")).digest("hex").slice(0, 12);

      const swSource = `// Auto-generated at build time by vite.config.ts
const CACHE_NAME = "coach-shell-${version}";
const PRECACHE_URLS = ${JSON.stringify(files, null, 2)};
const API_PREFIXES = ["/users", "/ask", "/health", "/integrations"];

self.addEventListener("install", (event) => {
  event.waitUntil(
    caches
      .open(CACHE_NAME)
      .then((cache) => cache.addAll(PRECACHE_URLS))
      .then(() => self.skipWaiting())
  );
});

self.addEventListener("activate", (event) => {
  event.waitUntil(
    caches
      .keys()
      .then((keys) =>
        Promise.all(
          keys
            .filter((k) => k.startsWith("coach-shell-") && k !== CACHE_NAME)
            .map((k) => caches.delete(k))
        )
      )
      .then(() => self.clients.claim())
  );
});

self.addEventListener("fetch", (event) => {
  const req = event.request;
  if (req.method !== "GET") return;

  const url = new URL(req.url);
  if (url.origin !== self.location.origin) return;
  if (url.pathname === "/sw.js") return;
  if (API_PREFIXES.some((prefix) => url.pathname === prefix || url.pathname.startsWith(prefix + "/"))) {
    return;
  }

  if (req.mode === "navigate") {
    event.respondWith(
      fetch(req)
        .then((res) => {
          if (res && res.ok) {
            const copy = res.clone();
            caches.open(CACHE_NAME).then((cache) => cache.put("/index.html", copy));
          }
          return res;
        })
        .catch(() => caches.match("/index.html").then((cached) => cached || caches.match("/")))
    );
    return;
  }

  event.respondWith(
    caches.match(req).then((cached) => {
      if (cached) return cached;
      return fetch(req).then((res) => {
        if (res && res.ok && res.type === "basic") {
          const copy = res.clone();
          caches.open(CACHE_NAME).then((cache) => cache.put(req, copy));
        }
        return res;
      });
    })
  );
});
`;
      fs.writeFileSync(path.join(outDir, "sw.js"), swSource, "utf8");
    },
  };
}

// The dev server proxies API paths to FastAPI, so the browser only ever talks
// to one origin and no CORS setup is needed.
export default defineConfig({
  plugins: [react(), tailwindcss(), offlineServiceWorkerPlugin()],
  server: {
    host: true, // also listen on the LAN IP so the phone can open the dashboard on the same Wi-Fi
    port: 5173,
    proxy: {
      "/users": "http://localhost:8000",
      "/ask": "http://localhost:8000",
      "/health": "http://localhost:8000",
      "/integrations": "http://localhost:8000",
    },
  },
});
