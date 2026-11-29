# Google Play: App content answers

Play Console > Policy > App content. Every section must be completed
before the first release can go out. These are the answers that match the
game as built. Re-check them if the game ever gains ads, purchases, online
features or analytics.

## Privacy policy

URL of the hosted `store/privacy-policy.html` (OWNER TO HOST: any static
page works, for example GitHub Pages or the studio site).

## Ads

"No, my app does not contain ads."

## App access

"All functionality is available without special access." (No login.)

## Content ratings (IARC questionnaire)

- Email for the rating certificate: OWNER TO FILL
- Category: Game
- Violence: yes. Realistic military setting, but small stylised figures
  seen from far above. Soldiers fall when hit; vehicles and buildings
  explode. No blood, no gore, no dismemberment, no violence against
  civilians or animals, no torture. Violence is the core activity.
- Fear / horror: no.
- Sexuality, nudity: no.
- Language: no strong language.
- Controlled substances (drugs, alcohol, tobacco): no.
- Gambling (real or simulated), loot boxes: no.
- User interaction: no chat, no sharing, no user-generated content, no
  location sharing, no purchases of digital goods.
- Expected result (the questionnaire decides): about PEGI 12 / ESRB Teen /
  USK 12. A 16 in some regions would not be surprising for realistic war.

## Target audience and content

- Target age groups: 13-15, 16-17, 18 and over. Do NOT tick any age
  under 13. That keeps the game outside the Families policy, which a war
  game should not enter.
- Could the store listing unintentionally appeal to children? No.

## News app

No.

## COVID-19 contact tracing and status

No.

## Data safety

- Does your app collect or share any of the required user data types? **No.**
- Is all of the user data collected by your app encrypted in transit? Not
  applicable (nothing is collected or transmitted).
- Do you provide a way for users to request that their data is deleted?
  Not applicable. All data is local; uninstalling removes it.
- Result shown on the listing: "No data collected", "No data shared with
  third parties".

This answer is true only while the release build requests no INTERNET
permission and has no analytics or crash-reporting SDK. The build agent's
report (see `store/LAUNCH.md`) lists the permissions in the merged
manifest; check them against this page before each release.

## Government apps, financial features, health

No, no, no.

## Sensitive events policy (read before submitting)

Play's policy on sensitive events covers apps that capitalise on or are
insensitive towards wars and armed conflicts, with an exception for
educational, documentary, scientific or artistic content. The campaign is a
fictional conflict with fictional people and places in 2031. The skirmish
sides, however, are named NATO and USSR, and the setting (a "Black Soil"
frontier province, a ceasefire line) can read as a reference to a war that
is being fought now. See `store/LAUNCH.md`, "Blocking decisions".
