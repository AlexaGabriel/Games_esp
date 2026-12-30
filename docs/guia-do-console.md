# Guia do Microconsole ESP32

## 1. Visão geral

O micro-console usa um ESP32 com OLED monocromático de **128x64 pixels**. Os jogos são escritos em **Lua 5.1** e entregues como “cartuchos”: uma pasta contendo `game.json` e um arquivo `.lua`.

A tela é monocromática: não há cores, apenas pixels ligados e desligados. A API disponível nos cartuchos existentes é de primitivas gráficas — pixel, retângulo, círculo, linha e texto. Não há API de sprites, imagens ou som observada nos jogos.

### Características relevantes

- Resolução: 128x64 (8192 pixels).
- Fonte de texto monospacada: os jogos calculam centro com aproximadamente **6 px por caractere** e **8 px de altura**.
- Limite confortável de texto: cerca de **21 caracteres por linha** e **8 linhas**.
- Coordenações em pixels, com origem no canto superior esquerdo.
- O motor chama `init()` uma vez e `update(dt)` a cada frame, com `dt` em segundos.

## 2. Estrutura de um cartucho

```text
Jogos_ESP/
└── games/
    └── meu-jogo/
        ├── game.json
        └── meu-jogo.lua
```

Exemplo de `game.json` baseado nos cartuchos existentes:

```json
{
  "id": "meu-jogo",
  "name": "MEU JOGO",
  "version": "0.1.0",
  "author": "Seu Nome",
  "description": "Breve descrição do jogo.",
  "entry": "games/meu-jogo/meu-jogo.lua",
  "controls": ["LEFT", "RIGHT", "A", "START"],
  "tags": ["arcade", "retro"]
}
```

| Campo | Significado |
|---|---|
| `id` | identificador único do jogo |
| `name` | nome exibido |
| `version` | versão |
| `author` | autor |
| `description` | descrição/cartela |
| `entry` | caminho do Lua, relativo à raiz do projeto |
| `controls` | botões usados |
| `tags` | categorias |

O `entry` segue o padrão `games/<id>/<arquivo>.lua`. O `id` deve ser único e é recomendado que coincida com a pasta e o prefixo do arquivo Lua.

## 3. Ciclo de vida e loop principal

Todos os cartuchos usam dois pontos de entrada:

```lua
function init()
    -- chamado uma vez ao carregar
end

function update(dt)
    -- chamado a cada frame; dt em segundos
end
```

Padrão recomendado:

1. `init()`: carregar dados persistentes, pré-alocar vetores, definir o estado inicial e desenhar a tela inicial.
2. `update(dt)`: processar entrada, atualizar a lógica, desenhar tudo e chamar `show()`.
3. `clear()` no início de cada frame.
4. `show()` no final, para enviar o frame para o OLED.

Não há um callback separado de desenho nos exemplos: o desenho é feito dentro de `update()`. Segua esse padrão.

`dt` é a diferença de tempo em segundos. Os jogos existentes limitam `dt` para evitar saltos grandes após travamentos:

```lua
dt = dt or 0.016
if dt < 0 then dt = 0 end
if dt > 0.05 then dt = 0.05 end
```

Alguns jogos usam 0.1 s como limite. Use um valor conservador, como 0.05 s, salvo se a lógica depender de passos maiores.

Esqueleto mínimo:

```lua
local state = "MENU"

function init()
    -- carregar dados e preparar estado
    state = "MENU"
end

function update(dt)
    dt = dt or 0.016
    if dt < 0 then dt = 0 end
    if dt > 0.05 then dt = 0.05 end

    if state == "MENU" then
        if btn_just_pressed("A") or btn_just_pressed("START") then
            state = "PLAYING"
        end
    elseif state == "PLAYING" then
        -- lógica do jogo
    end

    clear()
    -- desenhar conforme o estado
    show()
end
```

## 4. API disponível

| Função | Uso |
|---|---|
| `clear()` | limpa o framebuffer |
| `show()` | envia o frame para a tela |
| `draw_pixel(x, y)` | desenha 1 pixel |
| `draw_rect(x, y, w, h, filled)` | retângulo; `filled` é booleano |
| `draw_circle(x, y, r, filled)` | círculo; `filled` é booleano |
| `draw_line(x1, y1, x2, y2)` | linha |
| `draw_text(x, y, text)` | texto monospacado, alinhado pelo canto superior esquerdo |
| `btn_pressed(btn)` | `true` enquanto o botão está segurado |
| `btn_just_pressed(btn)` | `true` apenas no frame em que o botão foi pressionado |
| `save_data(key, value)` | grava um valor persistente |
| `load_data(key, default)` | lê um valor persistente |
| `random(a, b)` | inteiro aleatório entre `a` e `b` |

Botões: `UP`, `DOWN`, `LEFT`, `RIGHT`, `A`, `B`, `START`.

Observações:

- `draw_text` usa fonte monospacada. Para centralizar, uma aproximação é `math.floor((128 - #texto * 6) / 2)`.
- `load_data` pode retornar número ou string dependendo do dado gravado. Valide e converta com `tonumber`.
- `random` é usado nos jogos como inteiro inclusivo, por exemplo `random(1, free)` e `random(0, 628)`.
- Não há, nos exemplos, função para carregar imagens ou tabelas de sprites; desenhe com as primitivas.

## 5. Controles e estados

Um padrão comum é uma máquina de estados:

```lua
local state = "MENU" -- MENU, PLAYING, PAUSED, GAMEOVER
```

Em `update`:

```lua
if state == "MENU" then
    if btn_just_pressed("A") or btn_just_pressed("START") then
        reset_game()
    end
elseif state == "PLAYING" then
    -- lógica
elseif state == "GAMEOVER" then
    if btn_just_pressed("A") or btn_just_pressed("START") then
        reset_game()
    end
end
```

Use `btn_pressed` para movimento contínuo e `btn_just_pressed` para ações pontuais (pular, atacar, comprar, iniciar). Isso evita repetir a ação enquanto o botão está segurado.

Estados comuns:

- `MENU` / `TITLE`: tela inicial e instruções.
- `PLAYING`: loop principal.
- `PAUSED`: congelar lógica e manter desenho.
- `GAMEOVER` / `FINISH`: resultado e opção de reiniciar ou voltar ao menu.

Ao pausar, interrompa a atualização da lógica, mas continue desenhando a tela pausada.

## 6. Persistência

Dados entre execuções:

```lua
-- init
local hi = tonumber(load_data("high_score", 0)) or 0

-- quando muda
if score > hi then
    hi = score
    save_data("high_score", hi)
end
```

Boas práticas:

- Salve apenas quando o valor muda, não a cada frame.
- Valide o valor carregado: número não negativo e limite máximo.
- Use chaves claras e consistentes (`high_score`, `best_lap_ms`, `gold`, `up_hp`, etc.).
- Se o dado puder ser string, trate com `tonumber`.
- Guarde o estado que precisa sobreviver a desligamentos; não persista estado efêmero de frame.

## 7. Boas práticas e limites

- **Pré-aloque vetores** de entidades em `init()` e use contadores (`n`, `count`). Os jogos existentes não criam tabelas durante `update()`.
- **Limite entidades**: defina máximos fixos (inimigos, balas, partículas) e reutilize slots.
- **Evite alocações e concatenações por frame** quando possível; cacheie textos de HUD.
- **Use coordenadas inteiras** quando a binding exigir inteiros; o `bit-dungeon` comenta isso explicitamente.
- **Cuidado com limites do Lua 5.1**: o `bit-dungeon` comenta o limite de 60 upvalues por função e divide o `init()` em auxiliares.
- **Redesenho completo** é o padrão dos jogos existentes: `clear()`, desenhar, `show()`. Se a performance ficar baixa, estude atualizações parciais.
- **Aproveite o HUD**: reserve faixas superiores para score, vida, fase e menu.
- **Teste pausas, reinícios e dados salvos**. Verifique comportamento com `dt` grande.
- **Texto**: respeite os ~21x8 caracteres; evite textos que tocam as bordas.
- **Colisões**: use caixas ou círculos simples; em tela pequena, margens generosas evitam “fumaça” visual.
- **Coordenadas fracionárias**: use `math.floor` ao desenhar quando necessário, especialmente para entidades em movimento contínuo.

## 8. Checklist final

- [ ] `game.json` válido, com `entry` correto.
- [ ] `init()` e `update(dt)` definidos.
- [ ] `clear()` no início e `show()` no fim de cada frame.
- [ ] Estados implementados: menu, jogo, pausa (se houver) e game over.
- [ ] Entradas com `btn_pressed`/`btn_just_pressed` usadas corretamente.
- [ ] Nenhuma tabela nova dentro do loop crítico (ideal).
- [ ] Limites de entidades e timers.
- [ ] Dados persistentes carregados e validados.
- [ ] Textos cabem em 128x64.
- [ ] Teste com `dt` normal, grande e zero.
- [ ] Teste reinício, pausa e troca de estado.
