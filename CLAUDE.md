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
  lentes por causa do conteúdo. Cada cor/lente tem o seu lugar e o aprende-se de cabeça. Lente sem conteúdo escurece (`dim`), não some.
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
câmera e bordas a cada corte, e a `proporcao` do vídeo (`videoAuto`, achada ~5 s depois do início) que muda a estrutura. Limites conhecidos
de `âncoras`: a média de famílias (`E["fam"]`) não reinicia na troca de vídeo, então o novo vídeo leva alguns minutos para assumir os
tamanhos; com vídeo 4:3 ou vertical a estrutura perde linhas (a de cima primeiro, com a referência) em vez de encolher.
- `âncoras` aceita disposição manual: clique em duas cores (ou `parede replicas trocar <cor> <cor>`) fixa a ordem das 6 famílias na tela (salva em
  `lentes.json`, chave `ancoras`); o automático só volta com clique direito / `trocar soltar`. Na ordem manual a posição dentro da linha é a do usuário.
