import { readFile } from "node:fs/promises";
import path from "node:path";
import { describe, expect, it } from "vitest";

describe("database CI target safety", () => {
  it("runs migration and pgTAP checks only against an isolated local stack", async () => {
    const workflow = await readFile(path.join(process.cwd(), ".github", "workflows", "ci.yml"), "utf8");
    expect(workflow).toContain("supabase start");
    expect(workflow).toContain("supabase db reset --no-seed");
    expect(workflow).toContain("supabase test db");
    expect(workflow).not.toMatch(/--remote|--linked|--db-url|SUPABASE_ACCESS_TOKEN|SUPABASE_DB_PASSWORD/i);
  });

  it("keeps browser Supabase configuration on the approved Vue publishable-key path", async () => {
    const root = process.cwd();
    const [client, envExample, viteConfig] = await Promise.all([
      readFile(path.join(root, "src", "lib", "vue-supabase.ts"), "utf8"),
      readFile(path.join(root, ".env.example"), "utf8"),
      readFile(path.join(root, "vite.config.ts"), "utf8"),
    ]);
    const source = client + "\n" + envExample + "\n" + viteConfig;
    expect(source).toContain("VITE_SUPABASE_URL");
    expect(source).toContain("VITE_SUPABASE_PUBLISHABLE_KEY");
    expect(source).toContain("fisndfcdwkwnngbimvsb.supabase.co");
    expect(source).not.toMatch(/SUPABASE_SERVICE_ROLE_KEY|service_role|NEXT_PUBLIC_SUPABASE/i);
    expect(viteConfig).toContain("@vitejs/plugin-vue");
    expect(viteConfig).not.toMatch(/react|next/i);
  });
});
