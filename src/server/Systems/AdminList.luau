--!strict
-- AdminList (L10): the accounts that may use the admin panel (GDD Phase 2 Bab 12: "dibatasi lewat daftar UserId admin di
-- server"). SERVER ONLY: this file lives in ServerScriptService, never in ReplicatedStorage, so clients can not read it.
--
-- HOW TO FILL IT: put the Roblox UserId (the number in your profile URL, roblox.com/users/<number>/profile) of each person
-- who may kick, ban, grant or revoke. Keep it short: every account here can use EVERY admin action. Example:
--     UserIds = { 123456789, 987654321 },
-- Empty = nobody is an admin in a live server (ModerationService prints a warning at boot). In Studio, the Dev flag StudioAdmin (GameConfig)
-- makes every test player an admin so the panel can be tried without editing this file.
-- Admins listed here can not be kicked or banned through the panel (including by another admin).

local AdminList = {
	UserIds = { 11577025626 } :: { number }, -- hdoka007
}

return AdminList
