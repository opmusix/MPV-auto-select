local mp = require 'mp'
local msg = require 'mp.msg'

-- ==========================================
-- CONFIGURATION & SMART KEYWORDS
-- ==========================================
-- If true, subtitle tracks with no language tag ("" or "und") are allowed
-- as long as they aren't flagged or matched by SUB_EXCLUDE.
-- Set to false to require an explicit English language tag.
local ALLOW_UNKNOWN_SUB_LANG = true

local AUDIO_LANGS = {
    jp = { "ja", "jp", "jpn", "jap", "japanese" },
    en = { "en", "eng", "english" },
    hi = { "hi", "hin", "hindi" },
    zh = { "zh", "zho", "chi", "chs", "cht", "cmn", "chinese", "mandarin" }
}

local AUDIO_PRIORITY = {
    { name = "Japanese", priority = 1, keywords = AUDIO_LANGS.jp },
    { name = "English",  priority = 2, keywords = AUDIO_LANGS.en },
    { name = "Hindi",    priority = 3, keywords = AUDIO_LANGS.hi },
    { name = "Chinese",  priority = 4, keywords = AUDIO_LANGS.zh },
}

-- Language-only match for subtitles (do NOT put "full" or "dialogue" here)
local SUB_LANGS_EN = { "en", "eng", "english" }

-- Title keywords to exclude from subtitles
local SUB_EXCLUDE = {
    "sign", "signs", "song", "songs", "s s",
    "forced", "op", "ed", "commentary", "raw",
    "dub", "dubs", "dubbed", "dubtitle", "dubtitles",
    "sdh", "cc", "closed caption", "closed captions",
    "hearing impaired", "impaired"
}

-- ==========================================
-- STATE VARIABLES
-- ==========================================
local valid_audio = {}
local valid_subs = {}

-- Symmetrical ASCII normalization
local function normalize_str(s)
    if not s then return "" end
    s = s:lower()
    s = s:gsub("%p", " "):gsub("%s+", " "):gsub("^%s*(.-)%s*$", "%1")
    return s
end

-- Whole-word pattern search (prevents matching "ed" inside "retimed", "en" inside "french", etc.)
local function is_match(text, keyword_list)
    local clean_text = normalize_str(text)
    if clean_text == "" then return false end

    for _, kw in ipairs(keyword_list) do
        local clean_kw = normalize_str(kw)
        if clean_kw ~= "" then
            local pattern = "%f[%a]" .. clean_kw .. "%f[%A]"
            if clean_text:find(pattern) then
                return true
            end
        end
    end
    return false
end

local function is_unknown_lang(clean_lang)
    return clean_lang == "" or clean_lang == "und"
end

local function detect_audio_lang(source)
    if source == "" then return nil end
    for _, entry in ipairs(AUDIO_PRIORITY) do
        if is_match(source, entry.keywords) then
            return entry
        end
    end
    return nil
end

local function track_id_str(id)
    if type(id) == "number" then
        return string.format("%d", id)
    end
    return tostring(id)
end

local function format_osd_name(track)
    if track.title and track.title ~= "" then
        return track.name .. " — " .. track.title
    end
    return track.name
end

local function find_current_index(list, prop_name)
    local current_id = mp.get_property(prop_name)
    local current_num = tonumber(current_id)

    for i, track in ipairs(list) do
        if current_num and type(track.id) == "number" then
            if current_num == track.id then
                return i
            end
        elseif current_id == tostring(track.id) then
            return i
        end
    end
    return 0
end

-- ==========================================
-- TRACK FILTERING
-- ==========================================
local function analyze_tracks()
    valid_audio = {}
    valid_subs = {}

    local tracks = mp.get_property_native("track-list", {}) or {}

    for global_track_idx, t in ipairs(tracks) do
        local clean_lang = normalize_str(t.lang)
        local title = t.title or ""
        local unknown_lang = is_unknown_lang(clean_lang)

        -- AUDIO FILTERING
        if t.type == "audio" then
            local matched = detect_audio_lang(clean_lang)
            if not matched and unknown_lang then
                matched = detect_audio_lang(title)
            end

            if matched then
                table.insert(valid_audio, {
                    id = t.id,
                    name = matched.name,
                    title = title,
                    priority = matched.priority,
                    original_index = global_track_idx
                })
            end

        -- SUBTITLE FILTERING
        elseif t.type == "sub" then
            -- 1. Reject via native mpv track flags (catches forced, SDH/hearing-impaired, commentary)
            local excluded_by_flag = t.forced or t["hearing-impaired"] or t.commentary

            -- 2. Reject via title keywords (Signs & Songs, Dubtitles, SDH, etc.)
            local excluded_by_title = is_match(title, SUB_EXCLUDE)

            -- 3. Require English language tag (or untagged if ALLOW_UNKNOWN_SUB_LANG is enabled)
            local is_english = is_match(clean_lang, SUB_LANGS_EN)
            local valid_lang = is_english or (unknown_lang and (is_match(title, SUB_LANGS_EN) or ALLOW_UNKNOWN_SUB_LANG))

            if not excluded_by_flag and not excluded_by_title and valid_lang then
                table.insert(valid_subs, {
                    id = t.id,
                    name = "English",
                    title = title,
                    original_index = global_track_idx
                })
            end
        end
    end

    -- Sort audio by language priority, then original file order
    table.sort(valid_audio, function(a, b)
        if a.priority ~= b.priority then
            return a.priority < b.priority
        end
        return a.original_index < b.original_index
    end)

    -- Keep subtitles in original file order
    table.sort(valid_subs, function(a, b)
        return a.original_index < b.original_index
    end)

    -- Number duplicate names (e.g., "English" -> "English 1", "English 2")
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

    resolve_duplicate_names(valid_audio)
    resolve_duplicate_names(valid_subs)

    table.insert(valid_subs, { id = "no", name = "None", title = "" })
    table.insert(valid_audio, { id = "no", name = "None", title = "" })
end

-- ==========================================
-- AUTO-APPLY ON LOAD
-- ==========================================
local function auto_setup()
    analyze_tracks()

    if #valid_audio > 1 then
        mp.set_property("aid", track_id_str(valid_audio[1].id))
    end

    if #valid_subs > 1 then
        mp.set_property("sid", track_id_str(valid_subs[1].id))
    else
        mp.set_property("sid", "no")
    end
end

-- ==========================================
-- CUSTOM CYCLERS & SCALERS
-- ==========================================
local function cycle_subs()
    if #valid_subs == 0 then return end
    local current_idx = find_current_index(valid_subs, "sid")
    local next_idx = (current_idx % #valid_subs) + 1
    local next_sub = valid_subs[next_idx]
    mp.set_property("sid", track_id_str(next_sub.id))
    mp.osd_message("Subtitle: " .. format_osd_name(next_sub), 2)
end

local function cycle_audio()
    if #valid_audio == 0 then return end
    local current_idx = find_current_index(valid_audio, "aid")
    local next_idx = (current_idx % #valid_audio) + 1
    local next_audio = valid_audio[next_idx]
    mp.set_property("aid", track_id_str(next_audio.id))
    mp.osd_message("Audio: " .. format_osd_name(next_audio), 2)
end

local function adjust_sub_scale(amount)
    local delta = tonumber(amount)
    if not delta then return end
    local current = mp.get_property_number("sub-scale", 1.0)
    local new_scale = math.max(0.1, current + delta)
    mp.set_property_number("sub-scale", new_scale)
    mp.osd_message(string.format("Sub Scale: %.2fx", new_scale), 1)
end

-- Debug Dump Script Message
local function dump_tracks()
    for i, a in ipairs(valid_audio) do
        msg.info(("Audio %d: id=%s name=%s title=%s"):format(i, tostring(a.id), a.name, a.title or ""))
    end
    for i, s in ipairs(valid_subs) do
        msg.info(("Sub %d: id=%s name=%s title=%s"):format(i, tostring(s.id), s.name, s.title or ""))
    end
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
