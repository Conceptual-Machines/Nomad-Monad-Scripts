-- @description SideFX - Smart FX Container Manager
-- @author Nomad Monad
-- @version 0.1.0
-- @provides
--   [nomain] lib/*.lua
-- @link https://github.com/lucaromagnoli/Nomad-Monad-Scripts
-- @about
--   # SideFX
--   
--   Smart FX container management for Reaper 7+.
--   
--   Features:
--   - Visual rack-style FX chain view
--   - One-click parallel chain creation
--   - Instrument layer routing (fix multi-instrument container issues)
--   - Container routing diagnostics
--
-- @changelog
--   v0.1.0 - Initial release
--     + Container visualization
--     + Parallel rack creation
--     + Instrument layer creation
--     + Routing diagnostics

local r = reaper

-- Setup paths
local script_path = ({ r.get_action_context() })[2]:match('^.+[\\//]')
package.path = script_path .. "?.lua;" .. package.path

-- Load modules
local container = require('lib.container')
local routing = require('lib.routing')

--------------------------------------------------------------------------------
-- ImGui Setup
--------------------------------------------------------------------------------

local ctx = nil
local WINDOW_FLAGS = r.ImGui_WindowFlags_None()
local WINDOW_TITLE = "SideFX"
local WINDOW_WIDTH = 400
local WINDOW_HEIGHT = 500

-- UI State
local state = {
    track = nil,
    track_name = "No track selected",
    fx_list = {},
    selected_fx = {},  -- Set of selected FX indices
    show_debug = false,
}

--------------------------------------------------------------------------------
-- Helper Functions
--------------------------------------------------------------------------------

local function get_selected_track()
    local track = r.GetSelectedTrack(0, 0)
    if track then
        local _, name = r.GetTrackName(track)
        return track, name
    end
    return nil, "No track selected"
end

local function refresh_fx_list()
    state.fx_list = {}
    if not state.track then
        return
    end
    state.fx_list = container.get_all_fx_flat(state.track)
end

local function toggle_fx_selection(fx_idx)
    if state.selected_fx[fx_idx] then
        state.selected_fx[fx_idx] = nil
    else
        state.selected_fx[fx_idx] = true
    end
end

local function get_selected_fx_indices()
    local indices = {}
    for idx, _ in pairs(state.selected_fx) do
        indices[#indices + 1] = idx
    end
    table.sort(indices)
    return indices
end

local function clear_selection()
    state.selected_fx = {}
end

--------------------------------------------------------------------------------
-- UI Components
--------------------------------------------------------------------------------

local function draw_fx_item(fx_info)
    local indent = string.rep("  ", fx_info.depth)
    local icon = fx_info.is_container and "📦 " or "🔌 "
    local label = indent .. icon .. fx_info.name
    
    local is_selected = state.selected_fx[fx_info.fx_idx] == true
    
    if r.ImGui_Selectable(ctx, label, is_selected) then
        -- Shift+click for multi-select
        if r.ImGui_IsKeyDown(ctx, r.ImGui_Mod_Shift()) then
            toggle_fx_selection(fx_info.fx_idx)
        else
            clear_selection()
            state.selected_fx[fx_info.fx_idx] = true
        end
    end
    
    -- Double-click to open FX window
    if r.ImGui_IsItemHovered(ctx) and r.ImGui_IsMouseDoubleClicked(ctx, 0) then
        r.TrackFX_Show(state.track, fx_info.fx_idx, 3) -- Show floating window
    end
end

local function draw_fx_list()
    if r.ImGui_BeginChild(ctx, "FXList", 0, -80, r.ImGui_ChildFlags_Border()) then
        if #state.fx_list == 0 then
            r.ImGui_TextDisabled(ctx, "No FX on track")
        else
            for _, fx_info in ipairs(state.fx_list) do
                draw_fx_item(fx_info)
            end
        end
        r.ImGui_EndChild(ctx)
    end
end

local function draw_action_buttons()
    local selected_count = 0
    for _ in pairs(state.selected_fx) do
        selected_count = selected_count + 1
    end
    
    local has_selection = selected_count >= 2
    
    -- Parallel Rack button
    if not has_selection then
        r.ImGui_BeginDisabled(ctx)
    end
    
    if r.ImGui_Button(ctx, "⫴ Parallel Rack", 120, 0) then
        local indices = get_selected_fx_indices()
        if #indices >= 2 then
            routing.create_parallel_rack(state.track, indices)
            clear_selection()
            refresh_fx_list()
        end
    end
    if r.ImGui_IsItemHovered(ctx, r.ImGui_HoveredFlags_AllowWhenDisabled()) then
        r.ImGui_SetTooltip(ctx, "Create parallel chain from selected FX (select 2+)")
    end
    
    if not has_selection then
        r.ImGui_EndDisabled(ctx)
    end
    
    r.ImGui_SameLine(ctx)
    
    -- Instrument Layer button
    if not has_selection then
        r.ImGui_BeginDisabled(ctx)
    end
    
    if r.ImGui_Button(ctx, "🎹 Instrument Layer", 120, 0) then
        local indices = get_selected_fx_indices()
        if #indices >= 2 then
            routing.create_instrument_layer(state.track, indices)
            clear_selection()
            refresh_fx_list()
        end
    end
    if r.ImGui_IsItemHovered(ctx, r.ImGui_HoveredFlags_AllowWhenDisabled()) then
        r.ImGui_SetTooltip(ctx, "Create instrument layer with proper routing (select 2+)")
    end
    
    if not has_selection then
        r.ImGui_EndDisabled(ctx)
    end
    
    r.ImGui_SameLine(ctx)
    
    -- Serial Chain button
    if not has_selection then
        r.ImGui_BeginDisabled(ctx)
    end
    
    if r.ImGui_Button(ctx, "→ Chain", 80, 0) then
        local indices = get_selected_fx_indices()
        if #indices >= 1 then
            routing.create_serial_chain(state.track, indices)
            clear_selection()
            refresh_fx_list()
        end
    end
    if r.ImGui_IsItemHovered(ctx, r.ImGui_HoveredFlags_AllowWhenDisabled()) then
        r.ImGui_SetTooltip(ctx, "Group selected FX into a container")
    end
    
    if not has_selection then
        r.ImGui_EndDisabled(ctx)
    end
end

local function draw_toolbar()
    if r.ImGui_Button(ctx, "🔄 Refresh") then
        refresh_fx_list()
    end
    
    r.ImGui_SameLine(ctx)
    
    if r.ImGui_Button(ctx, "🔍 Diagnose") then
        -- Find containers and diagnose them
        for _, fx_info in ipairs(state.fx_list) do
            if fx_info.is_container then
                local issues = routing.diagnose_container(state.track, fx_info.fx_idx)
                if #issues > 0 then
                    for _, issue in ipairs(issues) do
                        r.ShowConsoleMsg("SideFX: " .. issue.message .. "\n")
                    end
                end
            end
        end
    end
    if r.ImGui_IsItemHovered(ctx) then
        r.ImGui_SetTooltip(ctx, "Check containers for routing issues")
    end
    
    r.ImGui_SameLine(ctx)
    
    if r.ImGui_Button(ctx, "🔧 Auto-Fix") then
        for _, fx_info in ipairs(state.fx_list) do
            if fx_info.is_container then
                local fixed = routing.auto_fix_container(state.track, fx_info.fx_idx)
                if fixed > 0 then
                    r.ShowConsoleMsg(string.format("SideFX: Fixed %d issues in %s\n", fixed, fx_info.name))
                end
            end
        end
        refresh_fx_list()
    end
    if r.ImGui_IsItemHovered(ctx) then
        r.ImGui_SetTooltip(ctx, "Automatically fix detected routing issues")
    end
    
    r.ImGui_SameLine(ctx)
    r.ImGui_Spacing(ctx)
    r.ImGui_SameLine(ctx)
    
    _, state.show_debug = r.ImGui_Checkbox(ctx, "Debug", state.show_debug)
end

local function draw_debug_panel()
    if not state.show_debug then
        return
    end
    
    if r.ImGui_CollapsingHeader(ctx, "Debug Info") then
        r.ImGui_Text(ctx, string.format("Track: %s", state.track_name))
        r.ImGui_Text(ctx, string.format("FX Count: %d", #state.fx_list))
        r.ImGui_Text(ctx, string.format("Selected: %d", #get_selected_fx_indices()))
        
        if r.ImGui_Button(ctx, "Print Structure to Console") then
            if state.track then
                r.ShowConsoleMsg("\n=== SideFX: FX Structure ===\n")
                container.debug_print_structure(state.track)
                r.ShowConsoleMsg("============================\n")
            end
        end
    end
end

--------------------------------------------------------------------------------
-- Main Loop
--------------------------------------------------------------------------------

local function frame()
    -- Check for track changes
    local track, name = get_selected_track()
    if track ~= state.track then
        state.track = track
        state.track_name = name
        clear_selection()
        refresh_fx_list()
    end
    
    -- Set up window
    r.ImGui_SetNextWindowSize(ctx, WINDOW_WIDTH, WINDOW_HEIGHT, r.ImGui_Cond_FirstUseEver())
    
    local visible, open = r.ImGui_Begin(ctx, WINDOW_TITLE, true, WINDOW_FLAGS)
    
    if visible then
        -- Header
        r.ImGui_Text(ctx, "Track: " .. state.track_name)
        r.ImGui_Separator(ctx)
        
        -- Toolbar
        draw_toolbar()
        r.ImGui_Separator(ctx)
        
        -- FX List
        draw_fx_list()
        
        -- Action buttons
        draw_action_buttons()
        
        -- Debug panel
        draw_debug_panel()
        
        r.ImGui_End(ctx)
    end
    
    if open then
        r.defer(frame)
    end
end

local function init()
    -- Check for ImGui
    if not r.ImGui_CreateContext then
        r.ShowMessageBox(
            "SideFX requires the ReaImGui extension.\n\nPlease install it via ReaPack.",
            "SideFX - Missing Dependency",
            0
        )
        return
    end
    
    -- Create ImGui context
    ctx = r.ImGui_CreateContext(WINDOW_TITLE)
    
    -- Initial state
    state.track, state.track_name = get_selected_track()
    refresh_fx_list()
    
    -- Start main loop
    r.defer(frame)
end

-- Run
init()

