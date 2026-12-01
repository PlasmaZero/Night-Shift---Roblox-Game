-- The original best/escapes/tasks fields are still the authoritative totals.
local StatsRecord = {}
local BATCH_TTL = 3 * 24 * 60 * 60

function StatsRecord.Count(value)
	value = tonumber(value)
	return if type(value) == "number" and value >= 0 and value < math.huge then math.floor(value) else 0
end

function StatsRecord.Read(record)
	record = if type(record) == "table" then record else {}
	return {
		best = StatsRecord.Count(record.best),
		escapes = StatsRecord.Count(record.escapes),
		tasks = StatsRecord.Count(record.tasks),
		batches = if type(record.batches) == "table" then record.batches else {},
	}
end

function StatsRecord.Apply(record, batch, now)
	if batch.at < now - BATCH_TTL then
		return nil
	end
	local totals = StatsRecord.Read(record)
	local recent = {}
	for id, timestamp in totals.batches do
		if type(timestamp) == "number" and timestamp >= now - BATCH_TTL then
			recent[id] = timestamp
		end
	end
	if not recent[batch.id] then
		totals.best = math.max(totals.best, batch.best)
		totals.escapes += batch.escapes
		totals.tasks += batch.tasks
		recent[batch.id] = batch.at
	end
	totals.batches = recent
	return totals
end

return StatsRecord
