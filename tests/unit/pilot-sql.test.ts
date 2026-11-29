import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

/** The SQL Editor bundle must contain every platform migration unchanged and in order. */
describe("supabase/pilot/platforma-migracije.sql", () => {
  const root = join(__dirname, "..", "..");
  const dir = join(root, "supabase", "migrations");
  const bundle = readFileSync(join(root, "supabase", "pilot", "platforma-migracije.sql"), "utf8");
  const platform = readdirSync(dir)
    .filter((f) => /^20261110\d+_.+\.sql$/.test(f))
    .sort();

  it("contains every platform migration verbatim, in filename order", () => {
    expect(platform.length).toBeGreaterThan(0);
    let position = 0;
    for (const file of platform) {
      const sql = readFileSync(join(dir, file), "utf8").trimEnd();
      const index = bundle.indexOf(sql, position);
      expect(index, `${file} is missing or out of date; run node scripts/build-pilot-sql.mjs`).toBeGreaterThan(-1);
      position = index + sql.length;
    }
  });

  it("runs in one transaction with a preflight check", () => {
    expect(bundle.indexOf("begin;")).toBeLessThan(bundle.indexOf("$preflight$"));
    expect(bundle.trimEnd().lastIndexOf("commit;")).toBeGreaterThan(bundle.lastIndexOf(platform.at(-1)!));
  });
});
