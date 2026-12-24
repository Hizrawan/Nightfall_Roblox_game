# Recruitment and Surrender

To bring them back: move the services to `src/server/Services` and `RecruitmentUI` to `src/client/Controllers`, add them to `SERVICE_ORDER`
(after CaptureFlagService) and `CONTROLLER_ORDER`, put the pieces below back, and let SessionService call `SetOpen(true)` / `SetOpen(false)` /
`Reset()` of both next to CaptureFlagService. Helpers that were kept: `GroupService.Recruit` / `DetachToSolo`, `BaseService.HandleMemberDeparture` /
`HandleMemberArrival`, `AllianceService.LeaveAlliance`, `CombatService.PickBaseSpot`.

## GameConfig

```lua
	-- M15 Recruitment (GDD 8.2-8.4): after a valid PvP defeat the victim chooses Join / Reject.
	-- All numbers PROPOSED (P-05 timeout, cooldown); the two choices themselves are DECIDED.
	Recruitment = {
		Enabled = false, -- switched off in district mode: a beaten player is down, not recruited
		OfferSeconds = 20, -- no answer = Reject
		CooldownSeconds = 10 * MINUTE, -- before the same player can be offered a choice again
		OncePerPair = true, -- the same killer-victim pair is offered only once per session
		-- GDD 8.2: Reject "loses the old base claim": a Solo victim's base is Released, a Team
		-- member leaves the team and plays Solo (the team and its base stay). false = Reject
		-- changes nothing.
		RejectLeavesGroup = true,
		RateLimit = { Max = 4, Window = 2 }, -- RecruitmentChoose per player
	},

	-- M15 Surrender Victory (GDD 13.3).
	Surrender = {
		Enabled = false, -- switched off in district mode
		DisconnectGraceSeconds = 3 * MINUTE, -- a member offline longer than this stops blocking
		CheckSeconds = 5, -- how often the grace is re-evaluated
	},
```

## Types

```lua
-- M15 Recruitment / Surrender (GDD 8, 13.3).
export type RecruitmentChoice = "Join" | "Reject"

export type RecruitmentRecord = {
	victimId: number,
	killerId: number,
	fromGroupId: string, -- the victim's group when they were defeated
	toGroupId: string, -- the killer's group (the offered one)
	choice: RecruitmentChoice,
	timedOut: boolean, -- an unanswered offer counts as Reject
	at: number, -- server time
}

-- Payload of the RecruitmentOffer remote (S->C).
export type RecruitmentPayload = {
	kind: "Offer" | "Closed" | "Error",
	killerName: string?,
	groupName: string?, -- Offer / Closed(Join): the killer's group
	groupSize: number?,
	capacity: number?,
	canJoin: boolean?,
	leavesGroup: boolean?, -- Reject costs the old base claim (config)
	expiresAt: number?, -- server time
	result: string?, -- Closed: Join | Reject | Timeout | GroupGone
	reason: string?, -- Error / Closed: stable code
}
```

## Remotes

`RecruitmentOffer` (S->C, RecruitmentPayload), `RecruitmentChoose` (C->S, "Join" | "Reject").

## NightRecordService

```lua
local function onRecruitmentResolved(result: Types.RecruitmentRecord)
	if not open or result.choice ~= "Join" then
		return
	end
	local victim = Players:GetPlayerByUserId(result.victimId)
	if victim then
		PlayerStatsService.Increment(victim, "timesSurrendered")
	end
end
-- in Start: RecruitmentService.Resolved:Connect(onRecruitmentResolved)
```

## Locale (Indonesian, then English)

```lua
	["recruit.title"] = "Kamu dikalahkan oleh %s",
	["recruit.body"] = "Bergabung dengan %s (%d/%d) atau tolak?",
	["recruit.join"] = "Bergabung",
	["recruit.joinFull"] = "Tim penuh",
	["recruit.reject"] = "Tolak & bangun ulang",
	["recruit.rejectLeaves"] = "Menolak: kamu kehilangan klaim base lamamu dan bermain solo.",
	["recruit.rejectStays"] = "Menolak: tidak ada yang berubah.",
	["recruit.countdown"] = "Otomatis menolak dalam %d detik",
	["recruit.result.Join"] = "Kamu bergabung dengan %s.",
	["recruit.result.Reject"] = "Kamu menolak. Cari lokasi untuk membangun ulang.",
	["recruit.result.Timeout"] = "Waktu habis, dianggap menolak.",
	["recruit.result.GroupGone"] = "Tim pengalahmu sudah bubar. Dianggap menolak.",
	["recruit.err.GroupFull"] = "Tim itu sudah penuh.",
	["recruit.err.AlreadyInGroup"] = "Kamu sudah satu tim dengan mereka.",
	["recruit.err.NoOffer"] = "Tidak ada tawaran.",
	["recruit.err.Expired"] = "Tawaran sudah habis waktu.",
	["recruit.err.InvalidChoice"] = "Pilihan tidak valid.",

	["recruit.title"] = "You were defeated by %s",
	["recruit.body"] = "Join %s (%d/%d) or refuse?",
	["recruit.join"] = "Join",
	["recruit.joinFull"] = "Team full",
	["recruit.reject"] = "Reject & rebuild",
	["recruit.rejectLeaves"] = "Rejecting: you lose your old base claim and play solo.",
	["recruit.rejectStays"] = "Rejecting: nothing changes.",
	["recruit.countdown"] = "Rejects automatically in %d s",
	["recruit.result.Join"] = "You joined %s.",
	["recruit.result.Reject"] = "You refused. Find a place to rebuild.",
	["recruit.result.Timeout"] = "Time ran out, counted as a refusal.",
	["recruit.result.GroupGone"] = "Your conqueror's team disbanded. Counted as a refusal.",
	["recruit.err.GroupFull"] = "That team is full.",
	["recruit.err.AlreadyInGroup"] = "You are already on their team.",
	["recruit.err.NoOffer"] = "There is no offer.",
	["recruit.err.Expired"] = "The offer has expired.",
	["recruit.err.InvalidChoice"] = "Invalid choice.",
```

## Testing Recruitment & Surrender (M15)

Needs 2+ players in different groups with a base each. In Studio use `Test > Clients and Servers`. Player B kills player A with the Machete
(real PvP; a monster or fall never offers anything). A sees the Join / Reject panel with a 20 s countdown. **Join**: A moves into B's team
(respawn at B's base; A's old base passes ownership on or is Released if A was its last original member). **Reject** (or wait 20 s): a Solo
A loses the base claim, a Team member leaves the team and plays Solo. To get a Surrender Victory every original member of A's group
must be killed and choose Join on the same winner team (a Solo group needs just one). Kill the same victim again within the session or
within 10 minutes and nothing is offered. All numbers: `GameConfig.Recruitment` and `GameConfig.Surrender`.
