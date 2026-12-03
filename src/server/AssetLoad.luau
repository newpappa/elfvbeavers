-- InsertService.LoadAsset for many assets at once: each call is a web round trip, so loading
-- them one after another made server start take seconds. AssetLoad.many starts every load
-- together and returns when all have finished.
local InsertService = game:GetService("InsertService")

local AssetLoad = {}

-- ids: key -> asset id (nil or 0 is skipped). Returns key -> loaded Model, or key -> error text.
function AssetLoad.many<K>(ids: { [K]: number? }): ({ [K]: Instance }, { [K]: string })
	local loaded: { [K]: Instance } = {}
	local failed: { [K]: string } = {}
	local pending = 0
	local waiting: thread? = nil
	for key, id in ids do
		if not id or id == 0 then
			failed[key] = "no asset id"
			continue
		end
		pending += 1
		task.spawn(function()
			local ok, res = pcall(InsertService.LoadAsset, InsertService, id)
			if ok and res then
				loaded[key] = res
			else
				failed[key] = tostring(res)
			end
			pending -= 1
			if pending == 0 and waiting then
				task.spawn(waiting)
			end
		end)
	end
	if pending > 0 then
		waiting = coroutine.running()
		coroutine.yield()
	end
	return loaded, failed
end

-- Runs loader functions side by side (each may yield) and returns when all are done.
function AssetLoad.together(fns: { () -> () })
	local pending = #fns
	local waiting: thread? = nil
	for _, fn in fns do
		task.spawn(function()
			local ok, err = pcall(fn)
			if not ok then
				warn("[AssetLoad] " .. tostring(err))
			end
			pending -= 1
			if pending == 0 and waiting then
				task.spawn(waiting)
			end
		end)
	end
	if pending > 0 then
		waiting = coroutine.running()
		coroutine.yield()
	end
end

return AssetLoad
