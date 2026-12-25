# Retest: website texts + publish step (PR 86, 25 Dec)

## Website (after the merge deploys to GitHub Pages)
1. Become a tutor → "Get paid" (AR and EN): lists Sham Cash, Syriatel Cash, MTN Cash, bank account, PayPal, Western Union, as the app's payout screen does.
2. Pricing (AR and EN): only "Single lesson" and "Hours package", then payment methods. No parent plans, no $79 / $149 / $249.
3. Home and every other page: no student or parent quotes (Layan, Um Yousef, Sara).

## Releases (the first build after this merge)
4. Actions → the new "Build Dars" run finishes → Releases shows "Dars N" (not "test build"), NOT marked Latest. The Latest stays the build you published before.
5. Tester: https://github.com/3dmotionartist-bot/dars/releases/download/build-N/Dars-arm64.apk downloads build N.
6. Website "Android" button still downloads the old Latest build.
7. Actions → "Publish a build" → Run workflow → type N → Run. When it is green: Releases shows "Dars N" as Latest, and the website button now downloads build N (check the version in the app's Account screen).
8. Run "Publish a build" with a number that doesn't exist (e.g. 1): it stops with "There is no release build-1" and nothing changes.
