--!strict
-- Minimal in-process signal for upward communication between services
-- (e.g. PhaseChanged, StateChanged). Handlers run in their own thread so one
-- failing handler cannot break the others.

export type Connection = {
	Connected: boolean,
	Disconnect: (self: Connection) -> (),
}

export type Signal = {
	_handlers: { [Connection]: (...any) -> () },
	Connect: (self: Signal, handler: (...any) -> ()) -> Connection,
	Fire: (self: Signal, ...any) -> (),
}

local Signal = {}
Signal.__index = Signal

function Signal.new(): Signal
	return setmetatable({ _handlers = {} }, Signal) :: any
end

function Signal.Connect(self: Signal, handler: (...any) -> ()): Connection
	local handlers = self._handlers
	local connection: Connection = {
		Connected = true,
		Disconnect = function(conn: Connection)
			conn.Connected = false
			handlers[conn] = nil
		end,
	}
	handlers[connection] = handler
	return connection
end

function Signal.Fire(self: Signal, ...: any)
	-- Snapshot so handlers may connect/disconnect while firing.
	local snapshot = {}
	for _, handler in self._handlers do
		table.insert(snapshot, handler)
	end
	for _, handler in snapshot do
		task.spawn(handler, ...)
	end
end

return Signal
