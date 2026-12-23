# Arabic video help

The recordings use the real Arabic widgets with synthetic data and a MockClient. No live account, local credentials or database reset is needed. The recorder types into fields, taps controls, and samples intermediate animation frames. The macOS compositor adds the Arabic caption, cursor, focus outline and progress bar.

## Record on macOS

Use the repository's Flutter SDK, Xcode tools, Python 3 and ffprobe. Set TUTORIAL_DIR to an absolute working directory on a volume with several GB free. Keep the directory outside the public source tree.

```sh
mkdir -p .local
clang -O3 -fobjc-arc -framework AppKit -framework Foundation -framework CoreGraphics -framework AVFoundation -framework CoreMedia -framework CoreVideo -framework ImageIO tool/tutorials/render.m -o .local/render
flutter test --no-pub --dart-define=DRY=true test/support/record_tutorials.dart
python3 tool/tutorials/produce.py 'login|employees'
```

Omit the filter to capture the full set. Inspect the output, especially dialog targets and saved records. Each movie must be 30–60 seconds. The capture program can also use TUTORIAL_TMP to relocate Flutter temporary files.

## Warehouse manager lessons

Run `python3 tool/tutorials/produce.py 'manager-.*'` for all eight manager videos. Install Poppler's `pdftoppm` to render the first page of the actual exported labels. The recorder saves synthetic PDF and CSV files inside the corresponding recording directories. Use the MP4 files only for uploads.

Keep the `manager-*` lessons separate from the `entry-*` guides. Managers save immediately. Accounts limited to entry still use the approval workflow. Check that a manager sees the eight direct-save lessons and an entry account sees only the entry lessons.

## Publish and update

1. Create an empty JSON object in the working directory under `production/unlisted.json` for the initial run. Keep existing mappings on later runs. Run `python3 tool/tutorials/catalog.py` to stage titled uploads in `ready`.
2. In YouTube Studio, upload the new files as **Unlisted**. Verify visibility and the channel's video IDs. Enter each verified ID against its lesson slug in the private mapping and rerun the catalog script.
3. Set the production Vercel variable `AGRO_TUTORIALS` to the resulting `production/catalog.json` and deploy. Never commit the mapping, catalog or recordings. An unlisted video can be shared by anyone with the link.
4. Check the account menu and the video library icon inside Ask AgroNova. Search for a task in Arabic and check playback. The catalog request uses the signed-in employee's Supabase access token. The search text stays in the app.

Run `node --test test/tutorial_api.test.cjs` and `flutter test test/tutorials_test.dart` to verify access checks, search, and responsive player navigation.

## Share the guide

In the account menu, open **دليل الفيديو**. Choose **كل الأقسام** to copy the whole guide at `/help`, or select a module and use **نسخ رابط القسم**. For example, `/help/finance` opens the general ledger lessons. The recipient signs in with their own account. Links omit the search text, current video ID and workspace details.

When introducing a category, register its stable path in `HelpLinks.categories` and extend the link tests. Keep existing paths when renaming display labels. Vercel serves the Flutter app at `/help` and its subpaths. Other workspace URLs retain the existing hash navigation.


## Keeping the guide current

The Tutorial and Help review workflow runs on relevant pushes and pull requests.
It checks the reviewed screen fingerprints, walks every recording using synthetic
data, and tests search, links and account filtering. It has read-only repository
access and no publishing credentials. It reports a review failure independently
of the Vercel build.

1. Run `python3 tool/tutorials/review.py` to see which groups changed. Review the
   affected screen labels, navigation, role rules and the matching guide articles.
   Changes to shared widgets or the recorder flag the whole library.
2. On macOS, set TUTORIAL_DIR to a fresh private directory, create it and run
   `python3 tool/tutorials/review.py --record`. For a smaller selection, pass the
   affected lesson filter to produce.py. Check the rendered Arabic captions and
   controls. A nonvisual code change may need no replacement.
3. Upload replacements as Unlisted. Verify the visibility in Studio. In this
   batch's private production/unlisted.json, map only this batch's slugs to their
   new IDs. Run `python3 tool/tutorials/catalog.py --merge /absolute/path/to/previous/catalog.json`.
   This validates the entire directory before replacing the batch's catalog.
   Keep the previous catalog for rollback. Deploy the merged catalog and test both
   /help/inventory and /help/assets using the appropriate accounts.
4. Use `python3 tool/tutorials/review.py --reviewed inventory help` for those
   particular reviewed groups, replacing their names as required. Commit the
   reviewed hashes with the UI and guide changes. No private IDs are recorded.
