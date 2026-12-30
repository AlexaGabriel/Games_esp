# GP Apex F1

## Ficha técnica

- Tela: 128x64 monocromática, com estética de pista/rodovia.
- Volta: 1350 m; 3 voltas; 5 rivais (6 carros no total).
- Velocidade máxima: 290 km/h.
- Largada: 5 luzes, cada uma a 0.55 s; pausa aleatória de 0.6–1.2 s; depois `GO!` por 0.9 s.
- DRS: 3 s, +16 km/h de velocidade máxima, aceleração 1.12x, recarga 0.9 s. Só em reta, acima de 100 km/h, com rival a menos de 34 m.
- Melhor volta da corrida é salva em `best_lap_ms`.
- Posição final e tempo total exibidos na tela de chegada.

## Controles

| Entrada | Ação |
|---|---|
| A | acelera |
| DOWN | freia |
| LEFT / RIGHT | esterça |
| B | ativa DRS (quando disponível) |
| START | pausa/continua |

## Estados

- `TITLE`: título, melhor volta, carro e instruções.
- `GRID`: luzes de largada.
- `RACE`: corrida.
- `PAUSED`: overlay de pausa.
- `FINISH`: resultado final.

## Laço de jogo

1. `init()` carrega `best_lap_ms` e desenha o título.
2. A/START no título inicia a largada.
3. Em `GRID`, as luzes acendem uma a cada 0.55 s; após a última, há uma pausa aleatória. A partida começa com 50 km/h se A estiver segurado, senão 10 km/h.
4. Em `RACE`, a física atualiza velocidade, lateral/esterço, força centrífuga, off-road e colisões com rivais.
5. O DRS só fica disponível em reta, com velocidade suficiente e rival à frente; acioná-lo aumenta o limite de velocidade e a aceleração.
6. Cada volta é cronometrada; a melhor volta da corrida é atualizada e, se for a melhor histórica, salva em `best_lap_ms`.
7. Ao completar 3 voltas, o estado vai para `FINISH`; a posição é calculada por distância.
8. START pausa; START novamente retoma.
9. No fim, A/START recomeça e B volta ao título.

A IA dos rivais reduz a velocidade em curvas e mantém posições na grid. Colisões empurram o jogador, reduzem velocidade e causam tremor. Ultrapassar a muro/barreira gera perda de velocidade e retorno ao limite.

## Recriações das telas

### Título

```text
┌────────────────────────────────┐
│▩▩                        ▩▩    │
│          GP APEX               │
│      MELHOR 1:23.4             │
│          [F1]                  │
│      A:ACEL B:DRS              │
│   DOWN:FREIO SETAS:DIR         │
│      START:CORRER              │
└────────────────────────────────┘
```

### Largada

```text
┌────────────────────────────────┐
│         LARGADA F1             │
│                                │
│     ●     ●     ●     ●   ●    │
│                                │
│       LUZES ACENDENDO          │
│                                │
│        A: ACELERAR             │
└────────────────────────────────┘
```

A mensagem muda para `PREPARE-SE` quando as cinco luzes já acenderam.

### Corrida

```text
┌────────────────────────────────┐
│P1 L2 195 1:23.4        DRS>    │
│                                │
│        ░░░░░░░░░░░░░░░░        │
│      ░░░░░░░░░░░░░░░░░░░░      │
│    ░░░░░░░░░░░░░░░░░░░░░░░░    │
│   ░░░░░░░░░░░░░░░░░░░░░░░░░░   │
│    ░░░░░░░░░░░░░░░░░░░░░░░░    │
│      ░░░░░░░░░░░░░░░░░░░░      │
│        ░░░░░░░░░░░░░░░░        │
│         ░░[F1]░░░░░░░░         │
│        ░░░░░░░░░░░░░░░░        │
│      ░░░░░░░░░░░░░░░░░░░░      │
│    ░░░░░░░░░░░░░░░░░░░░░░░░    │
│  ░░░░░░░░░░░░░░░░░░░░░░░░░░░░  │
└────────────────────────────────┘
```

O HUD mostra posição, volta, velocidade arredondada e tempo da volta. `DRS>` indica DRS ativo; `DRS` piscando indica disponível; `GO!` aparece após a largada.

### Chegada

```text
┌────────────────────────────────┐
│        VITORIA! P1             │
│        POSICAO P1/6            │
│        TEMPO 3:45.2            │
│        MELHOR VOLTA 1:12.8     │
│        NOVO RECORDE!           │
│      A:CORRER B:MENU           │
└────────────────────────────────┘
```

Para 2º/3º lugar, o título muda para `PODIO P2` / `PODIO P3`; caso contrário, `RACE FINAL`.

## Customização

- Tabela `C`: largura da pista, comprimento de volta, número de voltas, velocidade, aceleração, freio, esterço, centrífuga, DRS, contato e parâmetros da IA.
- Formato da pista em `center_m()` e `track_turn()`.
- Grid e rivais em `reset_cars()` (quantidade e posições).
- Largada e `GO!` em `update_grid()` e `update_race()`.
- Posição e tempo em `compute_pos()`, `finish_race()` e `draw_finish()`.
- Persistência: `best_lap_ms` em `init()` e `update_race()`.
