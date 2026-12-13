// Copies the web game files from the repo root into www/, which Capacitor
// packs into the iOS and Android apps. www/ is generated, so it is not committed.
import { cpSync, existsSync, mkdirSync, readdirSync, rmSync } from "node:fs";
import { join } from "node:path";

const root = new URL("..", import.meta.url).pathname;
const out = join(root, "www");
const keep = /\.(html|js|wasm|swf|png|jpg|webmanifest)$/i;
const skip = new Set(["index 2.html", "capacitor.config.json"]);

rmSync(out, { recursive: true, force: true });
mkdirSync(out);
let n = 0;
for (const name of readdirSync(root)) {
  if (!keep.test(name) || skip.has(name)) continue;
  cpSync(join(root, name), join(out, name));
  n++;
}
if (!existsSync(join(out, "index.html")) || !existsSync(join(out, "game.swf"))) {
  throw new Error("index.html or game.swf is missing from the repo root");
}
console.log(`Copied ${n} files into www/`);
