import { build } from "vite";
import { writeFile, readdir, copyFile } from "node:fs/promises";
import { createHash } from "node:crypto";
import { readFile } from "node:fs/promises";
const roles = {
  customer: "Customer",
  rider: "Rider",
  partner: "Refill Partner",
  admin: "Admin",
};
for (const [role, title] of Object.entries(roles)) {
  const dir = "dist/" + role;
  await build({
    base: "./",
    define: { __ROLE__: JSON.stringify(role) },
    build: { outDir: dir, emptyOutDir: true },
  });
  for (const size of [192, 512])
    await copyFile(
      "icons/" + role + "-" + size + ".png",
      dir + "/icon-" + size + ".png",
    );
  const manifest = {
    id: "./",
    scope: "./",
    start_url: "./",
    name: "Gas Connect " + title,
    short_name: "GC " + title,
    display: "standalone",
    background_color: "#f4f4eb",
    theme_color: "#113f37",
    icons: [192, 512].map((n) => ({
      src: "icon-" + n + ".png",
      sizes: n + "x" + n,
      type: "image/png",
    })),
  };
  await writeFile(dir + "/manifest.webmanifest", JSON.stringify(manifest));
  const assets = (await readdir(dir + "/assets")).map((x) => "assets/" + x);
  const files = [
    "index.html",
    "manifest.webmanifest",
    "icon-192.png",
    "icon-512.png",
    ...assets,
  ];
  const hash = createHash("sha256");
  for (const file of files) hash.update(await readFile(dir + "/" + file));
  const sw = await readFile("worker.template.js", "utf8");
  await writeFile(
    dir + "/sw.js",
    sw
      .replace("STATIC_FILES", JSON.stringify(files))
      .replace("BUILD_VERSION", hash.digest("hex").slice(0, 16)),
  );
}
