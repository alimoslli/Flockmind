# When Flockmind gets an Apple developer account

Today Flockmind is signed with its own certificate. It works, but the first time someone opens it their Mac says
"unidentified developer" and they have to click Open Anyway. With an Apple Developer account ($99 a year), Apple
checks each build (notarization) and Flockmind opens like any app. The build is already set up for it. Here is the
switch, in order. Order matters: installed copies only accept an update signed by a team they already know.

## 1. Join and make the two keys (on developer.apple.com, about 20 minutes)

1. Join the Apple Developer Program. Note your **Team ID** (10 letters and numbers, under Membership).
2. Certificates → **+** → **Developer ID Application**. Download it, double-click it so it lands in Keychain Access,
   then in Keychain Access right-click it → Export → save as `devid.p12` with a password.
3. App Store Connect → Users and Access → Integrations → **App Store Connect API** → **+** (role: Developer).
   Download the `.p8` file. Note its **Key ID** and the **Issuer ID** at the top.

## 2. Tell GitHub who Flockmind is (first, alone)

In github.com/alimoslli/Flockmind → Settings → Secrets and variables → Actions:

- **Variables** tab: `PERCH_TEAM_ID` = your Team ID.

Then push any change to `mac/` (or run the workflow by hand) and let that build install itself. It is still signed
the old way, but now every copy out there knows your team and will accept the Developer ID builds.
Wait a day so everyone's Flockmind has picked it up (it checks every 3 hours).

## 3. Add the signing secrets

Same page, **Secrets** tab:

| Secret | What goes in it |
| --- | --- |
| `APPLE_DEVELOPER_ID_P12` | `base64 -i devid.p12 \| pbcopy`, then paste |
| `APPLE_DEVELOPER_ID_PASSWORD` | the password you gave the `.p12` |
| `APPLE_API_KEY_P8` | the whole text of the `.p8` file |
| `APPLE_API_KEY_ID` | the Key ID |
| `APPLE_API_ISSUER` | the Issuer ID |

From the next build on, Flockmind is signed with your Developer ID, notarized and stapled. Keep `PERCH_SIGN_P12`: it is
the fallback if the Apple secrets are ever missing.

## 4. Change the README

Delete the "Open Anyway" line from the install steps. That's it.

## If something goes wrong

- The build log says what Apple rejected (`notarytool` prints a link to the log).
- An installed Flockmind that refuses the new build says "The update isn't signed as Flockmind, so it wasn't installed." in its menu. That means step 2
  didn't reach it; it can be fixed by downloading Flockmind.zip once by hand.
