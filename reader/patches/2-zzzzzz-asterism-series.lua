-- Asterism series lookup, revision 15. Local metadata always wins.
-- Never write into books, sidecars, Aleph's index or the CWA catalogue.
local P=package.loaded.asterism
if not (P and P.active and P.study and P.on) then return end
local root=P.root.."/cache/asterism/grid10/"
local folder=P.home.."/CWA/"
local function loadMap()
    local raw=P.study.read(root.."series.tsv",524288)
    if not raw or raw:sub(-1)~="\n" then return end
    local lines=raw:gmatch("[^\r\n]+")
    local scope=(lines() or ""):match("^AsterismSeries1\t(%x+)$")
    if not scope or #scope~=64 then return end
    local members,keys={},{}
    for line in lines do
        local id,key,position,name=line:match("^([%x%-]+)\t([%x%-]+)\t([%d%.Ee%+%-]+)\t([^\t]+)$")
        local number=tonumber(position)
        if not id or #id~=36 or members[id] or not number or math.abs(number)>=1000000
            or name:find("%c") or (key~="-" and (#key~=32 or not key:match("^%x+$") or keys[key])) then return end
        local row={series=name,seriesIndex=number}
        members[id]=row
        if key~="-" then keys[key]=row end
    end
    return {scope=scope,members=members,keys=keys}
end
local function install()
    local Local=require("aleph_local")
    if Local.asterism_series then return end
    local map=loadMap()
    if not map then return end
    local sha=require("ffi/sha2")
    local cw=require("aleph_cweb")
    local fs=require("libs/libkoreader-lfs")
    local lastURL,lastUser,matched
    local function allowed()
        if not P.on("library") then return false end
        local c=cw.config()
        if not c or (c.folder or ""):gsub("/+$","")~=folder:sub(1,-2) then return false end
        local url,user=cw.rootURL() or "",c.user or ""
        if url~=lastURL or user~=lastUser then
            matched=sha.sha256(url.."\0"..user)==map.scope
            lastURL,lastUser=url,user
        end
        return matched
    end
    local bound=setmetatable({},{__mode="k"})
    local live=false
    local mt={__index=function(book,k)
        if live and (k=="series" or k=="seriesIndex") then
            local rec=bound[book]
            if rec and rec.path==book.path and rec.size==book.size and rec.modified==book.modified
                and not rawget(book,"series") then return rec.row[k] end
        end
    end}
    local function bind(lib)
        local enabled=allowed()
        live=enabled
        lib._group_cache=nil
        if not enabled then return end
        local receipts=fs.attributes(root.."imports","mode")=="directory"
        for _,b in ipairs(lib.books or {}) do
            if getmetatable(b)==mt then setmetatable(b,nil);bound[b]=nil end
            if not getmetatable(b) and not rawget(b,"series") and rawget(b,"seriesIndex")==nil
                and type(b.path)=="string" and b.path:sub(1,#folder)==folder and b.modified and b.size then
                local key=sha.md5(b.path..":"..b.modified..":"..b.size)
                local row=map.keys[key]
                if not row and receipts then
                    local text=P.study.read(root.."imports/"..key..".txt",96) or ""
                    local uuid=text:match("^([%x%-]+)\t[%x%-%.img]+$")
                    row=uuid and map.members[uuid]
                end
                if row then
                    bound[b]={row=row,path=b.path,size=b.size,modified=b.modified}
                    setmetatable(b,mt)
                end
            end
        end
    end
    local function refresh(lib)
        if not lib or getmetatable(lib)~=Local then return end
        if not pcall(bind,lib) then live=false;lib._group_cache=nil end
    end
    local new,touch=Local.new,Local.touch
    function Local.new(...)
        local lib=new(...)
        refresh(lib)
        return lib
    end
    function Local:touch(...)
        refresh(self)
        return touch(self,...)
    end
    for _,key in ipairs({"groups","groupEntries","query"}) do
        local original=Local[key]
        Local[key]=function(self,...)
            if getmetatable(self)==Local then
                local ok,enabled=pcall(allowed)
                if not ok then live=false;self._group_cache=nil
                elseif enabled~=live then refresh(self) end
            end
            return original(self,...)
        end
    end
    local a=P.library
    if a and a.index then
        local index=a.index
        a.index=function(...)
            local model=index(...)
            local ok,enabled=pcall(allowed)
            if ok and enabled then
                for _,r in ipairs(model.rows or {}) do
                    local rec=map.members[r.id]
                    if rec and rec.series==r.series then r.volume=rec.seriesIndex end
                end
            end
            return model
        end
    end
    Local.asterism_series=true
    refresh(Local.shared())
end
require("userpatch").registerPatchPluginFunc("aleph",function()
    if not pcall(install) then require("logger").warn("Asterism series lookup unavailable") end
end)
