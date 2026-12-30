-- ===========================================================================
-- BIT-DUNGEON
-- Rogue-lite para o micro-console ESP32 (OLED 128x64 monocromático)
--
-- API da engine:
--   clear, draw_pixel, draw_rect, draw_circle, draw_line, draw_text, show,
--   btn_pressed, btn_just_pressed, save_data, load_data, random
--
-- Estrutura:
--   TITLE -> CAMP (loja) -> DUNGEON -> GAME_OVER -> CAMP / TITLE
--
-- Memória:
--   Todos os vetores de entidades são pré-alocados em init().
--   Nenhuma tabela é criada durante update() ou durante o desenho.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Constantes de tela e jogabilidade
-- ---------------------------------------------------------------------------
local ROOM_L = 0
local ROOM_R = 127
local ROOM_T = 11
local ROOM_B = 59

local CENTER_X = 64
local CENTER_Y = 35

local PLAYER_R     = 3
local PLAYER_SPEED = 64

local DASH_SPEED    = 230
local DASH_DURATION = 0.14
local DASH_CD_BASE  = 1.10
local DASH_CD_STEP  = 0.12
local DASH_CD_MIN   = 0.45

local ATTACK_CD   = 0.24
local ATTACK_ANIM = 0.12
local INVULN_TIME = 0.90

local HP_BASE = 3
local UP_MAX  = 5

local MAX_ENEMIES   = 8
local MAX_BULLETS   = 16
local MAX_PARTICLES = 64
local MAX_OBSTACLES = 4
local MAX_CHESTS    = 2
local PILLAR_COUNT  = 10

local ENEMY_SLIME  = 1
local ENEMY_ARCHER = 2
local ENEMY_BOSS   = 3

-- Posições candidatas para os pilares (centro do pilar 8x8).
local PILLAR_CX = { 18, 46, 82, 110, 18, 46, 82, 110, 30, 98 }
local PILLAR_CY = { 24, 24, 24, 24, 50, 50, 50, 50, 38, 38 }

local mfloor = math.floor
local sqrt   = math.sqrt
local cos    = math.cos
local sin    = math.sin
local max    = math.max

-- ---------------------------------------------------------------------------
-- Dados persistentes e estado global
-- ---------------------------------------------------------------------------
local gold       = 0
local best_floor = 0
local up_hp      = 0
local up_dmg     = 0
local up_dash    = 0

local state = "TITLE"          -- TITLE | CAMP | DUNGEON | GAME_OVER
local floor_no = 0
local run_gold = 0
local max_hp   = HP_BASE
local hp       = HP_BASE
local sword_dmg = 1
local dash_cd_max = DASH_CD_BASE

-- Jogador
local px, py = 64, 54
local facing_x, facing_y = 0, -1

local attack_cd   = 0
local attack_anim = 0
local dash_cd     = 0
local dash_timer  = 0
local dash_trail_t = 0
local dash_dir_x, dash_dir_y = 1, 0
local invuln_timer = 0

-- Câmera / efeitos
local shake_timer = 0
local shake_mag   = 0
local shake_x     = 0
local shake_y     = 0

-- Loja e game over
local camp_sel       = 1
local camp_msg       = ""
local camp_msg_x     = 19
local camp_msg_timer = 0
local over_lock      = 0

-- Portal
local portal_active = false
local portal_timer  = 0

-- Textos em cache (evitam concatenação a cada frame)
local gold_text      = "G0"
local gold_full_text = "GOLD 0"
local best_text      = "BEST 0"
local floor_text     = "F0"
local shop_text1     = ""
local shop_text2     = ""
local shop_text3     = ""
local over_floor_text = ""
local over_gold_text  = ""

-- Contadores de entidades
local enemy_count  = 0
local alive_count  = 0
local bullet_count = 0
local obs_count    = 0
local chest_count  = 0
local p_next       = 0

-- Vetores pré-alocados: inimigos
local e_type  = {}
local e_alive = {}
local e_x     = {}
local e_y     = {}
local e_r     = {}
local e_hp    = {}
local e_maxhp = {}
local e_timer = {}
local e_anim  = {}
local e_vx    = {}
local e_vy    = {}
local e_phase = {}
local e_flash = {}

-- Vetores pré-alocados: projéteis
local b_x    = {}
local b_y    = {}
local b_vx   = {}
local b_vy   = {}
local b_life = {}
local b_r    = {}

-- Vetores pré-alocados: partículas
local p_x    = {}
local p_y    = {}
local p_vx   = {}
local p_vy   = {}
local p_life = {}

-- Vetores pré-alocados: obstáculos e baús
local o_x = {}
local o_y = {}
local o_w = {}
local o_h = {}

local c_x    = {}
local c_y    = {}
local c_open = {}

local pillar_used = {}

-- ---------------------------------------------------------------------------
-- Textos e custos
-- ---------------------------------------------------------------------------
local function hp_cost()
    return 8 + up_hp * 6
end

local function dmg_cost()
    return 10 + up_dmg * 8
end

local function dash_cost()
    return 9 + up_dash * 7
end

local function format_upgrade(label, lvl, maxlvl, cost)
    if lvl >= maxlvl then
        return label .. " Lv " .. lvl .. "  MAX"
    end
    return label .. " Lv " .. lvl .. "  C " .. cost
end

local function refresh_texts()
    gold_text      = "G" .. gold
    gold_full_text = "GOLD " .. gold
    best_text      = "BEST " .. best_floor
    floor_text     = "F" .. floor_no

    shop_text1 = format_upgrade("HP+  ", up_hp, UP_MAX, hp_cost())
    shop_text2 = format_upgrade("SWORD", up_dmg, UP_MAX, dmg_cost())
    shop_text3 = format_upgrade("DASH ", up_dash, UP_MAX, dash_cost())
end

local function load_number(key, default)
    local v = load_data(key, default)
    if type(v) == "number" then
        return v
    elseif type(v) == "string" then
        local n = tonumber(v)
        if n ~= nil then
            return n
        end
    end
    return default
end

-- ---------------------------------------------------------------------------
-- Partículas e screen shake
-- ---------------------------------------------------------------------------
local function spawn_particle(x, y, vx, vy, life)
    p_next = p_next + 1
    if p_next > MAX_PARTICLES then
        p_next = 1
    end
    p_x[p_next]    = x
    p_y[p_next]    = y
    p_vx[p_next]   = vx
    p_vy[p_next]   = vy
    p_life[p_next] = life
end

local function spawn_burst(x, y, count, speed, life)
    for i = 1, count do
        local ang = random(0, 359) * 0.0174533
        local spd = speed * (0.35 + random(0, 65) / 100)
        spawn_particle(
            x,
            y,
            cos(ang) * spd,
            sin(ang) * spd,
            life * (0.55 + random(0, 45) / 100)
        )
    end
end

local function start_shake(mag, duration)
    if shake_timer <= 0 then
        shake_mag   = mag
        shake_timer = duration
    else
        if mag > shake_mag then
            shake_mag = mag
        end
        if duration > shake_timer then
            shake_timer = duration
        end
    end
end

-- ---------------------------------------------------------------------------
-- Colisão e movimento
-- ---------------------------------------------------------------------------
local function in_bounds(x, y, r)
    return x >= ROOM_L + r and x <= ROOM_R - r
       and y >= ROOM_T + r and y <= ROOM_B - r
end

local function hits_obstacle(x, y, r)
    for i = 1, obs_count do
        if x + r > o_x[i] and x - r < o_x[i] + o_w[i]
        and y + r > o_y[i] and y - r < o_y[i] + o_h[i] then
            return true
        end
    end
    return false
end

local function can_stand(x, y, r)
    return in_bounds(x, y, r) and not hits_obstacle(x, y, r)
end

local function slide_move(x, y, dx, dy, r)
    local nx = x + dx
    if can_stand(nx, y, r) then
        x = nx
    end
    local ny = y + dy
    if can_stand(x, ny, r) then
        y = ny
    end
    return x, y
end

-- ---------------------------------------------------------------------------
-- Estado de game over e mensagens da loja
-- ---------------------------------------------------------------------------
local function game_over()
    hp = 0
    state = "GAME_OVER"
    over_lock = 0.6

    if floor_no > best_floor then
        best_floor = floor_no
        save_data("best_floor", best_floor)
    end
    save_data("gold", gold)

    refresh_texts()
    over_floor_text = "FLOOR " .. floor_no
    over_gold_text  = "GOLD +" .. run_gold
end

local function set_camp_message(text, x)
    camp_msg       = text
    camp_msg_x     = x
    camp_msg_timer = 0.9
end

local function enter_camp()
    state = "CAMP"
    camp_sel = 1
    camp_msg = ""
    camp_msg_timer = 0
    refresh_texts()
end

local function enter_title()
    state = "TITLE"
    refresh_texts()
end

-- ---------------------------------------------------------------------------
-- Ouro persistente
-- ---------------------------------------------------------------------------
local function add_gold(amount, x, y)
    gold = gold + amount
    run_gold = run_gold + amount
    save_data("gold", gold)
    refresh_texts()

    if x ~= nil and y ~= nil then
        spawn_burst(x, y, 3, 26, 0.28)
    end
end

-- ---------------------------------------------------------------------------
-- Dano no jogador
-- ---------------------------------------------------------------------------
local function damage_player(amount, source_x, source_y)
    if invuln_timer > 0 or dash_timer > 0 then
        return false
    end

    hp = hp - amount
    invuln_timer = INVULN_TIME
    start_shake(2, 0.20)
    spawn_burst(px, py, 5, 42, 0.30)

    -- Empurrão leve para longe da fonte do dano.
    local kx = px - source_x
    local ky = py - source_y
    local len = sqrt(kx * kx + ky * ky)
    if len < 0.01 then
        kx = -facing_x
        ky = -facing_y
        len = 1
    end
    kx = kx / len
    ky = ky / len
    px, py = slide_move(px, py, kx * 8, ky * 8, PLAYER_R)

    if hp <= 0 then
        hp = 0
        game_over()
        return true
    end
    return false
end

-- ---------------------------------------------------------------------------
-- Inimigos: criação, morte e procura de posição livre
-- ---------------------------------------------------------------------------
local function kill_enemy(i)
    if not e_alive[i] then
        return
    end

    local kind = e_type[i]
    local x = e_x[i]
    local y = e_y[i]

    e_alive[i] = false
    alive_count = alive_count - 1

    local reward
    if kind == ENEMY_BOSS then
        reward = 8 + floor_no + random(0, 2)
        spawn_burst(x, y, 18, 82, 0.55)
        start_shake(2, 0.26)
    else
        reward = 1 + random(0, 1)
        if kind == ENEMY_ARCHER then
            reward = reward + 1
        end
        spawn_burst(x, y, 10, 60, 0.45)
        start_shake(1, 0.12)
    end

    add_gold(reward, x, y)

    if alive_count <= 0 and not portal_active then
        portal_active = true
        portal_timer = 0
        spawn_burst(CENTER_X, CENTER_Y, 12, 36, 0.60)
    end
end

local function spawn_bullet(x, y, vx, vy, r, life)
    if bullet_count >= MAX_BULLETS then
        return
    end
    bullet_count = bullet_count + 1
    b_x[bullet_count]    = x
    b_y[bullet_count]    = y
    b_vx[bullet_count]   = vx
    b_vy[bullet_count]   = vy
    b_r[bullet_count]    = r
    b_life[bullet_count] = life
end

local function spot_is_free(x, y, r, min_player_dist, avoid_center)
    local dx = x - px
    local dy = y - py
    if dx * dx + dy * dy < min_player_dist * min_player_dist then
        return false
    end

    if avoid_center then
        local cx = x - CENTER_X
        local cy = y - CENTER_Y
        if cx * cx + cy * cy < 16 * 16 then
            return false
        end
    end

    if not can_stand(x, y, r) then
        return false
    end

    for i = 1, enemy_count do
        if e_alive[i] then
            local ex = x - e_x[i]
            local ey = y - e_y[i]
            local rr = r + e_r[i] + 4
            if ex * ex + ey * ey < rr * rr then
                return false
            end
        end
    end

    for i = 1, chest_count do
        local cx = x - c_x[i]
        local cy = y - c_y[i]
        local rr = r + 6
        if cx * cx + cy * cy < rr * rr then
            return false
        end
    end

    return true
end

local function find_free_spot(r, min_player_dist, avoid_center)
    local xmin = ROOM_L + r + 2
    local xmax = ROOM_R - r - 2
    local ymin = ROOM_T + r + 2
    local ymax = ROOM_B - r - 2

    for attempt = 1, 60 do
        local x = random(xmin, xmax)
        local y = random(ymin, ymax)
        if spot_is_free(x, y, r, min_player_dist, avoid_center) then
            return x, y
        end
    end

    -- Fallback determinístico em varredura, caso as tentativas falhem.
    for y = ymin, ymax, 6 do
        for x = xmin, xmax, 6 do
            if spot_is_free(x, y, r, min_player_dist, avoid_center) then
                return x, y
            end
        end
    end

    return CENTER_X, ymin
end

local function spawn_enemy(kind, fl)
    if enemy_count >= MAX_ENEMIES then
        return
    end

    local i = enemy_count + 1
    enemy_count = i

    e_type[i]  = kind
    e_alive[i] = true
    e_flash[i] = 0
    e_phase[i] = 0
    e_anim[i]  = 0
    e_vx[i]    = 0
    e_vy[i]    = 0

    if kind == ENEMY_BOSS then
        local x, y = CENTER_X, 24
        if not can_stand(x, y, 8) then
            x, y = find_free_spot(8, 26, false)
        end
        e_x[i] = x
        e_y[i] = y
        e_r[i] = 8
        e_maxhp[i] = 8 + fl * 2 + mfloor(fl / 5) * 2
        e_hp[i] = e_maxhp[i]
        e_timer[i] = 1.2

    elseif kind == ENEMY_ARCHER then
        local x, y = find_free_spot(4, 26, true)
        e_x[i] = x
        e_y[i] = y
        e_r[i] = 4
        e_maxhp[i] = 2 + mfloor(fl / 3)
        e_hp[i] = e_maxhp[i]
        e_timer[i] = random(70, 150) / 100

    else
        local x, y = find_free_spot(4, 24, true)
        e_x[i] = x
        e_y[i] = y
        e_r[i] = 4
        e_maxhp[i] = 2 + mfloor(fl / 4)
        e_hp[i] = e_maxhp[i]
        e_timer[i] = random(60, 120) / 100
    end

    alive_count = alive_count + 1
end

local function spawn_chest()
    if chest_count >= MAX_CHESTS then
        return
    end
    local x, y = find_free_spot(4, 16, true)
    chest_count = chest_count + 1
    c_x[chest_count] = x
    c_y[chest_count] = y
    c_open[chest_count] = false
end

-- ---------------------------------------------------------------------------
-- Geração de andares
-- ---------------------------------------------------------------------------
local function start_floor()
    -- Jogador sempre começa embaixo, olhando para cima.
    px = 64
    py = 54
    facing_x = 0
    facing_y = -1

    attack_cd = 0
    attack_anim = 0
    dash_cd = 0
    dash_timer = 0
    dash_trail_t = 0
    invuln_timer = 0.6

    shake_timer = 0
    shake_mag = 0
    shake_x = 0
    shake_y = 0

    enemy_count = 0
    alive_count = 0
    bullet_count = 0
    obs_count = 0
    chest_count = 0
    portal_active = false
    portal_timer = 0

    for i = 1, MAX_PARTICLES do
        p_life[i] = 0
    end

    -- Pilares procedurais, sempre fora do centro (local do portal).
    for i = 1, PILLAR_COUNT do
        pillar_used[i] = false
    end

    local num_obs = 2 + mfloor(floor_no / 2)
    if num_obs > MAX_OBSTACLES then
        num_obs = MAX_OBSTACLES
    end

    local attempts = 0
    while obs_count < num_obs and attempts < 40 do
        attempts = attempts + 1
        local idx = random(1, PILLAR_COUNT)
        if not pillar_used[idx] then
            pillar_used[idx] = true
            obs_count = obs_count + 1
            o_x[obs_count] = PILLAR_CX[idx] - 4
            o_y[obs_count] = PILLAR_CY[idx] - 4
            o_w[obs_count] = 8
            o_h[obs_count] = 8
        end
    end

    -- Baús: um ou dois por sala.
    local num_chests = 1
    if random(0, 1) == 1 then
        num_chests = 2
    end
    for i = 1, num_chests do
        spawn_chest()
    end

    -- Inimigos: boss a cada 5 andares; nos demais, composição crescente.
    if floor_no % 5 == 0 then
        spawn_enemy(ENEMY_BOSS, floor_no)
    else
        local n = 2 + mfloor(floor_no / 2)
        if n > 6 then
            n = 6
        end
        for i = 1, n do
            local kind = ENEMY_SLIME
            if floor_no >= 2 and random(0, 2) == 0 then
                kind = ENEMY_ARCHER
            end
            spawn_enemy(kind, floor_no)
        end
    end

    if alive_count == 0 then
        portal_active = true
        portal_timer = 0
    end

    refresh_texts()
end

local function descend_floor()
    -- Pequena cura ao descer: recompensa sobrevivência sem trivializar o jogo.
    if hp < max_hp then
        hp = hp + 1
    end

    floor_no = floor_no + 1
    if floor_no > best_floor then
        best_floor = floor_no
        save_data("best_floor", best_floor)
    end

    refresh_texts()
    start_floor()
end

local function start_run()
    floor_no = 1
    run_gold = 0

    max_hp = HP_BASE + up_hp
    hp = max_hp
    sword_dmg = 1 + up_dmg

    dash_cd_max = DASH_CD_BASE - up_dash * DASH_CD_STEP
    if dash_cd_max < DASH_CD_MIN then
        dash_cd_max = DASH_CD_MIN
    end

    if floor_no > best_floor then
        best_floor = floor_no
        save_data("best_floor", best_floor)
    end

    refresh_texts()
    start_floor()
    state = "DUNGEON"
end

-- ---------------------------------------------------------------------------
-- Loja do acampamento
-- ---------------------------------------------------------------------------
local function buy_selected()
    if camp_sel == 1 then
        if up_hp >= UP_MAX then
            set_camp_message("MAX LEVEL", 37)
            return
        end
        local cost = hp_cost()
        if gold < cost then
            set_camp_message("NOT ENOUGH GOLD", 19)
            return
        end
        gold = gold - cost
        up_hp = up_hp + 1
        save_data("gold", gold)
        save_data("up_hp", up_hp)

    elseif camp_sel == 2 then
        if up_dmg >= UP_MAX then
            set_camp_message("MAX LEVEL", 37)
            return
        end
        local cost = dmg_cost()
        if gold < cost then
            set_camp_message("NOT ENOUGH GOLD", 19)
            return
        end
        gold = gold - cost
        up_dmg = up_dmg + 1
        save_data("gold", gold)
        save_data("up_dmg", up_dmg)

    else
        if up_dash >= UP_MAX then
            set_camp_message("MAX LEVEL", 37)
            return
        end
        local cost = dash_cost()
        if gold < cost then
            set_camp_message("NOT ENOUGH GOLD", 19)
            return
        end
        gold = gold - cost
        up_dash = up_dash + 1
        save_data("gold", gold)
        save_data("up_dash", up_dash)
    end

    refresh_texts()
    set_camp_message("BOUGHT!", 43)
end

-- ---------------------------------------------------------------------------
-- Ataque e atualização de entidades
-- ---------------------------------------------------------------------------
local function try_attack()
    if attack_cd > 0 then
        return
    end

    attack_cd = ATTACK_CD
    attack_anim = ATTACK_ANIM

    local hit_any = false

    for i = 1, enemy_count do
        if e_alive[i] then
            local dx = e_x[i] - px
            local dy = e_y[i] - py
            local r = e_r[i]
            local reach = 15 + r
            local dist2 = dx * dx + dy * dy

            if dist2 <= reach * reach then
                local dot = dx * facing_x + dy * facing_y
                -- Golpe em semicírculo frontal; muito perto, acerta sempre.
                if dot >= 0 or dist2 <= 25 then
                    e_hp[i] = e_hp[i] - sword_dmg
                    e_flash[i] = 0.14
                    hit_any = true
                    spawn_burst(e_x[i], e_y[i], 4, 38, 0.24)
                    if e_hp[i] <= 0 then
                        kill_enemy(i)
                    end
                end
            end
        end
    end

    if hit_any then
        start_shake(1, 0.08)
    end
end

local function update_particles(dt)
    local drag = 1 - dt * 2.4
    if drag < 0 then
        drag = 0
    end

    for i = 1, MAX_PARTICLES do
        if p_life[i] > 0 then
            p_life[i] = p_life[i] - dt
            if p_life[i] > 0 then
                p_x[i] = p_x[i] + p_vx[i] * dt
                p_y[i] = p_y[i] + p_vy[i] * dt
                p_vx[i] = p_vx[i] * drag
                p_vy[i] = p_vy[i] * drag
            end
        end
    end
end

local function update_slime(i, dt)
    if e_anim[i] > 0 then
        -- Fase de pulo: move em linha reta e quica nos obstáculos.
        e_anim[i] = e_anim[i] - dt
        local nx = e_x[i] + e_vx[i] * dt
        local ny = e_y[i] + e_vy[i] * dt

        local ok_x = can_stand(nx, e_y[i], e_r[i])
        local ok_y = can_stand(e_x[i], ny, e_r[i])

        if ok_x then
            e_x[i] = nx
        else
            e_vx[i] = -e_vx[i]
        end
        if ok_y then
            e_y[i] = ny
        else
            e_vy[i] = -e_vy[i]
        end

        if e_anim[i] <= 0 then
            e_anim[i] = 0
            e_vx[i] = 0
            e_vy[i] = 0
        end

    else
        e_timer[i] = e_timer[i] - dt
        if e_timer[i] <= 0 then
            local dx = px - e_x[i]
            local dy = py - e_y[i]
            local len = sqrt(dx * dx + dy * dy)

            if len < 0.01 then
                dx = random(-10, 10)
                dy = random(-10, 10)
                len = sqrt(dx * dx + dy * dy)
                if len < 0.01 then
                    dx = 1
                    dy = 0
                    len = 1
                end
            end

            local speed = 54 + floor_no * 1.5
            if speed > 76 then
                speed = 76
            end

            e_vx[i] = (dx / len) * speed
            e_vy[i] = (dy / len) * speed
            e_anim[i] = 0.30

            local wait = 1.05 - floor_no * 0.015
            if wait < 0.55 then
                wait = 0.55
            end
            e_timer[i] = wait + random(0, 35) / 100
        end
    end
end

local function update_archer(i, dt)
    local dx = px - e_x[i]
    local dy = py - e_y[i]
    local dist2 = dx * dx + dy * dy

    -- Mantém distância: recua se perto, aproxima se longe, para no meio.
    if dist2 > 0.01 then
        local dist = sqrt(dist2)
        local ux = dx / dist
        local uy = dy / dist
        local move = 0

        if dist < 32 then
            ux = -ux
            uy = -uy
            move = 17
        elseif dist > 58 then
            move = 17
        end

        if move > 0 then
            e_x[i], e_y[i] = slide_move(
                e_x[i], e_y[i],
                ux * move * dt, uy * move * dt,
                e_r[i]
            )
        end
    end

    e_timer[i] = e_timer[i] - dt
    if e_timer[i] <= 0 then
        local bx = e_x[i]
        local by = e_y[i]
        local ddx = px - bx
        local ddy = py - by
        local len = sqrt(ddx * ddx + ddy * ddy)

        if len > 0.01 then
            local speed = 30 + floor_no * 0.5
            if speed > 42 then
                speed = 42
            end
            spawn_bullet(
                bx, by,
                (ddx / len) * speed,
                (ddy / len) * speed,
                1.5,
                4.0
            )
        end

        e_timer[i] = 1.55 + random(0, 40) / 100
    end
end

local function update_boss(i, dt)
    local phase = e_phase[i]

    if phase == 0 then
        -- Idle: aproximação lenta.
        local dx = px - e_x[i]
        local dy = py - e_y[i]
        local len = sqrt(dx * dx + dy * dy)
        if len > 0.01 then
            e_x[i], e_y[i] = slide_move(
                e_x[i], e_y[i],
                (dx / len) * 10 * dt,
                (dy / len) * 10 * dt,
                e_r[i]
            )
        end

        e_timer[i] = e_timer[i] - dt
        if e_timer[i] <= 0 then
            -- Mira no jogador e guarda a direção unitária.
            local lx = px - e_x[i]
            local ly = py - e_y[i]
            local l = sqrt(lx * lx + ly * ly)
            if l < 0.01 then
                lx = 1
                ly = 0
                l = 1
            end
            e_vx[i] = lx / l
            e_vy[i] = ly / l
            e_phase[i] = 1
            e_anim[i] = 0.45
        end

    elseif phase == 1 then
        -- Windup: parado, "carregando" a investida.
        e_anim[i] = e_anim[i] - dt
        if e_anim[i] <= 0 then
            local speed = 92 + floor_no * 2
            if speed > 130 then
                speed = 130
            end
            e_vx[i] = e_vx[i] * speed
            e_vy[i] = e_vy[i] * speed
            e_phase[i] = 2
            e_anim[i] = 0.55
            start_shake(1, 0.10)
        end

    elseif phase == 2 then
        -- Investida: atravessa a sala até bater ou acabar o tempo.
        e_anim[i] = e_anim[i] - dt
        local nx = e_x[i] + e_vx[i] * dt
        local ny = e_y[i] + e_vy[i] * dt

        local ok_x = can_stand(nx, e_y[i], e_r[i])
        local ok_y = can_stand(e_x[i], ny, e_r[i])

        if ok_x then
            e_x[i] = nx
        end
        if ok_y then
            e_y[i] = ny
        end

        if (not ok_x) or (not ok_y) then
            e_anim[i] = 0
        end

        if e_anim[i] <= 0 then
            e_phase[i] = 3
            e_timer[i] = 0.85
            e_vx[i] = 0
            e_vy[i] = 0
            start_shake(2, 0.16)
            spawn_burst(e_x[i], e_y[i], 8, 55, 0.35)
        end

    else
        -- Recuperação após a investida.
        e_timer[i] = e_timer[i] - dt
        if e_timer[i] <= 0 then
            e_phase[i] = 0
            e_timer[i] = 1.0 + random(0, 35) / 100
        end
    end
end

local function update_enemies(dt)
    for i = 1, enemy_count do
        if e_alive[i] then
            if e_flash[i] > 0 then
                e_flash[i] = e_flash[i] - dt
                if e_flash[i] < 0 then
                    e_flash[i] = 0
                end
            end

            local kind = e_type[i]
            if kind == ENEMY_SLIME then
                update_slime(i, dt)
            elseif kind == ENEMY_ARCHER then
                update_archer(i, dt)
            else
                update_boss(i, dt)
            end

            -- Dano por contato.
            local dx = e_x[i] - px
            local dy = e_y[i] - py
            local rr = PLAYER_R + e_r[i]
            if dx * dx + dy * dy <= rr * rr then
                if dash_timer <= 0 and invuln_timer <= 0 then
                    if damage_player(1, e_x[i], e_y[i]) then
                        return
                    end
                end
            end
        end
    end
end

local function update_bullets(dt)
    for i = bullet_count, 1, -1 do
        local x = b_x[i] + b_vx[i] * dt
        local y = b_y[i] + b_vy[i] * dt
        b_x[i] = x
        b_y[i] = y
        b_life[i] = b_life[i] - dt

        local dead = false

        if b_life[i] <= 0
        or x < ROOM_L or x > ROOM_R
        or y < ROOM_T or y > ROOM_B
        or hits_obstacle(x, y, b_r[i]) then
            dead = true
        else
            local dx = x - px
            local dy = y - py
            local rr = PLAYER_R + b_r[i]
            if dx * dx + dy * dy <= rr * rr then
                if dash_timer > 0 then
                    -- Dash desvia/destrói o projétil.
                    spawn_burst(x, y, 3, 34, 0.22)
                    dead = true
                elseif invuln_timer <= 0 then
                    dead = true
                    if damage_player(1, x, y) then
                        return
                    end
                end
            end
        end

        if dead then
            b_x[i]    = b_x[bullet_count]
            b_y[i]    = b_y[bullet_count]
            b_vx[i]   = b_vx[bullet_count]
            b_vy[i]   = b_vy[bullet_count]
            b_life[i] = b_life[bullet_count]
            b_r[i]    = b_r[bullet_count]
            bullet_count = bullet_count - 1
        end
    end
end

-- ---------------------------------------------------------------------------
-- Atualização do andar
-- ---------------------------------------------------------------------------
local function update_dungeon(dt)
    -- Timers do jogador.
    if attack_cd > 0 then
        attack_cd = attack_cd - dt
        if attack_cd < 0 then attack_cd = 0 end
    end
    if attack_anim > 0 then
        attack_anim = attack_anim - dt
        if attack_anim < 0 then attack_anim = 0 end
    end
    if dash_cd > 0 then
        dash_cd = dash_cd - dt
        if dash_cd < 0 then dash_cd = 0 end
    end
    if invuln_timer > 0 then
        invuln_timer = invuln_timer - dt
        if invuln_timer < 0 then invuln_timer = 0 end
    end

    -- Screen shake.
    if shake_timer > 0 then
        shake_timer = shake_timer - dt
        if shake_timer <= 0 then
            shake_timer = 0
            shake_mag = 0
            shake_x = 0
            shake_y = 0
        else
            shake_x = random(-shake_mag, shake_mag)
            shake_y = random(-shake_mag, shake_mag)
        end
    else
        shake_x = 0
        shake_y = 0
    end

    update_particles(dt)

    -- Entrada de movimento.
    local ix, iy = 0, 0
    if btn_pressed("LEFT") then
        ix = ix - 1
    end
    if btn_pressed("RIGHT") then
        ix = ix + 1
    end
    if btn_pressed("UP") then
        iy = iy - 1
    end
    if btn_pressed("DOWN") then
        iy = iy + 1
    end

    if dash_timer > 0 then
        -- Continuação do dash.
        local step_dt = dash_timer
        if step_dt > dt then
            step_dt = dt
        end
        px, py = slide_move(
            px, py,
            dash_dir_x * DASH_SPEED * step_dt,
            dash_dir_y * DASH_SPEED * step_dt,
            PLAYER_R
        )
        dash_timer = dash_timer - dt
        if dash_timer <= 0 then
            dash_timer = 0
        end

        dash_trail_t = dash_trail_t - dt
        if dash_trail_t <= 0 then
            dash_trail_t = 0.025
            spawn_burst(px, py, 1, 7, 0.18)
        end

    else
        local moving = false
        if ix ~= 0 or iy ~= 0 then
            local len = sqrt(ix * ix + iy * iy)
            ix = ix / len
            iy = iy / len
            facing_x = ix
            facing_y = iy
            moving = true
        end

        if btn_just_pressed("B") and dash_cd <= 0 then
            -- Inicia dash na direção do movimento ou na última direção.
            if moving then
                dash_dir_x = ix
                dash_dir_y = iy
            else
                dash_dir_x = facing_x
                dash_dir_y = facing_y
            end

            dash_timer = DASH_DURATION
            dash_trail_t = 0
            dash_cd = dash_cd_max
            if invuln_timer < DASH_DURATION + 0.08 then
                invuln_timer = DASH_DURATION + 0.08
            end
            facing_x = dash_dir_x
            facing_y = dash_dir_y
            spawn_burst(px, py, 4, 26, 0.20)
        elseif moving then
            px, py = slide_move(
                px, py,
                ix * PLAYER_SPEED * dt,
                iy * PLAYER_SPEED * dt,
                PLAYER_R
            )
        end
    end

    -- Ataque com espada.
    if btn_just_pressed("A") then
        try_attack()
    end

    -- Inimigos e projéteis.
    update_enemies(dt)
    if state ~= "DUNGEON" then
        return
    end

    update_bullets(dt)
    if state ~= "DUNGEON" then
        return
    end

    -- Baús: abrem por contato.
    for i = 1, chest_count do
        if not c_open[i] then
            local dx = c_x[i] - px
            local dy = c_y[i] - py
            if dx * dx + dy * dy <= 36 then
                c_open[i] = true
                local reward = 4 + floor_no * 2 + random(0, 2)
                add_gold(reward, c_x[i], c_y[i])
                spawn_burst(c_x[i], c_y[i], 8, 45, 0.40)
            end
        end
    end

    -- Portal: aparece no centro quando a sala está limpa.
    if portal_active then
        portal_timer = portal_timer + dt
        if portal_timer > 0.45 then
            local dx = px - CENTER_X
            local dy = py - CENTER_Y
            if dx * dx + dy * dy <= 36 then
                descend_floor()
                return
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- Atualização dos menus
-- ---------------------------------------------------------------------------
local function update_title()
    if btn_just_pressed("A") or btn_just_pressed("START") then
        enter_camp()
    end
end

local function update_camp()
    if btn_just_pressed("UP") then
        camp_sel = camp_sel - 1
        if camp_sel < 1 then
            camp_sel = 3
        end
        camp_msg_timer = 0
    elseif btn_just_pressed("DOWN") then
        camp_sel = camp_sel + 1
        if camp_sel > 3 then
            camp_sel = 1
        end
        camp_msg_timer = 0
    elseif btn_just_pressed("A") then
        buy_selected()
    elseif btn_just_pressed("B") then
        enter_title()
    elseif btn_just_pressed("START") then
        start_run()
    end
end

local function update_game_over()
    if over_lock <= 0 then
        if btn_just_pressed("A") or btn_just_pressed("START") then
            enter_camp()
        elseif btn_just_pressed("B") then
            enter_title()
        end
    end
end

-- ---------------------------------------------------------------------------
-- Desenho: HUD e cena da dungeon
-- ---------------------------------------------------------------------------
local function draw_hud()
    draw_text(1, 1, "HP")
    for i = 1, max_hp do
        draw_rect(15 + (i - 1) * 5, 2, 4, 5, i <= hp)
    end
    draw_text(60, 1, floor_text)
    draw_text(98, 1, gold_text)
    draw_rect(0, 9, 128, 1, true)
end

local function draw_dungeon()
    local ox = shake_x
    local oy = shake_y

    clear()
    draw_hud()

    -- Pilares.
    for i = 1, obs_count do
        draw_rect(o_x[i] + ox, o_y[i] + oy, o_w[i], o_h[i], true)
    end

    -- Baús.
    for i = 1, chest_count do
        local x = c_x[i] + ox
        local y = c_y[i] + oy
        if c_open[i] then
            draw_rect(x - 4, y - 1, 8, 4, true)
            draw_line(x - 4, y - 2, x - 2, y - 4)
            draw_line(x + 4, y - 2, x + 2, y - 4)
        else
            draw_rect(x - 4, y - 4, 8, 2, true)
            draw_rect(x - 4, y - 1, 8, 5, true)
        end
    end

    -- Portal central.
    if portal_active then
        draw_circle(CENTER_X + ox, CENTER_Y + oy, 7, false)
        draw_circle(CENTER_X + ox, CENTER_Y + oy, 3, true)

        local a = portal_timer * 3.0
        local j = 0
        while j < 4 do
            local ang = a + j * 1.5708
            draw_pixel(
                mfloor(CENTER_X + ox + cos(ang) * 9),
                mfloor(CENTER_Y + oy + sin(ang) * 9)
            )
            j = j + 1
        end
    end

    -- Inimigos.
    for i = 1, enemy_count do
        if e_alive[i] then
            -- Coordenadas inteiras: compatível com bindings que exigem inteiros.
            local ex = mfloor(e_x[i] + ox)
            local ey = mfloor(e_y[i] + oy)
            local kind = e_type[i]

            if kind == ENEMY_SLIME then
                -- Quadrado que pulsa: 6x6 parado, 8x8 no pulo.
                local half = 3
                if e_anim[i] > 0 then
                    half = 4
                end
                draw_rect(ex - half, ey - half, half * 2, half * 2, true)
                if e_flash[i] > 0 then
                    draw_rect(ex - 5, ey - 5, 10, 10, false)
                end

            elseif kind == ENEMY_ARCHER then
                -- Losango com núcleo.
                draw_line(ex, ey - 4, ex + 4, ey)
                draw_line(ex + 4, ey, ex, ey + 4)
                draw_line(ex, ey + 4, ex - 4, ey)
                draw_line(ex - 4, ey, ex, ey - 4)
                draw_pixel(mfloor(ex), mfloor(ey))
                if e_flash[i] > 0 then
                    draw_rect(ex - 5, ey - 5, 10, 10, false)
                end

            else
                -- Boss: núcleo cheio + anel; anel extra no windup.
                draw_circle(ex, ey, 6, true)
                draw_circle(ex, ey, 8, false)
                if e_phase[i] == 1 then
                    draw_circle(ex, ey, 10, false)
                end
            end
        end
    end

    -- Projéteis (pixels 2x2).
    for i = 1, bullet_count do
        draw_rect(
            mfloor(b_x[i] + ox - 1),
            mfloor(b_y[i] + oy - 1),
            2, 2, true
        )
    end

    -- Partículas.
    for i = 1, MAX_PARTICLES do
        if p_life[i] > 0 then
            draw_pixel(
                mfloor(p_x[i] + ox),
                mfloor(p_y[i] + oy)
            )
        end
    end

    -- Jogador (pisca durante a invencibilidade, mas não durante o dash).
    local blink = false
    if invuln_timer > 0 and dash_timer <= 0 then
        if mfloor(invuln_timer * 30) % 2 == 0 then
            blink = true
        end
    end

    if not blink then
        local pxi = mfloor(px + ox)
        local pyi = mfloor(py + oy)
        draw_circle(pxi, pyi, PLAYER_R, true)
        draw_pixel(
            mfloor(pxi + facing_x * 4),
            mfloor(pyi + facing_y * 4)
        )
    end

    -- Arco da espada.
    if attack_anim > 0 then
        local progress = 1 - (attack_anim / ATTACK_ANIM)
        if progress < 0 then
            progress = 0
        elseif progress > 1 then
            progress = 1
        end

        local a1 = -0.9 + progress * 1.8
        local a2 = a1 + 0.9
        local c1 = cos(a1)
        local s1 = sin(a1)
        local c2 = cos(a2)
        local s2 = sin(a2)

        local r_out = 13
        local r_in = 6

        local o1x = mfloor(px + ox + (facing_x * c1 - facing_y * s1) * r_out)
        local o1y = mfloor(py + oy + (facing_y * c1 + facing_x * s1) * r_out)
        local o2x = mfloor(px + ox + (facing_x * c2 - facing_y * s2) * r_out)
        local o2y = mfloor(py + oy + (facing_y * c2 + facing_x * s2) * r_out)

        local i1x = mfloor(px + ox + (facing_x * c1 - facing_y * s1) * r_in)
        local i1y = mfloor(py + oy + (facing_y * c1 + facing_x * s1) * r_in)
        local i2x = mfloor(px + ox + (facing_x * c2 - facing_y * s2) * r_in)
        local i2y = mfloor(py + oy + (facing_y * c2 + facing_x * s2) * r_in)

        draw_line(o1x, o1y, o2x, o2y)
        draw_line(i1x, i1y, i2x, i2y)
        draw_line(o1x, o1y, i1x, i1y)
        draw_line(o2x, o2y, i2x, i2y)
    end

    -- Barra de recarga do dash (canto inferior esquerdo).
    local ready = 1
    if dash_cd_max > 0 then
        ready = 1 - (dash_cd / dash_cd_max)
    end
    if ready < 0 then
        ready = 0
    elseif ready > 1 then
        ready = 1
    end

    draw_rect(4, 60, 40, 3, false)
    local fill_w = mfloor(38 * ready)
    if fill_w > 0 then
        draw_rect(5, 61, fill_w, 1, true)
    end

    -- Barra de vida do boss.
    for i = 1, enemy_count do
        if e_alive[i] and e_type[i] == ENEMY_BOSS then
            draw_rect(40, 10, 48, 4, false)
            local w = mfloor(46 * e_hp[i] / e_maxhp[i])
            if w < 0 then
                w = 0
            elseif w > 46 then
                w = 46
            end
            if w > 0 then
                draw_rect(41, 11, w, 2, true)
            end
            break
        end
    end

    show()
end

-- ---------------------------------------------------------------------------
-- Desenho: título, acampamento e game over
-- ---------------------------------------------------------------------------
local function draw_title()
    clear()
    draw_rect(2, 2, 124, 60, false)

    draw_text(31, 8, "BIT-DUNGEON")
    draw_rect(31, 17, 66, 1, true)
    draw_text(34, 22, "ROGUE-LITE")

    draw_text(43, 34, best_text)
    draw_text(43, 43, gold_full_text)
    draw_text(25, 52, "PRESS A/START")

    show()
end

local function draw_camp()
    clear()

    draw_text(2, 1, "CAMP")
    draw_text(48, 1, gold_text)
    draw_text(80, 1, best_text)
    draw_rect(0, 9, 128, 1, true)

    if camp_msg_timer > 0 then
        draw_text(camp_msg_x, 11, camp_msg)
    else
        draw_text(40, 11, "UPGRADES")
    end

    local sel_y = 21
    if camp_sel == 2 then
        sel_y = 33
    elseif camp_sel == 3 then
        sel_y = 45
    end
    draw_rect(3, sel_y - 1, 122, 9, false)

    if camp_sel == 1 then
        draw_text(6, 21, ">")
    elseif camp_sel == 2 then
        draw_text(6, 33, ">")
    else
        draw_text(6, 45, ">")
    end

    draw_text(16, 21, shop_text1)
    draw_text(16, 33, shop_text2)
    draw_text(16, 45, shop_text3)

    draw_text(1, 56, "A:BUY B:BACK START:GO")

    show()
end

local function draw_game_over()
    clear()
    draw_rect(2, 2, 124, 60, false)

    draw_text(37, 8, "GAME OVER")
    draw_text(40, 22, over_floor_text)
    draw_text(38, 33, over_gold_text)
    draw_text(40, 44, best_text)
    draw_text(4, 54, "A/START:CAMP B:TITLE")

    show()
end

-- ---------------------------------------------------------------------------
-- Inicializacao dividida em helpers para respeitar o limite de 60 upvalues
-- por funcao do Lua 5.1.
-- ---------------------------------------------------------------------------
local function init_persistent()
    -- Dados persistentes.
    gold       = mfloor(load_number("gold", 0))
    best_floor = mfloor(load_number("best_floor", 0))
    up_hp      = mfloor(load_number("up_hp", 0))
    up_dmg     = mfloor(load_number("up_dmg", 0))
    up_dash    = mfloor(load_number("up_dash", 0))

    if gold < 0 then gold = 0 end
    if best_floor < 0 then best_floor = 0 end
    if up_hp < 0 then up_hp = 0 elseif up_hp > UP_MAX then up_hp = UP_MAX end
    if up_dmg < 0 then up_dmg = 0 elseif up_dmg > UP_MAX then up_dmg = UP_MAX end
    if up_dash < 0 then up_dash = 0 elseif up_dash > UP_MAX then up_dash = UP_MAX end
end

local function init_alloc_arrays()
    -- Pre-alocacao dos inimigos.
    for i = 1, MAX_ENEMIES do
        e_type[i]  = 0
        e_alive[i] = false
        e_x[i]     = 0
        e_y[i]     = 0
        e_r[i]     = 0
        e_hp[i]    = 0
        e_maxhp[i] = 0
        e_timer[i] = 0
        e_anim[i]  = 0
        e_vx[i]    = 0
        e_vy[i]    = 0
        e_phase[i] = 0
        e_flash[i] = 0
    end

    -- Pre-alocacao dos projeteis.
    for i = 1, MAX_BULLETS do
        b_x[i]    = 0
        b_y[i]    = 0
        b_vx[i]   = 0
        b_vy[i]   = 0
        b_life[i] = 0
        b_r[i]    = 0
    end

    -- Pre-alocacao das particulas.
    for i = 1, MAX_PARTICLES do
        p_x[i]    = 0
        p_y[i]    = 0
        p_vx[i]   = 0
        p_vy[i]   = 0
        p_life[i] = 0
    end

    -- Pre-alocacao de obstaculos e baus.
    for i = 1, MAX_OBSTACLES do
        o_x[i] = 0
        o_y[i] = 0
        o_w[i] = 0
        o_h[i] = 0
    end
    for i = 1, MAX_CHESTS do
        c_x[i]    = 0
        c_y[i]    = 0
        c_open[i] = false
    end
    for i = 1, PILLAR_COUNT do
        pillar_used[i] = false
    end
end

local function init_reset_state()
    -- Estado inicial.
    state = "TITLE"
    floor_no = 0
    run_gold = 0
    p_next = 0
    enemy_count = 0
    alive_count = 0
    bullet_count = 0
    obs_count = 0
    chest_count = 0

    px = 64
    py = 54
    facing_x = 0
    facing_y = -1
    attack_cd = 0
    attack_anim = 0
    dash_cd = 0
    dash_timer = 0
    dash_trail_t = 0
    dash_dir_x = 1
    dash_dir_y = 0
    invuln_timer = 0

    shake_timer = 0
    shake_mag = 0
    shake_x = 0
    shake_y = 0

    portal_active = false
    portal_timer = 0

    camp_sel = 1
    camp_msg = ""
    camp_msg_x = 19
    camp_msg_timer = 0
    over_lock = 0
    over_floor_text = ""
    over_gold_text = ""
end

local function init_stats()
    max_hp = HP_BASE + up_hp
    hp = max_hp
    sword_dmg = 1 + up_dmg
    dash_cd_max = DASH_CD_BASE - up_dash * DASH_CD_STEP
    if dash_cd_max < DASH_CD_MIN then
        dash_cd_max = DASH_CD_MIN
    end
end

function init()
    init_persistent()
    init_alloc_arrays()
    init_reset_state()
    init_stats()

    refresh_texts()
    draw_title()
end

function update(dt)
    dt = dt or 0.016
    if dt < 0 then
        dt = 0
    end
    if dt > 0.1 then
        dt = 0.1
    end

    if camp_msg_timer > 0 then
        camp_msg_timer = camp_msg_timer - dt
        if camp_msg_timer < 0 then
            camp_msg_timer = 0
        end
    end

    if over_lock > 0 then
        over_lock = over_lock - dt
        if over_lock < 0 then
            over_lock = 0
        end
    end

    if state == "TITLE" then
        update_title()
    elseif state == "CAMP" then
        update_camp()
    elseif state == "DUNGEON" then
        update_dungeon(dt)
    else
        update_game_over()
    end

    -- Desenha sempre o estado atual (inclusive após uma transição).
    if state == "TITLE" then
        draw_title()
    elseif state == "CAMP" then
        draw_camp()
    elseif state == "DUNGEON" then
        draw_dungeon()
    else
        draw_game_over()
    end
end
