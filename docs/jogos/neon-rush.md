# Neon Rush

## Ficha técnica

- Tela: 128x64 monocromática.
- Runner de gravidade: a nave fica em x=22 e alterna entre a pista de cima (y≈16) e a de baixo (y≈58).
- Velocidade: base 82 px/s, máxima 190 px/s; aumenta com a distância.
- Vida: 3 corações.
- PHASE: 0.45 s de duração, 2.4 s de recarga; orbs reduzem a recarga em 0.35 s.
- Orbs: valem 10 pontos multiplicados pelo combo (máximo 9); o combo dura 4 s.
- Setores: a cada 250 unidades de distância.
- Pontuação: acompanha a distância percorrida.

## Controles

| Entrada | Ação |
|---|---|
| A | alterna a gravidade |
| UP | vai para a pista de cima |
| DOWN | vai para a pista de baixo |
| B | ativa o PHASE |
| START | pausa/continua |

## Estados

- `TITLE`: título, recorde, demonstração e instruções.
- `PLAYING`: runner, obstáculos, orbs, partículas e HUD.
- `PAUSED`: overlay de pausa.
- `GAMEOVER`: resultado, recorde e opção de reiniciar.

## Laço de jogo

1. `init()` carrega `high_score` e inicializa arrays pré-alocados de obstáculos, orbs, partículas e estrelas.
2. A/START ou START começa a partida.
3. O mundo rola para a esquerda com a velocidade atual. A velocidade cresce com a distância até o máximo.
4. A gravidade e a velocidade vertical da nave são atualizados a cada frame; a nave fica presa nas faixas de cima ou baixo.
5. Obstáculos são paredes sólidas e minas flutuantes. Orbs aparecem em faixas seguras.
6. Colisão com obstáculo reduz 1 HP, zera o combo e aplica 1.4 s de invencibilidade. Com 0 HP, termina a partida.
7. PHASE anula colisões por 0.45 s e desenha um aura.
8. Ao pegar um orb, o score sobe, o combo aumenta (máximo 9) e a recarga do PHASE diminui.
9. O combo cai para 1 após 4 s sem orbs.
10. O recorde é salvo ao finalizar se a pontuação for maior.
11. START pausa; START novamente retoma.

A tela inclui estrelas em parallax, trilhos, partículas, explosão na morte, tremor de tela e banner de setor.

## Recriações das telas

### Título

```text
┌────────────────────────────────┐
│                                │
│          NEON RUSH             │
│       GRAVITY RUNNER           │
│          HI 00000              │
│    <>                          │
│      A:FLIP B:PHASE            │
│      PRESS A / START           │
│                                │
└────────────────────────────────┘
```

### Jogando

```text
┌────────────────────────────────┐
│SCORE 00123   x4  ♥♥♥      B    │
│  ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓   │
│                                │
│              ██                │
│              ██   ◆   ◆        │
│              ██   ◆   ◆        │
│                                │
│                                │
│        <>▓▓                    │
│                                │
│                                │
│                                │
│                                │
│  ▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓▓   │
└────────────────────────────────┘
```

Legenda: `<>` nave, `◆` orb, `▓` parede/trilho, `♥` coração. O HUD traz score, combo, corações, indicador `B` e a barra de recarga do PHASE no canto superior direito.

### Pausa / fim de jogo

```text
┌────────────────────────────────┐
│                                │
│           PAUSED               │
│       START: RESUME            │
│      A:FLIP B:PHASE            │
│                                │
│                                │
│                                │
│                                │
│                                │
│                                │
└────────────────────────────────┘
```

No game over, a tela mostra `GAME OVER`, a pontuação, o recorde e, se aplicável, `NEW RECORD!`.

## Customização

- `GRAV_ACCEL`, `MAX_FALL`: física da gravidade.
- `BASE_SPEED`, `MAX_SPEED`, `SPEED_GAIN`, `DIST_SCALE`: velocidade e pontuação.
- `PHASE_TIME`, `PHASE_CD`, `PHASE_ORB_CD`: PHASE.
- `MAX_HP`, `ORB_VALUE`, `COMBO_TIME`, `MAX_COMBO`: vida, orbs e combo.
- `SECTOR_LEN`: frequência dos banners de setor.
- `spawn_pattern()`: probabilidades e formatos dos obstáculos por nível de dificuldade.
- Posição da nave (`PLAYER_X`), faixas (`LANE_CEIL`, `LANE_FLOOR`) e limites do teto/chão.
