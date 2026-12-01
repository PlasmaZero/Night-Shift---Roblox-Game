local Rules = require("../src/ReplicatedStorage/GameRules")
local StatsRecord = require("../src/ServerScriptService/StatsRecord")

assert(Rules.TaskCount(1, 1, 10) == 3, "solo opener")
assert(Rules.TaskCount(5, 1, 10) == 5, "solo late nights")
assert(Rules.TaskCount(5, 2, 10) == 7, "two-player progression")
assert(Rules.TaskCount(6, 4, 10) == 9, "four-player overtime")
assert(Rules.TaskCount(50, 4, 4) == 4, "never requires more terminals than exist")
assert(Rules.TaskCount(1, 2, 0) == 0, "handles unavailable terminals")
assert(Rules.TaskCount(5, 4, 10) == Rules.TaskCount(99, 4, 10), "overtime difficulty cap")

for night = 1, 10 do
	for _, escape in { true, false } do
		for _, alarmed in { true, false } do
			local speed = Rules.SentinelSpeed(night, escape, alarmed)
			assert(speed > Rules.WalkSpeed and speed < Rules.SprintSpeed, "chase speed bounds")
		end
	end
end
assert(Rules.SentinelSpeed(40, true, true) == 23.5, "overtime escape and alarms remain outrunnable")
assert(Rules.NextNight(5, true) == 6, "campaign completion continues into overtime")
assert(Rules.NextNight(5, false) == 5, "failed campaign night retries")
assert(Rules.NextNight(9, false) == 1, "overtime wipe resets the shift")

local duration, width = Rules.Calibration(5)
local laterDuration, laterWidth = Rules.Calibration(99)
assert(duration == laterDuration and width == laterWidth, "calibration also caps in overtime")
assert(not Rules.CanBypass(1, 3, false), "first night introduces standard calibration")
assert(Rules.CanBypass(2, 2, false), "bypass can shortcut at least two stages")
assert(not Rules.CanBypass(2, 1, false), "bypass cannot replace just one stage")
assert(not Rules.CanBypass(5, 3, true), "spent bypass stays unavailable")
local bypassDuration, bypassWidth = Rules.Calibration(5, true)
assert(bypassDuration < duration and bypassWidth < width, "bypass is a harder check")
local lateBypassDuration, lateBypassWidth = Rules.Calibration(99, true)
assert(bypassDuration == lateBypassDuration and bypassWidth == lateBypassWidth, "bypass difficulty also caps")
local zoneStart = 0.45
assert(Rules.CalibrationHit(duration * (zoneStart + width / 2), duration, zoneStart, width), "center of the zone")
assert(Rules.CalibrationHit(duration * zoneStart - 0.025, duration, zoneStart, width), "edge grace")
assert(not Rules.CalibrationHit(duration * zoneStart - 0.06, duration, zoneStart, width), "early miss")
assert(not Rules.CalibrationHit(duration * (zoneStart + width) + 0.06, duration, zoneStart, width), "late miss")
assert(not Rules.CalibrationHit(-0.01, duration, zoneStart, width), "rejects a pre-sweep press")
assert(not Rules.CalibrationHit(duration + 0.01, duration, zoneStart, width), "rejects an expired press")

local now = 1000
local legacy = { best = 8, escapes = 10, tasks = 20 }
local first = { id = "server-a", at = now, best = 5, escapes = 1, tasks = 3 }
local second = { id = "server-b", at = now, best = 9, escapes = 2, tasks = 4 }
local saved = StatsRecord.Apply(legacy, first, now)
assert(saved.best == 8 and saved.escapes == 11 and saved.tasks == 23, "legacy stats merge")
saved = StatsRecord.Apply(saved, second, now)
saved = StatsRecord.Apply(saved, first, now)
saved = StatsRecord.Apply(saved, second, now)
assert(saved.best == 9 and saved.escapes == 13 and saved.tasks == 27, "overlapping writes survive retried batches")
assert(legacy.escapes == 10 and legacy.tasks == 20, "UpdateAsync reducer leaves input untouched")
local fresh = StatsRecord.Apply(nil, first, now)
assert(fresh.best == 5 and fresh.tasks == 3, "new profile")
assert(StatsRecord.Apply(saved, first, now + 4 * 24 * 60 * 60) == nil, "expired batch cannot replay")

print("Gameplay regression checks passed")
