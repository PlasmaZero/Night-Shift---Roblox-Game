local HttpService = game:GetService("HttpService")

local state = { phase = "WAITING", night = 1, remaining = 0, id = 0, endsAt = 0, extracted = 0 }
local RoundState = {}

function RoundState.Get()
	return state
end

function RoundState.Set(phase, night, remaining, id, endsAt, extracted)
	state = table.freeze({
		phase = phase,
		night = night,
		remaining = remaining or 0,
		id = id or 0,
		endsAt = endsAt or 0,
		extracted = extracted or 0,
	})
	-- One replicated value gives new clients a complete snapshot immediately.
	workspace:SetAttribute("RoundState", HttpService:JSONEncode(state))
end

function RoundState.IsActive()
	return state.phase == "TASKS" or state.phase == "ESCAPE"
end

return RoundState
