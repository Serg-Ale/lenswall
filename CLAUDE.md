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
