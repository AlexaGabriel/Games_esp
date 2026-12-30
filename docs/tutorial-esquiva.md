# Tutorial: jogo “Esquiva”

Objetivo: criar um cartucho completo e jogável em que um quadrado escapa de blocos que caem. A pontuação cresce com o tempo e a melhor pontuação é salva entre execuções.

Este tutorial usa tabelas para simplificar a leitura. Em jogos maiores, prefira vetores pré-alocados, como fazem `snake`, `neon-rush`, `bit-dungeon` e `gp-apex`.

## Passo 1 — Criar a estrutura

Crie a pasta `games/esquiva/` com dois arquivos:

```text
games/
└── esquiva/
    ├── game.json
    └── esquiva.lua
```

## Passo 2 — Descrever o cartucho

Em `game.json`:

```json
{
  "id": "esquiva",
  "name": "ESQUIVA",
  "version": "0.1.0",
  "author": "Seu Nome",
  "description": "Esquiva blocos que caem e pontue por tempo.",
  "entry": "games/esquiva/esquiva.lua",
  "controls": ["LEFT", "RIGHT", "A", "START"],
  "tags": ["arcade", "retro"]
}
```

Ajuste `author` e a descrição. O `entry` deve apontar para o arquivo Lua.

## Passo 3 — Escrever o jogo

Em `esquiva.lua`:

```lua
local W, H = 128, 64
local state = "PLAY"
local score, hi = 0, 0
local px, py = 64, H - 12
local obst_n = 0
local ox, oy, ow, oh = {}, {}, {}, {}
local spawn_t = 0

function init()
    hi = tonumber(load_data("hi", 0)) or 0
end

function update(dt)
    dt = dt or 0.016
    if dt < 0 then dt = 0 end
    if dt > 0.05 then dt = 0.05 end

    if state == "PLAY" then
        score = score + dt * 10

        if btn_pressed("LEFT") then px = px - 90 * dt end
        if btn_pressed("RIGHT") then px = px + 90 * dt end
        px = math.max(4, math.min(W - 8, px))

        spawn_t = spawn_t + dt
        if spawn_t > 0.7 and obst_n < 24 then
            spawn_t = 0
            obst_n = obst_n + 1
            ox[obst_n] = random(8, W - 24)
            oy[obst_n] = -8
            ow[obst_n] = 8
            oh[obst_n] = 8
        end

        for i = obst_n, 1, -1 do
            oy[i] = oy[i] + 70 * dt

            if oy[i] > H then
                obst_n = obst_n - 1
                ox[i], oy[i], ow[i], oh[i] =
                    ox[obst_n], oy[obst_n], ow[obst_n], oh[obst_n]
            elseif math.abs(ox[i] - px) < ow[i]
                and math.abs(oy[i] - py) < 8 then
                state = "OVER"
                if score > hi then
                    hi = math.floor(score)
                    save_data("hi", hi)
                end
                break
            end
        end
    end

    clear()

    if state == "PLAY" then
        draw_text(4, 4, "SCORE " .. math.floor(score))
        draw_text(4, 12, "HI " .. hi)
    else
        draw_text(24, 24, "GAME OVER")
        draw_text(24, 36, "SCORE " .. math.floor(score))
        draw_text(24, 48, "A/START RETRY")
        if btn_pressed("A") or btn_pressed("START") then
            state = "PLAY"
            score = 0
            obst_n = 0
        end
    end

    draw_rect(math.floor(px), math.floor(py), 8, 8, true)

    for i = 1, obst_n do
        draw_rect(math.floor(ox[i]), math.floor(oy[i]), ow[i], oh[i], true)
    end

    show()
end
```

## Passo 4 — Entender o código

- `W`, `H` e `py` definem a área e a posição vertical do jogador.
- `state` controla `PLAY` e `OVER`.
- `score` aumenta com `dt * 10`, ou seja, 10 pontos por segundo.
- `px` é movido por 90 px/s com LEFT/RIGHT e limitado aos limites da tela.
- `spawn_t` acumula tempo; a cada 0.7 s é criado um bloco, até um máximo de 24.
- Os blocos descem a 70 px/s. Quando saem pela base, o slot é reutilizado trocando o último elemento com a posição vazada.
- A colisão é uma aproximação de caixas: diferença horizontal menor que a largura do bloco e diferença vertical menor que 8 px.
- Ao colidir, a pontuação é comparada com a melhor pontuação salva e `save_data` grava o novo recorde.
- `clear()` limpa o frame, o desenho acontece e `show()` envia para a tela.
- A reinício é feita no estado `OVER` com A/START, zerando pontuação e obstáculos.

## Passo 5 — Testar

1. Carregue o cartucho e confirme que a tela aparece sem erros.
2. Meça a velocidade do deslocamento e ajuste `90 * dt` e `70 * dt`.
3. Ajuste a frequência de spawn (`0.7`) e o máximo (`24`).
4. Teste colisões nas bordas: o jogador não deve sair da tela.
5. Termine uma partida, reinicie e confirme que o `HI` permanece.
6. Teste com `dt` grande (por exemplo, simular uma pausa longa) para garantir que a limitação em 0.05 s evita saltos.
7. Verifique se os textos “SCORE”, “HI”, “GAME OVER” e “A/START RETRY” cabem na tela.

## Próximos passos

- Adicionar menu inicial e estados `MENU`/`PAUSED`.
- Criar diferentes tipos de obstáculo (mais rápido, larguíssimo, em linha).
- Adicionar power-up, vidas ou combos.
- Trocar tabelas por vetores pré-alocados quando o número de entidades crescer.
- Separar funções de desenho e lógica, mantendo `update` responsável por orquestrar.
