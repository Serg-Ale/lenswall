# Armadilhas (cada uma custou um teste)

**Captura e PipeWire**
- **Nunca divida o descritor de arquivo do PipeWire entre processos.** Um segundo consumidor na mesma conexão corrompe o
  protocolo e o visualizador fica preto (`ready` falso, nó consumidor `suspended`). Por isso o detector lê miniaturas em vez
  do PipeWire. O GStreamer (`pipewiresrc`) também travava em `set_state` ("caps not fixed") com essa captura.
- Uma **janela `mpv` com decodificação por GPU aberta** fez o seletor do portal do KDE dar `EGL_BAD_ALLOC` e abortar
  (heap corrompido) no `Start`. Com o espelho `mpv` fechado a captura voltou. Se o portal recusar com código 2:
  `parede replicas escolher` (esquece o token; o KDE pergunta a janela de novo).
- `textureSize` de um `ShaderEffectSource` ligado à largura **animada** da célula realocava textura a cada quadro
  (`EGL_BAD_ALLOC` depois de minutos). Use o tamanho final da célula.
- A captura de janela inclui a página em volta do vídeo fora da tela cheia: marque a **área do vídeo** (`E`, `V`).

**Análise**
- O OpenCV abre um thread por núcleo a cada análise; com poucos quadros por segundo isso custa mais que a detecção
  (`cv2.setNumThreads(1)` derrubou de 153% para ~10% de um núcleo). A detecção também rodava mal dentro da thread do
  GStreamer: analise no laço principal.
- OCR sobre jogo escuro devolve "palavras" de confiança baixa: filtre por confiança (≥70) e por tamanho do bloco (≥8 letras).
- Agrupar palavras ordenando pela altura do centro **parte a linha** (2 px de diferença trocam a ordem): ordene da
  esquerda para a direita. Há teste para isso.
- Rosto "maior" a cada quadro troca a câmera do streamer por um personagem do jogo: **rastreie** (a câmera fica parada).
- Bordas de uma câmera sobreposta ficam sempre no mesmo lugar; as do jogo mudam: acumule bordas no tempo.

**Visualizador**
- O QML não lê variáveis de ambiente: o `parede-captura` grava `captura.json` ao lado do `replicas.qml` com os caminhos.
- O visualizador lê `controle.json` a cada 300 ms: comandos em sequência mais rápida que isso se perdem (só o último vale).
- Se um perfil salvo vira o ativo ao abrir, é o `lentes.json`; `parede replicas perfil auto` volta ao automático.

**KWin**
- Gerenciadores de tiling (ex.: Krohnkite) ladrilham as janelas do `mpv` da parede: marque a classe `mpv-parede` como
  flutuante. A janela do visualizador é posta em tela cheia no monitor em retrato pelo script do KWin.
- `pkill -f "texto que está no seu próprio comando"` mata o shell que o chamou; use `pgrep -f "[t]exto"` ou o PID.
