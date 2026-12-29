# Calendar data handling

Inlet uses EventKit and the account already synced by macOS Internet Accounts. Google handles account sign-in through macOS. The app does not request an OAuth secret, read browser sessions or contact the calendar API directly.

A calendar selection is local to the Mac. Its email address and EventKit source and calendar IDs stay out of portable preferences. EventKit exposes calendar titles and source descriptions, which are user-editable. The match filters local calendars. It cannot verify account ownership with the provider. Only an exact match on a supported CalDAV source can be selected. Subscribed and delegated sources are excluded. Ambiguous, missing or changed IDs stop event queries until the selection can be confirmed again.

The app requests a seven-day window from the selected calendar only. Ended, canceled and declined events are excluded. Up to three events are shown at once. To read fresh data, keep Internet Accounts signed in. A successful local read alone cannot prove the last server sync time. Event rows open the corresponding day on calendar.google.com with an account hint. The URL includes a date and account address and never contains an event title or participant list.

## Optional reminders

The upcoming-event option defaults to off and stays local to this Mac. It never prompts for access on its own. Only a live authorized match can show a title on Today. The next timed event within 24 hours is eligible. When the island is closed and free of other alerts, a single four-second cue appears within the final five minutes. Events sharing a start time share one cue. The deduplication state lasts until quit. Only the calendar symbol and time remaining appear in compact mode.

## Optional local snapshot

A trusted local importer can pipe one JSON object to the executable at launch using `--google-agenda-stdin`. The user must have chosen an account in Inlet first. Close standard input after writing. The JSON contains an `account` string that must match the local selection, `captured` as Unix time in seconds and an `events` array. Each entry contains `title`, `start`, `end` and an optional boolean `allDay`. Times are Unix seconds. The importer is responsible for filtering to the selected primary calendar and omitting canceled and declined events.

A snapshot is labeled with its capture time. It is limited to 64 KiB and 100 entries and expires within 24 hours. Inlet discards it on account change, quit or a successful read of the linked calendar. It never becomes a sync credential and is never written to disk by the app. The Sync button connects the selected macOS calendar for ongoing updates.
