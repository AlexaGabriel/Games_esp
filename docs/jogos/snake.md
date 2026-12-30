# Snake

## Ficha técnica

- Tela: 128x64 monocromática.
- Grade: 32x16 células de 4 px.
- HUD: 8 px de altura (duas linhas de grade).
- Área útil: 32x14 = 448 células.
- Velocidade: 0.18 s por passo inicial; mínimo de 0.07 s; acelera 0.004 s a cada fruta.
- Cobra inicial: 3 segmentos.
- Pontuação: +1 por fruta.
- Vitória: preencher as 448 células.

## Controles

| Entrada | Ação |
|---|---|
| UP / DOWN / LEFT / RIGHT | muda a direção (sem curva de 180°) |
| A / START | inicia a partida e reinicia após game over |

## Estados

- `MENU`: tela inicial, recorde e instrução.
- `PLAYING`: movimento por passos, colisões, fruta e pontuação.
- `GAMEOVER`: resultado, recorde e opção de reiniciar.

## Laço de jogo

1. `init()` carrega `high_score`, zera a partida e desenha o menu.
2. A/START chama `reset_game()`: cobra de 3 segmentos na linha central, fruta sorteada, velocidade inicial.
3. Em `PLAYING`, as setas definem uma direção pendente. A direção só é aplicada no passo, evitando voltas de 180°.
4. Um temporizador acumula `dt` e chama `step_snake()` a cada intervalo.
5. O passo calcula a nova cabeça. Borda ou colisão com o corpo encerra a partida.
6. Se a cabeça chega à fruta, a cobra cresce, o score sobe, a velocidade aumenta e uma nova fruta é sorteada.
7. Ao ultrapassar o recorde, `high_score` é salvo com `save_data`.
8. Em `GAMEOVER`, A/START reinicia.

## Recriações das telas

### Menu

```text
┌────────────────────────────────┐
│                                │
│              SNAKE             │
│                                │
│              HI 0              │
│                                │
│          PRESS A/START         │
│   ██████                       │
│                                │
└────────────────────────────────┘
```

### Jogando

```text
┌────────────────────────────────┐
│SCORE 00000        HI 00000     │
│────────────────────────────────│
│                                │
│                                │
│                                │
│                                │
│                                │
│                                │
│                                │
│               ████████ •       │
│                                │
│                                │
│                                │
│                                │
│                                │
└────────────────────────────────┘
```

`•` representa a fruta. As células da cobra têm 4x4 px.

### Game over

```text
┌────────────────────────────────┐
│                                │
│          GAME OVER             │
│                                │
│                                │
│          SCORE 000123          │
│          HI 000456             │
│                                │
│                                │
│          A/START RETRY         │
│                                │
└────────────────────────────────┘
```

Se a cobra preencher a tabela, a mensagem muda para `YOU WIN!`.

## Customização

- `BASE_INTERVAL`, `MIN_INTERVAL` e `SPEED_STEP`: ritmo e aceleração.
- Tamanho inicial da cobra e posição inicial em `reset_game()`.
- Valor da pontuação por fruta: hoje `score = score + 1`.
- Posição do HUD (`draw_text(2, 0, ...)`, `draw_text(80, 0, ...)`) e da linha divisória (`draw_rect(0, HUD_H - 1, 128, 1, true)`).
- Cores não existem; a tela é monocromática. Use formas, posições e animações para diferenciar elementos.
