# Werklijsten

**Open de app:** https://sportboulevard-dordrecht.github.io/Checklist-Sportboulevard/

Een simpele webapp om werkprocessen af te tekenen: schoonmaaklijsten, controlerondes, openen en sluiten, technische controles. Werkt op Android-tablets en -telefoons en op iPhones, en is als app op het beginscherm te zetten.

## Wat de app doet

- **Inloggen** met voornaam, achternaam en een pincode van 6 cijfers. Na 5 foute pogingen is het account 15 minuten geblokkeerd.
- **Gedeelde tablets**: vink bij het inloggen "Gedeeld apparaat" aan. Na 5 minuten zonder gebruik wordt iemand dan automatisch uitgelogd.
- **Aftekenen** per dag (of per week bij wekelijkse lijsten), met naam en tijd. Na het aftekenen kun je een opmerking toevoegen, bijvoorbeeld een meetwaarde.
- **Opmerking per lijst**: onderaan elke lijst kan iedereen per dag (of week) een opmerking kwijt, bijvoorbeeld voor de volgende dienst. Niet verplicht.
- **Foto per taak**: tik op een afgetekende taak en kies *Foto toevoegen*. De foto wordt automatisch verkleind (meestal 50–150 KB). Niet verplicht. Trek je de aftekening in, dan verdwijnt de foto ook.
- **Twee rollen**:
  - *Medewerker*: aftekenen, en de eigen aftekeningen intrekken of van een opmerking voorzien.
  - *Leidinggevende*: daarnaast controle, export, en lijsten en medewerkers beheren binnen de eigen groep(en). Kan alleen medewerkers aanmaken of hun pincode resetten.
  - *Hoofdbeheerder*: alles, ook groepen, lijsten verwijderen en leidinggevenden en hoofdbeheerders aanwijzen.
- **Groepen** (bijv. Zwembad, Schoonmaak algemeen, IJsbaan, Horeca): koppel een lijst aan een groep via *Lijsten*, en geef medewerkers toegang via *Team* → medewerker aanpassen. Medewerkers zien alleen de lijsten van hun groep(en) plus lijsten zonder groep. Een groep met *ziet alle lijsten* aangevinkt (Schoonmaak algemeen) ziet alles. Hoofdbeheerders zien altijd alles.
- **Controle** (hoofdbeheerder en leidinggevenden, voor hun eigen groepen): per week een overzicht per lijst met % afgetekend, open taken, opmerkingen en foto's. Zet per lijst *Akkoord* of *Niet akkoord* met een opmerking. Het resultaat komt mee in de export.
- **Export** naar CSV voor Excel, over een gekozen periode, met per taak de status, wie hem aftekende, hoe laat, de opmerkingen en of er een foto is. Foto's zelf bekijk je in de app.

## Online zetten: stap voor stap

### 1. Database (Supabase)

1. Maak een account op [supabase.com](https://supabase.com) en klik op **New project**.
   - Naam: `werklijsten`
   - Database password: bedenk een sterk wachtwoord en bewaar het zelf.
   - Region: **Central EU (Frankfurt)**.
2. Wacht tot het project klaar is (ongeveer 2 minuten).
3. Ga links naar **SQL Editor**, klik op **New query**, plak de hele inhoud van [`supabase/database.sql`](supabase/database.sql) en klik op **Run**. Je ziet dan "Success. No rows returned".
4. Ga naar **Project Settings → API** (of **Data API** / **API Keys**) en noteer:
   - de **Project URL**, bijvoorbeeld `https://abcdefgh.supabase.co`
   - de **anon public key** of **publishable key**

   Gebruik **nooit** de `service_role` of secret key.

### 2. Koppelen

Open [`config.js`](config.js) en vul de twee gegevens in:

```js
window.WL_CONFIG = {
  url: 'https://abcdefgh.supabase.co',
  key: 'eyJhbGciOi... of sb_publishable_...'
};
```

### 3. Hosting (GitHub Pages)

1. Maak een account op [github.com](https://github.com) en maak een **public** repository aan, bijvoorbeeld `werklijsten`.
2. Zet alle bestanden uit deze map erin. Via de website kan dat met **Add file → Upload files** en dan alles erin slepen.
3. Ga in de repository naar **Settings → Pages**.
   - Bij *Source* kies je **Deploy from a branch**.
   - Branch: **main**, map: **/ (root)**.
   - Klik op **Save**.
4. Na een minuut staat de app op `https://JOUW-GEBRUIKERSNAAM.github.io/werklijsten/`.

In de repository staat alleen code, geen namen of gegevens. Die staan in Supabase, achter de inlog.

### 4. Eerste keer openen

Open de link. Omdat er nog niemand bestaat, vraagt de app om **je eigen hoofdbeheerdersaccount** aan te maken. Doe dit direct na het online zetten. Daarna:

1. **Medewerkers**: voeg collega's toe. Met de knop "Maak pincode" genereer je een willekeurige pincode. Geef die persoonlijk door.
2. **Lijsten**: maak je lijsten aan en koppel ze eventueel aan een medewerker.
3. Collega's kunnen hun pincode zelf wijzigen door op hun naam te tikken.

### 5. Op tablets en telefoons zetten

- **Android (Chrome)**: open de link en tik op **App installeren**. Die knop staat ook in de app zelf. Of gebruik menu ⋮ → **Toevoegen aan startscherm**.
- **iPhone/iPad (Safari)**: open de link, tik op de deelknop en kies **Zet op beginscherm**.

## Goed om te weten

- **Slaapstand**: een gratis Supabase-project gaat in slaapstand na een week zonder gebruik. Bij dagelijks gebruik gebeurt dat niet. Gebeurt het toch, dan zet je het in Supabase met één klik weer aan.
- **Geschiedenis blijft bewaard**: verwijderde medewerkers en lijsten worden alleen uitgezet, dus oude aftekeningen blijven bewaard.
- **Updates**:
  - Vervang de bestanden op GitHub. Iedereen krijgt de nieuwe versie zodra de app opnieuw opent.
  - Is de database gewijzigd, draai dan `supabase/database.sql` opnieuw. Dat kan veilig: bestaande gegevens blijven staan.
- **Privacy (AVG)**: de app slaat namen, versleutelde pincodes en tijdstippen van aftekeningen op in Supabase, in Frankfurt. Stem dit af met je IT- of privacycontactpersoon.

## Bestanden

| Bestand | Wat |
|---|---|
| `index.html` | De app |
| `config.js` | Koppeling met Supabase (hier vul je je gegevens in) |
| `manifest.webmanifest`, `sw.js`, `icons/` | Maken de app installeerbaar op het beginscherm |
| `supabase/database.sql` | Database-opzet, één keer plakken in Supabase |

## Pincode vergeten

Nieuwe accounts en gereset accounts krijgen pincode **123456**. Bij de eerste keer inloggen moet de medewerker meteen een eigen pincode kiezen (123456 mag niet).

- **Medewerker**: een leidinggevende of hoofdbeheerder reset de pincode via *Team* → *Bewerken* → *Pincode resetten naar 123456*.
- **Leidinggevende**: een hoofdbeheerder doet hetzelfde.
- **Hoofdbeheerder**: een tweede hoofdbeheerder kan je pincode resetten. Daarom is het verstandig om er altijd twee te hebben. Lukt dat niet, open dan in Supabase de *SQL Editor* en voer dit uit (met je eigen naam en een nieuwe pincode van 6 cijfers):

  ```sql
  update wl_medewerkers
     set pin_hash = extensions.crypt('123456', extensions.gen_salt('bf')), fouten = 0, geblokkeerd_tot = null
   where lower(voornaam) = 'voornaam' and lower(achternaam) = 'achternaam' and actief;
  ```
