# Načrt nadgradnje servisne platforme TenderMed

Stanje: predlog za odobritev · pripravljeno 29. 11. 2026, posodobljeno po vaših odgovorih · velja za platformo pod `/app` v tem repozitoriju
(veja `main`, vključno z združenim PR #2).

Dokument opisuje postopno nadgradnjo obstoječe platforme. Ne predlaga nove platforme: vse spremembe so dodane k
obstoječim modulom, podatkovnim strukturam in potekom dela ter jih je mogoče vklapljati postopoma.

---

## Kazalo

1. [Povzetek](#1-povzetek)
2. [Predpostavke in odločitve](#2-predpostavke-in-odločitve)
3. [Pregled obstoječe platforme](#3-pregled-obstoječe-platforme)
4. [Načela nadgradnje](#4-načela-nadgradnje)
5. [Prednostni seznam izboljšav po fazah](#5-prednostni-seznam-izboljšav-po-fazah)
6. [Funkcionalne specifikacije modulov](#6-funkcionalne-specifikacije-modulov)
7. [Spremembe podatkovnega modela](#7-spremembe-podatkovnega-modela)
8. [Vloge in dovoljenja](#8-vloge-in-dovoljenja)
9. [Uporabniški vmesnik: ključni zasloni](#9-uporabniški-vmesnik-ključni-zasloni)
10. [Spremembe strežniškega dela in vmesnikov](#10-spremembe-strežniškega-dela-in-vmesnikov)
11. [Migracija in združljivost obstoječih podatkov](#11-migracija-in-združljivost-obstoječih-podatkov)
12. [Časovni načrt po fazah](#12-časovni-načrt-po-fazah)
13. [Načrt validacije z uporabniki](#13-načrt-validacije-z-uporabniki)
14. [Kazalniki uspešnosti (KPI)](#14-kazalniki-uspešnosti-kpi)
15. [Tveganja in ukrepi](#15-tveganja-in-ukrepi)
16. [Odločitve, ki jih potrebujem pred začetkom](#16-odločitve-ki-jih-potrebujem-pred-začetkom)

---

## 1. Povzetek

**Komu je platforma namenjena:** podjetjem, ki na podlagi aktualnih javnih razpisov iščejo nove izdelke za uvoz in
imajo lasten servis. Taka podjetja so tudi pilotne stranke. Nadgradnja povezuje njihov servis (prijave okvar,
e-pošta, postopek, dokumentacija) s podatki o zanesljivosti in vrednosti modelov, ki podpirajo izbor izdelkov za uvoz
in za ponudbe na razpisih.

**Cilji nadgradnje**

- krajši čas od prijave okvare do popravila;
- pregled nad vsemi servisnimi primeri na enem mestu, vključno s komunikacijo;
- enoten servisni postopek za vse serviserje;
- zanesljivi podatki o okvarah, stroških in vrednosti posameznih modelov naprav kot podlaga za izbor izdelkov.

**Kaj platforma že ima** (podrobno v poglavju 3): register opreme z lokacijami in servisnimi načrti, servisne
zahtevke s statusi, termini, sporočili in zapisi o izvedbi, zunanje serviserje z dostopom do posameznega zahtevka,
zasebne dokumente, obvestila v aplikaciji in čakalno vrsto za e-pošto, katalog dobaviteljev, revizijsko sled ter
uvoz in izvoz opreme v CSV.

**Glavne vrzeli**

- prijavo okvare lahko odda samo upravljavec opreme; končni uporabnik, koda QR ali javni obrazec niso podprti;
- prejeta e-pošta se v platformi ne shranjuje in ni povezana z zahtevki;
- servisni zapis je prosto besedilo brez korakov, porabljenih delov, porabljenega časa in diagnoze;
- proizvajalec in model sta prosto besedilo, zato analitike po modelih ni mogoče zanesljivo izračunati;
- ni vlog serviser (kot član podjetja), produktni vodja, vodja servisa in končni uporabnik;
- ni stroškov, cen, ocen zadovoljstva, globalnega iskanja ter izvoza v Excel in PDF.

**Predlagane faze** (ocena dela za enega razvijalca, ki pozna kodo; podrobnosti v poglavju 12)

| Faza | Vsebina                                                                                                      | Ocena       |
| ---- | ------------------------------------------------------------------------------------------------------------ | ----------- |
| 0    | Priprava: zagon obstoječega pilota, izhodiščne meritve, jezikovni katalog, zastavice funkcij                 | 1–1,5 tedna |
| 1    | Prijava okvar (obrazec, številka primera, statusi, fotografije in video, sledenje, koda QR), modeli naprav   | 5–6 tednov  |
| 2    | E-pošta pri servisnih nalogah (ročni uvoz, kategorije, samodejno ujemanje, zgodovina komunikacije)           | 3–4 tedne   |
| 3    | Stranke in nameščena oprema, nove vloge (serviser, končni uporabnik, vodja servisa, produktni vodja)         | 3–4 tedne   |
| 4    | Hitrejši tok: ocena nujnosti, dodelitev, roki odziva, nadzorna plošča, opomniki, rezervni deli, čas, iskanje | 5–6 tednov  |
| 5    | Vodeni servisni potek, znane napake, interna vprašanja, servisno poročilo v PDF                              | 4–5 tednov  |
| 6    | Knjižnica navodil in videov s predlogi v nalogi                                                              | 3–4 tedne   |
| 7    | Analitika zanesljivosti in kazalnik »vrednost za denar«, izvozi v Excel in PDF                               | 4–5 tednov  |
| 8    | Dostop proizvajalcev in dobaviteljev, povezava z nabiralnikom (ko bo odločena), dodatni jeziki               | 2–4 tedne   |

Skupaj približno 30–40 tednov dela enega razvijalca. Faze 2, 6 in 7 je mogoče delno izvajati vzporedno, če sodeluje
več razvijalcev. Ocene ne vključujejo priprave vsebin (navodila, videi, znane napake), ki jo opravijo produktni vodje.

**Prvi korak:** faza 0 in faza 1. Faza 1 ima največji neposredni učinek (hitrejša in popolnejša prijava okvar) ob
najmanjšem tveganju, ker obstoječih zahtevkov in statusov ne spreminja.

---

## 2. Predpostavke in odločitve

| #   | Tema                | Predpostavka ali odločitev                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 | Vir                   |
| --- | ------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | --------------------- |
| P1  | Platforma           | Nadgradi se platforma TenderMed pod `/app` (ta repozitorij).                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               | vaša izbira           |
| P2  | Jezik               | Celoten načrt in vsa besedila za uporabnike so v slovenščini. Imena tabel, polj in funkcij ostanejo v programski obliki (angleško), ker so del kode.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       | vaša izbira           |
| P3  | E-pošta             | Povezave z nabiralnikom zaenkrat ni. Faza 2 temelji na ročnem uvozu sporočil (`.eml`, `.msg`, prilepljeno besedilo). Posredovanje na servisni naslov in povezava z nabiralnikom sta predvideni pozneje (faza 8).                                                                                                                                                                                                                                                                                                                                                                                                                                           | vaša izbira           |
| P4  | Poslovni model      | Platformo uporabljajo podjetja, ki na podlagi aktualnih javnih razpisov iščejo nove izdelke za uvoz in imajo lasten servis. Vsako podjetje je ena organizacija na platformi; vodstvo, produktni vodje, prodaja in serviserji so njeni člani. Stranke podjetja (bolnišnice, zdravstveni domovi, fizioterapije, zasebne ambulante), pri katerih je nameščena prodana ali servisirana oprema, so zapisi znotraj organizacije podjetja. Osebje strank prijavlja okvare prek kode QR, spletnega obrazca ali e-pošte, po želji z računom z omejenim dostopom. Zdravstvene ustanove, ki platformo uporabljajo za lastno opremo, jo uporabljajo naprej kot doslej. | vaš odgovor (29. 11.) |
| P5  | Klinične odločitve  | Platforma ne daje kliničnih priporočil in ne nadomešča postopkov ustanove. Opozorila o varnosti uporabe so organizacijska.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 | obstoječe načelo      |
| P6  | Podatki o pacientih | Platforma ni namenjena podatkom o pacientih. Obrazci in e-pošta opozarjajo, naj jih uporabniki ne vpisujejo.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               | obstoječe načelo      |
| P7  | Obstoječi statusi   | Statusi servisnih zahtevkov (`novo` … `zakljuceno`, `preklicano`) ostanejo nespremenjeni. Statusi prijav okvar so nova, ločena entiteta.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   | predlog               |
| P8  | Infrastruktura      | Supabase (PostgreSQL, Auth, Storage) in Vercel ostaneta. Na paketu Vercel Hobby se načrtovano opravilo izvede enkrat na dan, zato pogostejši opomniki zahtevajo `pg_cron` v Supabase ali višji paket Vercel.                                                                                                                                                                                                                                                                                                                                                                                                                                               | obstoječe stanje      |
| P9  | Pilotne stranke     | Pilotni stranki sta podjetji z opisom iz P4. V dokumentaciji ju imenujemo z naključnima imenoma »Pilotno podjetje Alfa« in »Pilotno podjetje Beta«.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        | vaš odgovor (29. 11.) |
| P10 | Pošiljanje e-pošte  | Platforma zaenkrat ne pošilja e-pošte. Potrditve prijav in obvestila so prikazani na zaslonu in v obvestilih v aplikaciji; prijavitelj brez računa dobi povezavo za sledenje na zaslonu (lahko jo shrani ali natisne). Pošiljanje se vklopi pozneje z nastavitvijo ponudnika (čakalna vrsta e-pošte je že pripravljena).                                                                                                                                                                                                                                                                                                                                   | vaš odgovor (29. 11.) |
| P11 | Hramba prijav       | Prijave okvar se hranijo neomejeno. Osebni kontaktni podatki prijaviteljev se po zaprtju primera in dogovorjenem obdobju anonimizirajo (poglavje 6.9).                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     | vaš odgovor (29. 11.) |
| P12 | Razpisi             | Iskanje izdelkov na podlagi razpisov ni del tega načrta. Analitika zanesljivosti (faza 7) je pripravljena tako, da jo bo mogoče povezati z modulom razpisov, ko bo načrtovan.                                                                                                                                                                                                                                                                                                                                                                                                                                                                              | predlog               |

---

## 3. Pregled obstoječe platforme

### 3.1 Moduli in strani

| Modul                  | Strani in poti                                                                                | Kaj omogoča                                                                                                                                                        |
| ---------------------- | --------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Prijava in računi      | `/prijava`, `/pozabljeno-geslo`, `/ponastavitev-gesla`, `/povabilo/[token]`, `/auth/callback` | prijava z e-pošto in geslom, obnovitev gesla, dostop samo s povabilom                                                                                              |
| Izbira organizacije    | `/app`                                                                                        | seznam organizacij uporabnika, dodeljene servisne naloge                                                                                                           |
| Pregled                | `/app/[org]/pregled`                                                                          | števci opreme, zamujenih rokov, rokov v 30 dneh, odprtih zahtevkov, izvedb za potrditev                                                                            |
| Oprema                 | `/app/[org]/oprema`, `/oprema/[id]`, `/oprema/uvoz`, `/oprema/izvoz`                          | register opreme z iskanjem in filtri, lokacije, servisni načrti, dokumenti, zgodovina sprememb, uvoz in izvoz CSV                                                  |
| Koledar                | `/app/[org]/koledar`                                                                          | roki servisnih načrtov za 30, 90 ali 365 dni                                                                                                                       |
| Servisi                | `/app/[org]/servisi`, `/servisi/[id]`                                                         | servisni zahtevki: statusi, termini, sporočila (skupna in interna), izvedba, potrditev, razveljavitev, nadomestna oprema, dokumenti, časovnica, zunanji serviserji |
| Servisne naloge        | `/app/servisne-naloge`, `/servisne-naloge/[id]`                                               | pogled zunanjega serviserja na dodeljene zahtevke                                                                                                                  |
| Dokumenti              | `/app/dokumenti/[id]` (prenos)                                                                | zasebni dokumenti pri opremi in zahtevkih, preverjanje vrste datoteke                                                                                              |
| Obvestila              | `/app/[org]/obvestila`                                                                        | obvestila v aplikaciji, nastavitve e-pošte                                                                                                                         |
| Katalog in priporočila | `/app/[org]/katalog`, `/katalog/povprasevanja`, `/app/[org]/priporocila`                      | izdelki odobrenih dobaviteljev, priporočila po pravilih, povpraševanja                                                                                             |
| Nastavitve             | `/app/[org]/nastavitve`                                                                       | organizacija, člani in vloge, povabila, lokacije, prejemniki opomnikov                                                                                             |
| Načrtovano opravilo    | `/api/cron/notifications` (enkrat na dan)                                                     | opomniki o rokih, pošiljanje e-pošte, čiščenje nedokončanih nalaganj                                                                                               |

### 3.2 Vloge

| Vloga                                    | Obseg                                                                                                    |
| ---------------------------------------- | -------------------------------------------------------------------------------------------------------- |
| Lastnik (`owner`)                        | vse, vključno z nastavitvami organizacije in lastniki                                                    |
| Skrbnik (`admin`)                        | operativno delo, člani (razen lastnikov), povabila, dodelitev serviserjev, razveljavitev izvedb, katalog |
| Upravljavec opreme (`equipment_manager`) | oprema, načrti, zahtevki, izvedbe, dokumenti, povpraševanja                                              |
| Pregledovalec (`viewer`)                 | samo branje                                                                                              |
| Zunanji serviser (dodelitev na zahtevek) | en zahtevek: termini, skupna sporočila, izvedba, dokumenti; brez dostopa do registra organizacije        |
| Upravljavec platforme                    | brez vloge v aplikaciji; ukazi s strežniškim ključem (nova organizacija, odobritev dobavitelja)          |

### 3.3 Ključni poteki dela

1. **Servisni zahtevek:** upravljavec opreme odpre zahtevek za napravo → lastnik ali skrbnik povabi zunanjega
   serviserja → termin (predlog,
   potrditev) → `v_izvedbi` → serviser zabeleži izvedbo → ustanova jo potrdi ali zavrne → `zakljuceno`.
2. **Servisni načrt:** interval po navodilih proizvajalca, pogodbi ali postopku → roki v koledarju → opomniki →
   potrjena izvedba premakne naslednji rok.
3. **Dokument:** nalaganje prek podpisanega naslova → strežnik preveri velikost in vrsto → prenos prek povezave, ki
   velja 60 sekund.
4. **Obvestila:** dogodek v bazi → obvestilo v aplikaciji → e-pošta prek čakalne vrste (ko je pošiljanje nastavljeno).

### 3.4 Obstoječe podatkovne strukture

| Področje                   | Tabele                                                                                                                                                         | Pomembna polja                                                                                                                             |
| -------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------ |
| Organizacije in uporabniki | `organizations`, `organization_memberships`, `profiles`, `invitations`                                                                                         | vrsta organizacije (`healthcare_provider`, `distributor`, `service_provider`, `manufacturer`), vloga                                       |
| Naprave                    | `equipment`, `locations`                                                                                                                                       | inventarna in serijska številka, **proizvajalec in model kot prosto besedilo**, kategorija, datumi nakupa, zagona in garancije, status     |
| Servisni načrti            | `maintenance_plans`                                                                                                                                            | način rokov, interval, naslednji rok, opomniki, podlaga                                                                                    |
| Servisne naloge            | `service_requests`                                                                                                                                             | referenčna številka (zaporedna znotraj organizacije), vrsta, naslov, opis, nujnost (`normal`, `urgent`), status, nadomestna oprema, termin |
| Sodelovanje                | `service_assignments`, `appointment_proposals`, `service_messages`, `service_events`                                                                           | dodelitve, predlogi terminov, sporočila, časovnica                                                                                         |
| Izvedbe                    | `completion_records`                                                                                                                                           | datum, izid, **povzetek kot prosto besedilo**, potrditev, razveljavitev, popravek                                                          |
| Dokumenti                  | `documents` (+ zasebno vedro `documents`)                                                                                                                      | vrsta dokumenta, povezava z opremo ali zahtevkom, deljenje s serviserjem; dovoljeni PDF, JPEG, PNG, WebP, DOCX, XLSX do 20 MB              |
| Obvestila                  | `notifications`, `notification_preferences`, `email_outbox`                                                                                                    | vrsta obvestila, ključ dogodka, stanje pošiljanja                                                                                          |
| Katalog                    | `catalog_products`, `catalog_compatibility`, `catalog_sources`, `supplier_approvals`, `supplier_inquiries`, `recommendation_feedback`, `catalog_private_notes` | izdelki (vključno z vrsto `spare_part`), združljivi modeli, viri                                                                           |
| Revizija                   | `audit_events`                                                                                                                                                 | kdo, kdaj, katera tabela in katera polja (brez vrednosti)                                                                                  |

Strank kot ločene entitete ni: stranka je organizacija. Rezervnih delov kot zaloge ali porabe ni: obstajajo le
katalogni izdelki dobaviteljev vrste »rezervni del«.

### 3.5 Tehnično stanje

- Next.js 16, React 19, TypeScript, Tailwind; Supabase z RLS na vseh tabelah; 83 testov baze, 144 enotskih in
  109 e2e testov.
- Besedila vmesnika so v slovenščini, vendar zapisana neposredno v komponentah (ni jezikovnega kataloga).
- Pošiljanje e-pošte (Resend) je izdelano, vendar ni nastavljeno (ni preverjene domene).
- Prijavljene strani niso bile preizkušene proti pravemu projektu Supabase. Iz repozitorija ni razvidno, ali so bile
  migracije platforme medtem uveljavljene v produkciji.

### 3.6 Vrzeli glede na zahteve

| Področje                    | Trenutno stanje                                                                                   | Vrzel                                                                                                                                                                                                                                                                                                        |
| --------------------------- | ------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Prijava okvare              | Zahtevek odpre samo lastnik, skrbnik ali upravljavec opreme. Polja: vrsta, naslov, opis, nujnost. | Ni obrazca za končnega uporabnika, kode QR, javnega obrazca, prijave po e-pošti. Ni strukturiranih polj (kdaj se pojavi, vpliv, varnost). Fotografije šele po odprtju zahtevka; video ni dovoljen. Ni enolične številke primera za komunikacijo navzven, ni zaznavanja podvojenih in ponavljajočih se okvar. |
| E-pošta                     | Samo odhodna obvestila.                                                                           | Prejeta e-pošta se ne shranjuje, ne povezuje in ne razvršča.                                                                                                                                                                                                                                                 |
| Servisna dokumentacija      | Izvedba = datum, izid, prosto besedilo; dokumenti posebej.                                        | Ni korakov, porabljenih delov, časa, končne diagnoze, vzroka, servisnega poročila v PDF.                                                                                                                                                                                                                     |
| Rezervni deli               | Samo katalog dobaviteljev.                                                                        | Ni seznama delov podjetja, porabe, cen, stanja naročila in dobavnih rokov.                                                                                                                                                                                                                                   |
| Analitika                   | Števci na pregledu.                                                                               | Ni šifranta modelov (prosto besedilo), stroškov, nabavnih cen, ocen zadovoljstva, primerjav.                                                                                                                                                                                                                 |
| Vloge                       | Štiri vloge organizacije + zunanji serviser na zahtevek.                                          | Ni končnega uporabnika (prijavitelja pri stranki), serviserja kot člana podjetja, produktnega vodje, vodje servisa s KPI. Proizvajalec je samo dobavitelj v katalogu.                                                                                                                                        |
| Stranke in nameščena oprema | Oprema je vedno last organizacije, ki jo vnese; stranke podjetja niso posebna entiteta.           | Podjetje ne more voditi nameščene opreme pri več strankah z ločenimi lokacijami, kontakti in dostopom osebja strank.                                                                                                                                                                                         |
| Hitrost obdelave            | Nujnost »običajna/nujno«; dnevni opomniki o rokih.                                                | Ni ocene nujnosti, samodejne dodelitve, rokov odziva, nadzorne plošče serviserja, opomnikov za neposodobljene primere.                                                                                                                                                                                       |
| Navodila in videi           | Dokumenti pri napravi.                                                                            | Ni knjižnice po modelih, videov, predlogov v nalogi, ocen koristnosti.                                                                                                                                                                                                                                       |
| Iskanje                     | Iskanje po seznamu opreme, zahtevkov in kataloga.                                                 | Ni skupnega iskanja po napravah, serijskih številkah, strankah, nalogah, prijavah in e-pošti.                                                                                                                                                                                                                |
| Izvozi                      | CSV opreme.                                                                                       | Ni izvoza v Excel in PDF za naloge, prijave, poročila in analitiko.                                                                                                                                                                                                                                          |
| Jeziki                      | Slovenščina v komponentah.                                                                        | Ni kataloga besedil za poznejše jezike.                                                                                                                                                                                                                                                                      |

### 3.7 Kje je mogoče dodajati brez motenj

- **Nove tabele** za prijave okvar, e-pošto, korake, dele, čas, znanje in analitiko; obstoječe tabele dobijo samo
  nova neobvezna polja.
- **Novi zavihki** na obstoječi strani servisne naloge (»E-pošta«, »Koraki«, »Deli in čas«); vsebina obstoječih kartic
  ostane.
- **Nove vloge** se dodajo k obstoječim štirim; obstoječi uporabniki obdržijo svoje pravice.
- **Statusi zahtevkov** ostanejo; prijava okvare ima svoje statuse, ki se usklajujejo z zahtevkom.
- **Zastavice funkcij** na ravni organizacije omogočijo, da se novi moduli vklopijo najprej pri pilotni stranki.
- **Obstoječi mehanizmi** se ponovno uporabijo: dokumenti in preverjanje datotek, obvestila in e-poštna vrsta,
  revizijska sled, časovnica zahtevka, povabila, testno okolje baze.

---

## 4. Načela nadgradnje

1. **Dodajanje namesto zamenjave.** Migracije samo dodajajo tabele, polja in funkcije. Brisanje ali preimenovanje
   obstoječih struktur ni predvideno.
2. **Postopna objava.** Vsak modul ima zastavico na ravni organizacije (`organization_features`). Brez vklopa se
   uporabniku nič ne spremeni.
3. **Varnost v bazi.** Vsaka nova tabela ima RLS; dovoljenja se preverjajo v bazi, na strežniku in v vmesniku, kot doslej.
4. **Brez podvojenega vnosa.** Podatki o napravi, stranki in lokaciji se pri prijavi, e-pošti in analitiki prevzamejo iz
   obstoječih zapisov.
5. **Slovenščina kot privzeti jezik.** Vsa nova besedila gredo v jezikovni katalog; obstoječa se prenašajo postopoma.
6. **Varstvo podatkov že v zasnovi.** Najmanj osebnih podatkov, opredeljen rok hrambe, anonimizirana analitika za
   zunanje deležnike.
7. **Merljivost.** Vsak modul beleži časovne žige, ki jih potrebujejo kazalniki iz poglavja 14.
8. **Pojasnljivost.** Samodejni predlogi (nujnost, kategorija, ujemanje e-pošte, priporočila) vedno prikažejo razlog in jih
   je mogoče ročno spremeniti.

---

## 5. Prednostni seznam izboljšav po fazah

Razvrstitev upošteva učinek na cilje, tveganje za obstoječe uporabnike in odvisnosti.

| Prednost | Izboljšava                                                           | Faza | Učinek                      | Tveganje                            |
| -------- | -------------------------------------------------------------------- | ---- | --------------------------- | ----------------------------------- |
| 1        | Prijava okvare v 2–3 minutah s številko primera in statusom          | 1    | zelo velik                  | nizko                               |
| 2        | Fotografije in video pri prijavi, dopolnjevanje brez podvajanja      | 1    | velik                       | nizko                               |
| 3        | Koda QR na napravi s predizpolnjenim obrazcem                        | 1    | velik                       | srednje (javni dostop)              |
| 4        | Šifrant proizvajalcev in modelov naprav, povezava obstoječe opreme   | 1    | velik (osnova za analitiko) | nizko                               |
| 5        | Zaznavanje podvojenih in ponavljajočih se okvar                      | 1    | srednji                     | nizko                               |
| 6        | Zavihek »E-pošta«, ročni uvoz, kategorije, samodejno ujemanje        | 2    | velik                       | nizko                               |
| 7        | Stranke in nameščena oprema, vloge                                   | 3    | zelo velik (pogoj za 8–11)  | srednje (dovoljenja)                |
| 8        | Ocena nujnosti, kategorija, dodelitev serviserju, roki odziva        | 4    | zelo velik                  | srednje                             |
| 9        | Nadzorna plošča serviserja, opomniki za neposodobljene primere       | 4    | velik                       | nizko                               |
| 10       | Rezervni deli: poraba, cene, stanje naročila, dobavni roki; čas dela | 4    | velik                       | nizko                               |
| 11       | Globalno iskanje                                                     | 4    | srednji                     | nizko                               |
| 12       | Vodeni servisni potek, znane napake, interna vprašanja               | 5    | velik                       | nizko                               |
| 13       | Servisno poročilo v PDF, izvoz seznamov v Excel                      | 5    | srednji                     | nizko                               |
| 14       | Knjižnica navodil in videov s predlogi v nalogi                      | 6    | velik (dolgoročno)          | srednje (vsebine, avtorske pravice) |
| 15       | Analitika zanesljivosti, »vrednost za denar«, opozorila              | 7    | velik (dolgoročno)          | srednje (kakovost podatkov)         |
| 16       | Dostop proizvajalcev in dobaviteljev                                 | 8    | srednji                     | srednje (pogodbe, zasebnost)        |
| 17       | Povezava z nabiralnikom in posredovanje na servisni naslov           | 8    | srednji                     | srednje (ponudnik še ni izbran)     |

---

## 6. Funkcionalne specifikacije modulov

### 6.1 Modul M1 — Prijava okvare (faza 1)

**Namen:** vsak, ki opazi okvaro, jo prijavi v največ 2–3 minutah, dobi številko primera in lahko spremlja stanje.

**Kanali prijave**

| Kanal                                   | Kdo                                               | Kako                                                                                                                       |
| --------------------------------------- | ------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------- |
| Aplikacija (splet in mobilni brskalnik) | prijavljeni uporabniki z dovoljenjem za prijavo   | gumb »Prijavi okvaro« na seznamu opreme, na strani naprave in na pregledu                                                  |
| Koda QR na napravi                      | kdorkoli z dostopom do naprave (tudi brez računa) | koda odpre javni obrazec s predizpolnjenim proizvajalcem, modelom, serijsko številko in lokacijo                           |
| E-pošta                                 | stranke, ki pišejo na servisni naslov             | v fazi 2 se iz uvoženega sporočila ustvari prijava (»Ustvari prijavo iz e-pošte«); samodejni prejem v fazi 8               |
| Mobilna naprava                         | vsi                                               | isti obrazec, prilagojen telefonu; fotografiranje in snemanje neposredno s kamero; namestitev kot spletna aplikacija (PWA) |
| Telefon                                 | servisna služba                                   | serviser ali vodja vnese prijavo v imenu stranke (kanal »telefon«)                                                         |

**Polja obrazca** (oznake, kot jih vidi uporabnik)

| Oznaka                                  | Obvezno                      | Opomba                                                                                               |
| --------------------------------------- | ---------------------------- | ---------------------------------------------------------------------------------------------------- |
| Naprava                                 | da                           | izbira iz registra (iskanje po nazivu, inventarni ali serijski številki); pri kodi QR že izbrana     |
| Proizvajalec, Model, Serijska številka  | samodejno                    | prevzeto iz naprave; če naprave ni v registru, »Naprave ni na seznamu« odpre tri polja za ročni vnos |
| Datum nakupa ali namestitve             | samodejno                    | prevzeto iz naprave; urejanje samo za prijave brez naprave v registru                                |
| Lokacija                                | samodejno                    | prevzeto iz naprave, mogoče popraviti                                                                |
| Opis okvare                             | da                           | 10–2000 znakov; namig: »Kaj se dogaja? Ali se prikaže sporočilo ali koda napake?«                    |
| Kdaj se okvara pojavi                   | da                           | Vedno · Občasno · Ob vklopu · Med uporabo · Po padcu ali udarcu · Drugo                              |
| Vpliv na delo                           | da                           | Naprava ne deluje · Deluje z omejitvami · Deluje normalno                                            |
| Ali je nadaljnja uporaba lahko nevarna? | da                           | Da · Ne · Ne vem — ob »Da« se prikaže opozorilo (spodaj)                                             |
| Fotografije ali video                   | ne                           | do 5 datotek (JPEG, PNG, WebP, HEIC, MP4, MOV); prikaz napredka nalaganja                            |
| Predlagani ukrep                        | ne                           | Prosim za obisk serviserja · Prosim za nadomestno napravo · Prosim za klic · Drugo                   |
| Ime in priimek, E-pošta, Telefon        | samo pri prijavi brez računa | za povratne informacije; vsaj e-pošta ali telefon                                                    |

Opozorilo ob »Da« pri varnosti: »Če obstaja sum, da je uporaba naprave nevarna za paciente ali uporabnike, naprave
ne uporabljajte in ravnajte po postopku vaše ustanove. Prijava bo obravnavana prednostno.«

Ciljni čas izpolnjevanja: največ 2–3 minute. Obrazec meri čas od odprtja do oddaje (za kazalnik v poglavju 14) in
ima največ tri korake na telefonu: **Naprava → Kaj se dogaja → Slike in kontakt**.

**Številka primera:** `P-LLLL-NNNNNN` (npr. `P-2026-000123`), enolična v celotni platformi. Servisne naloge dobijo
enako obliko `S-2026-000045` poleg obstoječe zaporedne številke znotraj organizacije. Številka je v zadevi vseh
sporočil, zato jo lahko modul E-pošta samodejno prepozna.

**Statusi prijave**

| Status      | Pomen                                                               | Kdo ga nastavi                          |
| ----------- | ------------------------------------------------------------------- | --------------------------------------- |
| Prijavljena | prijava je oddana                                                   | sistem                                  |
| V pregledu  | servis preverja prijavo                                             | serviser ali vodja servisa              |
| Potrjena    | okvara je potrjena, prijava je povezana s servisno nalogo           | serviser ali vodja servisa              |
| V servisu   | povezana naloga je v izvedbi                                        | samodejno iz naloge                     |
| Popravljena | izvedba je zabeležena in potrjena                                   | samodejno iz naloge                     |
| Zaprta      | primer je zaključen                                                 | samodejno ob zaključku naloge ali ročno |
| Zavrnjena   | ni okvare, podvojena prijava ali napačna naprava; razlog je obvezen | serviser ali vodja servisa              |

Prehodi: Prijavljena → V pregledu → Potrjena → V servisu → Popravljena → Zaprta. Iz »Prijavljena« ali »V pregledu«
je mogoča »Zavrnjena«. Iz »Popravljena« je mogoča vrnitev v »V servisu«, če prijavitelj sporoči, da okvara ni
odpravljena (gumb »Okvara ni odpravljena« na strani za sledenje).

**Usklajevanje z obstoječimi statusi naloge** (statusi naloge se ne spremenijo)

| Status naloge (obstoječi)                                           | Status povezane prijave                                                        |
| ------------------------------------------------------------------- | ------------------------------------------------------------------------------ |
| `novo`, `v_usklajevanju`, `termin_potrjen`                          | Potrjena                                                                       |
| `v_izvedbi`                                                         | V servisu                                                                      |
| `caka_na_potrditev`, ali izvedba zabeležena brez potrebne potrditve | Popravljena                                                                    |
| `zakljuceno`                                                        | Zaprta                                                                         |
| `preklicano`                                                        | Zavrnjena (razlog iz preklica) ali vrnitev v »V pregledu« po izbiri serviserja |

**Povezave:** prijavo je mogoče povezati z obstoječo ali novo servisno nalogo (več prijav na eno nalogo), rezervnim
delom (faza 4), garancijskim primerom (faza 4) in komunikacijo s proizvajalcem (e-pošta iz faze 2 ali povpraševanje).

**Podvojene in ponavljajoče se okvare**

- _Podvojena prijava:_ če ima naprava odprto prijavo ali nalogo, obrazec pred oddajo prikaže »Za to napravo že
  obstaja odprta prijava P-2026-000120. Ali želite dodati podatke k njej?« z gumboma »Dodaj k obstoječi« in
  »Vseeno oddaj novo prijavo«.
- _Ponavljajoča se okvara iste naprave:_ nova potrjena prijava z isto kategorijo okvare v 90 dneh po zaključku
  prejšnje (privzeto, nastavljivo) dobi oznako »Ponavljajoča se okvara«.
- _Podobne okvare istega modela ali serije:_ ob potrditvi sistem poišče prijave istega modela (ali iste serije po
  razponu serijskih številk) z isto kategorijo okvare v zadnjih 12 mesecih. Pri vsaj treh primerih (nastavljivo) se
  prikaže »Podobne okvare pri tem modelu: 4 v 12 mesecih« s povezavami in predlogom, naj produktni vodja preveri,
  ali gre za znano napako (faza 5).

**Sledenje in dopolnitve**

- Prijavljeni uporabnik vidi svoje prijave v »Moje prijave«. Prijavitelj brez računa dobi povezavo za sledenje
  (naključen žeton, shranjen samo kot izvleček; velja do zaprtja primera + 30 dni).
- Na strani za sledenje lahko prijavitelj doda opis, fotografije ali video (»Dodaj podatke«). Nova prijava se ne ustvari.
- Ob zaprtju prejme prošnjo za oceno: »Kako ste zadovoljni z rešitvijo?« (1–5 zvezdic in neobvezen komentar).

**Potrditveno sporočilo prijavitelju**

> **Zadeva:** Prejeli smo prijavo okvare P-2026-000123
>
> Pozdravljeni,
>
> prejeli smo vašo prijavo okvare naprave {naziv naprave} (serijska številka {serijska številka}).
>
> Številka primera: **P-2026-000123**
> Pričakovan odziv servisa: do {datum in ura}
>
> Stanje prijave lahko spremljate na povezavi: {povezava}. Na isti povezavi lahko dodate podatke ali fotografije,
> zato nove prijave ni treba oddati.
>
> Če obstaja sum, da je uporaba naprave nevarna, naprave ne uporabljajte in ravnajte po postopku vaše ustanove.
>
> Lep pozdrav,
> {ime podjetja}

Pričakovan odziv se izračuna iz roka odziva za prioriteto (faza 4). Do faze 4 se prikaže besedilo, ki ga nastavi
podjetje (npr. »Odzvali se bomo v enem delovnem dnevu.«). Platforma zaenkrat ne pošilja
e-pošte (P10): potrditev s številko primera in povezavo za sledenje je prikazana na zaslonu (z gumboma »Kopiraj
povezavo« in »Natisni«) in v obvestilih v aplikaciji. Besedilo sporočila zgoraj se uporabi, ko bo pošiljanje vklopljeno.

**Koda QR na napravi**

- Vsaka naprava dobi naključen, preklicljiv žeton (ne identifikator iz baze). Koda vodi na `/p/{žeton}`.
- Javni obrazec prikaže proizvajalca, model, lokacijo in skrajšano serijsko številko (npr. `…4821`), da ne razkrije
  celotnih podatkov naključnemu obiskovalcu.
- Zaščita: Cloudflare Turnstile (že pripravljen za javne obrazce), omejitev števila prijav na IP in napravo, skrita
  past za robote, največja velikost datotek.
- Tisk nalepk: »Natisni kode QR« pri lokaciji ali izbrani opremi ustvari PDF (A4, mreža nalepk z nazivom, inventarno
  številko in kratkim navodilom »Okvara? Skenirajte in prijavite.«).
- Preklic: »Ustvari novo kodo QR« razveljavi staro (npr. če je nalepka poškodovana ali zlorabljena).

**Sprejemni pogoji (izbor)**

- Uporabnik na telefonu odda prijavo prek kode QR v manj kot 3 minutah (merjeno v testu uporabnosti, poglavje 13).
- Vsaka prijava dobi enolično številko in je vidna v revizijski sledi.
- Prijava brez računa nikoli ne razkrije podatkov drugih naprav ali prijav.

### 6.2 Modul M2 — E-pošta pri servisnih nalogah (faza 2)

**Namen:** vsa komunikacija o napravi in primeru je na enem mestu, ob nalogi in napravi.

**Zavihek »E-pošta«** na vsaki servisni nalogi, na strani naprave (vsa sporočila naprave) in na prijavi okvare.

**Dodajanje sporočil brez povezave z nabiralnikom** (vaša odločitev P3)

| Način            | Opis                                                                                                                                                                       |
| ---------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Naloži sporočilo | povleci in spusti datoteko `.eml` ali `.msg` (v Gmailu »Prenesi sporočilo«, v Outlooku »Shrani kot« ali povlecite sporočilo iz nabiralnika na namizje); več datotek hkrati |
| Prilepi besedilo | obrazec s pošiljateljem, prejemniki, datumom, zadevo in besedilom za primere, ko izvoz ni mogoč                                                                            |
| Poveži obstoječe | izbira že uvoženega sporočila iz »Nabiralnika platforme« (sporočila, ki še niso povezana)                                                                                  |

Kasneje (faza 8): posredovanje na namenski servisni naslov in povezava z nabiralnikom (Microsoft 365, Google
Workspace ali IMAP), ko bo ponudnik izbran. Zasnova podatkov je za to že pripravljena (vir sporočila).

**Obdelava naloženega sporočila**

1. Strežnik prebere sporočilo (knjižnici `mailparser` za `.eml` in `@kenjiuno/msgreader` za `.msg`).
2. Shrani izvirnik v zasebno shrambo, priponke kot dokumente (obstoječe preverjanje vrste in velikosti).
3. Besedilo HTML očisti (`sanitize-html`); prikaz je v izoliranem okvirju brez zunanjih slik (brez sledilnih pik).
4. Prepozna podvojena sporočila po glavi `Message-ID`.
5. Izvede samodejno ujemanje (spodaj) in predlaga kategorijo.

**Samodejno ujemanje**

| Prednost | Pravilo                                                                              | Ravnanje                                 |
| -------- | ------------------------------------------------------------------------------------ | ---------------------------------------- |
| 1        | številka primera `P-…` ali `S-…` v zadevi ali besedilu                               | samodejna povezava                       |
| 2        | številka naročila (naročilnica, ponudba), ki je vpisana pri nalogi ali naročilu dela | samodejna povezava, če je zadetek en sam |
| 3        | serijska številka naprave (normalizirana: brez presledkov in vezajev, velike črke)   | predlog: naprava in njene odprte naloge  |
| 4        | ime stranke ali domena pošiljatelja, ki ustreza stranki                              | predlog: stranka in njene odprte naloge  |

Predlogi se zbirajo v »Predlogi povezav« s pojasnilom (npr. »Ujemanje: serijska številka SN-4821 v zadevi«).
Uporabnik jih potrdi ali zavrne z enim klikom. Zavrnjeni predlogi se ne ponovijo. Vsaka povezava hrani vir
(ročno, samodejno, potrjen predlog) in pravilo ujemanja.

**Prikaz na zavihku:** datum prejema, pošiljatelj, zadeva, kategorija, status, ikona priponk (hiter prenos), oznaka
»samodejno povezano«; filtri po kategoriji in statusu; razvrstitev po datumu; prikaz celotne niti (po `In-Reply-To`
in `References`).

**Kategorije:** Prijava okvare · Komunikacija s stranko · Ponudba dobavitelja · Naročilo delov · Potrditev popravila ·
Garancijski primer · Proizvajalec · Drugo. Predlog kategorije po ključnih besedah (npr. »ponudba«, »naročilnica«,
»garancija«), uporabnik jo lahko spremeni.

**Statusi sporočila:** Novo · Pregledano · Zahteva odgovor · Rešeno.

**Dejanja:** »Ustvari prijavo iz e-pošte« (izpolni obrazec iz sporočila), »Ustvari nalogo«, »Poveži z napravo«,
»Odstrani povezavo« (sporočilo ostane v nabiralniku platforme), »Prenesi izvirnik«.

**Varstvo podatkov:** opozorilo ob nalaganju »E-pošta lahko vsebuje osebne podatke. Ne nalagajte sporočil s podatki
o pacientih.«; dostop imajo samo člani z dovoljenjem za nalogo; rok hrambe po pravilniku podjetja (poglavje 6.9).

**Sprejemni pogoji (izbor)**

- Sporočilo s številko primera v zadevi se poveže brez posredovanja uporabnika.
- Serviser na zavihku naprave vidi vsa sporočila, povezana z napravo in njenimi nalogami, kronološko.

### 6.3 Modul M3 — Stranke, nameščena oprema in vloge (faza 3)

**Namen:** podjetje vodi nameščeno opremo pri vseh svojih strankah v eni organizaciji; serviserji podjetja delajo z
vsemi nalogami brez povabila za vsak zahtevek; osebje stranke vidi samo opremo in prijave svoje ustanove.

- **Stranke** (`customers`): naziv, vrsta stranke (bolnišnica, zdravstveni dom, fizioterapija, zasebna ambulanta, dom
  za starejše, drugo), regija (statistične regije Slovenije), naslov, davčna številka, kontaktne osebe za servis.
- **Nameščena oprema:** naprava v registru dobi stranko in lokacijo pri stranki (oddelek, prostor). Obstoječa oprema
  brez stranke ostane oprema organizacije (npr. zdravstvena ustanova z lastnim servisom).
- **Osebje stranke:** končni uporabnik dobi račun z dostopom samo do naprav in prijav svoje stranke (po želji samo
  svojega oddelka). Za večino prijav računa ni treba: prijava prek kode QR ali spletnega obrazca.
- **Nove vloge** (poglavje 8): Končni uporabnik, Serviser, Produktni vodja, Vodja servisa. Obstoječe vloge ostanejo.
- **Zunanji serviserji na zahtevek** (obstoječa možnost) ostanejo za podizvajalce.
- **Pogled stranke:** stran stranke z vso nameščeno opremo, odprtimi prijavami in nalogami, zgodovino servisa in
  e-pošto; izvoz zgodovine za stranko (PDF).
- **Povezava s prodajo in razpisi:** analitika zanesljivosti po modelih (faza 7) je dostopna produktnim vodjem in
  vodstvu kot podlaga za izbor izdelkov za uvoz in za ponudbe na razpisih.

### 6.4 Modul M4 — Hitrejši tok od okvare do popravila (faza 4)

**Ocena nujnosti in prioriteta** (pravila, vidna in nastavljiva vodji servisa)

| Pogoj                                          | Prioriteta    |
| ---------------------------------------------- | ------------- |
| »Ali je nadaljnja uporaba lahko nevarna?« = Da | P1 – Kritično |
| Naprava ne deluje in ima kritičnost »visoka«   | P1 – Kritično |
| Naprava ne deluje                              | P2 – Visoka   |
| Deluje z omejitvami                            | P3 – Srednja  |
| Deluje normalno / samo opozorilo               | P4 – Nizka    |

Kritičnost naprave (nizka, srednja, visoka) določi stranka ali vodja servisa pri napravi. Serviser lahko prioriteto
spremeni z razlogom; sprememba je zabeležena.

**Predlog kategorije okvare:** šifrant kategorij (Napajanje in baterija · Zaslon in upravljanje · Senzorji in sonde ·
Mehanski deli · Programska oprema · Kabli in dodatna oprema · Hlajenje in ventilacija · Kalibracija in meritve ·
Drugo). Predlog po ključnih besedah v opisu in po znanih napakah modela; prikaz »Predlagano, ker: …«.

**Dodelitev serviserju:** pravila po regiji stranke, kategoriji naprave, usposobljenosti za model in trenutni
obremenitvi (najmanj odprtih nalog). Vodja servisa lahko dodelitev spremeni; serviser dobi obvestilo.

**Roki odziva (SLA):** profil po prioriteti (npr. P1: odziv 4 ure, P2: 1 delovni dan …; vrednosti nastavi podjetje,
po potrebi posebej za stranko). Prikaz preostalega časa na nalogi in nadzorni plošči; opozorilo pred iztekom in ob prekoračitvi.

**Nadzorna plošča serviserja** (podrobno v poglavju 9): Nujno · Moje odprte naloge · Čaka na rezervni del ·
Brez posodobitve · Nevarna nadaljnja uporaba · Današnji termini. Vodja servisa vidi enako za vse serviserje in
obremenitev po serviserju.

**Opomniki za neposodobljene primere:** če naloga ni bila posodobljena v nastavljenem času (privzeto P1: 4 ure,
P2: 1 delovni dan, P3: 3 delovne dni, P4: 5 delovnih dni), prejme opomnik serviser, ob ponovni prekoračitvi še
vodja servisa. Pogostost preverjanja: vsakih 15 minut prek razširitve `pg_cron` v Supabase (razpoložljivost preverimo v
fazi 0), ker Vercel Hobby izvaja opravila le enkrat na dan.

**Rezervni deli**

- Seznam delov podjetja: številka dela, naziv, proizvajalec, združljivi modeli, nabavna cena, običajen dobavni rok,
  dobavitelj, neobvezna povezava na izdelek v katalogu.
- Pri nalogi: »Potreben del« → stanje Potreben · Naročen · Na poti · Prispel · Vgrajen · Vrnjen; pričakovan datum;
  številka naročila (za ujemanje e-pošte).
- Poraba: količina, cena na enoto, vir (zaloga, naročilo, garancija).
- Dobavni rok se izračuna iz dejanskih datumov naročila in prispetja (za analitiko).

**Čas dela:** vnosi časa (datum, trajanje, vrsta: delo · pot · čakanje, korak postopka); seštevek na nalogi.

**Garancijski primeri:** pri nalogi »Garancijski primer« s številko zahtevka pri proizvajalcu, statusom (Odprt ·
Poslan proizvajalcu · Odobren · Zavrnjen · Zaključen) in kritimi stroški.

**Globalno iskanje:** polje »Iskanje« v zgornji vrstici (tudi bližnjica Ctrl + K) za naprave, serijske in inventarne
številke, stranke, naloge, prijave in e-pošto; rezultati po skupinah; samo zapisi, ki jih uporabnik sme videti.

### 6.5 Modul M5 — Vodeni servisni potek (faza 5)

**Zavihek »Koraki«** na servisni nalogi. Koraki so privzeto:

| #   | Korak                     | Kaj se zabeleži                                                                                 |
| --- | ------------------------- | ----------------------------------------------------------------------------------------------- |
| 1   | Prijava prejeta           | povezane prijave, prva ocena                                                                    |
| 2   | Začetna diagnoza          | ugotovitve, kategorija okvare, fotografije                                                      |
| 3   | Pregled zgodovine naprave | samodejni povzetek: prejšnje okvare, izvedbe, ponavljajoče se okvare                            |
| 4   | Pregled navodil           | odprti viri (iz modula M6)                                                                      |
| 5   | Določitev rezervnih delov | potrebni deli, naročila                                                                         |
| 6   | Izvedba popravila         | opis dela, porabljeni deli, čas, fotografije                                                    |
| 7   | Testiranje                | izvedeni preizkusi in rezultati (npr. funkcionalni preizkus, meritve po navodilih proizvajalca) |
| 8   | Dokumentacija             | servisno poročilo, priloge                                                                      |
| 9   | Zaključek                 | končna diagnoza, vzrok, rešitev, priporočilo stranki                                            |

Vsak korak ima status Ni začet · V teku · Opravljen · Preskočen (z obveznim razlogom), opombe, fotografije, čas in
izvajalca. Vodja servisa lahko za vrsto naloge (npr. popravilo, varnostno-tehnični pregled) nastavi, kateri koraki so
obvezni pred zabeležbo izvedbe. Obstoječi gumb »Zabeleži izvedbo« ostane; ob manjkajočih obveznih korakih prikaže,
kaj manjka.

**Plošča »Pomoč pri tej nalogi«** ob korakih:

- _Znane napake:_ zapisi za isti model ali serijo in kategorijo okvare (simptom, vzrok, rešitev, deli, viri) z oznako
  vira (izkušnje servisa, proizvajalec, servisni bilten).
- _Podobni rešeni primeri:_ zaključene naloge istega modela z enako kategorijo in podobnim opisom (iskanje po
  besedilu z razširitvama `pg_trgm` in `unaccent`), z njihovo končno diagnozo in porabljenimi deli.
- _Navodila, videi, orodja in deli:_ iz modula M6 in seznama delov.
- _Opozorilo:_ »Pri tem modelu je bilo v zadnjih 12 mesecih 4 podobnih okvar« (iz M1).

**Interno vprašanje:** gumb »Ne najdem rešitve – vprašaj« odpre vprašanje za izkušene serviserje, produktnega
vodjo ali proizvajalca (slednje prek povpraševanja ali e-pošte). Vprašanje ima status Odprto · Odgovorjeno · Zaprto;
odgovor je mogoče z enim klikom predlagati kot novo znano napako (potrdi produktni vodja).

**Servisno poročilo (PDF):** povzetek naloge, naprava, stranka, koraki, porabljeni deli, čas, rezultati testiranja,
podpis serviserja (ime in datum) in neobvezna potrditev stranke. Poročilo se shrani kot dokument naloge.

### 6.6 Modul M6 — Pametna pomoč: navodila in videi (faza 6)

**Knjižnica vsebin** (`/app/[org]/znanje`): navodila za uporabo, servisni priročniki, sheme, varnostna opozorila,
servisni bilteni in videi. Razvrščanje po proizvajalcu, modelu (in seriji), kategoriji okvare, vrsti popravila in delu.
Stanja vsebine: Osnutek · Objavljeno · Umaknjeno (umaknjena vsebina ostane v zgodovini nalog, kjer je bila uporabljena).

**Video vsebine:** naslov, trajanje, jezik, koraki z oznakami časa (poglavja), povezani deli in kategorije okvar,
varnostna opozorila. Shranjevanje v zasebni shrambi s kratkotrajnimi povezavami. Za večje datoteke je treba preveriti
omejitve paketa Supabase ali uporabiti ločeno storitev za video; zunanje povezave (npr. neobjavljen video na
platformi za video) so dovoljene z opozorilom o zasebnosti.

**Predlogi v nalogi:** razvrstitev po pravilih: točen model > serija > proizvajalec in kategorija naprave; ujemanje
kategorije okvare in izbranega dela; iskanje po besedilu opisa okvare; višje ocenjene vsebine prej. Vsak predlog
prikaže razlog (»Isti model in del: baterijski modul«).

**Predvajanje v nalogi:** video se predvaja v plošči ob korakih; poglavja za skok na korak; »Označi trenutek«
(osebna oznaka s časom in opombo); osebne opombe so vidne samo avtorju.

**Ocena po popravilu:** »Ali vam je bila vsebina v pomoč?« (Da/Ne, 1–5) in »Predlagaj izboljšavo«. Predlogi gredo v
vrsto produktnega vodje.

**Urejanje brez razvijalca:** produktni vodja nalaga, posodablja (nova različica) in umika vsebine prek vmesnika.

**Avtorske pravice:** navodila proizvajalcev se praviloma uporabljajo samo interno; pred deljenjem s strankami je
treba preveriti pogoje proizvajalca. Pri vsaki vsebini je polje »Vir in pravice uporabe«.

**Kasnejša možnost (ni del ocen):** pomočnik z umetno inteligenco, ki odgovarja samo iz knjižnice vsebin in navaja
vire. Pred uvedbo je potrebna ocena natančnosti na resničnih primerih in pogodba o obdelavi podatkov s ponudnikom.

### 6.7 Modul M7 — Analitika zanesljivosti in vrednosti (faza 7)

**Viri podatkov:** prijave okvar, servisne naloge in izvedbe, porabljeni deli in čas, garancijski primeri, ocene
zadovoljstva, podatki o napravah (model, datumi, nabavna cena), šifrant modelov (pričakovana življenjska doba).
Dodaten vnos ni potreben, razen nabavne cene in pričakovane življenjske dobe, kjer manjkata.

**Kazalniki po napravi in modelu**

| Kazalnik                     | Definicija                                                                              |
| ---------------------------- | --------------------------------------------------------------------------------------- |
| Število prijavljenih okvar   | potrjene prijave (brez zavrnjenih in podvojenih) v obdobju                              |
| Delež ponavljajočih se okvar | potrjene prijave z oznako »ponavljajoča se« / vse potrjene prijave                      |
| Povprečni čas do okvare      | povprečno število dni med zagonom ali prejšnjim popravilom in naslednjo potrjeno okvaro |
| Povprečni čas popravila      | od prijave do izvedbe (koledarski dnevi) in povprečen čas dela (ure)                    |
| Stroški rezervnih delov      | vsota porabljenih delov (brez garancijskih) v obdobju                                   |
| Število servisnih obiskov    | zabeležene izvedbe                                                                      |
| Zadovoljstvo uporabnikov     | povprečna ocena 1–5 in število ocen                                                     |
| Izpad delovanja              | dnevi od prijave z vplivom »ne deluje« do popravila                                     |
| Dobavni rok delov            | povprečje in 90. percentil (dnevi) za dele, uporabljene pri modelu                      |

**Kazalnik »Vrednost za denar« (0–100)** — prikazan vedno skupaj z deli, iz katerih je izračunan:

- _Letni strošek lastništva_ = nabavna cena / pričakovana življenjska doba + (deli + delo) na leto uporabe.
- _Pogostost okvar_ = potrjene okvare na 1 leto uporabe naprave.
- _Razpoložljivost_ = delež časa brez izpada.
- _Dobava delov_ = 90. percentil dobavnega roka.

Vsak del se pretvori v lestvico 0–100 glede na primerljive modele iste kategorije, nato se izračuna tehtano
povprečje (privzete uteži: strošek lastništva 40 %, pogostost okvar 30 %, razpoložljivost 20 %, dobava delov 10 %;
uteži nastavi produktni vodja). Kazalnik se ne prikaže, če je podatkov premalo (privzeto: manj kot 5 naprav ali
manj kot 5 let skupne uporabe); takrat je napis »Premalo podatkov za zanesljivo oceno«.

**Opozorila:** »Pogoste ponavljajoče se okvare«, »Dolgi dobavni roki delov«, »Visoki stroški popravil« (letni strošek
vzdrževanja nad nastavljenim deležem nabavne cene). Pragove nastavi produktni vodja.

**Pomoč pri odločitvah:** pri modelu ali posamezni napravi predlog z razlogi: »Primerno za nakup« · »Primerno za
nadaljnjo uporabo« · »Priporočeno vzdrževanje« · »Razmislite o zamenjavi«, z navedbo podatkov in opombo »Predlog
temelji na podatkih platforme; odločitev ostaja vaša.«

**Izbor izdelkov za uvoz in razpise:** pri modelu je vidno, ali ga podjetje že prodaja ali servisira, koliko naprav
je nameščenih, kakšni so kazalniki in opozorila. Produktni vodja lahko model označi »Primeren za ponudbe«,
»Preveriti pred ponudbo« ali »Ni priporočljiv« z obrazložitvijo; oznaka je vidna pri pripravi ponudb in pozneje v
modulu razpisov.

**Primerjava:** do 4 modeli iste kategorije drug ob drugem (kazalniki, opozorila, število naprav in let uporabe).

**Filtri:** obdobje, regija, vrsta stranke, proizvajalec, model, kategorija naprave.

**Kdo vidi kaj**

- Končni uporabnik stranke: zgodovina okvar in popravil opreme svoje ustanove.
- Vodja servisa, produktni vodja in vodstvo podjetja: analitika vseh strank podjetja.
- Proizvajalec (faza 8): samo zbirni podatki za svoje modele, brez imen strank, in samo kadar skupina vsebuje
  vsaj 3 stranke in 5 naprav.

**Izvedba:** zbirne poizvedbe v materializiranih pogledih, ki se osvežijo ponoči; izvoz v Excel in PDF.

### 6.8 Modul M8 — Dostop proizvajalcev in dobaviteljev (faza 8)

- **Dogovor o deljenju** (`manufacturer_access_grants`): kateri podatki (zbirna statistika okvar, garancijski primeri,
  povratne informacije), za katere modele, s privolitvijo katerih strank, veljavnost.
- Proizvajalec vidi zbirne kazalnike svojih modelov, garancijske primere, ki so mu bili poslani, in odgovore na
  interna vprašanja, naslovljena nanj. Osebnih podatkov in imen strank ne vidi, razen v garancijskem primeru, ki mu
  ga stranka pošlje.
- Proizvajalec lahko objavi servisne biltene in znane napake, ki jih produktni vodja potrdi.

### 6.9 Skupne zahteve

| Zahteva                             | Rešitev                                                                                                                                                                                                                                                                                                            |
| ----------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Moderen, pregleden, mobilen vmesnik | obstoječi oblikovni sistem; obrazci za telefon (en stolpec, veliki gumbi, kamera); namestitev kot spletna aplikacija                                                                                                                                                                                               |
| Nalaganje fotografij, PDF in videov | obstoječi postopek nalaganja z dodatnimi vrstami (HEIC, MP4, MOV, WebM) in ločeno omejitvijo velikosti za video; preverjanje vsebine datoteke                                                                                                                                                                      |
| Iskanje                             | globalno iskanje (M4)                                                                                                                                                                                                                                                                                              |
| Revizijska sled                     | obstoječa `audit_events` za vse nove tabele; časovnica primera prikazuje dogodke v slovenščini                                                                                                                                                                                                                     |
| Obvestila                           | nove vrste: nova prijava, sprememba statusa, dodelitev, opomnik, prekoračen rok odziva, nov predlog povezave e-pošte, odgovor na interno vprašanje                                                                                                                                                                 |
| Izvoz v Excel in PDF                | knjižnici `exceljs` in `@react-pdf/renderer`; izvoz seznamov (prijave, naloge, deli, analitika) in servisnega poročila                                                                                                                                                                                             |
| Jezik                               | jezikovni katalog (`src/i18n/sl`) za nova besedila, postopni prenos obstoječih; jezik profila za poznejše jezike                                                                                                                                                                                                   |
| Varstvo podatkov (GDPR)             | evidenca obdelav, rok hrambe po vrsti podatkov (prijave, e-pošta, fotografije), izbris ali anonimizacija ob izteku, izvoz podatkov posameznika, pogodbe o obdelavi (Supabase, Vercel, ponudnik e-pošte in videa), regija hrambe v EU (preveriti v projektu Supabase), anonimizirana analitika za zunanje deležnike |
| Postopna objava                     | zastavice funkcij po organizaciji                                                                                                                                                                                                                                                                                  |

**Hramba prijav (vaša odločitev P11):** prijave okvar, njihove fotografije in povezane naloge se hranijo neomejeno,
ker so podlaga za analitiko zanesljivosti. Splošna uredba o varstvu podatkov zahteva, da se osebni podatki ne hranijo
dlje, kot je potrebno, zato načrt predlaga: ime, e-pošta in telefon prijavitelja brez računa se po zaprtju primera in
dogovorjenem obdobju (predlog: 2 leti, potrdite s pravnim svetovalcem) samodejno anonimizirajo; tehnični del prijave
ostane. Fotografije, na katerih so lahko osebe, se pred hrambo pregledajo ali obrežejo po navodilih podjetja.

Rok hrambe za druge vrste podatkov (e-pošta, dokumenti) določite skupaj s pravnim svetovalcem; platforma omogoča nastavitev in
samodejni izbris ali anonimizacijo.

---

## 7. Spremembe podatkovnega modela

Imena so v programski obliki. Vse spremembe so dodajne; vsaka nova tabela ima RLS, revizijsko sled in teste
dovoljenj v obstoječem testnem okolju (`npm run test:db`).

### 7.1 Nove entitete

| Tabela                       | Faza | Namen                             | Ključna polja                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| ---------------------------- | ---- | --------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `organization_features`      | 0    | zastavice funkcij                 | `organization_id`, `feature_key`, `enabled`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `manufacturers`              | 1    | šifrant proizvajalcev             | `name`, `normalized_name`, `website`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `device_models`              | 1    | šifrant modelov                   | `manufacturer_id`, `name`, `model_code`, `category`, `expected_service_life_years`, `reference_price_eur`, `status`                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `device_model_series`        | 1    | serije po serijskih številkah     | `device_model_id`, `label`, `serial_prefix` ali `serial_from`/`serial_to`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `fault_categories`           | 1    | šifrant kategorij okvar           | `code`, `label_sl`, `sort_order`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| `fault_reports`              | 1    | prijave okvar                     | `reference` (P-…), `organization_id`, `equipment_id`, `channel`, posnetek naprave (`manufacturer_name`, `model`, `serial_number`, `installed_on`), `description`, `occurrence`, `impact`, `safety_risk`, `suggested_action`, `fault_category_id`, `priority`, `status`, `rejection_reason`, `duplicate_of_id`, `service_request_id`, `is_recurring`, `reporter_user_id` ali kontakt (`reporter_name`, `reporter_email`, `reporter_phone`), `tracking_token_hash`, `form_seconds`, `satisfaction_rating`, `satisfaction_comment`, časovni žigi po statusih |
| `fault_report_updates`       | 1    | dopolnitve prijavitelja           | `fault_report_id`, `body`, `author`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `equipment_report_tokens`    | 1    | žetoni QR                         | `equipment_id`, `token_hash`, `created_at`, `revoked_at`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `email_messages`             | 2    | uvožena sporočila                 | `organization_id`, `message_id_header`, `from_address`, `to_addresses`, `cc_addresses`, `subject`, `sent_at`, `body_text`, `raw_storage_path`, `source` (`upload`, `paste`, `forward`, `mailbox`), `category`, `status`, `thread_key`, `uploaded_by`                                                                                                                                                                                                                                                                                                      |
| `email_links`                | 2    | povezave sporočil                 | `email_id`, `entity_type` (`service_request`, `fault_report`, `equipment`, `warranty_case`, `part_order`), `entity_id`, `link_source` (`manual`, `auto`, `suggestion_accepted`), `matched_rule`, `matched_value`                                                                                                                                                                                                                                                                                                                                          |
| `email_link_suggestions`     | 2    | predlogi povezav                  | `email_id`, `entity_type`, `entity_id`, `matched_rule`, `status` (`pending`, `accepted`, `rejected`)                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `customers`                  | 3    | stranke podjetja                  | `organization_id`, `name`, `customer_type`, `region`, `address`, `tax_number`, `notes`, `archived_at`                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `customer_contacts`          | 3    | kontaktne osebe strank            | `customer_id`, `full_name`, `email`, `phone`, `role_label` (osebni podatki: dostop po vlogah, izbris ob koncu sodelovanja)                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `product_assessments`        | 7    | oznake modelov za izbor izdelkov  | `organization_id`, `device_model_id`, `assessment` (`suitable_for_offers`, `check_before_offer`, `not_recommended`), `reason`, `assessed_by`, `assessed_at`                                                                                                                                                                                                                                                                                                                                                                                               |
| `sla_profiles`               | 4    | roki odziva                       | `organization_id`, `priority`, `response_minutes`, `resolution_minutes`, `stale_after_minutes`, delovni čas                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `routing_rules`              | 4    | dodelitev                         | `organization_id`, pogoji (regija, kategorija, model), cilj (serviser ali skupina)                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| `technician_skills`          | 4    | usposobljenost                    | `user_id`, `device_model_id` ali `category`, `level`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `parts`                      | 4    | rezervni deli                     | `organization_id`, `part_number`, `name`, `manufacturer_id`, `unit_cost_eur`, `typical_lead_days`, `supplier_name`, `catalog_product_id`                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `part_compatibility`         | 4    | združljivost delov                | `part_id`, `device_model_id`, `device_model_series_id`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `part_orders`                | 4    | potrebni in naročeni deli         | `service_request_id`, `part_id`, `quantity`, `status` (`needed`, `ordered`, `in_transit`, `arrived`, `installed`, `returned`), `order_number`, `ordered_at`, `expected_at`, `arrived_at`                                                                                                                                                                                                                                                                                                                                                                  |
| `part_usages`                | 4    | porabljeni deli                   | `service_request_id`, `part_id`, `quantity`, `unit_cost_eur`, `source` (`stock`, `order`, `warranty`)                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `time_entries`               | 4    | čas dela                          | `service_request_id`, `user_id`, `work_date`, `minutes`, `kind` (`work`, `travel`, `waiting`), `step_key`                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `warranty_cases`             | 4    | garancijski primeri               | `service_request_id`, `manufacturer_id`, `claim_number`, `status`, `covered_amount_eur`                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `service_task_steps`         | 5    | koraki postopka                   | `service_request_id`, `step_key`, `status`, `notes`, `minutes`, `completed_by`, `completed_at`, `skip_reason`                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| `step_templates`             | 5    | obvezni koraki po vrsti naloge    | `organization_id`, `request_type`, `step_key`, `required`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `known_faults`               | 5    | znane napake                      | `device_model_id`, `device_model_series_id`, `fault_category_id`, `symptom`, `cause`, `solution`, `severity`, `source`, `status` (`draft`, `confirmed`, `retired`)                                                                                                                                                                                                                                                                                                                                                                                        |
| `internal_questions`         | 5    | interna vprašanja                 | `service_request_id`, `asked_by`, `audience` (`experts`, `product_manager`, `manufacturer`), `question`, `status`, `known_fault_id`                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `internal_answers`           | 5    | odgovori                          | `question_id`, `author_id`, `body`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| `knowledge_items`            | 6    | navodila, sheme, opozorila, videi | `organization_id`, `kind`, `title`, `language`, `version`, `status`, `storage_path` ali `external_url`, `duration_seconds`, `rights_note`, `visibility` (`internal`, `customers`)                                                                                                                                                                                                                                                                                                                                                                         |
| `knowledge_targets`          | 6    | razvrstitev                       | `knowledge_item_id`, `device_model_id`, `device_model_series_id`, `fault_category_id`, `part_id`, `repair_type`                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| `video_chapters`             | 6    | poglavja videa                    | `knowledge_item_id`, `start_seconds`, `title`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| `knowledge_bookmarks`        | 6    | osebne oznake in opombe           | `user_id`, `knowledge_item_id`, `position_seconds`, `note`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `knowledge_feedback`         | 6    | ocene in predlogi                 | `knowledge_item_id`, `service_request_id`, `helpful`, `rating`, `comment`, `suggestion`, `status`                                                                                                                                                                                                                                                                                                                                                                                                                                                         |
| `analytics_settings`         | 7    | pragovi in uteži                  | `organization_id`, ključ, vrednost                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| `mv_model_reliability`       | 7    | materializiran pogled             | kazalniki po modelu in obdobju                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| `manufacturer_access_grants` | 8    | dostop proizvajalcev              | `manufacturer_organization_id`, `device_model_id`, `customer_organization_id` (privolitev), `scopes`, `valid_to`                                                                                                                                                                                                                                                                                                                                                                                                                                          |

### 7.2 Nova polja v obstoječih tabelah

| Tabela                     | Nova polja                                                                                                                                                                                                                                                                                 |
| -------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `organizations`            | `case_reference_prefix`                                                                                                                                                                                                                                                                    |
| `locations`                | `customer_id` (lokacija pri stranki), `region`, `address`                                                                                                                                                                                                                                  |
| `equipment`                | `customer_id`, `device_model_id`, `device_model_series_id`, `purchase_price_eur`, `installed_on`, `criticality` (`low`, `medium`, `high`)                                                                                                                                                  |
| `service_requests`         | `case_reference` (S-…), `priority_level` (P1–P4, poleg obstoječega `priority`), `fault_category_id`, `assigned_technician_id`, `sla_response_due_at`, `sla_resolution_due_at`, `first_response_at`, `last_activity_at`, `final_diagnosis`, `root_cause`, `order_number`, `customer_rating` |
| `completion_records`       | `labour_minutes`, `parts_cost_eur` (izračunano), `first_time_fix`                                                                                                                                                                                                                          |
| `documents`                | `fault_report_id`, `email_id`, `knowledge_item_id`; dodatne vrste MIME za video in HEIC                                                                                                                                                                                                    |
| `organization_memberships` | `customer_id` (končni uporabnik stranke), `location_ids` (neobvezna omejitev po lokacijah)                                                                                                                                                                                                 |
| `notifications`            | nove vrste (`fault_report`, `sla_warning`, `stale_case`, `email_suggestion`, `question_answer`)                                                                                                                                                                                            |

Obstoječe polje `service_requests.priority` (`normal`, `urgent`) ostane zaradi združljivosti; novo polje
`priority_level` (P1–P4) ga dopolnjuje. Preslikava: `urgent` → P2, `normal` → P3.

### 7.3 Relacije (povzetek)

```text
manufacturers 1─n device_models 1─n device_model_series
device_models 1─n equipment ─n─1 organizations (stranka)
equipment 1─n fault_reports n─1 service_requests (servisna naloga)
service_requests 1─n service_task_steps, part_orders, part_usages, time_entries, internal_questions, warranty_cases
email_messages 1─n email_links ─> service_requests | fault_reports | equipment | warranty_cases | part_orders
device_models 1─n known_faults, knowledge_targets, part_compatibility
organizations (podjetje) 1─n customers 1─n locations, equipment, customer_contacts
```

### 7.4 Dovoljenja v bazi (načelo)

- Člani podjetja z internimi vlogami vidijo vse stranke svoje organizacije (obstoječi `is_org_member`).
- Nova pomožna funkcija `private.can_view_customer(customer_id)` vrne `true` za interne člane organizacije in za
  končne uporabnike, katerih članstvo je vezano na to stranko. Uporabi se v pravilih RLS za opremo, naloge, prijave,
  dokumente in e-pošto, poleg obstoječih `is_org_member` in `can_view_request`.
- Javni obrazec QR in stran za sledenje ne uporabljata neposrednega dostopa do tabel: vse gre prek strežniških
  funkcij, ki preverijo žeton in vrnejo samo dovoljene podatke.
- Proizvajalci berejo samo zbirne poglede z minimalno velikostjo skupine.

---

## 8. Vloge in dovoljenja

### 8.1 Pregled vlog

| Vloga (prikaz v vmesniku)      | Programsko ime                                         | Organizacija              | Nova / obstoječa |
| ------------------------------ | ------------------------------------------------------ | ------------------------- | ---------------- |
| Lastnik                        | `owner`                                                | vse                       | obstoječa        |
| Skrbnik                        | `admin`                                                | vse                       | obstoječa        |
| Upravljavec opreme             | `equipment_manager`                                    | podjetje ali ustanova     | obstoječa        |
| Pregledovalec                  | `viewer`                                               | vse                       | obstoječa        |
| Končni uporabnik               | `end_user` (članstvo vezano na stranko)                | podjetje (osebje stranke) | nova             |
| Serviser                       | `technician`                                           | podjetje                  | nova             |
| Produktni vodja                | `product_manager`                                      | podjetje                  | nova             |
| Vodja servisa                  | `service_manager`                                      | podjetje                  | nova             |
| Zunanji serviser (na zahtevek) | dodelitev                                              | –                         | obstoječa        |
| Proizvajalec ali dobavitelj    | člani organizacije proizvajalca z dogovorom o deljenju | proizvajalec              | razširjena       |

### 8.2 Matrika dovoljenj (novi in spremenjeni moduli)

Legenda: ✔ dovoljeno · (l) samo lastni zapisi · (s) samo podatki lastne stranke · (z) zbirni podatki · — ni dovoljeno

| Dejanje                                        | Končni uporabnik (osebje stranke) | Serviser | Produktni vodja | Vodja servisa | Lastnik, skrbnik |   Proizvajalec    |
| ---------------------------------------------- | :-------------------------------: | :------: | :-------------: | :-----------: | :--------------: | :---------------: |
| Prijaviti okvaro                               |               ✔ (s)               |    ✔     |        —        |       ✔       |        ✔         |         —         |
| Videti naprave                                 |               ✔ (s)               |    ✔     |        ✔        |       ✔       |        ✔         |         —         |
| Spremljati stanje prijave                      |             ✔ (l, s)              |    ✔     |        —        |       ✔       |        ✔         |         —         |
| Oceniti rešitev                                |               ✔ (l)               |    —     |        —        |       —       |        —         |         —         |
| Triaža, potrditev, zavrnitev prijave           |                 —                 |    ✔     |        —        |       ✔       |        ✔         |         —         |
| Voditi servisno nalogo, korake, diagnozo       |                 —                 |    ✔     |        —        |       ✔       |        ✔         |         —         |
| Beležiti dele in čas                           |                 —                 |    ✔     |        —        |       ✔       |        ✔         |         —         |
| E-pošta: nalaganje, povezovanje                |                 —                 |    ✔     |        —        |       ✔       |        ✔         |         —         |
| Uporabljati navodila in videe                  |        po vidnosti vsebine        |    ✔     |        ✔        |       ✔       |        ✔         |         —         |
| Urejati šifrant modelov, znane napake, vsebine |                 —                 | predlog  |        ✔        |       ✔       |        ✔         | predlog (bilteni) |
| Urejati stranke in nameščeno opremo            |                 —                 |    ✔     |        —        |       ✔       |        ✔         |         —         |
| Zgodovina okvar opreme lastne ustanove         |               ✔ (s)               |    —     |        —        |       —       |        —         |         —         |
| Analitika vseh strank, KPI, stroški            |                 —                 |    —     |        ✔        |       ✔       |        ✔         |         —         |
| Obremenitev serviserjev                        |                 —                 |    —     |        —        |       ✔       |        ✔         |         —         |
| Oznake modelov za izbor izdelkov               |                 —                 |    —     |        ✔        |       —       |        ✔         |         —         |
| Dodelitev nalog, pravila, roki odziva          |                 —                 |    —     |        —        |       ✔       |        ✔         |         —         |
| Zbirna statistika okvar lastnih modelov        |                 —                 |    —     |        —        |       —       |        —         |        (z)        |
| Garancijski primeri, poslani proizvajalcu      |                 —                 |    ✔     |        —        |       ✔       |        ✔         |    ✔ (poslani)    |

Obstoječe vloge obdržijo vse sedanje pravice (glej `docs/permission-matrix.md`). Vsa dejanja se preverijo v bazi.

---

## 9. Uporabniški vmesnik: ključni zasloni

Opisi so na ravni žičnih modelov. Vsa besedila so taka, kot jih vidi uporabnik.

### 9.1 Prijava okvare prek kode QR (telefon)

```text
┌──────────────────────────────┐
│ Prijava okvare               │
│ Korak 1 od 3 · Naprava       │
│ ┌──────────────────────────┐ │
│ │ Terapevtski ultrazvok    │ │
│ │ Proizvajalec X · TU-2    │ │
│ │ Serijska št.: …4821      │ │
│ │ Lokacija: Fizioterapija  │ │
│ └──────────────────────────┘ │
│ [ To ni prava naprava ]      │
│                              │
│ ⚠ Za to napravo že obstaja   │
│ odprta prijava P-2026-000120.│
│ [ Dodaj k obstoječi ]        │
│                              │
│ [        Naprej        ]     │
└──────────────────────────────┘
Korak 2: Kaj se dogaja (opis, Kdaj se okvara pojavi, Vpliv na delo, Ali je nadaljnja uporaba lahko nevarna?)
Korak 3: Slike in kontakt ([ Fotografiraj ] [ Posnemi video ] [ Izberi datoteko ], ime, e-pošta ali telefon)
Potrditev: »Prijava je oddana. Številka primera: P-2026-000123.« [ Spremljaj stanje ] [ Natisni ali shrani ]
```

### 9.2 Servisna naloga z zavihki

```text
#45 S-2026-000045 · Okvara zaslona          [P2 – Visoka] [V izvedbi]  Rok odziva: še 3 h 20 min
Stranka: Zdravstveni dom … · Naprava: Monitor VM-200 (SN …) · Dodeljeno: Ana N.
┌─────────┬────────┬──────────┬──────────┬───────────┬───────────┐
│ Pregled │ Koraki │ E-pošta 3│ Dokumenti│ Deli in čas│ Zgodovina │
└─────────┴────────┴──────────┴──────────┴───────────┴───────────┘
Pregled: obstoječe kartice (stanje, termini, izvedba, sporočila) + povezane prijave + opozorilo
         »Ponavljajoča se okvara (2. v 90 dneh)« + »Podobne okvare pri tem modelu: 4«
```

### 9.3 Zavihek »E-pošta«

```text
[ Naloži sporočilo (.eml, .msg) ]  [ Prilepi besedilo ]  [ Poveži obstoječe ]   Filter: [Vse kategorije ▾]
Predlogi povezav (2)  ── »Ujemanje: serijska številka SN-4821 v zadevi«  [Potrdi] [Zavrni]
───────────────────────────────────────────────────────────────────────────────────────
12. 11. 2026 09:14  servis@dobavitelj.si   Ponudba za baterijski modul   Ponudba dobavitelja  📎 2  Pregledano
11. 11. 2026 16:02  info@zd-….si           RE: Okvara zaslona [S-2026-000045]  Komunikacija s stranko  samodejno
───────────────────────────────────────────────────────────────────────────────────────
Izbrano sporočilo: glava, besedilo (brez zunanjih slik), priponke [Prenesi], [Ustvari prijavo iz e-pošte]
```

### 9.4 Zavihek »Koraki« s pomočjo

```text
┌──────────────────────────┬──────────────────────────────────────────────┐
│ ✔ 1 Prijava prejeta      │ Pomoč pri tej nalogi                         │
│ ✔ 2 Začetna diagnoza     │ Znane napake (1)                             │
│ ● 3 Pregled zgodovine    │   »Zaslon ugasne po 10 min – napajalni modul« │
│ ○ 4 Pregled navodil      │   Vir: izkušnje servisa · Deli: PSU-200      │
│ ○ 5 Rezervni deli        │ Podobni rešeni primeri (3)                   │
│ ○ 6 Izvedba popravila    │ Navodila in videi                            │
│ ○ 7 Testiranje           │   ▶ Zamenjava napajalnega modula · 6:40      │
│ ○ 8 Dokumentacija        │   📄 Servisni priročnik VM-200, pogl. 5       │
│ ○ 9 Zaključek            │ [ Ne najdem rešitve – vprašaj ]              │
│ [ Označi korak opravljen ]│                                              │
└──────────────────────────┴──────────────────────────────────────────────┘
```

### 9.5 Nadzorna plošča serviserja

```text
Moje delo · danes 29. 11.                                   [Samo moje ▾] [Vse regije ▾]
┌ Nujno (2) ───────────┐ ┌ Čaka na del (3) ─────┐ ┌ Brez posodobitve (1) ┐ ┌ Nevarna uporaba (1) ┐
│ P1 S-…046 Defibr. DF │ │ S-…041 PSU-200       │ │ S-…038  3 dni        │ │ P-…129 Aspirator    │
│ rok: še 1 h 05 min   │ │ pričakovano 2. 12.   │ │ [Posodobi]           │ │ [Odpri]             │
└──────────────────────┘ └──────────────────────┘ └──────────────────────┘ └─────────────────────┘
Današnji termini · Moje odprte naloge (tabela z rokom odziva, stranko, napravo, statusom)
```

### 9.6 Analitika modela

```text
Monitor VM-200 (Proizvajalec X) · 24 naprav pri 9 strankah · 61 let uporabe        Obdobje: [12 mesecev ▾]
Vrednost za denar: 72 / 100   ⚠ Dolgi dobavni roki delov (90. percentil 34 dni)
┌ Okvare: 18 ┐ ┌ Ponavljajoče: 22 % ┐ ┌ Čas do okvare: 410 dni ┐ ┌ Čas popravila: 6 dni ┐ ┌ Deli: 3.420 € ┐
Sestava ocene: strošek lastništva 68 · pogostost okvar 74 · razpoložljivost 81 · dobava delov 52
Predlog: »Primerno za nadaljnjo uporabo« — razlogi … »Predlog temelji na podatkih platforme; odločitev ostaja vaša.«
[Primerjaj z drugimi modeli] [Izvozi v Excel] [Izvozi v PDF]
```

(Številke v primerih so zgolj ponazoritev postavitve.)

### 9.7 Druge strani

- **Moje prijave** (končni uporabnik): seznam z napravo, številko, statusom in zadnjo spremembo; gumb »Prijavi okvaro«.
- **Stran za sledenje** (`/sledenje/{žeton}`): časovnica statusov, pričakovan odziv, »Dodaj podatke«, »Okvara ni
  odpravljena«, ocena ob zaprtju.
- **Knjižnica znanja** (`/app/[org]/znanje`): iskanje in filtri, urejanje za produktnega vodjo, vrsta predlogov za
  izboljšave.
- **Šifrant modelov** (`/app/[org]/modeli`): proizvajalci, modeli, serije, »Nepovezana oprema« (povezovanje prostih
  vnosov z modeli).
- **Nastavitve servisa**: prioritete in roki odziva, pravila dodelitve, obvezni koraki, pragovi analitike.

---

## 10. Spremembe strežniškega dela in vmesnikov

| Področje              | Spremembe                                                                                                                                                                                                                                                                                                                                                        |
| --------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Poti (strani)         | `/app/[org]/prijave`, `/app/[org]/stranke`, `/app/[org]/stranke/[id]`, `/app/[org]/prijave/[id]`, `/app/[org]/eposta`, `/app/[org]/znanje`, `/app/[org]/modeli`, `/app/[org]/analitika`, `/app/[org]/deli`, `/app/moje-delo` (nadzorna plošča), javni `/p/[token]` in `/sledenje/[token]`                                                                        |
| Strežniška dejanja    | oddaja in dopolnitev prijave, triaža, povezovanje z nalogo, uvoz e-pošte, potrditev predlogov, koraki, deli, čas, garancije, vprašanja, vsebine znanja, nastavitve SLA in pravil                                                                                                                                                                                 |
| Funkcije v bazi (RPC) | `submit_fault_report`, `submit_public_fault_report` (prek žetona), `transition_fault_report`, `link_fault_report`, `detect_similar_faults`, `import_email_message`, `match_email_message`, `accept_email_suggestion`, `assign_service_request`, `evaluate_priority`, `complete_task_step`, `record_part_usage`, `search_everything`, `refresh_reliability_views` |
| Poti za datoteke      | uvoz `.eml`/`.msg` (strežniška obdelava), izvozi `/api/izvoz/...` (Excel, PDF), tisk nalepk QR (PDF)                                                                                                                                                                                                                                                             |
| Načrtovana opravila   | `pg_cron` na 15 minut: roki odziva, opomniki za neposodobljene primere; obstoječe dnevno opravilo: opomniki o rokih, osvežitev analitike, izbris po roku hrambe                                                                                                                                                                                                  |
| Obvestila             | nove vrste in predloge besedil v slovenščini; obstoječa čakalna vrsta e-pošte                                                                                                                                                                                                                                                                                    |
| Javni vmesnik         | pozneje: REST/izvoz za proizvajalce v okviru dogovora o deljenju (faza 8)                                                                                                                                                                                                                                                                                        |

Nove knjižnice: `mailparser`, `@kenjiuno/msgreader`, `sanitize-html`, `exceljs`, `@react-pdf/renderer`, `qrcode`.
Razširitvi baze: `pg_trgm`, `unaccent` (iskanje), `pg_cron` (opomniki).

---

## 11. Migracija in združljivost obstoječih podatkov

1. **Brez spremembe obstoječih statusov in pravic.** Vse obstoječe strani delujejo enako, dokler zastavica modula ni
   vklopljena.
2. **Številke primerov:** obstoječi zahtevki dobijo `case_reference` (`S-LLLL-NNNNNN`) po vrstnem redu nastanka;
   zaporedna številka znotraj organizacije (#12) ostane vidna.
3. **Šifrant modelov:** iz obstoječih vrednosti `manufacturer_name` in `model` se ustvarijo predlogi proizvajalcev in
   modelov (normalizacija: velike in male črke, presledki, ločila). Produktni vodja jih potrdi; naprave se povežejo z
   `device_model_id`. Nepovezane naprave so na seznamu »Nepovezana oprema«. Prosto besedilo ostane shranjeno.
4. **Prioriteta:** `urgent` → P2, `normal` → P3.
5. **Zgodovina za analitiko:** obstoječe izvedbe štejejo kot servisni obiski; brez podatkov o delih in času so v
   analitiki označene »brez podatkov o stroških« in ne vplivajo na kazalnike stroškov.
6. **Zunanji serviserji:** obstoječe dodelitve ostanejo in se uporabljajo za podizvajalce.
7. **Stranke:** obstoječa oprema ostane brez stranke (oprema organizacije). Podjetje stranke vnese ročno ali z uvozom
   CSV (nov stolpec »stranka« v obstoječem formatu uvoza opreme) in jim dodeli nameščeno opremo.
8. **Dokumenti:** obstoječi dokumenti ostanejo; nove vrste datotek se dodajo k obstoječemu vedru z ločeno omejitvijo
   velikosti za video.
9. **Postopek uvedbe vsake faze:** migracija na testni bazi → testi baze in e2e → uveljavitev v produkciji z vašim
   izrecnim dovoljenjem → vklop zastavice pri pilotni stranki → spremljanje → vklop za vse.
10. **Povratek:** zastavica se izklopi; podatki novih tabel ostanejo in ne vplivajo na obstoječe module.

---

## 12. Časovni načrt po fazah

Ocene so v tednih dela enega razvijalca, ki pozna kodo. Vključujejo razvoj, teste in dokumentacijo, ne vključujejo
priprave vsebin, pravnih pregledov in čakanja na odločitve.

### Faza 0 — Priprava (1–1,5 tedna)

- Zagon obstoječega pilota po `docs/pilot-runbook.md` (migracije, nastavitve, ročni preizkus), ker nove faze
  gradijo na delujočem pilotu.
- Izhodiščne meritve KPI (poglavje 14), kontekstualni razgovori s serviserji in uporabniki (poglavje 13).
- Jezikovni katalog za nova besedila, zastavice funkcij, odločitve iz poglavja 16.
- **Učinek:** zanesljiva osnova. **Tveganje:** nizko. **Odvisnosti:** vaše dovoljenje za uveljavitev migracij.

### Faza 1 — Prijava okvar in modeli naprav (5–6 tednov)

- M1 v celoti: obrazec, številke primerov, statusi, fotografije in video, sledenje, dopolnitve, ocena, podvojene in
  ponavljajoče se okvare, koda QR in tisk nalepk, izvoz seznama prijav v Excel.
- Šifrant proizvajalcev, modelov, serij in kategorij okvar; povezovanje obstoječe opreme.
- Osebje strank prijavlja okvare brez računa prek kode QR in spletnega obrazca; računi končnih uporabnikov strank
  sledijo v fazi 3.
- **Učinek:** krajši čas do prijave, popolnejši podatki že ob prijavi. **Tveganje:** srednje za javni obrazec QR
  (zloraba) — zaščita s Turnstile in omejitvami. **Odvisnosti:** faza 0; za potrditve po e-pošti nastavljeno pošiljanje.

### Faza 2 — E-pošta pri servisnih nalogah (3–4 tedne)

- M2: ročni uvoz, nabiralnik platforme, kategorije, statusi, samodejno ujemanje in predlogi, zavihek na nalogi,
  prijavi in napravi, »Ustvari prijavo iz e-pošte«.
- **Učinek:** celotna komunikacija na enem mestu. **Tveganje:** nizko (brez povezave z nabiralnikom). **Odvisnosti:**
  faza 1 (številke primerov).

### Faza 3 — Stranke, nameščena oprema in vloge (3–4 tedne)

- M3: stranke in kontaktne osebe, nameščena oprema in lokacije pri strankah, uvoz strank, stran stranke, vloge
  serviser, produktni vodja, vodja servisa in končni uporabnik stranke, omejitev po lokaciji; razširitev pravil RLS in
  testov dovoljenj.
- **Učinek:** podjetje vodi vso nameščeno opremo in servis vseh strank na enem mestu; serviserji delajo brez povabila
  za vsak zahtevek. **Tveganje:** srednje (dostop osebja strank) — zmanjšano z razširitvijo obstoječega varnostnega
  pregleda baze (osebje ene stranke ne vidi podatkov druge). **Odvisnosti:** faza 1.

### Faza 4 — Hitrejši tok, deli in iskanje (5–6 tednov)

- M4: ocena nujnosti, kategorija, dodelitev, roki odziva, nadzorna plošča, opomniki (`pg_cron`), rezervni deli in
  naročila, čas dela, garancijski primeri, globalno iskanje.
- **Učinek:** krajši čas do začetka servisa, pregled nad čakanjem na dele. **Tveganje:** srednje (pravila dodelitve
  morajo ustrezati praksi) — pravila so nastavljiva, ročna sprememba je vedno mogoča. **Odvisnosti:** faza 3.

### Faza 5 — Vodeni potek in znane napake (4–5 tednov)

- M5: koraki, obvezni koraki po vrsti naloge, pomoč pri nalogi, podobni primeri, znane napake, interna vprašanja,
  servisno poročilo v PDF, izvoz nalog v Excel.
- **Učinek:** enoten postopek, več popravil ob prvem obisku. **Tveganje:** nizko (koraki so neobvezni, dokler jih
  vodja ne nastavi kot obvezne). **Odvisnosti:** faza 4 (deli, čas).

### Faza 6 — Navodila in videi (3–4 tedne)

- M6: knjižnica, različice, video s poglavji in oznakami, predlogi v nalogi, ocene in predlogi izboljšav.
- **Učinek:** hitrejše popravilo pri redkih okvarah. **Tveganje:** srednje (avtorske pravice, velikost videov).
  **Odvisnosti:** faza 1 (modeli), faza 5 (plošča pomoči); vsebine pripravijo produktni vodje.

### Faza 7 — Analitika zanesljivosti in vrednosti (4–5 tednov)

- M7: kazalniki, »vrednost za denar«, opozorila, pomoč pri odločitvah, primerjava, filtri, izvozi.
- **Učinek:** boljše odločitve o nakupu, vzdrževanju in zamenjavi. **Tveganje:** srednje (malo podatkov na začetku) —
  pragovi za minimalno velikost vzorca. **Odvisnosti:** podatki iz faz 1, 4 in 5 vsaj 6–12 mesecev za zanesljive
  kazalnike.

### Faza 8 — Proizvajalci, nabiralnik, jeziki (2–4 tedne)

- M8: dogovori o deljenju in zbirni pogledi za proizvajalce; posredovanje na servisni naslov in povezava z
  nabiralnikom po vaši izbiri ponudnika; drugi jeziki po potrebi.
- **Tveganje:** srednje (pogodbe in zasebnost). **Odvisnosti:** pravni okvir za deljenje, izbira ponudnika e-pošte.

### Pregled časovnice (en razvijalec, zaporedno)

```text
Mesec:   1      2      3      4      5      6      7      8      9      10
F0       ▇
F1        ▇▇▇▇▇▇
F2               ▇▇▇▇
F3                   ▇▇▇▇▇
F4                        ▇▇▇▇▇▇
F5                              ▇▇▇▇▇
F6                                   ▇▇▇▇
F7                                       ▇▇▇▇▇
F8                                            ▇▇▇
Pilot ob vsaki fazi: vklop pri pilotni stranki 2–4 tedne pred splošnim vklopom.
```

---

## 13. Načrt validacije z uporabniki

**Udeleženci**

| Skupina                                                                                  | Število | Vloga v validaciji                                                                   |
| ---------------------------------------------------------------------------------------- | ------- | ------------------------------------------------------------------------------------ |
| Serviserji                                                                               | 3–5     | razgovori, testi korakov, e-pošte, nadzorne plošče, navodil                          |
| Končni uporabniki (npr. fizioterapevti, medicinske sestre, tehnično osebje)              | 5–8     | prijava okvare prek kode QR in telefona, sledenje                                    |
| Vodja servisa                                                                            | 1–2     | prioritete, dodelitev, KPI, nastavitve                                               |
| Produktni vodja ali vodja prodaje                                                        | 1–2     | šifrant modelov, znane napake, vsebine, analitika, oznake modelov za izbor izdelkov  |
| Pilotne stranke: podjetja, ki uvažajo izdelke na podlagi razpisov in imajo lasten servis | 1–2     | uvedba v realnem okolju; pri vsakem tudi 1–2 njegovi stranki za prijave prek kode QR |

**Postopek**

1. **Pred razvojem (faza 0):** kontekstualni razgovori in opazovanje (kako danes poteka prijava, kje se izgubi čas,
   kje je e-pošta), zbiranje 20–30 nedavnih primerov za izhodiščne meritve.
2. **Prototip pred vsako fazo:** klikljivi prototip ključnih zaslonov (poglavje 9); 5 uporabnikov na krog,
   naloge z merjenjem časa, popravki pred razvojem.
3. **Test uporabnosti po razvoju:** naloge, npr. »Prijavite okvaro naprave prek kode QR«, »Povežite to sporočilo z
   nalogo«, »Najdite navodilo za zamenjavo baterije«. Merimo uspešnost, čas, napake in vprašalnik SUS (System
   Usability Scale).
4. **Pilot (2–4 tedne na fazo):** vklop pri pilotni stranki, tedenski pregled z uporabniki, spremljanje KPI,
   seznam popravkov pred splošnim vklopom.
5. **Merila za splošni vklop** (predlog): ≥ 90 % uspešno opravljenih nalog v testu, prijava prek kode QR v ≤ 3 min pri
   ≥ 80 % udeležencev, SUS ≥ 70, brez odprtih napak, ki ovirajo delo.

---

## 14. Kazalniki uspešnosti (KPI)

Ciljne vrednosti so predlogi; potrdimo jih po izhodiščni meritvi v fazi 0.

| KPI                                   | Definicija                                                                                                                                          | Vir                       | Predlagan cilj (12 mesecev) |
| ------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------- | ------------------------- | --------------------------- |
| Čas od prijave do prvega odziva       | mediana od oddaje prijave do prve spremembe statusa ali sporočila servisa                                                                           | prijave, časovnica        | −50 %                       |
| Čas od prijave do popravila           | mediana in 90. percentil od prijave do izvedbe                                                                                                      | prijave, izvedbe          | −30 %                       |
| Delež primerov v roku odziva          | primeri z odzivom pred iztekom roka / vsi primeri                                                                                                   | naloge (SLA)              | ≥ 90 %                      |
| Ponavljajoče se okvare                | potrjene okvare iste naprave in kategorije v 90 dneh po popravilu / vse potrjene okvare                                                             | prijave                   | −25 %                       |
| Popravilo ob prvem obisku             | izvedbe brez ponovnega obiska za isto okvaro / vse izvedbe                                                                                          | izvedbe                   | +15 odstotnih točk          |
| Čas izpolnjevanja prijave             | mediana časa od odprtja do oddaje obrazca                                                                                                           | prijave                   | ≤ 3 min                     |
| Povezana e-pošta                      | delež uvoženih servisnih sporočil, povezanih z nalogo ali napravo                                                                                   | e-pošta                   | ≥ 90 %                      |
| Uporaba pomoči                        | delež nalog, pri katerih je bila odprta vsaj ena vsebina iz knjižnice ali znana napaka                                                              | znanje                    | ≥ 50 % pri popravilih       |
| Koristnost vsebin                     | povprečna ocena koristnosti                                                                                                                         | ocene vsebin              | ≥ 4 / 5                     |
| Strošek vzdrževanja na napravo        | (deli + delo) na napravo na leto, po kategoriji                                                                                                     | deli, čas                 | −10 %                       |
| Odločitve o izboru izdelkov s podatki | delež odločitev o uvozu ali ponudbi modela na razpisu, pri katerih je bila pred odločitvijo pregledana analitika modela (oznaka modela v platformi) | analitika, oznake modelov | ≥ 70 %                      |
| Zadovoljstvo uporabnikov              | povprečna ocena ob zaprtju primera                                                                                                                  | ocene                     | ≥ 4,3 / 5                   |

Kazalniki se prikazujejo na nadzorni plošči vodje servisa in v mesečnem izvozu (Excel, PDF).

---

## 15. Tveganja in ukrepi

| Tveganje                                                                      | Verjetnost          | Učinek                         | Ukrep                                                                                                                                                  |
| ----------------------------------------------------------------------------- | ------------------- | ------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Neenotni podatki o modelih (prosto besedilo)                                  | visoka              | analitika ni zanesljiva        | šifrant modelov v fazi 1, seznam nepovezane opreme, predlogi povezav                                                                                   |
| Premalo podatkov za analitiko                                                 | visoka na začetku   | zavajajoči kazalniki           | minimalna velikost vzorca, napis »Premalo podatkov«                                                                                                    |
| Zloraba javnega obrazca QR                                                    | srednja             | lažne prijave                  | Turnstile, omejitve, preklic žetona, triaža pred potrditvijo                                                                                           |
| Osebni ali zdravstveni podatki v e-pošti in prijavah, neomejena hramba prijav | srednja             | kršitev varstva podatkov       | opozorila, anonimizacija kontaktnih podatkov po dogovorjenem obdobju, dostop po vlogah, pogodbe o obdelavi                                             |
| Velikost video datotek in omejitve paketa                                     | srednja             | nalaganje ne uspe ali stroški  | ločena omejitev za video, stiskanje, zunanja storitev za video po potrebi                                                                              |
| Avtorske pravice navodil proizvajalcev                                        | srednja             | pravna tveganja                | polje »Vir in pravice uporabe«, privzeto samo interna raba                                                                                             |
| Pravila dodelitve ne ustrezajo praksi                                         | srednja             | slabša sprejetost              | nastavljiva pravila, ročna sprememba, pilot                                                                                                            |
| Nizka uporaba kode QR                                                         | srednja             | manj prijav prek QR            | vidne nalepke, kratko navodilo na nalepki, usposabljanje                                                                                               |
| Pogostejši opomniki na paketu Vercel Hobby                                    | gotovo              | opomniki samo enkrat na dan    | `pg_cron` v Supabase ali višji paket Vercel                                                                                                            |
| Povezava z nabiralnikom še ni izbrana                                         | gotovo              | ni samodejnega prejema e-pošte | ročni uvoz v fazi 2, povezava v fazi 8                                                                                                                 |
| Obveznosti ob resnih zapletih z medicinskimi pripomočki                       | nizka, resen učinek | pravna in varnostna tveganja   | ob »nevarna uporaba« opozorilo, da je treba ravnati po postopku ustanove in zakonodaji o medicinskih pripomočkih; platforma tega postopka ne nadomešča |
| Obseg se med razvojem širi                                                    | srednja             | zamude                         | faze z jasnimi merili, nove zahteve v naslednjo fazo                                                                                                   |

---

## 16. Odločitve, ki jih potrebujem pred začetkom

Odgovorjeno 29. 11. 2026: poslovni model (P4), pilotne stranke (P9), pošiljanje e-pošte zaenkrat ne (P10), hramba prijav
(P11), uveljavitev migracij obstoječe platforme v produkciji (dovoljeno; izvedete jo z eno datoteko po
`docs/pilot-runbook.md`, korak 1).

Odprto:

1. **Kontaktne osebe** v pilotnih podjetjih Alfa in Beta za razgovore (serviserji, vodja servisa, produktni vodja,
   osebje 1–2 njihovih strank).
2. **Pošiljanje e-pošte** (pozneje): ponudnik in naslov pošiljatelja, ko ga boste želeli vklopiti.
3. **Roki odziva** po prioritetah (P1–P4) in delovni čas servisa.
4. **Obdobje anonimizacije** kontaktnih podatkov prijaviteljev ter rok hrambe e-pošte in dokumentov (s pravnim
   svetovalcem).
5. **Modul razpisov:** ali naj pripravim ločen načrt za iskanje izdelkov na podlagi razpisov (P12).
6. **Vrstni red faz:** ali potrjujete predlagani vrstni red (1 → 2 → 3 → 4 …) ali želite fazo 3 (stranke in
   nameščena oprema) pred fazo 2.
