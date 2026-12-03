# lenswall

Espelha o vídeo de uma janela (Zen, Stremio…) num monitor vertical como lentes que seguem o conteúdo. KDE Plasma 6 / Wayland.
README.md explica o uso; `docs/armadilhas.md` guarda o que custou caro. O que o código não diz:

- `bin/` são os scripts instalados em `~/.local/bin` (nomes em português: `parede` é a CLI, `parede-captura` abre a captura
  e o visualizador, `parede-rosto` analisa, `parede-vigia` é o espelho `mpv` opcional). `share/replicas.qml` é o visualizador
  inteiro (layouts, lentes, editor, teclas). `kwin/parede/` põe a janela do visualizador em tela cheia no monitor em retrato.
- Testes: `~/.local/share/parede/env/bin/python -m unittest discover -s tests -v` (precisam de numpy e opencv; sem modelo,
  sem PipeWire). A lógica pura de `bin/parede-rosto` é importada pelos testes: mantenha o laço em `main()`.
- Mudou o QML ou o detector? `./install.sh` copia e recarrega o KWin; reinicie com `parede replicas parar && parede replicas`.
- Os comandos `parede replicas ...` escrevem `controle.json`, lido a cada 300 ms: espace os comandos (só o último vale).
- Nunca divida o fd do PipeWire entre processos (tela preta), nunca nomeie caminhos de usuário no código (o QML recebe tudo
  pelo `captura.json` ao lado dele) e não commite capturas com janelas suas ou vídeo de terceiros.

## Regra de design: a parede é previsível (vale para todo layout, perfil e modo)

Quem olha a parede é uma pessoa, e uma parede que se reorganiza o tempo todo confunde. Decisão do dono (dez/2026), acima de qualquer
ganho de "inteligência" do detector:

- **A estrutura é fixa.** Mesmas lentes, mesmas posições, mesma ordem. Nada de criar lente nova, trocar lugares ou mudar o número de
  lentes por causa do conteúdo. Cada cor/lente tem o seu lugar e o aprende-se de cabeça. Lente sem conteúdo continua visível e inteira: nada de escurecer (`dim`) nem desativar, decisão do dono.
- **Só o que é lento muda**, e muda por média de tempo (dezenas de segundos), nunca por quadro nem por corte de cena. Troca de
  tamanho/posição exige histerese: o desafiante precisa ficar à frente por uma margem E por vários segundos seguidos.
- **Cortes de cena não reiniciam nada** que o usuário já decorou (tamanhos, ordem, caixas). A escolha por "o que domina" olha o vídeo,
  não a cena.
- **Cenas inteiras**: lente mostra o quadro com a proporção do vídeo. Recorte/zoom só nas lentes que existem para isso (lupa, close),
  nunca para preencher a tela; a sobra de altura vira corte leve nas laterais, nunca esticado nem faixa vazia.
- **O monitor é preenchido** (sem faixas em branco): a estrutura já nasce somando a altura da tela.
- Ao mexer em qualquer layout, teste a regra: uma cena que muda a cada 5 s não pode mudar a parede. Há testes em `tests/test_analise.py`
  (classe `FamiliasFixas`) como modelo.

Pontos que AINDA violam a regra e devem ser migrados: espectro adaptativo (`C`: faixas e tamanhos seguem a cena e reiniciam a cada
corte; o detector ainda calcula o espectro todo quadro mesmo no mapa fixo), lentes que somem por `redundantes()`/texto sem texto, a troca
automática de perfil (`auto`) e o modo `cinema` (3 cortes em 30 s) que mudam o conjunto de lentes, `esquecer_plano()` reiniciando rosto,
câmera e bordas a cada corte, e a `proporcao` do vídeo (`videoAuto`, achada ~5 s depois do início) que muda a geometria dos layouts de perfil.
O layout `âncoras` já segue a regra: nada na estrutura depende do conteúdo.

## Espaço de cor, âncoras e medições (dez/2026)

- O filtro (`share/cor.frag`) tem dois espaços, escolhidos por `ok: true` no objeto do filtro (uniform `espaco`): **OKLCH** (matiz + croma, porta de
  croma 0,03–0,07, ajustada em dez/2026 depois de medir ~1,7 de 6 lentes cinza com 0,04–0,09) em `âncoras` e nos filtros "só vermelho/azul/verde/personalizado"; **HSV** (legado) em `tricromia`, `espectro` e no que sobrou.
  Migrar o resto é pendência. Motivo da troca: a saturação HSV dispara em pixel quase preto (27% do que o detector contava como "cor" era escuro)
  e trata pele pastel de forma irregular. Recompile o shader com `/usr/lib/qt6/bin/qsb --qt6 -o share/cor.frag.qsb share/cor.frag`.
- As famílias de cor de `âncoras` vivem em dois lugares que precisam bater: `FAMILIAS` em `bin/parede-rosto` e `famMatiz/famMeia` no QML (um teste confere
  só esses dois; a conta OKLCH também está no shader e em `matizOk`). O detector usa a mesma conta do shader (`peso_familia`): a área medida é a que
  aparece colorida.
- `âncoras` (tecla 8): 6 lentes IGUAIS (H/6 de altura, proporção exata do vídeo), uma por família, empilhadas na ordem padrão (azul, roxo, ciano, verde, vermelho, laranja, escolha do dono: frio em cima, quente e constante no ponto doce) ou na do usuário,
  cada uma com uma coluna ao lado (nome, %, barra, mapa 16×9 de onde a cor mora). Só os números e o mapa mudam (médias de 3 s). Já houve ranking de
  tamanho com média de 2 min e histerese; saiu porque o dono preferiu foco igual em todas as cores.
- Trocar cores de lugar: clique em duas cores (lente ou coluna) ou `parede replicas trocar <cor> <cor>`; a disposição fica salva em `lentes.json` (chave
  `ancoras`) até clique direito / `trocar soltar`.
- O visualizador grava `area.json` (a área do vídeo: a marcada com `V` ou a achada sem barras) em `$XDG_RUNTIME_DIR/parede` e o detector mede as cores só
  dentro dela, com uma folga de borda (`FAM_INSET`).
- `parede replicas medir <rótulo>|parar` grava o histograma de matiz (só números) em `~/.local/state/parede/matiz.jsonl`. Medido em ~10 min de 3 tipos de
  vídeo: 6 famílias separam melhor que 12 uniformes (5 de 12 vazias) e que 8 (3 de 8 vazias em cena de pele); foi o que decidiu manter 6.
- Cuidado ao reinstalar: `./install.sh --skip-deps` agora mantém o shebang do venv no `parede-rosto` (sem isso o detector morre calado, sem OpenCV).
