# Answer Key for iMessage

An iMessage app for the group chat. Send a market as a card and everyone's copy
stays live: odds move as people bet, and you bet by tapping inside the bubble.
The drawer lists markets, creates them, sells, settles and shows who bet what.

Friends' stocks work the same way: send one as a live card, trade it in the bubble,
and use the drawer for the price history, life events, holders and trades. Logging a
life event offers a card for the group to confirm or dispute in the chat.

It talks straight to the site's Supabase project as the signed-in player, so
points, rules, markets and stocks are the same as on the website. There is no extra server.

## Before it works against the live project

In this order, so the website never stops working:

1. In Supabase, open **Authentication → Email Templates** and add
   `Code: {{ .Token }}` to both **Magic Link** and **Confirm signup**. Keep the
   links as they are for now.
2. Run `supabase/fix-settlement.sql`, `supabase/place-bet.sql` and
   `supabase/protect-points.sql` in the SQL editor, then `supabase/reject-events.sql`
   if the project already has stocks.
3. Deploy the matching site build. Right after, replace both emails with
   `supabase/sign-in-email.html`, as in section 4 of [SETUP.md](../SETUP.md). Until
   then, the old links don't sign anyone in, but the codes do.
4. A day later, drop the old function with the command at the top of
   `place-bet.sql`. A site tab opened before step 3 can't bet after this until
   it is reloaded.

To go back to the old site build, first set the link in both emails back to
`{{ .ConfirmationURL }}`, because it signs in with that. If step 4 is done, also run
`supabase/place-bet-revert.sql`.

## Run it on your iPhone

1. Copy `Local.xcconfig.example` to `Local.xcconfig` and fill it in.
2. On the phone turn on **Settings → Privacy & Security → Developer Mode**.
3. Open `AnswerKey.xcodeproj`, choose your phone and press Run. When Xcode asks
   which app to run, pick Messages.
4. In a chat tap **+**, then **Answer Key**, then **Sign in**.

With a free Apple account the app stops opening after 7 days, until you run it again.

## Give it to everyone

This needs one paid Apple Developer membership in the group.

1. Set `DEVELOPMENT_TEAM` to the paid team and `BUNDLE_ID` to the final ID.
2. In App Store Connect create an app with that bundle ID.
3. In Xcode choose **Product → Archive**, then **Distribute App → TestFlight**.
4. Add each friend under **Users and Access**, then put them in an internal
   testing group. For people who shouldn't have App Store Connect access, use an
   external group with a public link instead; Apple reviews its first build.

TestFlight builds expire after 90 days, so upload a new one before then.
Raise `CURRENT_PROJECT_VERSION` each time.

People without the app see a static card with the question and odds.
On a Mac without the app the card opens the market on the website.

## Run it on a Mac

Cards are live in Messages on a Mac too. Build the `AnswerKeyMac` scheme for
**My Mac (Mac Catalyst)** and copy `Answer Key.app` to an Applications folder.
The app only carries the extension: it never needs opening and stays out of the Dock.

Apple refuses this build in App Store Connect ("extension bundle … is not supported for
this platform"), so TestFlight can't deliver it to a Mac.

The Messages **+** menu on a Mac lists Apple's own apps only, so Answer Key can't
appear there. Click **Details** on any card instead. That opens the drawer, where you
sign in, browse and send cards. The Mac signs in separately from the phone.
Messages fixes that drawer at 320 by 480 points for every app but Apple's own, so
`fittedToMac` keeps it compact. A sheet can't grow past it, and links don't open from it.

Messages remembers each card's size. After changing a card's height or width, resize the
Messages window to have it measured again.

The extension must keep device family 6 (the Mac idiom). Without it Messages refuses
to load the extension, and every card turns into an empty bubble.

## Tests

`Tests/backend.sh` starts a throwaway local Supabase (needs Docker). The chat test
drives the real Messages app in the simulator against it, never the live project.

```sh
cd ios
export TEST_RUNNER_ANON_KEY=$(Tests/backend.sh start)
PHONE='iPhone 17 Pro'
LOCAL="SUPABASE_URL=http://127.0.0.1:54321 SUPABASE_ANON_KEY=$TEST_RUNNER_ANON_KEY"
OPTIONS="-project AnswerKey.xcodeproj -scheme AnswerKey -derivedDataPath build"
xcodebuild build-for-testing ${=OPTIONS} -destination "platform=iOS Simulator,name=$PHONE" ${=LOCAL}
xcrun simctl boot "$PHONE"
xcrun simctl install "$PHONE" build/Build/Products/Debug-iphonesimulator/AnswerKey.app
xcodebuild test-without-building ${=OPTIONS} -destination "platform=iOS Simulator,name=$PHONE"
Tests/backend.sh stop
```

An iMessage-only app can't be launched, so the tests can't install it themselves.
Without the `simctl install` step they would miss the app or drive an old copy.
Stop and start the backend between runs, because the tests change its data.

In the iOS 26.3 simulator, Messages never tells a live bubble which message it is
showing. `MessagesViewController` works around that in simulator builds only, so
check on a real phone that a card you *receive* shows the right market.
