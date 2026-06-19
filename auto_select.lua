-- pure_subbed_matcher.lua
local mp = require 'mp'
local utils = require 'mp.utils'
local msg = require "mp.msg"

-- HELPERS
local function normalize(val)
    return (val or ""):lower()
end

local function is_jpn_audio(lang, title)
    lang, title = normalize(lang), normalize(title)
    return lang == "ja" or lang == "jpn" or lang == "jp" or title:find("japanese") or title:find("jpn")
end

-- ONLY allow English language
local function is_english_subtitle(lang)
    lang = normalize(lang)
    return lang == "en" or lang == "eng" or lang == "english"
end

-- BLACKLIST: Non-English languages
local function is_blocked_language(lang)
    lang = normalize(lang)
    local blocked_langs = {
        "fr", "french",
        "es", "spanish", "castilian",
        "de", "german", "deutsch",
        "it", "italian", "italiano",
        "pt", "portuguese", "português", "portugues",
        "ru", "russian", "russkiy",
        "zh", "chinese", "mandarin", "cantonese",
        "ja", "japanese",
        "ko", "korean",
        "bn", "bangla", "bengali",
        "ar", "arabic",
        "tr", "turkish",
        "pl", "polish",
        "nl", "dutch",
        "sv", "swedish",
        "da", "danish",
        "fi", "finnish",
        "no", "norwegian",
        "hu", "hungarian",
        "ro", "romanian",
        "cs", "czech",
        "el", "greek",
        "he", "hebrew",
        "hi", "hindi",
        "ta", "tamil",
        "te", "telugu",
        "th", "thai",
        "vi", "vietnamese",
        "id", "indonesian",
        "ms", "malay",
        "uk", "ukrainian",
        "bg", "bulgarian",
        "hr", "croatian",
        "sr", "serbian",
        "sk", "slovak",
        "sl", "slovenian",
    }
    
    for _, blocked in ipairs(blocked_langs) do
        if lang == blocked then
            return true
        end
    end
    return false
end

-- Block Signs/Songs (any variation)
local function is_signs_songs(title)
    title = normalize(title)
    return title:find("sign") or title:find("song")
end

-- CORE AUTO-SELECT LOGIC
local function auto_select_tracks()
    local tracks = mp.get_property_native("track-list", {})
    local target_aid = nil
    local best_sid = nil

    for _, t in ipairs(tracks) do
        if t.type == "audio" then
            if is_jpn_audio(t.lang, t.title) and not target_aid then
                target_aid = t.id
            end
        elseif t.type == "sub" then
            -- Must be English AND not Signs/Songs
            if is_english_subtitle(t.lang) and not is_blocked_language(t.lang) and not is_signs_songs(t.title) then
                if not best_sid then
                    best_sid = t.id
                end
            end
        end
    end

    -- Apply Japanese Audio
    if target_aid then
        if mp.get_property_number("aid", -1) ~= target_aid then
            mp.commandv("set", "aid", target_aid)
            msg.info("Forced Japanese Audio (ID: " .. target_aid .. ")")
        end
    end

    -- Apply English Subtitle
    if best_sid then
        if mp.get_property_number("sid", -1) ~= best_sid then
            mp.commandv("set", "sid", best_sid)
            msg.info("Forced English Subtitle (ID: " .. best_sid .. ")")
        end
    else
        mp.commandv("set", "sid", "no")
        msg.warn("No suitable English subtitle found.")
    end
end

-- CUSTOM CYCLE FUNCTION (English subs + none)
local function cycle_english_subs()
    local tracks = mp.get_property_native("track-list", {})
    local current_sid = mp.get_property_number("sid", -1)
    
    -- Collect valid English subtitles (not Signs/Songs)
    local valid_subs = {}
    local valid_subs_info = {}
    
    for _, t in ipairs(tracks) do
        if t.type == "sub" and is_english_subtitle(t.lang) and not is_blocked_language(t.lang) and not is_signs_songs(t.title) then
            table.insert(valid_subs, t.id)
            table.insert(valid_subs_info, {id = t.id, title = t.title})
        end
    end
    
    -- Add "none" option
    table.insert(valid_subs, "no")
    table.insert(valid_subs_info, {id = "no", title = "None"})
    
    -- Find current position
    local current_idx = 0
    for i, id in ipairs(valid_subs) do
        if id == current_sid then
            current_idx = i
            break
        end
    end
    
    -- Cycle to next
    local next_idx = (current_idx % #valid_subs) + 1
    local next_sid = valid_subs[next_idx]
    local next_info = valid_subs_info[next_idx]
    
    mp.commandv("set", "sid", next_sid)
    
    -- Show OSD
    local sub_name = next_info.title or "None"
    mp.osd_message(string.format("Subtitle: %s", sub_name), 2)
end

-- TRIGGERS
mp.register_event("file-loaded", function()
    mp.add_timeout(0.25, auto_select_tracks)
end)

mp.register_script_message("cycle-english-subs", cycle_english_subs)
