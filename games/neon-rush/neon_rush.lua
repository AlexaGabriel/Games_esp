-- NEON RUSH - runner de gravidade para o micro-console ESP32 (OLED 128x64)
-- Controles: A/UP/DOWN alternam a gravidade, B ativa o PHASE, START pausa.
-- API: clear, show, draw_pixel/rect/circle/line/text, btn_pressed,
-- btn_just_pressed, random, save_data e load_data.

-- ---------------------------------------------------------------------------
-- Geometria e balanceamento
-- ---------------------------------------------------------------------------
local SCREEN_W = 128
local SCREEN_H = 64

local CEIL_Y = 12              -- inicio dos obstaculos do teto
local FLOOR_Y = 62             -- linha do chao
local LANE_CEIL = 16           -- centro da nave no teto
local LANE_FLOOR = 58          -- centro da nave no chao
local ORB_CEIL_Y = 21          -- orbita segura do teto
local ORB_FLOOR_Y = 53         -- orbita segura do chao
local PLAYER_X = 22
local HALF_H = 3

local GRAV_ACCEL = 620
local MAX_FALL = 270

local BASE_SPEED = 82
local MAX_SPEED = 190
local SPEED_GAIN = 0.11
local DIST_SCALE = 0.1

local PHASE_TIME = 0.45
local PHASE_CD = 2.4
local PHASE_ORB_CD = 0.35
local HIT_INVULN = 1.4

local MAX_HP = 3
local MAX_HAZARDS = 8
local MAX_ORBS = 16
local MAX_PARTICLES = 48
local MAX_STARS = 18
local MAX_COMBO = 9
local COMBO_TIME = 4.0
local SECTOR_LEN = 250
local ORB_VALUE = 10

local DP = math.floor
local SIN = math.sin
local ABS = math.abs
local FMT = string.format

-- ---------------------------------------------------------------------------
-- Estado da partida
-- ---------------------------------------------------------------------------
local state = "TITLE"          -- TITLE | PLAYING | PAUSED | GAMEOVER
local high_score = 0
local score = 0
local distance = 0
local speed = BASE_SPEED
local hp = MAX_HP
local combo = 1
local combo_timer = 0
local sector = 1
local sector_banner = 0
local difficulty = 0
local hit_invuln = 0
local shake_t = 0
local shake_mag = 0
local gameover_lock = 0
local new_record = false
local time_now = 0
local world_scroll = 0

local hud_score_val = 0
local hud_score_text = "00000"
local hud_combo_text = ""
local hi_text = "HI 00000"
local sector_text = "SECTOR 1"
local gameover_score_text = "SCORE 00000"

local p_y = LANE_FLOOR
local p_vy = 0
local p_gr = 1
local phase_t = 0
local phase_cd = 0
local thruster_t = 0

local spawn_progress = 0
local next_gap = 100

-- Obstaculos: paredes listradas e minas flutuantes.
local hz_count = 0
local hz_x, hz_y, hz_w, hz_h = {}, {}, {}, {}
local hz_kind, hz_base, hz_amp, hz_phase = {}, {}, {}, {}

-- Coletaveis.
local orb_count = 0
local orb_x, orb_y, orb_phase = {}, {}, {}

-- Particulas em ring buffer.
local pt_next = 0
local pt_x, pt_y, pt_vx, pt_vy, pt_life, pt_max = {}, {}, {}, {}, {}, {}

-- Estrelas de parallax.
local st_x, st_y, st_layer, st_phase = {}, {}, {}, {}

-- ---------------------------------------------------------------------------
-- Utilidades
-- ---------------------------------------------------------------------------
local function center_x(label)
    return DP((SCREEN_W - #label * 6) / 2)
end

local function refresh_hud()
    hud_score_val = DP(score)
    hud_score_text = FMT("%05d", hud_score_val)
    if combo > 1 then
        hud_combo_text = "x" .. combo
    else
        hud_combo_text = ""
    end
    hi_text = FMT("HI %05d", high_score)
end

local function spawn_particle(x, y, vx, vy, life)
    pt_next = pt_next + 1
    if pt_next > MAX_PARTICLES then
        pt_next = 1
    end
    local i = pt_next
    pt_x[i] = x
    pt_y[i] = y
    pt_vx[i] = vx
    pt_vy[i] = vy
    pt_life[i] = life
    pt_max[i] = life
end

local function spawn_burst(x, y, count, spd, life)
    for i = 1, count do
        local a = random(0, 628) / 100
        local v = spd * (0.45 + random(0, 55) / 100)
        local l = life * (0.6 + random(0, 40) / 100)
        spawn_particle(x, y, SIN(a) * v, -SIN(a + 1.5708) * v, l)
    end
end

local function update_stars(dx)
    for i = 1, MAX_STARS do
        local nx = st_x[i] - dx * st_layer[i]
        if nx < -2 then
            nx = nx + 132
            st_y[i] = random(15, 59)
            st_phase[i] = random(0, 628) / 100
        end
        st_x[i] = nx
    end
end

local function update_particles(dt, drift)
    for i = 1, MAX_PARTICLES do
        if pt_life[i] > 0 then
            local l = pt_life[i] - dt
            pt_life[i] = l
            if l > 0 then
                pt_x[i] = pt_x[i] + pt_vx[i] * dt - drift
                pt_y[i] = pt_y[i] + pt_vy[i] * dt
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- Spawns
-- ---------------------------------------------------------------------------
local function spawn_hazard(x, kind, surf, w, h, base_y, amp)
    if hz_count >= MAX_HAZARDS then
        return
    end
    hz_count = hz_count + 1
    local i = hz_count
    hz_x[i] = x
    hz_w[i] = w
    hz_h[i] = h
    hz_kind[i] = kind
    if kind == 1 then
        if surf == 1 then
            hz_y[i] = FLOOR_Y - h
        else
            hz_y[i] = CEIL_Y
        end
        hz_base[i] = hz_y[i]
        hz_amp[i] = 0
        hz_phase[i] = 0
    else
        hz_y[i] = base_y
        hz_base[i] = base_y
        hz_amp[i] = amp
        hz_phase[i] = random(0, 628) / 100
    end
end

local function spawn_orb(x, y)
    if orb_count >= MAX_ORBS then
        return
    end
    orb_count = orb_count + 1
    local i = orb_count
    orb_x[i] = x
    orb_y[i] = y
    orb_phase[i] = random(0, 628) / 100
end

local function spawn_orb_line(x, y, count)
    for i = 0, count - 1 do
        spawn_orb(x + i * 10, y)
    end
end

-- Gera uma onda de obstaculos e define a distancia ate a proxima.
local function spawn_pattern()
    local x = 132
    local roll = random(1, 100)
    local p_single, p_pair, p_triple, p_wide
    if difficulty == 0 then
        p_single, p_pair, p_triple, p_wide = 70, 0, 0, 30
    elseif difficulty == 1 then
        p_single, p_pair, p_triple, p_wide = 38, 36, 0, 16
    elseif difficulty == 2 then
        p_single, p_pair, p_triple, p_wide = 22, 38, 24, 8
    else
        p_single, p_pair, p_triple, p_wide = 12, 38, 30, 10
    end

    local surf, w, h, dx

    if roll <= p_single then
        -- Parede unica: colete orbs na pista oposta.
        surf = random(0, 1) == 0 and 1 or -1
        w = random(9, 14)
        h = random(16, 24)
        spawn_hazard(x, 1, surf, w, h, 0, 0)
        if surf == 1 then
            spawn_orb_line(x + 2, ORB_CEIL_Y, 3)
        else
            spawn_orb_line(x + 2, ORB_FLOOR_Y, 3)
        end
        next_gap = DP(speed * (0.58 + random(0, 18) / 100)) + 22

    elseif roll <= p_single + p_pair then
        -- Dupla alternada: obriga uma troca de gravidade.
        surf = random(0, 1) == 0 and 1 or -1
        w = random(9, 13)
        h = random(16, 24)
        spawn_hazard(x, 1, surf, w, h, 0, 0)
        if surf == 1 then
            spawn_orb_line(x + 2, ORB_CEIL_Y, 2)
        else
            spawn_orb_line(x + 2, ORB_FLOOR_Y, 2)
        end

        dx = DP(speed * 0.62) + w + 8
        local s2 = -surf
        local w2 = random(9, 13)
        local h2 = random(16, 24)
        spawn_hazard(x + dx, 1, s2, w2, h2, 0, 0)
        if s2 == 1 then
            spawn_orb_line(x + dx + 2, ORB_CEIL_Y, 2)
        else
            spawn_orb_line(x + dx + 2, ORB_FLOOR_Y, 2)
        end

        next_gap = dx + DP(speed * (0.58 + random(0, 18) / 100)) + 22

    elseif roll <= p_single + p_pair + p_triple then
        -- Slalom triplo.
        surf = random(0, 1) == 0 and 1 or -1
        w = random(8, 11)
        h = random(16, 24)
        spawn_hazard(x, 1, surf, w, h, 0, 0)
        if surf == 1 then
            spawn_orb_line(x + 2, ORB_CEIL_Y, 2)
        else
            spawn_orb_line(x + 2, ORB_FLOOR_Y, 2)
        end

        dx = DP(speed * 0.58) + w + 8
        local s2 = -surf
        local w2 = random(8, 11)
        local h2 = random(16, 24)
        spawn_hazard(x + dx, 1, s2, w2, h2, 0, 0)
        if s2 == 1 then
            spawn_orb_line(x + dx + 2, ORB_CEIL_Y, 2)
        else
            spawn_orb_line(x + dx + 2, ORB_FLOOR_Y, 2)
        end

        local dx2 = dx + DP(speed * 0.58) + w2 + 8
        local w3 = random(8, 11)
        local h3 = random(16, 24)
        spawn_hazard(x + dx2, 1, surf, w3, h3, 0, 0)
        if surf == 1 then
            spawn_orb_line(x + dx2 + 2, ORB_CEIL_Y, 2)
        else
            spawn_orb_line(x + dx2 + 2, ORB_FLOOR_Y, 2)
        end

        next_gap = dx2 + DP(speed * (0.58 + random(0, 15) / 100)) + 22

    elseif roll <= p_single + p_pair + p_triple + p_wide then
        -- Parede larga e baixa.
        surf = random(0, 1) == 0 and 1 or -1
        w = random(16, 22)
        h = random(12, 18)
        spawn_hazard(x, 1, surf, w, h, 0, 0)
        if surf == 1 then
            spawn_orb_line(x + 4, ORB_CEIL_Y, 4)
        else
            spawn_orb_line(x + 4, ORB_FLOOR_Y, 4)
        end
        next_gap = w + DP(speed * (0.62 + random(0, 18) / 100)) + 22

    else
        -- Respiro com minas flutuantes e uma pista de orbs.
        if random(0, 1) == 0 then
            spawn_orb_line(x, ORB_FLOOR_Y, 3)
            spawn_orb_line(x + 42, ORB_FLOOR_Y, 3)
        else
            spawn_orb_line(x, ORB_CEIL_Y, 3)
            spawn_orb_line(x + 42, ORB_CEIL_Y, 3)
        end
        spawn_hazard(x + 22, 2, 0, 8, 8, random(32, 39), random(4, 5))
        if difficulty >= 2 then
            spawn_hazard(x + 22 + DP(speed * 0.34), 2, 0, 8, 8,
                random(32, 39), random(4, 5))
        end
        next_gap = DP(speed * (0.75 + random(0, 20) / 100)) + 26
    end
end

-- ---------------------------------------------------------------------------
-- Desenho: pecas basicas
-- ---------------------------------------------------------------------------
local function draw_heart(x, y)
    draw_rect(x + 1, y, 1, 1, true)
    draw_rect(x + 3, y, 1, 1, true)
    draw_rect(x, y + 1, 5, 2, true)
    draw_rect(x + 1, y + 3, 3, 1, true)
    draw_rect(x + 2, y + 4, 1, 1, true)
end

local function draw_ship(px, py, gr)
    draw_rect(px - 4, py - 2, 8, 4, false)
    draw_rect(px - 1, py - 1, 2, 2, true)
    draw_pixel(px + 4, py)
    if gr == 1 then
        draw_rect(px - 4, py + 2, 5, 1, true)
    else
        draw_rect(px - 4, py - 3, 5, 1, true)
    end
end

local function draw_stars(shx, shy)
    for i = 1, MAX_STARS do
        if st_layer[i] >= 0.85 then
            if SIN(time_now * 2.5 + st_phase[i]) > -0.7 then
                draw_rect(DP(st_x[i]) + shx, st_y[i] + shy, 2, 2, true)
            end
        elseif SIN(time_now * 3 + st_phase[i]) > -0.85 then
            draw_pixel(DP(st_x[i]) + shx, st_y[i] + shy)
        end
    end
end

local function draw_rails(shx, shy)
    local off = DP(world_scroll) % 16
    for i = -1, 8 do
        local x = i * 16 - off + shx
        draw_rect(x, 11 + shy, 10, 1, true)
        draw_rect(x + 3, 62 + shy, 11, 2, true)
    end
end

local function draw_background(shx, shy)
    draw_stars(shx, shy)
    draw_rails(shx, shy)
end

-- ---------------------------------------------------------------------------
-- Desenho: cena de jogo
-- ---------------------------------------------------------------------------
local function draw_hazards(shx, shy)
    for i = 1, hz_count do
        local x = DP(hz_x[i] + shx)
        local y = DP(hz_y[i] + shy)
        local w = hz_w[i]
        local h = hz_h[i]
        if x < 132 and x + w > -4 then
            if hz_kind[i] == 1 then
                draw_rect(x, y, w, h, false)
                for yy = y + 3, y + h - 4, 5 do
                    draw_rect(x + 1, yy, w - 2, 2, true)
                end
                if hz_y[i] + h > FLOOR_Y - 2 then
                    draw_rect(x, y, w, 2, true)
                else
                    draw_rect(x, y + h - 2, w, 2, true)
                end
            else
                local cx = x + 4
                local cy = y + 4
                draw_circle(cx, cy, 4, false)
                draw_rect(cx - 1, cy - 1, 3, 3, true)
                draw_pixel(cx - 3, cy - 3)
                draw_pixel(cx + 3, cy + 3)
            end
        end
    end
end

local function draw_orbs(shx, shy)
    for i = 1, orb_count do
        local cx = DP(orb_x[i] + shx)
        local cy = DP(orb_y[i] + shy)
        if cx > -4 and cx < 132 then
            draw_rect(cx - 1, cy - 1, 3, 3, true)
            if SIN(time_now * 8 + orb_phase[i]) > 0 then
                draw_pixel(cx - 2, cy)
                draw_pixel(cx + 2, cy)
                draw_pixel(cx, cy - 2)
                draw_pixel(cx, cy + 2)
            end
        end
    end
end

local function draw_particles(shx, shy)
    for i = 1, MAX_PARTICLES do
        if pt_life[i] > 0 then
            local px = DP(pt_x[i]) + shx
            local py = DP(pt_y[i]) + shy
            if pt_life[i] > 0.22 then
                draw_rect(px, py, 2, 2, true)
            else
                draw_pixel(px, py)
            end
        end
    end
end

local function draw_player(shx, shy)
    local px = PLAYER_X + shx
    local py = DP(p_y) + shy

    if phase_t > 0 then
        draw_pixel(px - 8, py - 2)
        draw_pixel(px - 9, py - 1)
        draw_pixel(px - 9, py + 1)
        draw_pixel(px - 8, py + 2)
        draw_pixel(px - 13, py - 1)
        draw_pixel(px - 13, py + 1)
        draw_pixel(px - 18, py)
    end

    if hit_invuln > 0 and DP(time_now * 18) % 2 == 0 then
        return
    end

    draw_ship(px, py, p_gr)
    if DP(time_now * 35) % 2 == 0 then
        draw_pixel(px - 6, py)
        if speed > 120 then
            draw_pixel(px - 7, py)
        end
    end
end

local function draw_hud()
    draw_text(2, 0, hud_score_text)
    if hud_combo_text ~= "" then
        draw_text(42, 0, hud_combo_text)
    end
    for i = 1, hp do
        draw_heart(66 + (i - 1) * 7, 1)
    end
    draw_text(97, 0, "B")

    draw_rect(106, 1, 18, 5, false)
    local prog = 1
    if phase_cd > 0 then
        prog = 1 - phase_cd / PHASE_CD
        if prog < 0 then
            prog = 0
        end
    end
    local fw = DP(16 * prog)
    if phase_t > 0 and DP(time_now * 24) % 2 == 0 then
        fw = 0
    end
    if fw > 0 then
        draw_rect(107, 2, fw, 3, true)
    end
end

local function draw_banner()
    local label = sector_text
    local x = center_x(label)
    local y = 26
    if sector_banner > 0.25 or DP(time_now * 20) % 2 == 0 then
        draw_text(x, y, label)
        draw_rect(x - 9, y + 3, 6, 1, true)
        draw_rect(x + #label * 6 + 3, y + 3, 6, 1, true)
    end
end

local function draw_playing()
    local shx, shy = 0, 0
    if shake_t > 0 then
        shx = DP(SIN(time_now * 77) * shake_mag)
        shy = DP(SIN(time_now * 61 + 1.3) * shake_mag * 0.65)
    end

    clear()
    draw_background(shx, shy)
    draw_hazards(shx, shy)
    draw_orbs(shx, shy)
    draw_particles(shx, shy)
    draw_player(shx, shy)
    draw_hud()
    if sector_banner > 0 then
        draw_banner()
    end
    show()
end

-- ---------------------------------------------------------------------------
-- Telas
-- ---------------------------------------------------------------------------
local function draw_title()
    clear()
    draw_background(0, 0)
    draw_circle(114, 20, 6, false)

    draw_text(center_x("NEON RUSH"), 14, "NEON RUSH")
    draw_text(center_x("GRAVITY RUNNER"), 23, "GRAVITY RUNNER")

    draw_text(center_x(hi_text), 33, hi_text)

    local demo_y = 37 + DP(SIN(time_now * 2.4) * 3)
    draw_ship(16, demo_y, 1)
    if DP(time_now * 30) % 2 == 0 then
        draw_pixel(10, demo_y)
    end

    draw_text(center_x("A:FLIP B:PHASE"), 44, "A:FLIP B:PHASE")
    if DP(time_now * 2) % 2 == 0 then
        draw_text(center_x("PRESS A / START"), 54, "PRESS A / START")
    end
    show()
end

local function draw_paused()
    clear()
    draw_background(0, 0)
    draw_rect(17, 18, 94, 30, false)
    draw_text(center_x("PAUSED"), 22, "PAUSED")
    draw_text(center_x("START: RESUME"), 35, "START: RESUME")
    draw_text(center_x("A:FLIP B:PHASE"), 53, "A:FLIP B:PHASE")
    show()
end

local function draw_gameover()
    clear()
    draw_background(0, 0)
    draw_particles(0, 0)

    draw_text(center_x("GAME OVER"), 14, "GAME OVER")
    draw_text(center_x(gameover_score_text), 24, gameover_score_text)
    draw_text(center_x(hi_text), 34, hi_text)

    if new_record then
        if DP(time_now * 6) % 2 == 0 then
            draw_text(center_x("NEW RECORD!"), 44, "NEW RECORD!")
        end
    else
        draw_text(center_x(sector_text), 44, sector_text)
    end

    if gameover_lock <= 0 and DP(time_now * 2) % 2 == 0 then
        draw_text(center_x("PRESS A/START"), 54, "PRESS A/START")
    end
    show()
end

-- ---------------------------------------------------------------------------
-- Regras
-- ---------------------------------------------------------------------------
local function start_game()
    state = "PLAYING"
    score = 0
    distance = 0
    speed = BASE_SPEED
    hp = MAX_HP
    combo = 1
    combo_timer = 0
    sector = 1
    sector_text = "SECTOR 1"
    sector_banner = 1.1
    difficulty = 0
    hit_invuln = 0
    shake_t = 0
    shake_mag = 0
    gameover_lock = 0
    new_record = false
    phase_t = 0
    phase_cd = 0
    thruster_t = 0
    spawn_progress = 0
    next_gap = 100
    p_gr = 1
    p_y = LANE_FLOOR
    p_vy = 0
    hz_count = 0
    orb_count = 0
    for i = 1, MAX_PARTICLES do
        pt_life[i] = 0
    end
    refresh_hud()
    spawn_orb_line(66, ORB_FLOOR_Y, 3)
end

local function end_game()
    state = "GAMEOVER"
    gameover_lock = 0.6
    local final_score = DP(score)
    if final_score > high_score then
        high_score = final_score
        new_record = true
        save_data("high_score", high_score)
    else
        new_record = false
    end
    refresh_hud()
    gameover_score_text = "SCORE " .. hud_score_text
    shake_t = 0.4
    shake_mag = 3
    spawn_burst(PLAYER_X, p_y, 18, 70, 0.55)
end

local function player_hit()
    if state ~= "PLAYING" then
        return
    end
    hp = hp - 1
    combo = 1
    combo_timer = 0
    hit_invuln = HIT_INVULN
    shake_t = 0.28
    shake_mag = 2.2
    spawn_burst(PLAYER_X, p_y, 12, 50, 0.4)
    refresh_hud()
    if hp <= 0 then
        end_game()
    end
end

local function collect_orb(i)
    combo_timer = COMBO_TIME
    score = score + ORB_VALUE * combo
    if combo < MAX_COMBO then
        combo = combo + 1
    end
    if phase_cd > 0 then
        phase_cd = phase_cd - PHASE_ORB_CD
        if phase_cd < 0 then
            phase_cd = 0
        end
    end
    spawn_burst(orb_x[i], orb_y[i], 6, 36, 0.28)
    refresh_hud()
end

-- ---------------------------------------------------------------------------
-- Atualizacao da partida
-- ---------------------------------------------------------------------------
local function update_player(dt)
    if btn_just_pressed("A") then
        p_gr = -p_gr
    elseif btn_just_pressed("UP") then
        if p_gr ~= -1 then
            p_gr = -1
        end
    elseif btn_just_pressed("DOWN") then
        if p_gr ~= 1 then
            p_gr = 1
        end
    end

    if btn_just_pressed("B") and phase_cd <= 0 then
        phase_t = PHASE_TIME
        phase_cd = PHASE_CD
        spawn_burst(PLAYER_X, p_y, 7, 40, 0.28)
    end

    p_vy = p_vy + p_gr * GRAV_ACCEL * dt
    if p_vy > MAX_FALL then
        p_vy = MAX_FALL
    elseif p_vy < -MAX_FALL then
        p_vy = -MAX_FALL
    end
    p_y = p_y + p_vy * dt

    if p_gr == 1 then
        if p_y >= LANE_FLOOR then
            p_y = LANE_FLOOR
            p_vy = 0
        end
    else
        if p_y <= LANE_CEIL then
            p_y = LANE_CEIL
            p_vy = 0
        end
    end
end

local function update_hazards(scroll_dx)
    local i = 1
    while i <= hz_count do
        hz_x[i] = hz_x[i] - scroll_dx
        if hz_kind[i] == 2 then
            hz_y[i] = hz_base[i] + SIN(time_now * 4 + hz_phase[i]) * hz_amp[i]
        end
        if hz_x[i] + hz_w[i] < -4 then
            hz_x[i] = hz_x[hz_count]
            hz_y[i] = hz_y[hz_count]
            hz_w[i] = hz_w[hz_count]
            hz_h[i] = hz_h[hz_count]
            hz_kind[i] = hz_kind[hz_count]
            hz_base[i] = hz_base[hz_count]
            hz_amp[i] = hz_amp[hz_count]
            hz_phase[i] = hz_phase[hz_count]
            hz_count = hz_count - 1
        else
            i = i + 1
        end
    end
end

local function update_orbs(scroll_dx)
    local i = 1
    while i <= orb_count do
        orb_x[i] = orb_x[i] - scroll_dx
        local ox = orb_x[i]
        local oy = orb_y[i]
        if ABS(ox - PLAYER_X) <= 6 and ABS(oy - p_y) <= 9 then
            collect_orb(i)
            orb_x[i] = orb_x[orb_count]
            orb_y[i] = orb_y[orb_count]
            orb_phase[i] = orb_phase[orb_count]
            orb_count = orb_count - 1
        elseif ox < -6 then
            orb_x[i] = orb_x[orb_count]
            orb_y[i] = orb_y[orb_count]
            orb_phase[i] = orb_phase[orb_count]
            orb_count = orb_count - 1
        else
            i = i + 1
        end
    end
end

local function check_hazard_hit()
    if hit_invuln > 0 or phase_t > 0 then
        return false
    end
    local px0 = PLAYER_X - 3
    local px1 = PLAYER_X + 3
    local py0 = p_y - HALF_H
    local py1 = p_y + HALF_H
    for i = 1, hz_count do
        local x = hz_x[i]
        local w = hz_w[i]
        if x < px1 and x + w > px0 then
            local y = hz_y[i]
            if y < py1 and y + hz_h[i] > py0 then
                return true
            end
        end
    end
    return false
end

local function update_playing(dt)
    update_player(dt)

    if phase_t > 0 then
        phase_t = phase_t - dt
        if phase_t < 0 then
            phase_t = 0
        end
    end
    if phase_cd > 0 then
        phase_cd = phase_cd - dt
        if phase_cd < 0 then
            phase_cd = 0
        end
    end
    if hit_invuln > 0 then
        hit_invuln = hit_invuln - dt
        if hit_invuln < 0 then
            hit_invuln = 0
        end
    end
    if combo_timer > 0 then
        combo_timer = combo_timer - dt
        if combo_timer <= 0 then
            combo_timer = 0
            if combo > 1 then
                combo = 1
                refresh_hud()
            end
        end
    end
    if sector_banner > 0 then
        sector_banner = sector_banner - dt
        if sector_banner < 0 then
            sector_banner = 0
        end
    end
    if shake_t > 0 then
        shake_t = shake_t - dt
        if shake_t <= 0 then
            shake_t = 0
            shake_mag = 0
        end
    end

    speed = BASE_SPEED + distance * SPEED_GAIN
    if speed > MAX_SPEED then
        speed = MAX_SPEED
    end
    local scroll_dx = speed * dt
    world_scroll = world_scroll + scroll_dx

    local advance = scroll_dx * DIST_SCALE
    distance = distance + advance
    score = score + advance

    local nd = DP(distance / 170)
    if nd > 3 then
        nd = 3
    end
    difficulty = nd

    local ns = DP(distance / SECTOR_LEN) + 1
    if ns ~= sector then
        sector = ns
        sector_text = "SECTOR " .. ns
        sector_banner = 1.1
    end

    update_hazards(scroll_dx)
    update_orbs(scroll_dx)
    update_particles(dt, scroll_dx * 0.35)
    update_stars(scroll_dx)

    thruster_t = thruster_t + dt
    while thruster_t >= 0.035 do
        thruster_t = thruster_t - 0.035
        spawn_particle(PLAYER_X - 6, p_y + random(-1, 1),
            -30 - random(0, 30), random(-12, 12), 0.18)
    end

    spawn_progress = spawn_progress + scroll_dx
    while spawn_progress >= next_gap do
        spawn_progress = spawn_progress - next_gap
        spawn_pattern()
    end

    if check_hazard_hit() then
        player_hit()
        if state ~= "PLAYING" then
            return
        end
    end

    local shown = DP(score)
    if shown ~= hud_score_val then
        hud_score_val = shown
        hud_score_text = FMT("%05d", shown)
    end
end

local function update_title(dt)
    local drift = 24 * dt
    world_scroll = world_scroll + drift
    update_stars(drift)
    if btn_just_pressed("A") or btn_just_pressed("START") then
        start_game()
    end
end

local function update_gameover(dt)
    local drift = 18 * dt
    world_scroll = world_scroll + drift
    update_stars(drift)
    update_particles(dt, drift * 0.35)

    if gameover_lock > 0 then
        gameover_lock = gameover_lock - dt
        if gameover_lock < 0 then
            gameover_lock = 0
        end
    elseif btn_just_pressed("A") or btn_just_pressed("START") then
        start_game()
    end
end

-- ---------------------------------------------------------------------------
-- Inicializacao
-- ---------------------------------------------------------------------------
local function init_state()
    state = "TITLE"
    score = 0
    distance = 0
    speed = BASE_SPEED
    hp = MAX_HP
    combo = 1
    combo_timer = 0
    sector = 1
    sector_banner = 0
    difficulty = 0
    hit_invuln = 0
    shake_t = 0
    shake_mag = 0
    gameover_lock = 0
    new_record = false
    time_now = 0
    world_scroll = 0
    p_y = LANE_FLOOR
    p_vy = 0
    p_gr = 1
    phase_t = 0
    phase_cd = 0
    thruster_t = 0
    spawn_progress = 0
    next_gap = 100
    hz_count = 0
    orb_count = 0
    pt_next = 0
end

local function init_arrays()
    for i = 1, MAX_HAZARDS do
        hz_x[i] = 0
        hz_y[i] = 0
        hz_w[i] = 0
        hz_h[i] = 0
        hz_kind[i] = 0
        hz_base[i] = 0
        hz_amp[i] = 0
        hz_phase[i] = 0
    end
    for i = 1, MAX_ORBS do
        orb_x[i] = 0
        orb_y[i] = 0
        orb_phase[i] = 0
    end
    for i = 1, MAX_PARTICLES do
        pt_x[i] = 0
        pt_y[i] = 0
        pt_vx[i] = 0
        pt_vy[i] = 0
        pt_life[i] = 0
        pt_max[i] = 0
    end
    for i = 1, MAX_STARS do
        st_x[i] = random(0, 127)
        st_y[i] = random(15, 59)
        local layer = random(0, 2)
        if layer == 0 then
            st_layer[i] = 0.25
        elseif layer == 1 then
            st_layer[i] = 0.5
        else
            st_layer[i] = 0.9
        end
        st_phase[i] = random(0, 628) / 100
    end
end

function init()
    high_score = DP(tonumber(load_data("high_score", 0)) or 0)
    if high_score < 0 then
        high_score = 0
    end
    init_state()
    init_arrays()
    hud_score_val = 0
    refresh_hud()
    draw_title()
end

-- ---------------------------------------------------------------------------
-- Loop principal
-- ---------------------------------------------------------------------------
function update(dt)
    dt = dt or 0.016
    if dt < 0 then
        dt = 0
    elseif dt > 0.05 then
        dt = 0.05
    end

    time_now = time_now + dt

    if state == "TITLE" then
        update_title(dt)
        if state == "TITLE" then
            draw_title()
        else
            draw_playing()
        end

    elseif state == "PLAYING" then
        if btn_just_pressed("START") then
            state = "PAUSED"
            draw_paused()
        else
            update_playing(dt)
            if state == "PLAYING" then
                draw_playing()
            elseif state == "GAMEOVER" then
                draw_gameover()
            end
        end

    elseif state == "PAUSED" then
        if btn_just_pressed("START") then
            state = "PLAYING"
            draw_playing()
        else
            draw_paused()
        end

    elseif state == "GAMEOVER" then
        update_gameover(dt)
        if state == "GAMEOVER" then
            draw_gameover()
        else
            draw_playing()
        end
    end
end
