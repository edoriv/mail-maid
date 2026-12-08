-- Mail Maid: native rules, no GUI automation, move only.
-- The environment carries opaque input values; no source is constructed from them.
on run
	set mode to system attribute "MAIL_MAID_MODE"
	set chosenName to system attribute "MAIL_MAID_RULE"
	set expectedDays to system attribute "MAIL_MAID_DAYS"
	set expectedDestination to system attribute "MAIL_MAID_DESTINATION"
	if mode is not in {"list", "preview", "move"} then error "Unsupported operation."
	if application "Mail" is not running then error "Mail is closed; no action taken."
	tell application "Mail"
		if mode is "list" then return {"ok", name of every rule}
		set matchingRules to every rule whose name is chosenName
		if (count of matchingRules) is not 1 then error "Rule missing or ambiguous."
		set chosenRule to item 1 of matchingRules
		-- A single move action only. Refuse all extra actions.
		if should move message of chosenRule is false then error "Only Move Message rules are supported."
		if delete message of chosenRule or should copy message of chosenRule or mark flagged of chosenRule or mark read of chosenRule or highlight text using color of chosenRule or stop evaluating rules of chosenRule then error "Rule contains an unsupported action."
		if mark flag index of chosenRule is not -1 or color message of chosenRule is not none then error "Rule contains an unsupported flag or color action."
		if run script of chosenRule is not missing value or play sound of chosenRule is not missing value then error "Rule contains an unsupported script or sound action."
		if forward message of chosenRule is not "" or forward text of chosenRule is not "" or redirect message of chosenRule is not "" or reply text of chosenRule is not "" then error "Rule contains an unsupported communication action."
		set theConditions to every rule condition of chosenRule
		if (count of theConditions) is not 1 then error "Version 0.1 supports one Date Received condition."
		set c to item 1 of theConditions
		if rule type of c is not header key or header of c is not "DateReceived" or qualifier of c is not greater than value then error "Expected Date Received is greater than N days."
		set rawDays to expression of c
		try
			set ageDays to rawDays as integer
			if (ageDays as text) is not rawDays or ageDays < 1 or ageDays > 36500 then error "Invalid age."
		on error
			error "Age must be a positive whole number of days."
		end try
		set destinationBox to move message of chosenRule
		if destinationBox is missing value then error "Move destination missing."
		set destinationName to name of destinationBox
		-- Initial release restricts moves to a unique top-level local mailbox.
		-- No implicit destination, no account Trash, no potentially permanent operation.
		if destinationName is in {"Inbox", "INBOX", "Junk", "Spam", "Trash", "Deleted Messages", "Sent", "Drafts", "Outbox"} then error "Choose a dedicated On My Mac mailbox for the initial test."
		set localMatches to every mailbox whose name is destinationName
		if (count of localMatches) is not 1 then error "Destination must be a unique top-level On My Mac mailbox."
		if destinationBox is not (item 1 of localMatches) then error "Destination identity could not be verified."
		if mode is "move" then
			if expectedDays is not (ageDays as text) or expectedDestination is not destinationName then error "Rule changed; preview and authorize it again."
		end if
		set cutoff to (current date) - ageDays * days
		set hits to every message of inbox whose date received is less than cutoff
		set matchCount to count of hits
		if mode is "preview" then
			set samples to {}
			repeat with i from 1 to (my smaller(matchCount, 10))
				set end of samples to subject of item i of hits
			end repeat
			return {"ok", ageDays as text, destinationName, matchCount as text, samples}
		end if
		if matchCount > 100 then error "Safety limit: more than 100 matches; no messages moved."
		set movedCount to 0
		repeat with aMessage in hits
			try
				move aMessage to destinationBox
				set movedCount to movedCount + 1
			on error errText
				return {"partial", movedCount as text, matchCount as text, errText}
			end try
		end repeat
		return {"ok", movedCount as text, matchCount as text}
	end tell
end run

on smaller(a, b)
	if a < b then return a
	return b
end smaller
