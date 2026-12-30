# Documentação do Microconsole ESP32

Guia para criar jogos para o micro-console ESP32 com OLED monocromático de 128x64 e motor Lua 5.1.

## Conteúdo

- [Guia do console](guia-do-console.md) — API, ciclo de jogo, `game.json`, persistência e boas práticas.
- [Tutorial: Esquiva](tutorial-esquiva.md) — jogo completo didático, do esqueleto ao teste.
- [Snake](jogos/snake.md)
- [Neon Rush](jogos/neon-rush.md)
- [Bit-Dungeon](jogos/bit-dungeon.md)
- [GP Apex F1](jogos/gp-apex.md)

## Estrutura dos documentos

```text
docs/
├── README.md
├── guia-do-console.md
├── tutorial-esquiva.md
└── jogos/
    ├── snake.md
    ├── neon-rush.md
    ├── bit-dungeon.md
    └── gp-apex.md
```

Cada documento de jogo contém ficha técnica, controles, estados, laço de jogo, recriações ASCII das telas e pontos de customização.

> As recriações ASCII são esquemas construídos a partir dos códigos dos jogos. Não são capturas de um build runtime; o projeto atual não contém o motor executável para gerar imagens reais.
