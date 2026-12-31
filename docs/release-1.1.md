# Lantern 1.1

Version 1.1, build 15. Six additions and a new price. The additions are picked from what people praise in apps like this one and what
they ask for in their reviews. Household sharing across phones is deliberately not in this release,
because it changes the promise that nothing leaves the phone. It gets its own release and its own
privacy review.

## The price

Lantern is now one purchase. **Whole House, $15.99, paid once**, covers everyone in the house with no
item limit. It replaces the three yearly plans (Duo $7.99, Family 6 $12.99, Family 10 $19.99) and the
7-day trial. Lantern without it is unchanged: one person, 50 items, one kit, and the whole Toolkit.

- Product: non-consumable `io.kismetstudio.lantern.wholehouse`, Family Sharing on.
- People who already pay yearly keep what they bought for as long as the subscription is active. The
  app still recognizes all three. Settings offers "Switch to Whole House" and keeps "Manage
  subscription" in view, and says so plainly if someone holds both, so nobody pays twice by accident.
- There is no trial on a one-time purchase. The 50 items and one person that come with Lantern are
  the trial.
- After 1.1 is live the yearly plans come off sale in App Store Connect. Existing subscribers keep
  renewing until they cancel.

## What is new

| Feature | Where | Free or paid |
| --- | --- | --- |
| Days covered widget | Home Screen (small, medium) and Lock Screen (rectangular, inline, circular) | Free |
| Outage clocks on the Lock Screen | Toolkit, Outage mode. Starts with "Power just went out" | Free |
| Medication refill reminders | Automatic once a medication has a count. Switch in Settings | Free |
| This week's step | Home, under "Where you stand". Leads the weekly notification | Free |
| Import a spreadsheet | Supplies menu, and Settings under "Export and import" | Free, inside the 50-item limit |
| Receipt, warranty and value on gear | Gear, on each piece. Total under the list. New export columns | Free |
| Lock with Face ID | Settings, Privacy | Free |

## App Store "What's New" text

```
Lantern 1.1 puts your numbers where you can see them.

• Widget. Days of food, water and medication on your Home Screen and Lock Screen, with this week's step.
• Outage clocks on the Lock Screen. Start an outage and the fridge and freezer countdowns stay in view until the power is back.
• Refill reminders. Lantern counts your medication down each day and reminds you about a week before it runs out, with the pharmacy number in the reminder.
• This week's step. One small thing to do, sized for one trip to the store.
• Import a spreadsheet. Already keep a pantry list in Numbers, Excel or Google Sheets? Bring it in as a CSV.
• Receipts and warranties for gear. Add what it cost, when the warranty ends and a photo of the receipt. Lantern keeps the total for your insurance list.
• Lock with Face ID. Optional, in Settings.

One more change: no more subscription. Whole House covers everyone in your home for a single payment. If you already pay yearly, your plan keeps working and you can switch in Settings.

Everything still stays on your phone. No account.
```

## How each one works

**Widget.** The widget cannot open the app's store, so the app writes a small snapshot (days of food,
water and medication, the goal, this week's step) to a shared container each time it leaves the screen.
The widget reads that. Medication keeps counting down between visits because the snapshot carries the
run-out date. With the Face ID lock on, a step that names a medication is replaced with "Open Lantern
for this week's step" so the name never shows on the Home Screen.

**Outage clocks.** A Live Activity, started and ended by the app itself with no server and no push.
The system ends a Live Activity after 8 hours and keeps it on the Lock Screen for up to 4 more, which
covers the 4-hour fridge window. The freezer clock (24 or 48 hours) outlasts that, so the full
countdown stays in Outage mode.

**Refill reminders.** A medication now remembers the day its count was entered and counts down from
there. The reminder fires 7 days before it runs out, 10 for a medication marked critical, at the hour
set for the weekly digest. Changing the count resets the clock. Medications taken as needed have no
run-out date and get no reminder.

**This week's step.** Picked in this order: a critical medication under 7 days, whichever of food and
water runs out sooner (one more day of it, not the whole shortfall), any medication under the goal,
something close to its date, a gear check that is due, pet food, cash, then first aid or formula.
There are no streaks and no score. When the numbers change, the step changes.

**Import.** Reads CSV, semicolon or tab separated text, from a file or the clipboard. Only a name
column is required. Headings are matched loosely (Item, Qty, Best By, Where and so on). A sheet with
no category column is treated as a pantry list. Missing storage locations are created. On the free
plan the import stops at the 50-item limit and says so before anything is added.

**Gear receipts.** Three new fields on each piece of gear: price paid, warranty end date and a photo
of the receipt. The receipt opens full size with pinch to zoom and a share button. The gear export
gains price_paid, warranty_until and receipt_photo columns.

**Face ID lock.** Off by default. Uses Face ID, Touch ID or the passcode through iOS. Lantern never
sees biometric data. The footer warns that a helper cannot open the medication card on a locked phone,
so print or share the card ahead of time.

## Data and privacy

Nothing new leaves the phone. No new network calls. The store gains four optional fields
(`Medication.supplyCountedAt`, `Equipment.purchasePrice`, `Equipment.warrantyUntil`,
`Equipment.receiptData`), all optional, so the existing store opens without a migration step.

New in the build:

- A second bundle ID, `io.kismetstudio.lantern.widgets`, for the widget extension.
- An App Group, `group.io.kismetstudio.lantern`, shared by the app and the widget.
- `NSSupportsLiveActivities` and `NSFaceIDUsageDescription` in the app's Info.plist.

The App Store privacy answers do not change: still "Data Not Collected".

## Before it ships

1. Build and run the unit tests on the Mac (new suites: WeeklyStepTests, RefillReminderTests,
   ImportServiceTests, EquipmentValueTests, WidgetSnapshotTests).
2. Check on a device or simulator: the widget in each size, an outage on the Lock Screen, a refill
   reminder in the pending list, an import of the template, a receipt photo, the lock.
3. Upload to TestFlight. Automatic signing has to register the new bundle ID and the App Group.
4. New screenshots are optional. The widget and the Lock Screen clocks are the two worth showing.
5. Submit for review, then update the site's how-to page (branch `lantern-1-1` in the site repo).
