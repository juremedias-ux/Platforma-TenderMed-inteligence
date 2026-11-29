#!/usr/bin/env node
/**
 * Builds supabase/pilot/platforma-migracije.sql: all platform migrations in
 * one script for the Supabase SQL Editor, run as a single transaction with a
 * preflight check (website migrations present, platform not yet applied)
 * and a verification query at the end.
 *
 *   node scripts/build-pilot-sql.mjs
 *
 * The migration files in supabase/migrations/ stay the source of truth;
 * rerun this script whenever a platform migration changes.
 */
import { readFileSync, readdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";

const root = new URL("..", import.meta.url).pathname;
const dir = join(root, "supabase", "migrations");
const platform = readdirSync(dir)
  .filter((f) => /^20261110\d+_.+\.sql$/.test(f))
  .sort();

const header = `-- =============================================================================
-- TenderMed Intelligence – migracije platforme (/app) v enem koraku
--
-- Datoteka je ustvarjena z ukazom \`node scripts/build-pilot-sql.mjs\` iz datotek
-- v mapi supabase/migrations/ (${platform.length} datotek). Ne urejajte je ročno.
--
-- Kako zaženete:
--   1. Supabase → projekt → SQL Editor → New query.
--   2. Prilepite celotno vsebino te datoteke in kliknite Run.
--   3. Na koncu se izpiše preglednica preverjanj; vse vrstice morajo imeti »OK«.
--
-- Varnost:
--   * Vse se izvede v eni transakciji. Če kateri koli ukaz ne uspe, se ne
--     uveljavi nič in baza ostane nespremenjena.
--   * Skript se ustavi, če migracije platforme že obstajajo ali če manjkata
--     migraciji spletne strani (obrazca za pilot in kontakt).
--   * Tabel spletne strani (demo_requests, contact_messages, form_rate_limits)
--     skript ne spreminja.
-- =============================================================================

begin;

do $preflight$
begin
  if to_regclass('public.form_rate_limits') is null or to_regclass('public.demo_requests') is null then
    raise exception 'Najprej uveljavite migraciji spletne strani (20261108120000_inquiries.sql in 20261109120000_email_only_pilot_signup.sql).';
  end if;
  if to_regclass('public.organizations') is not null or to_regnamespace('private') is not null then
    raise exception 'Migracije platforme so v tej bazi že uveljavljene (tabela public.organizations ali shema private že obstaja). Ničesar nisem spremenil.';
  end if;
end;
$preflight$;
`;

const body = platform
  .map((file) => {
    const sql = readFileSync(join(dir, file), "utf8").trimEnd();
    return `\n-- -----------------------------------------------------------------------------\n-- ${file}\n-- -----------------------------------------------------------------------------\n\n${sql}\n`;
  })
  .join("");

const versions = platform.map((f) => {
  const [version, ...rest] = f.replace(/\.sql$/, "").split("_");
  return `('${version}', '${rest.join("_")}')`;
});

const footer = `
-- Zapis v zgodovino migracij Supabase CLI (samo če ta tabela obstaja), da
-- poznejši \`supabase db push\` teh migracij ne poskuša ponoviti.
do $history$
begin
  if to_regclass('supabase_migrations.schema_migrations') is not null then
    insert into supabase_migrations.schema_migrations (version, name)
    values ${versions.join(",\n           ")}
    on conflict do nothing;
  end if;
end;
$history$;

commit;

-- Preverjanje po uveljavitvi (samo branje).
select preverjanje, case when ok then 'OK' else 'NAPAKA' end as rezultat
from (
  values
    ('Tabele platforme obstajajo',
      (select count(*) from information_schema.tables where table_schema = 'public'
        and table_name in ('organizations', 'equipment', 'maintenance_plans', 'service_requests', 'documents',
                           'notifications', 'email_outbox', 'catalog_products', 'supplier_inquiries', 'audit_events')) = 10),
    ('RLS je vklopljen na vseh tabelah v shemi public',
      not exists (select 1 from pg_class c join pg_namespace n on n.oid = c.relnamespace
                  where n.nspname = 'public' and c.relkind = 'r' and not c.relrowsecurity)),
    ('Zasebno vedro »documents« obstaja',
      exists (select 1 from storage.buckets where id = 'documents' and not public)),
    ('Anonimna vloga lahko kliče samo predogled povabila',
      not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                  where n.nspname = 'public' and has_function_privilege('anon', p.oid, 'execute')
                    and p.proname in ('accept_invitation', 'bootstrap_organization', 'claim_outbox', 'generate_due_reminders'))),
    ('Funkcija za prvo organizacijo obstaja',
      to_regprocedure('public.bootstrap_organization(text, text, text, bytea)') is not null)
) as checks(preverjanje, ok);
`;

writeFileSync(join(root, "supabase", "pilot", "platforma-migracije.sql"), header + body + footer);
console.log(`supabase/pilot/platforma-migracije.sql: ${platform.length} migracij`);
