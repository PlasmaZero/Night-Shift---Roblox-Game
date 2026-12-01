local Rules = {}

Rules.StandardNights = 5
Rules.WalkSpeed = 16
Rules.SprintSpeed = 24
Rules.RoundTimes = table.freeze({ Prep = 8, Escape = 50, Cleared = 3, Failed = 6, Won = 12, Respawn = 8 })

function Rules.Difficulty(night)
	return math.clamp(night, 1, Rules.StandardNights)
end

function Rules.TaskCount(night, crewSize, stationCount)
	local difficulty = Rules.Difficulty(night)
	local count = if crewSize == 1 then 3 + math.floor(difficulty / 2)
		else 2 + difficulty + math.clamp(crewSize - 2, 0, 2)
	return math.min(count, stationCount)
end

function Rules.SentinelSpeed(night, escaping, alarmed)
	local speed = 18 + Rules.Difficulty(night) + (if escaping then 1 else 0) + (if alarmed then 1.5 else 0)
	return math.min(speed, Rules.SprintSpeed - 0.5)
end

function Rules.CanBypass(night, checksLeft, used)
	return night >= 2 and checksLeft >= 2 and not used
end

function Rules.Calibration(night, bypass)
	local difficulty = Rules.Difficulty(night)
	local duration = 1.60 - difficulty * 0.09
	local width = 0.26 - difficulty * 0.016
	if bypass then
		return duration * 0.78, width * 0.70
	end
	return duration, width
end

function Rules.CalibrationHit(elapsed, duration, zoneStart, zoneWidth)
	local grace = 0.05 -- seconds on each edge, independent of sweep speed
	return elapsed >= 0 and elapsed <= duration
		and elapsed >= zoneStart * duration - grace
		and elapsed <= (zoneStart + zoneWidth) * duration + grace
end

function Rules.NextNight(night, escaped)
	if escaped then
		return night + 1
	end
	return if night > Rules.StandardNights then 1 else night
end

return table.freeze(Rules)
