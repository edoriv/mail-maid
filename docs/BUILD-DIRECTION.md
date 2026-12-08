# Mail Maid — build direction

Mail Maid is a local, deterministic, time-aware housekeeping companion for Apple Mail. It is forked from Mail Cleanup (MIT; retain the upstream license and copyright notice). Reuse the Swift menu bar shell, AppleScript bridge, scheduling and logging; do not inherit the upstream bulk-erasure behavior as a product feature.

## Non-negotiable constraints

- Operate on the user's configured Apple Mail accounts, without a separate IMAP client or credentials.
- No AI, cloud dependency, or subscription.
- Never activate Mail, select messages, invoke GUI menus, or require Accessibility.
- No permanent deletion or automatic emptying of Junk/Trash. Only explicitly chosen, reversible mailbox moves, after preview and opt-in.
- Idle between scheduled jobs; avoid periodic mailbox-count refresh or polling. Skip a run if Mail is closed.
- Never modify Mail's native rules or run every rule merely because a schedule is due.
- Never replay forwarding, replying, redirecting, arbitrary scripts, or other external side effects.
- Unknown conditions, unsupported actions, missing mailboxes and ambiguous rule identities fail closed: no mutation.

## First milestone

1. Discover native Mail rules and their properties/conditions read-only.
2. Display the rules in a native Swift UI and allow the user to select a single supported rule.
3. Keep rule schedules separate from Mail's native enabled state.
4. Re-evaluate the selected rule against the inbox using the scripting dictionary, not Apply Rules UI automation. Match all/any as defined in Mail; treat unsupported predicates as unsupported, never as wildcards.
5. Preview matching messages and destination. Start with the DateReceived greater-than-days condition and an explicit move-to-mailbox action. Reject any additional unsupported condition or non-move action.
6. After verification on a disposable test mailbox, add an opt-in schedule and log the result. Prevent overlapping runs.

Future milestones: expanded supported conditions (sender/subject/header/regex), deterministic expiration parsing, and separately opted-in Apple Reminders integration.

## Current status

The development preview replaces the inherited bulk-cleanup engine, disables the legacy CLI, removes the launchd templates, isolates the app identity, and eliminates periodic polling. It supports discovery, preview, manually confirmed moves and one opt-in scheduled move rule. The initial destination is restricted to a unique top-level On My Mac mailbox. A move is the only message mutation; Mail Maid never empties Trash. Live testing on macOS remains required before enabling scheduled moves.
