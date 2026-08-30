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

-- Check for English language variants (en, eng, en-US, en-GB, enm, etc.)
local function is_english_subtitle(lang, title)
    lang, title = normalize(lang), normalize(title)
    
    -- Matches any tag starting with 'en' (en, eng, en-us, enm, etc.) or 'english'
    if lang:find("^en") or lang == "english" then
        return true
    end
    
    -- Fallback for untagged tracks that state English in the track title
    if (lang == "" or lang == "und" or lang == "unk") and (title:find("english") or title:find("eng")) then
        return true
    end
    
    return false
end

-- Block Signs/Songs (any variation)
local function is_signs_songs(title)
    title = normalize(title)
    return title:find("sign") or title:find("song") or title:find("s&s")
end

-- Extract proper display title for OSD
local function get_track_display_name(t)
    if t.title and t.title ~= "" then
        return t.title
    end
    local lang_str = (t.lang and t.lang ~= "") and t.lang:upper() or "ENG"
    return string.format("Track %d [%s]", t.id, lang_str)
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
            if is_english_subtitle(t.lang, t.title) and not is_signs_songs(t.title) then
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
    
    local valid_subs = {}
    local valid_subs_info = {}
    
    for _, t in ipairs(tracks) do
        if t.type == "sub" and is_english_subtitle(t.lang, t.title) and not is_signs_songs(t.title) then
            table.insert(valid_subs, t.id)
            table.insert(valid_subs_info, {id = t.id, title = get_track_display_name(t)})
        end
    end
    
    -- Add "none" option
    table.insert(valid_subs, "no")
    table.insert(valid_subs_info, {id = "no", title = "None"})
    
    -- Find current position
    local current_idx = 0
    for i, id in ipairs(valid_subs) do
        if id == current_sid or (id == "no" and current_sid == -1) then
            current_idx = i
            break
        end
    end
    
    -- Cycle to next
    local next_idx = (current_idx % #valid_subs) + 1
    local next_sid = valid_subs[next_idx]
    local next_info = valid_subs_info[next_idx]
    
    mp.commandv("set", "sid", next_sid)
    
    -- Show OSD with full title name
    mp.osd_message(string.format("Subtitle: %s", next_info.title), 2)
end

-- Check if file path is in allowed folders on F: drive
local function is_allowed_path()
    local path = mp.get_property("path", "")
    if not path or path == "" then
        return false
    end
    local lower_path = path:lower()
    return lower_path:find("^f:/movies/") 
        or lower_path:find("^f:/youtube/") 
        or lower_path:find("^f:/anime/")
        or lower_path:find("^f:\\movies\\") 
        or lower_path:find("^f:\\youtube\\") 
        or lower_path:find("^f:\\anime\\")
end

-- TRIGGERS
mp.register_event("file-loaded", function()
    if is_allowed_path() then
        mp.add_timeout(0.25, auto_select_tracks)
    end
end)

mp.register_script_message("cycle-english-subs", cycle_english_subs)
