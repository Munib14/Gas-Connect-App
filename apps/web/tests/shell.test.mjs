import test from "node:test";
import assert from "node:assert/strict";
import { chromium } from "@playwright/test";
import { preview } from "vite";
import { mkdir } from "node:fs/promises";
test("four apps show role-specific forms, cache only shell assets and open offline", async () => {
  const server = await preview({
    build: { outDir: "dist" },
    preview: { host: "127.0.0.1", port: 0 },
  });
  let browser;
  try {
    browser = await chromium.launch({
      channel: process.env.BROWSER_CHANNEL || "msedge",
    });
    const base = "http://127.0.0.1:" + server.httpServer.address().port;
    await mkdir("test-results", { recursive: true });
    for (const [role, title] of Object.entries({
      customer: "Customer",
      rider: "Rider",
      partner: "Refill Partner",
      admin: "Admin",
    })) {
      const context = await browser.newContext(),
        page = await context.newPage();
      await page.goto(base + "/" + role + "/");
      assert.equal(await page.title(), "Gas Connect " + title);
      await page.getByRole("button", { name: "Sign in", exact: true }).click();
      assert.equal(await page.locator("input:invalid").count(), 2);
      if (role === "customer") {
        await page.getByRole("button", { name: "Create account" }).click();
        await page.getByRole("button", { name: "Back to sign in" }).click();
      }
      const manifest = await page.evaluate(
        async () => await (await fetch("./manifest.webmanifest")).json(),
      );
      assert.equal(manifest.name, "Gas Connect " + title);
      for (const width of [390, 768, 1280]) {
        await page.setViewportSize({ width, height: 800 });
        assert(
          await page.evaluate(
            () => document.documentElement.scrollWidth <= innerWidth,
          ),
        );
        await page.screenshot({
          path: "test-results/" + role + "-" + width + ".png",
        });
      }
      await page.evaluate(() => navigator.serviceWorker.ready.then(() => true));
      await page.reload();
      await context.setOffline(true);
      await page.reload();
      assert.match(await page.locator("#connection").innerText(), /Offline/);
      const keys = await page.evaluate(async () => {
        const cache = await caches.open((await caches.keys())[0]);
        return (await cache.keys()).map((req) => req.url);
      });
      assert(keys.every((url) => url.startsWith(base + "/" + role + "/")));
      await context.close();
    }
  } finally {
    await browser?.close();
    await server.close();
  }
});
