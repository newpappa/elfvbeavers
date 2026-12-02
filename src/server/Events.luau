-- Tiny event bus so gameplay modules can report what a player just did
-- (planted, bought a decoration, ...) without depending on the tutorial.
local Events = {}

local listeners: { (Player, string, any) -> () } = {}

function Events.on(fn: (Player, string, any) -> ())
	table.insert(listeners, fn)
end

function Events.fire(player: Player, key: string, data: any?)
	for _, fn in listeners do
		task.spawn(fn, player, key, data)
	end
end

function Events.find(list: { any }, id: string): any?
	for _, def in list do
		if def.id == id then
			return def
		end
	end
	return nil
end

return Events
