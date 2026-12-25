--!strict
-- One-time missions: each pays once per account. The rules are in OnceMissionService, the texts in Locale (once.<Id>.*).
--   Like     Roblox tells a game nothing about likes, so this one is based on trust.
--   Discord  needs the code from the community server (Systems/CommunityCode) and is only shown to players who may see
--            links to other sites (PolicyService: 13+). Without a code it is hidden for everybody.
--   Invite   somebody who never played before joined through this player's invite (Roblox friend referral).
export type Def = { Id: string, Coins: number }

local LIST: { Def } = {
	{ Id = "Like", Coins = 500 },
	{ Id = "Discord", Coins = 500 },
	{ Id = "Invite", Coins = 1000 },
}

local ById: { [string]: Def } = {}
for _, def in LIST do
	ById[def.Id] = def
end

return {
	List = LIST,
	ById = ById,
	LikeSeconds = 8, -- time between "how" and the claim button
	NewPlayerSeconds = 600, -- an invited player counts when the account's first visit began at most this long ago
	StoreName = "Referrals_v1",
	MaxInvitees = 50, -- names kept per inviter
}
