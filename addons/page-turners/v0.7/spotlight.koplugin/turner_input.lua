-- Read only an explicitly selected Linux Bluetooth input. No device grabs,
-- shell commands, key logging, global key map changes or radio management.
local ffi = require("ffi")
local bit = require("bit")
require("ffi/linux_input_h")
local C = ffi.C
local Input = {}
local fields = {"bustype", "vendor", "product", "version"}

local function attribute(base, key)
    local file = io.open(base .. key, "r")
    if not file then return end
    local line = file:read("*l")
    file:close()
    return line
end

local function clean(s)
    return s and #s > 0 and #s < 127 and not s:find("%c")
end

local function describe(index)
    local base = "/sys/class/input/event" .. index .. "/device/"
    local id = {}
    for i, field in ipairs(fields) do
        local raw = attribute(base, "id/" .. field)
        id[i] = raw and tonumber(raw, 16)
        if not id[i] or (i == 1 and id[i] ~= 5) then return end -- BUS_BLUETOOTH
    end
    local name = attribute(base, "name")
    if not clean(name) then return end
    local uniq = attribute(base, "uniq")
    if not clean(uniq) or not uniq:find("[1-9a-zA-Z]") then uniq = nil end
    return {name=name, id=id, uniq=uniq, index=index, keys=attribute(base, "capabilities/key")}
end

function Input.list()
    local list = {}
    for i=0,31 do
        local d = describe(i)
        if d and (not d.keys or d.keys:find("[1-9a-fA-F]")) then list[#list+1] = d end
    end
    return list
end

-- Never persist a transient event number. Some composite devices have several
-- interfaces under one identifier. Require an unambiguous capability match.
function Input.identity(d)
    return {name=d.name, id=d.id, uniq=d.uniq, keys=d.keys}
end

function Input.same(a, b)
    if not a or not b or type(a.id) ~= "table" or type(b.id) ~= "table"
            or a.name ~= b.name or a.uniq ~= b.uniq or a.keys ~= b.keys then return false end
    for i=1,4 do if a.id[i] ~= b.id[i] then return false end end
    return true
end

function Input.find(identity)
    if not identity.uniq then return end
    local found
    for _, d in ipairs(Input.list()) do
        if Input.same(identity, d) then
            if found then return end
            found = d
        end
    end
    return found
end

local function textField(fd, request)
    local buf = ffi.new("char[128]")
    local length = C.ioctl(fd, request, buf)
    if length > 0 and length < 128 then return ffi.string(buf) end
end

function Input.open(d)
    local fd = C.open("/dev/input/event" .. d.index, bit.bor(C.O_RDONLY, C.O_NONBLOCK, C.O_CLOEXEC))
    if fd < 0 then return end
    -- Check the actual fd in case hotplug reused a number during selection.
    local id = ffi.new("uint16_t[4]")
    local valid = C.ioctl(fd, 0x80084502, id) >= 0 -- EVIOCGID
        and textField(fd, 0x80804506) == d.name -- EVIOCGNAME(128)
        and (not d.uniq or textField(fd, 0x80804508) == d.uniq) -- EVIOCGUNIQ(128)
        and Input.same(d, describe(d.index))
    for i=1,4 do valid = valid and id[i-1] == d.id[i] end
    if not valid then C.close(fd) return end
    return {fd=fd, buf=ffi.new("struct input_event[64]")}
end

function Input.close(stream)
    if stream and stream.fd then C.close(stream.fd) stream.fd = nil end
end

-- Common arrows, page keys, volume, media controls, enter, space and mouse
-- buttons. Unknown codes can be inspected, but are never assigned an action.
local usable = {}
for _, code in ipairs({28,57,96,102,103,104,105,106,107,108,109,114,115,
        163,164,165,166,168,200,207,208,272,273,274,275,276,277,278,279,
        304,305,307,308,310,311,402,403}) do usable[code] = true end

function Input.allowed(code)
    return usable[code] == true
end

function Input.read(stream)
    local n = tonumber(C.read(stream.fd, stream.buf, ffi.sizeof(stream.buf)))
    if n < 0 then
        local err = ffi.errno()
        if err == C.EAGAIN or err == C.EINTR then return {} end
        return
    end
    local size = ffi.sizeof(stream.buf[0])
    if n == 0 or n % size ~= 0 then return end
    local presses = {}
    for i=0,n/size-1 do
        local e = stream.buf[i]
        if e.type == 0 and e.code == 3 then return end -- SYN_DROPPED
        if e.type == 1 and e.value == 1 then presses[#presses+1] = tonumber(e.code) end
    end
    return presses
end

return Input
