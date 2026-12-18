# Submission guide

## Before you submit (30 minutes)
1. `./tool/bootstrap.sh`
2. `flutter analyze` and `flutter test` - fix anything red (send me the output if stuck).
3. Fill in the Flutter version and coverage numbers in the README.
4. Remove the "Read this first" status block from the README once everything passes.
5. Push to a public GitHub repo; check the Actions tab goes green.
6. `flutter build apk --debug` and attach `build/app/outputs/flutter-apk/app-debug.apk`,
   or record the demo below.

## 90-second demo script
1. (0:00) Launch online: skeleton, then the list. Scroll to trigger the next page (loading footer).
2. (0:15) Search "an": debounce, results. Clear it.
3. (0:25) Open a contact, edit it, save. Create a new contact (show inline validation first).
4. (0:40) Turn on airplane mode: offline banner. Create one contact, edit another, delete a third.
   Point out the pending (clock) icons and "N changes will sync".
5. (1:05) Search while offline: still works from local data.
6. (1:10) Turn airplane mode off: banner flips to "Syncing", icons disappear.
7. (1:25) Toggle dark theme. Done.

## Questions to be ready for on the follow-up call
- Why is every operation payload-less? (it reads the current row, so edits coalesce safely)
- What happens on edit-then-delete offline? (planner drops the update, one DELETE is sent)
- Why generation counters AND cancellation tokens for search?
- Why a lock in the local data source, and why not hold it during network calls?
- Why does `remoteIsSimulated` exist? (DummyJSON does not persist writes)
- What is at-least-once delivery here and how would you make it exactly-once? (idempotency keys)
