# 9.17 consolidated Android QA

All cases are pending. Record the device, Android release, navigation mode and actual status for each case. Use a disposable dataset and the host-verified QA APK listed in the [development log](DEVELOPMENT_LOG.md#91706--integration-and-parent-qa). Use accounts and categories created for QA.

The user deferred this device run to the [combined 9.17 and 9.18 checklist](QA_ANDROID_9_18.md), which maps all ten original cases to the combined candidate.

The [current 9.24 physical checklist](QA_ANDROID_9_24.md#mapping-prior-pending-cases) maps these ten pending results to the latest candidate.

| Case | Device steps | Expected result |
|---|---|---|
| TC-01 | Verify the APK SHA-256 against the host release record. Install it over a compatible, same-signer QA build with existing Tasks, Finance Accounts and Categories. | The file checksum matches the 9.17 host record. The update opens with the same existing data. Report the checksum and install outcomes separately if either check is unavailable. |
| TC-02 | From Finance, open Transactions and return. Open history by tapping an account name in List and Grid. Try rapid repeated taps. | Global history opens once. Both account entry points show that account's history and current balance. Back returns to the prior Finance route and preserves its layout. |
| TC-03 | Add an Expense of ₹1.29 and an Income of ₹2.05 on a QA account. Enter a date and a note. Switch type while choosing a category. Try a zero amount, 1.234 and a date before the account opening date. | Eligible categories follow the selected type. Invalid values are rejected without rounding or saving. Each valid transaction appears once with the exact amount, date, and note. |
| TC-04 | Open Add, enter an amount, press Back, and choose Keep editing. Then discard. Reopen, complete the form, and rapidly tap Save. | Keep editing retains the draft. Discard returns without creating a row. Rapid taps create one transaction and show one saved status. |
| TC-05 | Edit an ordinary transaction, change its note and amount, and keep the existing date. Edit again and revert the draft. | The same history entry shows the saved changes. Reverting leaves the prior values intact. Current balance and matching totals reflect the committed edit once. |
| TC-06 | Archive the category of a QA transaction. Return to its transaction history and edit its note. Open Add and inspect eligible categories. | History retains the archived category name. Editing allows the note only, and Add omits the archived category. |
| TC-07 | Enter a note such as Train % Pass. Search for mixed-case Train %, then combine account, category, type and date filters. Clear the search and date filters. If the QA ledger spans multiple pages, use Next page and First page. | The literal percent sign matches the note. Only matching rows appear. Changing filters returns to the first page and page changes show no duplicate rows on a stable ledger. |
| TC-08 | Compare a selected account's opening and current balance. With a filter active, move a QA expense to another active account and open each account's history. | The old current balance loses the old debit and the destination reflects it once. Opening balances remain unchanged. Filtered totals reflect all matching rows and stay distinct from current balance. |
| TC-09 | With a disposable signed-in account, disable connectivity. Add or edit a QA transaction, force-stop the app, relaunch offline, and reopen Transactions and Tasks. | The workspace opens with local data. The transaction and the existing task persist. History and balances reflect the saved transaction. |
| TC-10 | With approved isolated auth, confirm a distinctive transaction note is visible. Return from Transactions, sign out through More, and open Transactions in another QA account. In the transaction UI, check portrait and landscape using 2× text, light and dark themes, both Android navigation modes and TalkBack. | The replacement session shows its own rows and labels. Transaction controls remain labeled, reachable, and scrollable with the keyboard open. |

Concurrent stale edits, post-commit refresh failure and overflow are covered by host fixtures. The [9.16 pending device checksum](QA_ANDROID_9_16.md) and [earlier performance deferrals](ROADMAP.md#future-application-performance-audit) retain their recorded status.
