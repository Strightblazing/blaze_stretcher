Text = Config.Text

-- Model hashes can come back signed on the client and unsigned on the server.
-- Normalise both to the same string key.
function ModelKey(hash)
    hash = math.tointeger(hash) or math.floor(hash)
    if hash < 0 then hash = hash + 4294967296 end
    return tostring(hash)
end

GurneyKey = ModelKey(Config.GurneyModel)

-- Debug log (Config.Debug). Prints in F8 / the server console. On the server, Dbg also
-- sends the line to the players involved so it lands in their FiveM log too.
function Dbg(fmt, ...)
    if not Config.Debug then return end
    local ok, msg = pcall(string.format, fmt, ...)
    msg = '[blaze_stretcher:debug] ' .. (ok and msg or tostring(fmt))
    print(msg)
    return msg
end
