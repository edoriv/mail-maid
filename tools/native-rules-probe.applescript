-- Mail Maid: read-only native rule discovery probe.
-- Run manually on macOS while Mail is already running.
-- Never activates Mail, changes rules, selects messages, or moves mail.
-- Keep results local: rule definitions may include personal contact details.

if application "Mail" is not running then return "Mail is not running; no action taken."

tell application "Mail"
    set ruleSnapshot to {}
    repeat with mailRule in every rule
        set ruleProperties to properties of mailRule
        set conditionProperties to properties of every rule condition of mailRule
        set end of ruleSnapshot to {ruleProperties, conditionProperties}
    end repeat
    return ruleSnapshot
end tell
