import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { test } from "node:test";

const require = createRequire(import.meta.url);
const headers = readFileSync(new URL("../_headers", import.meta.url), "utf8");

for (const file of ["tokens", "semantics"]) {
  test(`the content security policy allows the styles of ${file}.js`, () => {
    const styles = require(`../mu-ui/${file}.js`).css();
    const hash = createHash("sha256").update(styles).digest("base64");
    assert.ok(headers.includes(`'sha256-${hash}'`), `_headers needs 'sha256-${hash}' in style-src`);
  });
}
