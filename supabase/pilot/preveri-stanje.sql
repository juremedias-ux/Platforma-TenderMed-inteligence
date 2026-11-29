-- =============================================================================
-- TenderMed Intelligence – preverjanje stanja baze (samo branje, nič ne spremeni)
--
-- Supabase → SQL Editor → prilepite in zaženite. Rezultat pove, katere
-- migracije so že uveljavljene.
-- =============================================================================

select del, case when obstaja then 'uveljavljeno' else 'manjka' end as stanje
from (
  values
    ('Spletna stran: obrazca za pilot in kontakt (20261108120000)', to_regclass('public.demo_requests') is not null
      and to_regclass('public.contact_messages') is not null and to_regclass('public.form_rate_limits') is not null),
    ('Spletna stran: prijava za pilot samo z e-pošto (20261109120000)',
      exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'demo_requests'
              and column_name = 'full_name' and is_nullable = 'YES')),
    ('Platforma: osnova (organizacije, člani, povabila)', to_regclass('public.organizations') is not null),
    ('Platforma: oprema in servisni načrti', to_regclass('public.equipment') is not null),
    ('Platforma: servisni zahtevki', to_regclass('public.service_requests') is not null),
    ('Platforma: dokumenti', to_regclass('public.documents') is not null),
    ('Platforma: obvestila', to_regclass('public.notifications') is not null),
    ('Platforma: katalog', to_regclass('public.catalog_products') is not null)
) as checks(del, obstaja);
