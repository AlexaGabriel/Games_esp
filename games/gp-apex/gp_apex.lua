-- GP APEX - corrida estilo Formula 1 para o micro-console ESP32 (OLED 128x64)
-- Corrida de 3 voltas contra 5 rivais. Largada com 5 luzes, DRS,
-- pista com curvas, zebras, muro, placas e linha de chegada quadriculada.
-- Controles: A acelera, DOWN freia, LEFT/RIGHT esterca,
-- B abre o DRS em reta com rival a frente, START pausa.
-- API: clear, show, draw_rect/circle/text, btn_pressed, btn_just_pressed,
-- random, save_data e load_data.

local DP = math.floor
local SIN = math.sin
local ABS = math.abs
local MIN = math.min
local MAX = math.max
local FMT = string.format

local TAU = 6.283185307

-- ---------------------------------------------------------------------------
-- Configuracao e balanceamento
-- ---------------------------------------------------------------------------
local C = {
    W = 128,
    H = 64,
    ROAD_TOP = 12,
    PLAYER_Y = 44,
    HALF_PX = 34,
    MIN_CX = 40,
    MAX_CX = 88,
    PX_PER_M = 3.35,
    Y_PER_M = 1.25,

    ROAD_HALF = 8.6,
    RUNOFF = 10.8,

    LAP_LEN = 1350,
    START_OFFSET = 24,
    LAPS = 3,

    MAX_SPEED = 290,
    ACCEL = 52,
    BRAKE = 175,
    COAST = 30,
    OFF_MAX = 140,
    OFF_DRAG = 190,
    OVER_DRAG = 95,

    STEER = 21,
    STEER_DAMP = 3.8,
    CENTRIF = 21.0,
    LAT_VMAX = 9.5,

    DRS_TIME = 3.0,
    DRS_BONUS = 16,
    DRS_ACCEL = 1.12,
    DRS_COOL = 0.9,
    DRS_CURVE = 0.08,
    DRS_BREAK = 0.18,
    DRS_GAP = 34,

    CONTACT_GAP = 4.2,
    CONTACT_LAT = 2.1,

    GRID_LANE = 4.3,
    AI_ACCEL = 46,
    AI_BRAKE = 160,
    AI_CORNER = 1.45,
    AI_MIN_FACTOR = 0.50,
}

-- ---------------------------------------------------------------------------
-- Estado da partida (tabela unica para poucos upvalues)
-- ---------------------------------------------------------------------------
local S = {
    state = "TITLE",
    t = 0,

    total = 0,
    speed = 0,
    lat = 0,
    lat_v = 0,
    off = false,

    drs = 0,
    drs_cool = 0,
    drs_ready = false,

    race_time = 0,
    lap_start = 0,
    laps_done = 0,
    pos = 6,

    best_race_ms = 0,
    best_lap_ms = 0,
    new_best = false,
    final_pos = 6,
    final_time_text = "0:00.0",
    finish_lock = 0,

    lights = 0,
    grid_t = 0,
    hold_t = -1,
    go_t = 0,

    shake = 0,
    contact_cd = 0,

    cars = {},
    road_cx = {},

    hud_text = "",
    lap_text = "0:00.0",
    hud_pos = -1,
    hud_lap = -1,
    hud_tenths = -1,
    hud_speed = -1,
    title_info = "",
}

-- ---------------------------------------------------------------------------
-- Utilidades
-- ---------------------------------------------------------------------------
local function center_x(label)
    return DP((C.W - #label * 6) / 2)
end

local function fmt_tenths(ds)
    local m = DP(ds / 600)
    local s = DP((ds % 600) / 10)
    local d = ds % 10
    return FMT("%d:%02d.%d", m, s, d)
end

local function fmt_ms(ms)
    ms = DP(ms + 0.5)
    return fmt_tenths(DP(ms / 100))
end

local function center_m(s)
    local p = s * (TAU / C.LAP_LEN)
    return 8.5 * SIN(3 * p) + 4.5 * SIN(5 * p + 0.8) +
           2.5 * SIN(8 * p + 2.1)
end

local function track_turn(s)
    return (center_m(s + 2.5) - center_m(s - 2.5)) / 5
end

local function refresh_title_info()
    if S.best_lap_ms > 0 then
        S.title_info = "MELHOR " .. fmt_ms(S.best_lap_ms)
    else
        S.title_info = "3 VOLTAS - 6 CARROS"
    end
end

local function has_car_ahead(gap_max)
    local cars = S.cars
    for i = 1, #cars do
        local gap = cars[i].dist - S.total
        if gap > 0.5 and gap < gap_max then
            return true
        end
    end
    return false
end

-- ---------------------------------------------------------------------------
-- Inicializacao de corrida
-- ---------------------------------------------------------------------------
local function reset_cars()
    -- P1..P5 alternam esquerda/direita na grid; o jogador larga em P6.
    S.cars = {
        { dist = 25, speed = 0, lane = -C.GRID_LANE, lat = -C.GRID_LANE,
          top = 284, wave = 0.85, phase = 0.3 },
        { dist = 20, speed = 0, lane =  C.GRID_LANE, lat =  C.GRID_LANE,
          top = 280, wave = 0.80, phase = 1.7 },
        { dist = 15, speed = 0, lane = -C.GRID_LANE, lat = -C.GRID_LANE,
          top = 278, wave = 0.90, phase = 2.8 },
        { dist = 10, speed = 0, lane =  C.GRID_LANE, lat =  C.GRID_LANE,
          top = 276, wave = 0.75, phase = 4.1 },
        { dist = 5,  speed = 0, lane = -C.GRID_LANE, lat = -C.GRID_LANE,
          top = 274, wave = 0.80, phase = 5.2 },
    }
end

local function start_race()
    S.state = "GRID"
    S.total = 0
    S.speed = 0
    S.lat = C.GRID_LANE
    S.lat_v = 0
    S.off = false
    S.drs = 0
    S.drs_cool = 0
    S.drs_ready = false
    S.race_time = 0
    S.lap_start = 0
    S.laps_done = 0
    S.pos = 6
    S.best_race_ms = 0
    S.new_best = false
    S.final_pos = 6
    S.finish_lock = 0
    S.lights = 0
    S.grid_t = 0
    S.hold_t = -1
    S.go_t = 0
    S.shake = 0
    S.contact_cd = 0
    S.hud_pos = -1
    S.hud_lap = -1
    S.hud_tenths = -1
    S.hud_speed = -1
    reset_cars()
end

local function enter_title()
    S.state = "TITLE"
    S.drs = 0
    refresh_title_info()
end

-- ---------------------------------------------------------------------------
-- HUD
-- ---------------------------------------------------------------------------
local function refresh_hud()
    local lap = S.laps_done + 1
    if lap > C.LAPS then
        lap = C.LAPS
    end
    local tenths = DP((S.race_time - S.lap_start) * 10)
    if tenths < 0 then
        tenths = 0
    end
    local speed_show = DP((S.speed + 2.5) / 5) * 5

    if tenths ~= S.hud_tenths then
        S.hud_tenths = tenths
        S.lap_text = fmt_tenths(tenths)
    end

    if S.pos ~= S.hud_pos or lap ~= S.hud_lap or
       speed_show ~= S.hud_speed or tenths ~= S.hud_last_tenths then
        S.hud_pos = S.pos
        S.hud_lap = lap
        S.hud_speed = speed_show
        S.hud_last_tenths = tenths
        S.hud_text = FMT("P%d L%d %3d %s", S.pos, lap,
                         speed_show, S.lap_text)
    end
end

-- ---------------------------------------------------------------------------
-- Desenho da pista
-- ---------------------------------------------------------------------------
local function draw_f1(x, y)
    draw_rect(x - 6, y, 12, 2, true)       -- asa traseira
    draw_rect(x - 1, y + 2, 2, 12, true)   -- corpo/nariz
    draw_rect(x - 4, y + 3, 2, 4, true)    -- pneu traseiro esquerdo
    draw_rect(x + 2, y + 3, 2, 4, true)    -- pneu traseiro direito
    draw_rect(x - 5, y + 11, 2, 3, true)   -- pneu dianteiro esquerdo
    draw_rect(x + 3, y + 11, 2, 3, true)   -- pneu dianteiro direito
    draw_rect(x - 7, y + 16, 14, 2, true)  -- asa dianteira
    draw_rect(x - 2, y + 6, 4, 2, false)   -- cockpit/halo
    draw_rect(x - 3, y + 9, 6, 1, true)    -- suspensao/sidepod
end

local function draw_flag(ox, oy)
    for i = 0, 2 do
        for j = 0, 2 do
            if (i + j) % 2 == 0 then
                draw_rect(ox + i * 3, oy + j * 3, 3, 3, true)
            end
        end
    end
end

local function draw_track()
    local total = S.total
    local base = center_m(total)
    local shake = 0
    if S.shake > 0 then
        shake = DP(SIN(S.t * 95) * 2.2)
    end

    for y = C.ROAD_TOP, C.H - 1 do
        local ahead = (C.PLAYER_Y - y) / C.Y_PER_M
        local world = total + ahead
        local dx = (center_m(world) - base) * C.PX_PER_M
        local cx = DP(64 + dx + 0.5) + shake
        if cx < C.MIN_CX then
            cx = C.MIN_CX
        elseif cx > C.MAX_CX then
            cx = C.MAX_CX
        end
        S.road_cx[y] = cx

        local lx = cx - C.HALF_PX
        local rx = cx + C.HALF_PX

        -- bordas continuas da pista
        draw_rect(lx, y, 1, 1, true)
        draw_rect(rx, y, 1, 1, true)

        -- zebras alternadas (3 m de comprimento)
        local seg = DP((world + 200000) / 3) % 2
        if seg == 0 then
            draw_rect(lx - 3, y, 3, 1, true)
            draw_rect(rx + 1, y, 3, 1, true)
        end

        -- placas laterais para dar sensacao de velocidade
        local marker = (world + 200000) % 9
        if marker < 1 then
            draw_rect(lx - 8, y, 5, 1, true)
            draw_rect(rx + 4, y, 5, 1, true)
        end

        -- linha de largada/chegada quadriculada
        local rel = (world - C.START_OFFSET) % C.LAP_LEN
        if rel < 3 then
            local off = (DP((world + 100000) * 1.5) % 2) * 4
            local x = lx + 4 + off
            while x + 4 <= rx do
                draw_rect(x, y, 4, 1, true)
                x = x + 8
            end
        end
    end
end

local function draw_rival(car)
    local y = C.PLAYER_Y - (car.dist - S.total) * C.Y_PER_M
    local yi = DP(y + 0.5)
    if yi < C.ROAD_TOP or yi > C.H - 4 then
        return
    end
    local cx = S.road_cx[yi] or 64
    local x = DP(cx + car.lat * C.PX_PER_M + 0.5)
    draw_f1(x, yi)
end

local function draw_cars()
    local cars = S.cars
    for i = 2, #cars do
        local item = cars[i]
        local j = i - 1
        while j >= 1 and cars[j].dist < item.dist do
            cars[j + 1] = cars[j]
            j = j - 1
        end
        cars[j + 1] = item
    end

    for i = 1, #cars do
        if cars[i].dist >= S.total then
            draw_rival(cars[i])
        end
    end

    local shake = 0
    if S.shake > 0 then
        shake = DP(SIN(S.t * 95) * 2.2)
    end
    local px = DP(64 + S.lat * C.PX_PER_M + shake + 0.5)
    draw_f1(px, C.PLAYER_Y)

    for i = 1, #cars do
        if cars[i].dist < S.total then
            draw_rival(cars[i])
        end
    end
end

local function draw_hud()
    draw_text(1, 1, S.hud_text)

    if S.drs > 0 then
        draw_text(100, 1, "DRS>")
    elseif S.drs_ready and DP(S.t * 4) % 2 == 0 then
        draw_text(100, 1, "DRS")
    end

    if S.go_t > 0 and DP(S.go_t * 8) % 2 == 0 then
        draw_text(center_x("GO!"), 21, "GO!")
    end
end

local function draw_title()
    clear()
    draw_flag(2, 2)
    draw_flag(117, 2)
    draw_text(center_x("GP APEX"), 3, "GP APEX")
    draw_text(center_x(S.title_info), 13, S.title_info)

    draw_f1(58, 22)
    draw_text(center_x("A:ACEL B:DRS"), 43, "A:ACEL B:DRS")
    draw_text(center_x("DOWN:FREIO SETAS:DIR"), 51, "DOWN:FREIO SETAS:DIR")
    draw_text(center_x("START:CORRER"), 58, "START:CORRER")
    show()
end

local function draw_grid()
    clear()
    draw_text(center_x("LARGADA F1"), 4, "LARGADA F1")

    for i = 1, 5 do
        local x = 24 + (i - 1) * 20
        draw_circle(x, 25, 5, false)
        if i <= S.lights then
            draw_circle(x, 25, 4, true)
        end
    end

    if S.lights < 5 then
        draw_text(center_x("LUZES ACENDENDO"), 39, "LUZES ACENDENDO")
    else
        draw_text(center_x("PREPARE-SE"), 39, "PREPARE-SE")
    end
    draw_text(center_x("A: ACELERAR"), 52, "A: ACELERAR")
    show()
end

local function draw_race()
    clear()
    refresh_hud()
    draw_track()
    draw_cars()
    draw_hud()
    show()
end

local function draw_pause()
    clear()
    draw_text(center_x("PAUSA"), 8, "PAUSA")
    draw_text(center_x("CORRIDA CONGELADA"), 20, "CORRIDA CONGELADA")
    draw_text(center_x("START: CONTINUAR"), 36, "START: CONTINUAR")
    draw_text(center_x("B:DRS"), 48, "B:DRS")
    show()
end

local function draw_finish()
    clear()
    local title = "RACE FINAL"
    if S.final_pos == 1 then
        title = "VITORIA! P1"
    elseif S.final_pos == 2 then
        title = "PODIO P2"
    elseif S.final_pos == 3 then
        title = "PODIO P3"
    end
    draw_text(center_x(title), 4, title)
    local pos_line = FMT("POSICAO P%d/6", S.final_pos)
    draw_text(center_x(pos_line), 15, pos_line)
    local time_line = "TEMPO " .. S.final_time_text
    draw_text(center_x(time_line), 25, time_line)
    local best_line = "MELHOR VOLTA " .. fmt_ms(S.best_race_ms)
    draw_text(center_x(best_line), 35, best_line)
    if S.new_best then
        draw_text(center_x("NOVO RECORDE!"), 45, "NOVO RECORDE!")
    end
    draw_text(center_x("A:CORRER B:MENU"), 54, "A:CORRER B:MENU")
    show()
end

-- ---------------------------------------------------------------------------
-- Atualizacao
-- ---------------------------------------------------------------------------
local function update_title(dt)
    S.t = S.t + dt
    if btn_just_pressed("A") or btn_just_pressed("START") then
        start_race()
    end
end

local function update_grid(dt)
    S.t = S.t + dt
    S.grid_t = S.grid_t + dt

    if S.lights < 5 then
        if S.grid_t >= 0.55 then
            S.grid_t = S.grid_t - 0.55
            S.lights = S.lights + 1
            if S.lights >= 5 then
                S.hold_t = random(60, 120) / 100
            end
        end
    else
        S.hold_t = S.hold_t - dt
        if S.hold_t <= 0 then
            S.state = "RACE"
            S.go_t = 0.9
            S.race_time = 0
            S.lap_start = 0
            if btn_pressed("A") then
                S.speed = 50
            else
                S.speed = 10
            end
        end
    end
end

local function compute_pos()
    local p = 1
    local cars = S.cars
    for i = 1, #cars do
        if cars[i].dist > S.total then
            p = p + 1
        end
    end
    return p
end

local function update_drs(dt, brake)
    if S.drs > 0 then
        S.drs = S.drs - dt
        if S.drs <= 0 then
            S.drs = 0
            S.drs_cool = C.DRS_COOL
        end
    end
    if S.drs_cool > 0 then
        S.drs_cool = MAX(0, S.drs_cool - dt)
    end

    local t1 = ABS(track_turn(S.total + 4))
    local t2 = ABS(track_turn(S.total + 14))
    S.drs_ready = S.drs <= 0 and S.drs_cool <= 0 and S.speed > 100 and
                  t1 < C.DRS_CURVE and t2 < C.DRS_CURVE and
                  has_car_ahead(C.DRS_GAP)

    if S.drs_ready and btn_just_pressed("B") then
        S.drs = C.DRS_TIME
        S.drs_ready = false
    end

    if S.drs > 0 and
       (brake or ABS(track_turn(S.total + 5)) > C.DRS_BREAK) then
        S.drs = 0
        S.drs_cool = C.DRS_COOL
    end
end

local function update_ai(dt)
    local cars = S.cars
    for i = 1, #cars do
        local car = cars[i]
        local turn = (ABS(track_turn(car.dist + 3)) +
                      ABS(track_turn(car.dist + 10))) * 0.5
        local factor = 1 - turn * C.AI_CORNER
        if factor < C.AI_MIN_FACTOR then
            factor = C.AI_MIN_FACTOR
        end
        local target = car.top * factor
        if car.speed < target then
            local acc = C.AI_ACCEL * (1 - 0.45 * car.speed / car.top)
            car.speed = MIN(target, car.speed + acc * dt)
        else
            car.speed = MAX(target, car.speed - C.AI_BRAKE * dt)
        end
        if car.speed < 0 then
            car.speed = 0
        end
        car.dist = car.dist + car.speed / 3.6 * dt
        car.lat = car.lane + SIN(car.dist * 0.045 + car.phase) * car.wave
    end
end

local function resolve_contacts()
    local cars = S.cars
    for i = 1, #cars do
        local car = cars[i]
        local gap = car.dist - S.total
        local dlat = S.lat - car.lat
        if ABS(gap) < C.CONTACT_GAP and ABS(dlat) < C.CONTACT_LAT then
            local side = 1
            if dlat < 0 then
                side = -1
            end
            local push = C.CONTACT_LAT - ABS(dlat)
            S.lat = S.lat + side * push
            if S.lat > C.RUNOFF then
                S.lat = C.RUNOFF
            elseif S.lat < -C.RUNOFF then
                S.lat = -C.RUNOFF
            end

            if S.contact_cd <= 0 then
                if gap > 0.8 then
                    S.speed = MIN(S.speed, car.speed * 0.84)
                elseif gap < -0.8 then
                    car.speed = MIN(car.speed, S.speed * 0.86)
                end
                S.speed = MAX(0, S.speed - 5)
                S.lat_v = S.lat_v + side * 2.6
                S.contact_cd = 0.30
                S.shake = 0.26
            end
        end
    end
end

local function finish_race()
    S.final_pos = compute_pos()
    S.final_time_text = fmt_ms(DP(S.race_time * 1000 + 0.5))
    S.state = "FINISH"
    S.finish_lock = 0.8
    S.drs = 0
    S.drs_ready = false
end

local function update_race(dt)
    local throttle = btn_pressed("A")
    local brake = btn_pressed("DOWN")
    local steer = 0
    if btn_pressed("RIGHT") then
        steer = steer + 1
    end
    if btn_pressed("LEFT") then
        steer = steer - 1
    end

    S.t = S.t + dt
    S.race_time = S.race_time + dt
    if S.go_t > 0 then
        S.go_t = MAX(0, S.go_t - dt)
    end
    if S.shake > 0 then
        S.shake = MAX(0, S.shake - dt)
    end
    if S.contact_cd > 0 then
        S.contact_cd = MAX(0, S.contact_cd - dt)
    end

    update_drs(dt, brake)

    local max_speed = C.MAX_SPEED
    if S.drs > 0 then
        max_speed = max_speed + C.DRS_BONUS
    end
    if S.off then
        max_speed = MIN(max_speed, C.OFF_MAX)
    end

    if brake then
        S.speed = S.speed - C.BRAKE * dt
    elseif throttle and S.speed < max_speed then
        local acc = C.ACCEL * (1 - 0.55 * S.speed / max_speed)
        if S.drs > 0 then
            acc = acc * C.DRS_ACCEL
        end
        S.speed = S.speed + acc * dt
    elseif not throttle then
        S.speed = S.speed - C.COAST * dt
    end
    if S.speed > max_speed then
        S.speed = MAX(max_speed, S.speed - C.OVER_DRAG * dt)
    end
    if S.speed < 0 then
        S.speed = 0
    end

    -- esterco e forca centrifuga nas curvas (mais exigente)
    if S.speed > 8 then
        local sf = MIN(1, S.speed / 160)
        local steering = C.STEER * (0.30 + 0.70 * sf)
        S.lat_v = S.lat_v + steer * steering * dt
        local turn = track_turn(S.total + 2)
        S.lat_v = S.lat_v - turn * (0.5 + sf * 1.6) * C.CENTRIF * dt
        S.lat_v = S.lat_v * (1 - C.STEER_DAMP * dt)
        S.lat_v = MAX(-C.LAT_VMAX, MIN(C.LAT_VMAX, S.lat_v))
        S.lat = S.lat + S.lat_v * dt
    else
        S.lat_v = S.lat_v * (1 - C.STEER_DAMP * dt)
    end

    S.off = ABS(S.lat) > C.ROAD_HALF
    if S.off then
        S.speed = MAX(0, S.speed - C.OFF_DRAG * dt)
        S.shake = MAX(S.shake, 0.08)
    end

    -- muro/barreira no limite externo
    if S.lat > C.RUNOFF then
        S.lat = C.RUNOFF
        if S.lat_v > 0 then
            S.lat_v = -S.lat_v * 0.20
        end
        S.speed = S.speed * 0.90
        S.shake = MAX(S.shake, 0.28)
    elseif S.lat < -C.RUNOFF then
        S.lat = -C.RUNOFF
        if S.lat_v < 0 then
            S.lat_v = -S.lat_v * 0.20
        end
        S.speed = S.speed * 0.90
        S.shake = MAX(S.shake, 0.28)
    end

    S.total = S.total + S.speed / 3.6 * dt

    update_ai(dt)
    resolve_contacts()

    while S.laps_done < C.LAPS and
          S.total >= C.START_OFFSET + (S.laps_done + 1) * C.LAP_LEN do
        local lap_time = S.race_time - S.lap_start
        local ms = DP(lap_time * 1000 + 0.5)
        if ms < 1 then
            ms = 1
        end
        if S.best_race_ms == 0 or ms < S.best_race_ms then
            S.best_race_ms = ms
        end
        if S.best_lap_ms == 0 or ms < S.best_lap_ms then
            S.best_lap_ms = ms
            S.new_best = true
            save_data("best_lap_ms", ms)
        end
        S.lap_start = S.race_time
        S.laps_done = S.laps_done + 1
    end

    if S.laps_done >= C.LAPS then
        finish_race()
        return
    end

    S.pos = compute_pos()
end

local function update_finish(dt)
    S.t = S.t + dt
    if S.finish_lock > 0 then
        S.finish_lock = MAX(0, S.finish_lock - dt)
        return
    end
    if btn_just_pressed("A") or btn_just_pressed("START") then
        start_race()
    elseif btn_just_pressed("B") then
        enter_title()
    end
end

-- ---------------------------------------------------------------------------
-- API do console
-- ---------------------------------------------------------------------------
function init()
    S.best_lap_ms = DP(tonumber(load_data("best_lap_ms", 0)) or 0)
    if S.best_lap_ms < 0 then
        S.best_lap_ms = 0
    end
    S.t = 0
    S.laps_done = 0
    S.race_time = 0
    S.lap_start = 0
    reset_cars()
    enter_title()
    draw_title()
end

function update(dt)
    dt = dt or 0.016
    if dt < 0 then
        dt = 0
    elseif dt > 0.05 then
        dt = 0.05
    end

    if S.state == "TITLE" then
        update_title(dt)
        if S.state == "TITLE" then
            draw_title()
        else
            draw_grid()
        end

    elseif S.state == "GRID" then
        update_grid(dt)
        if S.state == "GRID" then
            draw_grid()
        else
            draw_race()
        end

    elseif S.state == "RACE" then
        if btn_just_pressed("START") then
            S.state = "PAUSED"
            draw_pause()
        else
            update_race(dt)
            if S.state == "RACE" then
                draw_race()
            else
                draw_finish()
            end
        end

    elseif S.state == "PAUSED" then
        if btn_just_pressed("START") then
            S.state = "RACE"
            draw_race()
        else
            draw_pause()
        end

    elseif S.state == "FINISH" then
        update_finish(dt)
        if S.state == "FINISH" then
            draw_finish()
        elseif S.state == "GRID" then
            draw_grid()
        else
            draw_title()
        end
    end
end
