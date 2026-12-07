Text = Config.Text

-- Model hashes can come back signed on the client and unsigned on the server.
-- Normalise both to the same string key.
function ModelKey(hash)
    hash = math.tointeger(hash) or math.floor(hash)
    if hash < 0 then hash = hash + 4294967296 end
    return tostring(hash)
end

GurneyKey = ModelKey(Config.GurneyModel)
