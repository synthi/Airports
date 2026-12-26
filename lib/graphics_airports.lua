-- Airports lib/graphics_airports.lua | Version 1.02
-- Screen graphics for Airports
-- 4 pages: TAPE (7), MIXER (8), AMBIENT (9), MASTER (10)
-- Config pages: TRICKS (6) for Jump/Random/Warp

local Graphics = {}

local sin = math.sin
local cos = math.cos
local floor = math.floor
local random = math.random
local pi = math.pi
local clamp = util.clamp
local linlin = util.linlin

local SPEED_MODE_NAMES = {"FREE", "OCTAVES", "OCT+5TH", "SEMI", "DIATONIC"}

-- P1 #10: tablas constantes a nivel de modulo (antes se creaban en cada frame)
local SRC_NAMES = {"INPUT","PRE REV","POST REV","TRK1","TRK2","TRK3","TRK4"}
local NOISE_NAMES = {"PINK","WHITE","CRACKLE","DIGIRAIN","LORENZ","GRIT"}
local BF_NAMES = {"OFF","50Hz","100Hz","200Hz"}
local JUMP_ITEMS = {"MODE","RATE (FREE)","DIV (SYNC)","RND LPOS"}
local RANDOM_ITEMS = {"SPEED","DEGRADE","LOOP POS","EQ/FILTER","VOLUME"}
local WARP_ITEMS = {"MODE","AMOUNT","SMOOTH","TARGET"}
local LEN_ID = {"l1_length","l2_length","l3_length","l4_length"}
-- tablas de valores reutilizadas (se mutan, no se recrean)
local jump_vals, random_vals, warp_vals = {}, {}, {}

-- P1 #9: cache de textos. string.format devuelve una cadena nueva cada vez
-- (basura para el GC a 30 Hz); aqui solo se formatea cuando el valor cambia.
local fmt_v, fmt_s = {}, {}
local function fmt(key, val, pattern)
   if fmt_v[key] == val then return fmt_s[key] end
   local s = string.format(pattern, val)
   fmt_v[key] = val; fmt_s[key] = s
   return s
end
local function fmt_speed(key, speed)
   if fmt_v[key] == speed then return fmt_s[key] end
   local s = string.format("%s %.2f", speed < 0 and "<<" or ">>", math.abs(speed))
   fmt_v[key] = speed; fmt_s[key] = s
   return s
end
local function trunc(key, s)
   if fmt_v[key] == s then return fmt_s[key] end
   local out = s
   if #out > 20 then out = "..." .. string.sub(out, -18) end
   fmt_v[key] = s; fmt_s[key] = out
   return out
end

local function draw_header_right(label) screen.level(15); screen.move(128, 8); screen.text_right(label) end

local function draw_left_e1(label, text)
    screen.level(3); screen.move(0, 8); screen.text(label)
    screen.level(15); screen.move(0, 15); screen.text(text)
end

local function draw_vertical_divider() screen.level(1); screen.move(85, 10); screen.line(85, 60); screen.stroke() end

local function draw_right_param_pair(label1, text1, label2, text2)
  local col1_x = 55
  local col2_x = 95
  local label_y = 53
  local value_y = 60
  screen.level(3); screen.move(col1_x, label_y); screen.text(label1)
  screen.level(15); screen.move(col1_x, value_y); screen.text(text1)
  screen.level(3); screen.move(col2_x, label_y); screen.text(label2)
  screen.level(15); screen.move(col2_x, value_y); screen.text(text2)
end

-- 16n popup display
local function draw_16n_popup(state)
    if state.popup and state.popup.active then
        if util.time() > state.popup.deadline then
            state.popup.active = false
        else
            screen.level(0)
            screen.rect(2, 11, 124, 11)
            screen.fill()
            screen.level(15)
            screen.rect(2, 11, 124, 11)
            screen.stroke()
            screen.move(64, 19)
            screen.text_center(state.popup.name .. ": " .. state.popup.value)
        end
    end
end

-- Goniameter block (visualization)
-- P1 #11: LUT de brillo (antes 15/(i*0.25+1) en cada fotograma) y circulo
-- unitario precalculado (evita 2 llamadas a cos/sin por punto).
local GONIO_LUT_LEN = 40
local GONIO_BRIGHT = {}
for i = 0, GONIO_LUT_LEN - 1 do
   GONIO_BRIGHT[i] = floor(15 / (i * 0.25 + 1))
end
local CIRC_N = 32
local CIRC_COS, CIRC_SIN = {}, {}
for i = 0, CIRC_N - 1 do
   local a = (i / CIRC_N) * 2 * pi
   CIRC_COS[i] = cos(a)
   CIRC_SIN[i] = sin(a)
end

local function draw_goniometer_block(state)
  local cx = 106
  local cy = 29
  local head = state.heads and state.heads.gonio or 1
  local gonio_len = state.GONIO_LEN or GONIO_LUT_LEN
  local hist = state.gonio_history
  if not hist then return end

  for i=0, gonio_len-1 do
     local idx = (head - 1 - i - 1) % gonio_len + 1
     local frame = hist[idx]
     if frame and frame.s > 0.1 then
        local brightness = GONIO_BRIGHT[i] or floor(15 / (i * 0.25 + 1))
        if brightness > 1 then
           screen.level(brightness)
           local s = frame.s
           local w = frame.w
           -- 10 puntos en el fotograma actual, 3 en los dos anteriores y 1 en
           -- el resto: ~40 puntos/frame en vez de ~88
           local points = (i == 0) and 10 or ((i <= 2) and 3 or 1)
           for p=1, points do
               local ci = random(CIRC_N) - 1
               local rad = random() * s
               local px = cx + (CIRC_COS[ci] * rad) + ((random()-0.5)*2 * w)
               local py = cy + (CIRC_SIN[ci] * rad * 1.4)
               if px > 86 and px < 127 and py > 12 and py < 50 then
                  screen.pixel(px, py); screen.fill()
               end
           end
        end
     end
  end
end

-- Plasma bar fluid (for meters)
-- P1 #10: get_brightness sale a nivel de modulo (antes se creaba una closure
-- nueva en cada llamada: 3 por fotograma en la pagina MASTER)
local function plasma_bright(pct, is_gr)
   if is_gr then return 8 end
   if pct < 0.6 then return 6 elseif pct < 0.9 then return 10 else return 15 end
end

local function draw_plasma_bar_fluid(x, y, w, h, val, is_inverted, is_gr)
   local seg_w = 2; local gap = 1; local total_segs = math.floor(w / (seg_w + gap))
   screen.level(1)
   for i=0, total_segs-1 do screen.rect(x + (i * (seg_w+gap)), y, seg_w, h); screen.fill() end
   local active_float = val * total_segs; local active_int = math.floor(active_float); local active_frac = active_float - active_int
   for i=0, active_int-1 do
      local pos_x = x + (i * (seg_w+gap)); if is_inverted then pos_x = x + w - ((i+1) * (seg_w+gap)) end
      local pct = (i+1) / total_segs; screen.level(plasma_bright(pct, is_gr)); screen.rect(pos_x, y, seg_w, h); screen.fill()
   end
   if active_frac > 0.1 and active_int < total_segs then
      local i = active_int; local pos_x = x + (i * (seg_w+gap)); if is_inverted then pos_x = x + w - ((i+1) * (seg_w+gap)) end
      local pct = (i+1) / total_segs; local base_b = plasma_bright(pct, is_gr); local tip_b = math.floor(base_b * active_frac)
      if tip_b > 0 then screen.level(tip_b); screen.rect(pos_x, y, seg_w, h); screen.fill() end
   end
end

-- ============================================================
-- PAGE 6: TRICKS CONFIG (Jump / Random / Warp)
-- ============================================================
local function draw_tricks_page(state)
    local sel = state.config_page_track or state.track_sel
    local t = state.tracks[sel]
    local config_type = state.config_page_type
   local cursor = state.config_page_cursor
   
   if config_type == "jump" then
      screen.level(4); screen.move(64, 8); screen.text_center(fmt(101, sel, "JUMP CONFIG — TRK %d"))
      
      jump_vals[1] = (t.jump_sync == 0) and "FREE" or "SYNC"
      jump_vals[2] = fmt(102, t.jump_rate, "%.2f Hz")
      jump_vals[3] = fmt(103, t.jump_div, "1/%d")
      jump_vals[4] = fmt(104, t.jump_rnd_lpos * 100, "%.0f%%")
      
      for i=1, 4 do
         local y = 13 + (i * 8)
         if cursor == i then screen.level(15); screen.move(0, y); screen.text(">") else screen.level(3) end
         screen.move(6, y); screen.text(JUMP_ITEMS[i])
         screen.level(15); screen.move(80, y); screen.text_right(jump_vals[i])
      end
      
       screen.level(3); screen.move(0, 60); screen.text("E2=NAV  E3=VAL")
       
    elseif config_type == "random" then
       screen.level(4); screen.move(64, 8); screen.text_center(fmt(111, sel, "RANDOM CONFIG — TRK %d"))
       
       random_vals[1] = (t.rnd_speed and "ON" or "OFF")
       random_vals[2] = (t.rnd_deg and "ON" or "OFF")
       random_vals[3] = (t.rnd_loop and "ON" or "OFF")
       random_vals[4] = (t.rnd_eq and "ON" or "OFF")
       random_vals[5] = (t.rnd_vol and "ON" or "OFF")
       
       for i=1, 5 do
          local y = 14 + (i * 7)
          if cursor == i then screen.level(15); screen.move(0, y); screen.text(">") else screen.level(3) end
          screen.move(6, y); screen.text(RANDOM_ITEMS[i])
          screen.level(15); screen.move(80, y); screen.text_right(random_vals[i])
          -- Speed mode name next to SPEED row (i=1)
          if i == 1 then
             local mode_name = SPEED_MODE_NAMES[t.rnd_speed_mode or 1] or "FREE"
             screen.level(8); screen.move(128, y); screen.text_right(mode_name)
          end
       end
       
       screen.level(3); screen.move(0, 60); screen.text("E2=NAV  E3=VAL  K2/3=SCALE")
       
    elseif config_type == "warp" then
      screen.level(4); screen.move(64, 8); screen.text_center("WARP CONFIG")
      
      warp_vals[1] = (state.warp_mode == 0) and "MULTIPLY" or "DIVIDE"
      warp_vals[2] = fmt(121, state.warp_amount, "%.2fx")
      warp_vals[3] = fmt(122, state.warp_smooth, "%.2fs")
      warp_vals[4] = (state.warp_target == 0) and "ALL" or "CURRENT"
      
      for i=1, 4 do
         local y = 13 + (i * 8)
         if cursor == i then screen.level(15); screen.move(0, y); screen.text(">") else screen.level(3) end
         screen.move(6, y); screen.text(WARP_ITEMS[i])
         screen.level(15); screen.move(80, y); screen.text_right(warp_vals[i])
      end
      
      local preview = state.tracks[sel].speed
      screen.level(3); screen.move(0, 60); screen.text(fmt(123, preview, "PREVIEW: %.2f"))
   end
   
   draw_16n_popup(state)
end

-- ============================================================
-- PAGE 6: TAPE LIBRARY (Load/save tapes) — EXACT Avant_lab_V
-- ============================================================
local function draw_tape_library_page(state)
   screen.level(15); screen.move(64, 8); screen.text_center("TAPE LIBRARY")
   local now = util.time()
   for i=1, 4 do
      local y = 15 + (i * 9)
      screen.level(i == state.tape_library_sel and 15 or 3)
      screen.move(5, y); screen.text(fmt(130 + i, i, "REEL %d"))
      local txt = ""
      if state.tape_msg_timers[i] and state.tape_msg_timers[i] > now then
         txt = "SAVED!"
      else
         if state.tape_filenames[i] then txt = state.tape_filenames[i]
         elseif (state.tracks[i].rec_len or 0) > 0.002 then txt = "[RECORDED]"
         else txt = "[EMPTY]" end
      end
      txt = trunc(140 + i, txt)
      screen.move(123, y); screen.text_right(txt)
   end
   screen.level(3); screen.move(5, 60); screen.text("E2:Sel  K2:Load  K3:Save")
   draw_16n_popup(state)
end

-- ============================================================
-- PAGE 7: TAPE (Looper control)
-- ============================================================
local function draw_tape_page(state, shift)
   local sel = state.track_sel or 1
   local t = state.tracks[sel]
   local now = util.time()
   
   -- Header: "TAPE X" top right
   screen.level(4); screen.move(128, 8); screen.text_right(fmt(150, sel, "TAPE %d"))
   
     -- Encoder labels
     if state.grid_track_held then
        -- Track Held mode (tertiary)
        draw_left_e1("REC LVL", fmt(151, t.rec_level or 0, "%.1fdB"))
        screen.level(3); screen.move(55, 53); screen.text("INPUT SRC")
        screen.level(15); screen.move(55, 60); screen.text(SRC_NAMES[(t.src_sel or 0) + 1])
     elseif shift then
        -- Shift mode (K1 held): E1=SPEED, E2=START, E3=END
        local speed = t.speed or 1
        draw_left_e1("SPEED", fmt_speed(152, speed))
        draw_right_param_pair("START", fmt(153, floor((t.loop_start or 0) * 100), "%d%%"),
                              "END", fmt(154, floor((t.loop_end or 1) * 100), "%d%%"))
     else
        -- Normal mode: E1=LENGTH, E2=DEGRADE, E3=DUB
        draw_left_e1("LENGTH", fmt(155, params:get(LEN_ID[sel]), "%.2fs"))
        screen.level(3); screen.move(55, 53); screen.text("DEGRADE")
        screen.level(15); screen.move(55, 60); screen.text(fmt(156, (t.wow_macro or 0)*100, "%.0f%%"))
        screen.level(3); screen.move(95, 53); screen.text("DUB")
        screen.level(15); screen.move(95, 60); screen.text(fmt(157, (t.overdub or 0.5)*100, "%.0f%%"))
     end
   
   -- E4 label top right, below TAPE X header
   screen.level(3); screen.move(128, 16); screen.text_right("E4:REC LVL")
   
   draw_goniometer_block(state)
   
   -- Track mini-bars
   local x_base = 0
   for i=1, 4 do
      local trk = state.tracks[i]; local y_off = 20 + (i * 9)
      screen.font_size(8); if i == sel then screen.level(15) else screen.level(2) end
      screen.move(x_base, y_off); screen.text(i)
      local bar_x = x_base + 8; local bar_w = 36
      screen.level(1); screen.rect(bar_x, y_off - 5, bar_w, 6); screen.fill()
      if trk.state == 2 then
         if now % 0.4 > 0.2 then screen.level(15); screen.rect(bar_x, y_off - 5, bar_w, 6); screen.fill() end
         screen.level(0); screen.move(bar_x + 2, y_off); screen.text("REC")
      elseif trk.state == 4 then
           screen.level(8); screen.rect(bar_x, y_off - 5, bar_w, 6); screen.fill()
           screen.level(0); screen.move(bar_x + 2, y_off); screen.text("OVR")
      elseif trk.state == 3 then
           local pos = trk.play_pos or 0; local px = bar_x + (pos * bar_w)
           screen.level(15); screen.pixel(px, y_off - 4); screen.fill(); screen.pixel(px, y_off - 3); screen.fill()
      elseif trk.state == 1 then screen.level(2); screen.pixel(bar_x + (bar_w/2), y_off - 3); screen.fill() end
      screen.level(3)
      local len_txt = fmt(160 + i, params:get(LEN_ID[i]), "%.1fs")
      screen.move(x_base + 12 + bar_w, y_off); screen.text_right(len_txt)
   end
   
   draw_16n_popup(state)
end

-- ============================================================
-- PAGE 8: SITRAL MIXER (4-canales vintage)
-- ============================================================
local function draw_mixer_page(state, shift)
   local sel = state.track_sel
   local t = state.tracks[sel]
   
   screen.level(4); screen.move(64, 8); screen.text_center("SITRAL MIXER")
   screen.font_size(8)
   
   -- Bottom labels
   if not shift then
      local vol_db = util.linlin(0, 1, -60, 12, t.vol or 0)
      screen.level(3); screen.move(0, 62); screen.text("VOL:")
      screen.level(15); screen.move(18, 62); screen.text(fmt(171, vol_db, "%.1fdB"))
      screen.level(3); screen.move(50, 62); screen.text("LOW:")
      screen.level(15); screen.move(68, 62); screen.text(fmt(172, t.l_low or 0, "%.1f"))
      screen.level(3); screen.move(95, 62); screen.text("HI:")
      screen.level(15); screen.move(110, 62); screen.text(fmt(173, t.l_high or 0, "%.1f"))
   else
      screen.level(3); screen.move(0, 62); screen.text("FLT:")
      screen.level(15); screen.move(18, 62); screen.text(fmt(174, t.l_filter or 0.5, "%.2f"))
      screen.level(3); screen.move(50, 62); screen.text("PAN:")
      screen.level(15); screen.move(68, 62); screen.text(fmt(175, t.l_pan or 0, "%.2f"))
      screen.level(3); screen.move(95, 62); screen.text("WID:")
      screen.level(15); screen.move(110, 62); screen.text(fmt(176, t.l_width or 1, "%.2f"))
   end
   
   -- Rails con faders
   local x_base = 25; local spacing = 26; local y_top = 17; local y_bot = 49; local h_rail = y_bot - y_top
   for i=1, 4 do
      local x = x_base + ((i-1) * spacing)
      local trk = state.tracks[i]
      local is_sel = (i == sel)
      
      -- Selection rectangle
      if is_sel then screen.level(1); screen.rect(x-12, y_top-6, 24, h_rail+11); screen.stroke() end
      
      -- Rail (center line)
      screen.level(2); screen.rect(x-1, y_top, 2, h_rail); screen.fill()
      
      -- Volume fader
      local vol = trk.vol or 0.833
      local y_vol = y_bot - (vol * h_rail)
      screen.level(is_sel and 15 or 8); screen.rect(x - 2, y_vol - 1, 5, 3); screen.fill()
      screen.level(0); screen.pixel(x, y_vol); screen.fill()
      
      -- Low shelf (left line)
      local low = trk.l_low or 0
      local high = trk.l_high or 0
      local y_mid = y_top + (h_rail/2)
      screen.level(3); screen.move(x-6, y_top+5); screen.line(x-6, y_bot-5); screen.stroke()
      local y_low = y_mid - (clamp(low, -18, 18) * 0.33)
      screen.level(is_sel and 15 or 6); screen.pixel(x-6, y_low); screen.fill()
      
      -- High shelf (right line)
      screen.level(3); screen.move(x+6, y_top+5); screen.line(x+6, y_bot-5); screen.stroke()
      local y_high = y_mid - (clamp(high, -18, 18) * 0.33)
      screen.level(is_sel and 15 or 6); screen.pixel(x+6, y_high); screen.fill()
      
      -- DJ Filter (center mark)
      local f = trk.l_filter or 0.5
      if math.abs(f - 0.5) > 0.01 then
         screen.level(15)
         local y_center = y_top + (h_rail/2)
         local dist = math.abs(f - 0.5)
         local h_cut = (dist / 0.5) * (h_rail / 2)
         screen.move(x, y_center)
         if f < 0.5 then screen.line(x, y_center + h_cut) else screen.line(x, y_center - h_cut) end
         screen.stroke()
      end
      
      -- Pan (bottom line)
      local p = trk.l_pan or 0
      local px = x + (p * 8)
      screen.level(4); screen.move(x-8, y_bot+2); screen.line(x+8, y_bot+2); screen.stroke()
      screen.level(is_sel and 15 or 8); screen.pixel(px, y_bot+2); screen.fill()
      
      -- Width (top dots)
      local w = trk.l_width or 1
      local wy = y_top - 4
      if w < 0.1 then screen.level(15); screen.pixel(x, wy); screen.fill()
      else screen.level(8); local spread = w * 2.5; screen.pixel(x-spread, wy); screen.fill(); screen.pixel(x+spread, wy); screen.fill() end
      
      -- Track number
      screen.level(is_sel and 15 or 2); screen.font_size(8); screen.move(x+8, y_top); screen.text(i)
   end
   
   draw_16n_popup(state)
end

-- ============================================================
-- PAGE 9: AMBIENT (Reverb + Noise + Global Filters)
-- ============================================================
local function draw_ambient_page(state, shift)
   screen.level(4); screen.move(64, 8); screen.text_center("AMBIENT ENGINE")
   
   if not shift then
      -- Normal: Rev Mix, Rev Time, Noise Amp, Noise Type
      local rev_mix = params:get("reverb_mix") or 0.25
      local rev_time = params:get("reverb_time") or 4.2
      local noise_amp = params:get("noise_amp") or 0
      local noise_type = params:get("noise_type") or 0
      
      screen.level(3); screen.move(0, 20); screen.text("REVERB")
      screen.level(15); screen.move(30, 20); screen.text(fmt(181, rev_mix * 100, "%.0f%%"))
      screen.level(3); screen.move(60, 20); screen.text("TIME")
      screen.level(15); screen.move(85, 20); screen.text(fmt(182, rev_time, "%.1fs"))
      
      screen.level(3); screen.move(0, 30); screen.text("NOISE")
      screen.level(15); screen.move(30, 30); screen.text(fmt(183, noise_amp * 100, "%.0f%%"))
      screen.level(3); screen.move(60, 30); screen.text("TYPE")
      screen.level(15); screen.move(85, 30); screen.text(NOISE_NAMES[noise_type])
      
      screen.level(3); screen.move(0, 53); screen.text("E1:REV MIX")
      screen.level(3); screen.move(50, 53); screen.text("E2:TIME")
      screen.level(3); screen.move(95, 53); screen.text("E3:NOISE")
   else
      -- Shift: Rev Damp, Global LPF, Global HPF — same layout as main
      screen.level(3); screen.move(0, 20); screen.text("DAMP")
      screen.level(15); screen.move(30, 20); screen.text(fmt(184, params:get("reverb_damp") or 4600, "%.0fHz"))
      screen.level(3); screen.move(60, 20); screen.text("LPF")
      screen.level(15); screen.move(85, 20); screen.text(fmt(185, params:get("global_lpf") or 20000, "%.0fHz"))
      
      screen.level(3); screen.move(0, 30); screen.text("HPF")
      screen.level(15); screen.move(30, 30); screen.text(fmt(186, params:get("global_hpf") or 20, "%.0fHz"))
      
      screen.level(3); screen.move(0, 53); screen.text("E1:DAMP")
      screen.level(3); screen.move(50, 53); screen.text("E2:LPF")
      screen.level(3); screen.move(95, 53); screen.text("E3:HPF")
   end
   
   draw_16n_popup(state)
end

-- ============================================================
-- PAGE 10: MASTER — EXACT Avant_lab_V layout
-- ============================================================
local function draw_master_page(state, shift)
   screen.font_size(8)
   
   if not shift then
      draw_left_e1("MONITOR", fmt(191, params:get("monitor_amp") or -60, "%.1fdB"))
   else
      draw_left_e1("MASTER", fmt(192, util.linlin(0, 1, -60, 12, params:get("main_mon") or 0.833), "%.1fdB"))
   end
   
   draw_vertical_divider()
   draw_header_right("MASTER")
   draw_goniometer_block(state)
   
   local cx = 50; local w = 52; local y_start = 28
   local gr = state.comp_gr or 0; local gr_norm = clamp(gr * 4, 0, 1)
   screen.level(3); screen.move(cx - 38, y_start - 4); screen.text_right("GR")
   draw_plasma_bar_fluid(cx - 30, y_start - 7, w, 2, gr_norm, true, true)
   
   local amp_l_db = 20 * math.log10(state.amp_l > 0.0001 and state.amp_l or 0.0001)
   local amp_r_db = 20 * math.log10(state.amp_r > 0.0001 and state.amp_r or 0.0001)
   local l_norm = linlin(-60, 0, 0, 1, amp_l_db); l_norm = clamp(l_norm, 0, 1)
   local r_norm = linlin(-60, 0, 0, 1, amp_r_db); r_norm = clamp(r_norm, 0, 1)
   
   screen.level(3); screen.move(cx - 38, y_start + 4); screen.text_right("L")
   draw_plasma_bar_fluid(cx - 30, y_start + 1, w, 4, l_norm, false, false)
   screen.level(3); screen.move(cx - 38, y_start + 11); screen.text_right("R")
   draw_plasma_bar_fluid(cx - 30, y_start + 8, w, 4, r_norm, false, false)
   
   local bf = params:get("bass_focus")
   screen.level(3); screen.move(0, 53); screen.text("MONO BASS")
   screen.level(bf > 1 and 15 or 6); screen.move(0, 60); screen.text(BF_NAMES[bf] or "OFF")
   
   if not shift then
      draw_right_param_pair("THRESH", fmt(193, params:get("bus_thresh") or -12, "%.1fdB"),
                            "RATIO", fmt(194, params:get("bus_ratio") or 2.2, "%.1f:1"))
   else
      draw_right_param_pair("BAL", fmt(195, params:get("balance") or 0, "%.2f"),
                            "DRIVE", fmt(196, params:get("bus_drive") or 1.0, "%.1fdB"))
   end
   
   draw_16n_popup(state)
end

-- ============================================================
-- MAIN DRAW FUNCTION
-- ============================================================
function Graphics.draw(state)
  local page = state.current_page
  local shift = state.k1_held or state.grid_shift_active or state.grid_track_held
  
  -- Config pages (Shift+button)
  if state.config_page_active then
     draw_tricks_page(state)
     return
  end
  
  -- Normal pages
  if page == 10 then draw_master_page(state, shift); return end
  if page == 9 then draw_ambient_page(state, shift); return end
  if page == 8 then draw_mixer_page(state, shift); return end
  if page == 7 then draw_tape_page(state, shift); return end
  if page == 6 then draw_tape_library_page(state); return end
  
  -- Fallback
  draw_tape_page(state, shift)
end

return Graphics