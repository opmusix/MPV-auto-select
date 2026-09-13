local mp = require 'mp'
local msg = require 'mp.msg'

-- ==========================================
-- SMART KEYWORDS
-- ==========================================
local AUDIO_LANGS = {
    jp = { "ja", "jpn", "japanese" },
    en = { "en", "eng", "english" },
    hi = { "hi", "hin", "hindi" }
}

local SUB_EXCLUDE = { "sign", "song", "s&s", "forced", "op", "ed", "commentary", "raw" }
local SUB_INCLUDE = { "en", "eng", "english", "dialogue", "full" }

-- ==========================================
-- STATE VARIABLES
-- ==========================================
local valid_audio = {}
local valid_subs = {}
local current_audio_idx = 1
local current_sub_idx = 1

-- Symmetrical ASCII normalization
local function normalize_str(s)
    if not s then return "" end
    s = s:lower()
    s = s:gsub("%p", " "):gsub("%s+", " "):gsub("^%s*(.-)%s*$", "%1")
    return s
end

-- Plain-text literal pattern search
local function is_match(text, keyword_list)
    local clean_text = normalize_str(text)
    for _, kw in ipairs(keyword_list) do
        local clean_kw = normalize_str(kw)
        if clean_kw ~= "" and clean_text:find(clean_kw, 1, true) then
            return true
        end
    end
    return false
end

-- ==========================================
-- TRACK FILTERING
-- ==========================================
local function analyze_tracks()
    valid_audio = {}
    valid_subs = {}
    current_audio_idx = 1
    current_sub_idx = 1
    
    local tracks = mp.get_property_native("track-list", {}) or {}
    local global_track_idx = 0

    for _, t in ipairs(tracks) do
        global_track_idx = global_track_idx + 1
        local lang = t.lang or ""
        local title = t.title or ""
        local combined_meta = lang .. " " .. title

        -- AUDIO FILTERING
        if t.type == "audio" then
            if is_match(combined_meta, AUDIO_LANGS.jp) then
                table.insert(valid_audio, { id = t.id, name = "Japanese", priority = 1, original_index = global_track_idx })
            elseif is_match(combined_meta, AUDIO_LANGS.en) then
                table.insert(valid_audio, { id = t.id, name = "English", priority = 2, original_index = global_track_idx })
            elseif is_match(combined_meta, AUDIO_LANGS.hi) then
                table.insert(valid_audio, { id = t.id, name = "Hindi", priority = 3, original_index = global_track_idx })
            end

        -- SUBTITLE FILTERING
        elseif t.type == "sub" then
            if not is_match(combined_meta, SUB_EXCLUDE) then
                if is_match(combined_meta, SUB_INCLUDE) or lang == "" or lang == "und" then
                    table.insert(valid_subs, { id = t.id, name = "English", original_index = global_track_idx })
                end
            end
        end
    end

    -- Sort by priority, then by original file order to ensure stable, predictable numbering
    table.sort(valid_audio, function(a, b)
        if a.priority ~= b.priority then
            return a.priority < b.priority
        else
            return a.original_index < b.original_index
        end
    end)

    table.sort(valid_subs, function(a, b)
        return a.original_index < b.original_index
    end)

    -- Helper to number duplicate names (e.g., "English" -> "English 1", "English 2")
    local function resolve_duplicate_names(track_list)
        local name_counts = {}
        for _, track in ipairs(track_list) do
            name_counts[track.name] = (name_counts[track.name] or 0) + 1
        end
        
        local name_indices = {}
        for _, track in ipairs(track_list) do
            if name_counts[track.name] > 1 then
                name_indices[track.name] = (name_indices[track.name] or 0) + 1
                track.name = track.name .. " " .. name_indices[track.name]
            end
        end
    end

    -- Apply numbering to both audio and subs if there are duplicates
    resolve_duplicate_names(valid_audio)
    resolve_duplicate_names(valid_subs)

    table.insert(valid_subs, { id = "no", name = "None" })
    table.insert(valid_audio, { id = "no", name = "None" })
end

-- ==========================================
-- AUTO-APPLY ON LOAD
-- ==========================================
local function auto_setup()
    analyze_tracks()

    if #valid_audio > 1 then
        mp.set_property("aid", valid_audio[1].id)
    end

    if #valid_subs > 1 then 
        mp.set_property("sid", valid_subs[1].id)
    else
        mp.set_property("sid", "no")
    end
end

-- ==========================================
-- CUSTOM CYCLERS & SCALERS
-- ==========================================
local function cycle_subs()
    if #valid_subs == 0 then return end
    current_sub_idx = (current_sub_idx % #valid_subs) + 1
    local next_sub = valid_subs[current_sub_idx]
    
    mp.set_property("sid", next_sub.id)
    mp.osd_message("Subtitle: " .. next_sub.name, 2)
end

local function cycle_audio()
    if #valid_audio == 0 then return end
    current_audio_idx = (current_audio_idx % #valid_audio) + 1
    local next_audio = valid_audio[current_audio_idx]
    
    mp.set_property("aid", next_audio.id)
    mp.osd_message("Audio: " .. next_audio.name, 2)
end

local function adjust_sub_scale(amount)
    local current = mp.get_property_number("sub-scale", 1.0)
    local new_scale = current + tonumber(amount)
    if new_scale < 0.1 then new_scale = 0.1 end
    mp.set_property("sub-scale", new_scale)
    mp.osd_message(string.format("Sub Scale: %.2fx", new_scale), 1)
end

-- Debug Dump Script Message
local function dump_tracks()
    for i, a in ipairs(valid_audio) do msg.info(("Audio %d: id=%s name=%s"):format(i, tostring(a.id), a.name)) end
    for i, s in ipairs(valid_subs) do msg.info(("Sub %d: id=%s name=%s"):format(i, tostring(s.id), s.name)) end
    mp.osd_message(string.format("Filtered: %d Audio, %d Subs", #valid_audio - 1, #valid_subs - 1), 3)
end

-- ==========================================
-- HOOKS & BINDS
-- ==========================================
mp.register_event("file-loaded", auto_setup)
mp.register_script_message("cycle-filtered-subs", cycle_subs)
mp.register_script_message("cycle-filtered-audio", cycle_audio)
mp.register_script_message("adjust-sub-scale", adjust_sub_scale)
mp.register_script_message("autoselect-dump", dump_tracks)
