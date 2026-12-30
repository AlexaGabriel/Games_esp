-- Snake para o micro-console ESP32 (OLED 128x64)
-- API esperada: clear, draw_rect, draw_text, show, btn_pressed,
-- save_data, load_data e random.

-- ---------------------------------------------------------------------------
-- Configuração do tabuleiro
-- ---------------------------------------------------------------------------
local CELL       = 4
local GRID_W     = 32          -- 128 / 4
local GRID_H     = 16          -- 64 / 4
local HUD_H      = 8           -- faixa superior em pixels
local HUD_ROWS   = 2           -- 8 / 4: duas linhas reservadas ao HUD
local MAX_CELLS  = GRID_W * (GRID_H - HUD_ROWS)

-- Ritmo do jogo (segundos por passo)
local BASE_INTERVAL = 0.18
local MIN_INTERVAL  = 0.07
local SPEED_STEP    = 0.004

-- ---------------------------------------------------------------------------
-- Estado persistente do cartucho
-- ---------------------------------------------------------------------------
local state        = "MENU"    -- MENU | PLAYING | GAMEOVER
local high_score   = 0
local score        = 0
local score_text   = "SCORE 0"
local hi_text      = "HI 0"
local win          = false

-- Cobra e fruta
local snake_x      = {}
local snake_y      = {}
local snake_len    = 0
local fruit_x      = -1
local fruit_y      = -1

-- Direção atual e direção pedida pelo jogador
local dir_x        = 1
local dir_y        = 0
local pending_dx   = 1
local pending_dy   = 0

-- Controle de tempo
local move_timer   = 0
local move_interval = BASE_INTERVAL

local max = math.max

-- ---------------------------------------------------------------------------
-- Utilidades
-- ---------------------------------------------------------------------------
local function refresh_hud()
    score_text = "SCORE " .. score
    hi_text    = "HI " .. high_score
end

local function is_snake(x, y)
    for i = 1, snake_len do
        if snake_x[i] == x and snake_y[i] == y then
            return true
        end
    end
    return false
end

-- Sorteia uma célula livre sem criar tabelas temporárias.
local function spawn_fruit()
    local free = 0

    for y = HUD_ROWS, GRID_H - 1 do
        for x = 0, GRID_W - 1 do
            if not is_snake(x, y) then
                free = free + 1
            end
        end
    end

    if free == 0 then
        fruit_x = -1
        fruit_y = -1
        return
    end

    local pick = random(1, free)
    if pick < 1 then pick = 1 elseif pick > free then pick = free end

    local seen = 0
    for y = HUD_ROWS, GRID_H - 1 do
        for x = 0, GRID_W - 1 do
            if not is_snake(x, y) then
                seen = seen + 1
                if seen == pick then
                    fruit_x = x
                    fruit_y = y
                    return
                end
            end
        end
    end
end

local function update_high_score()
    if score > high_score then
        high_score = score
        save_data("high_score", high_score)
        refresh_hud()
    end
end

local function end_game()
    state = "GAMEOVER"
    update_high_score()
    refresh_hud()
end

-- ---------------------------------------------------------------------------
-- Início de partida
-- ---------------------------------------------------------------------------
local function reset_game()
    score       = 0
    win         = false
    move_timer  = 0
    move_interval = BASE_INTERVAL

    dir_x, dir_y = 1, 0
    pending_dx, pending_dy = 1, 0

    snake_len = 3
    snake_x[1], snake_y[1] = 16, 9
    snake_x[2], snake_y[2] = 15, 9
    snake_x[3], snake_y[3] = 14, 9

    fruit_x, fruit_y = -1, -1
    refresh_hud()
    spawn_fruit()

    state = "PLAYING"
end

-- ---------------------------------------------------------------------------
-- Lógica de um passo da cobra
-- ---------------------------------------------------------------------------
local function step_snake()
    -- A direção só é aplicada no passo, evitando curvas de 180 graus.
    dir_x, dir_y = pending_dx, pending_dy

    local nx = snake_x[1] + dir_x
    local ny = snake_y[1] + dir_y

    -- Colisão com as bordas (as duas primeiras linhas são do HUD).
    if nx < 0 or nx >= GRID_W or ny < HUD_ROWS or ny >= GRID_H then
        end_game()
        return
    end

    local eating = (nx == fruit_x and ny == fruit_y)

    -- Se não estiver comendo, a cauda atual será liberada neste passo.
    local check_len = eating and snake_len or (snake_len - 1)
    for i = 1, check_len do
        if snake_x[i] == nx and snake_y[i] == ny then
            end_game()
            return
        end
    end

    local new_len = eating and (snake_len + 1) or snake_len

    -- Desloca o corpo para a direita nos índices, mantendo o índice 1 como cabeça.
    for i = new_len, 2, -1 do
        snake_x[i] = snake_x[i - 1]
        snake_y[i] = snake_y[i - 1]
    end

    snake_x[1] = nx
    snake_y[1] = ny
    snake_len  = new_len

    if eating then
        score = score + 1
        move_interval = max(MIN_INTERVAL, BASE_INTERVAL - score * SPEED_STEP)
        refresh_hud()

        if snake_len >= MAX_CELLS then
            win = true
            end_game()
            return
        end

        spawn_fruit()
        if fruit_x < 0 then
            win = true
            end_game()
        end
    end
end

-- ---------------------------------------------------------------------------
-- Desenho
-- ---------------------------------------------------------------------------
local function draw_hud()
    draw_text(2, 0, score_text)
    draw_text(80, 0, hi_text)
    draw_rect(0, HUD_H - 1, 128, 1, true)
end

local function draw_playing()
    clear()
    draw_hud()

    for i = 1, snake_len do
        draw_rect(snake_x[i] * CELL, snake_y[i] * CELL, CELL, CELL, true)
    end

    if fruit_x >= 0 then
        draw_rect(fruit_x * CELL + 1, fruit_y * CELL + 1, 2, 2, true)
    end

    show()
end

local function draw_menu()
    clear()
    draw_text(40, 4, "SNAKE")
    draw_text(48, 22, hi_text)
    draw_text(16, 40, "PRESS A/START")

    -- Pequena cobra decorativa.
    for i = 0, 5 do
        draw_rect(28 + i * CELL, 54, CELL, CELL, true)
    end

    show()
end

local function draw_game_over()
    clear()
    draw_text(32, 6, win and "YOU WIN!" or "GAME OVER")
    draw_text(40, 24, score_text)
    draw_text(48, 36, hi_text)
    draw_text(16, 52, "A/START RETRY")
    show()
end

-- ---------------------------------------------------------------------------
-- API do cartucho
-- ---------------------------------------------------------------------------
function init()
    high_score = tonumber(load_data("high_score", 0)) or 0
    score = 0
    win = false
    state = "MENU"
    move_timer = 0
    move_interval = BASE_INTERVAL
    fruit_x, fruit_y = -1, -1

    -- Pré-aloca os vetores da cobra uma única vez.
    for i = 1, MAX_CELLS do
        snake_x[i] = 0
        snake_y[i] = 0
    end

    refresh_hud()
    draw_menu()
end

function update(dt)
    dt = dt or 0.016
    if dt < 0 then dt = 0 end
    if dt > 0.1 then dt = 0.1 end

    if state == "MENU" then
        if btn_pressed("A") or btn_pressed("START") then
            reset_game()
        else
            draw_menu()
        end

    elseif state == "PLAYING" then
        if btn_pressed("UP") then
            if dir_y ~= 1 then pending_dx, pending_dy = 0, -1 end
        elseif btn_pressed("DOWN") then
            if dir_y ~= -1 then pending_dx, pending_dy = 0, 1 end
        elseif btn_pressed("LEFT") then
            if dir_x ~= 1 then pending_dx, pending_dy = -1, 0 end
        elseif btn_pressed("RIGHT") then
            if dir_x ~= -1 then pending_dx, pending_dy = 1, 0 end
        end

        move_timer = move_timer + dt

        while move_timer >= move_interval and state == "PLAYING" do
            move_timer = move_timer - move_interval
            step_snake()
        end

        if state == "PLAYING" then
            draw_playing()
        else
            draw_game_over()
        end

    elseif state == "GAMEOVER" then
        if btn_pressed("A") or btn_pressed("START") then
            reset_game()
        else
            draw_game_over()
        end
    end
end
