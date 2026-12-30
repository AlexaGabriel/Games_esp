# Bit-Dungeon

## Ficha técnica

- Tela: 128x64 monocromática.
- Sala: x 0–127, y 11–59 (largura 128, altura 49).
- Jogador: raio 3, velocidade 64 px/s.
- Dash: 230 px/s por 0.14 s; recarga inicial 1.10 s, reduzida 0.12 s por nível, mínimo 0.45 s.
- Ataque: arco frontal, cooldown 0.24 s, animação de 0.12 s.
- Invencibilidade: 0.9 s (o dash também garante invencibilidade durante a animação).
- Vida base: 3; máximo 8 com upgrades (3 + até 5 níveis).
- Espada inicial: 1; aumenta com o upgrade.
- Progressão: andares, ouro, upgrades permanentes e melhor andar.
- Boss: a cada 5 andares.

## Fluxo

`TITLE` → `CAMP` → `DUNGEON` → `GAME_OVER` → `CAMP` ou `TITLE`.

## Controles

| Contexto | Entrada | Ação |
|---|---|---|
| Dungeon | setas | move |
| Dungeon | A | ataca com a espada |
| Dungeon | B | dash na direção do movimento/última direção |
| Camp | UP / DOWN | seleciona HP+, SWORD ou DASH |
| Camp | A | compra o upgrade selecionado |
| Camp | B | volta ao título |
| Camp | START | começa a run |
| Game over | A / START | vai ao acampamento |
| Game over | B | volta ao título |

## Laço de jogo

1. `init()` carrega `gold`, `best_floor` e os níveis de upgrade; valida valores; pré-aloca inimigos, projéteis, partículas, obstáculos e baús; desenha o título.
2. A/START no título abre o acampamento.
3. No acampamento, o jogador compra upgrades com o ouro acumulado. Cada upgrade tem até 5 níveis e custo crescente.
4. START começa a run: vida e espada são recalculadas a partir dos upgrades, o andar 1 é gerado e o estado muda para `DUNGEON`.
5. Cada andar tem:
   - 2 + floor(andar)/2 pilares de 8x8, no máximo 4, posicionados entre 10 pontos candidatos;
   - 1 ou 2 baús;
   - inimigos: 2 + floor(andar)/2 (máx. 6), exceto boss em andares múltiplos de 5.
6. Slimes perseguem e pulam; arqueros mantêm distância e disparam projéteis; o boss tem fases de aproximação, carregamento, investida e recuperação.
7. O ataque acerta inimigos em semicírculo frontal; inimigos mortos dropam ouro.
8. Baús abrem por contato e dão ouro.
9. Com a sala limpa, um portal abre no centro após 0.45 s. Ao tocá-lo, o jogador sobe 1 de vida (se não estiver no máximo), desce um andar e atualiza o melhor andar.
10. Com 0 HP, entra em `GAME_OVER`, salva o ouro total e o melhor andar.
11. No game over, A/START volta ao acampamento e B ao título.

### Inimigos e recompensas

| Inimigo | Comportamento | Vida | Recompensa |
|---|---|---|---|
| Slime | persegue e salta | 2 + floor(andar/4) | 1–2 |
| Arqueiro | mantém distância e atira | 2 + floor(andar/3) | 2–3 |
| Boss | aproximação, carregamento, investida | 8 + andar*2 + floor(andar/5)*2 | 8 + andar + 0–2 |

### Upgrades

| Upgrade | Custo | Efeito |
|---|---|---|
| HP+ | 8 + 6*atual | +1 vida máxima |
| SWORD | 10 + 8*atual | +1 dano |
| DASH | 9 + 7*atual | −0.12 s de recarga de dash |

Todos têm máximo de 5 níveis.

## Recriações das telas

### Acampamento

```text
┌────────────────────────────────┐
│CAMP              G 120   BEST 7│
│────────────────────────────────│
│          UPGRADES              │
│   > HP+  Lv 2  C 20            │
│     SWORD Lv 1  C 18           │
│       DASH  Lv 0  C 9          │
│                                │
│                                │
│ A:BUY B:BACK START:GO          │
└────────────────────────────────┘
```

### Dungeon

```text
┌────────────────────────────────┐
│HP ██ ██ ██   F3   G 145        │
│────────────────────────────────│
│    ████                        │
│                  ◇             │
│        ▲                ▓      │
│                          ▓     │
│             ( )    ●           │
│            <>                  │
│        ▓███                    │
│                                │
│                                │
│                                │
│                                │
│                                │
│  [========]                    │
└────────────────────────────────┘
```

Legenda: `<>` jogador, `◇` baú, `▲` slime, `●` projétil, `▓` pilar, `( )` portal, `[====]` barra de recarga do dash. O HUD mostra HP, andar e ouro; um boss adicionalmente mostra uma barra de vida no topo.

### Game over

```text
┌────────────────────────────────┐
│          GAME OVER             │
│          FLOOR 7               │
│          GOLD +120             │
│          BEST 7                │
│  A/START:CAMP B:TITLE          │
└────────────────────────────────┘
```

## Customização

- Constantes de combate: `HP_BASE`, `UP_MAX`, `PLAYER_SPEED`, `DASH_SPEED`, `DASH_DURATION`, `DASH_CD_BASE`, `DASH_CD_STEP`, `ATTACK_CD`, `INVULN_TIME`.
- Custos e rótulos em `hp_cost()`, `dmg_cost()`, `dash_cost()` e `format_upgrade()`.
- Geração de andares em `start_floor()` (pilares, baús, quantidade e composição de inimigos).
- IA e vidas em `update_slime()`, `update_archer()`, `update_boss()` e `spawn_enemy()`.
- Recompensas em `kill_enemy()` e no baú (`4 + floor*2 + random(0, 2)`).
- Tamanho da sala e posições dos pilares em `ROOM_L/R/T/B` e `PILLAR_CX/CY`.
