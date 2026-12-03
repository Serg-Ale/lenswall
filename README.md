# lenswall

> Mirror the video you are watching onto a tall second monitor as a wall of **lenses** that follow the content:
> the streamer's camera, the subtitle, where the action is, each framed to fit. KDE Plasma 6 / Wayland.

Você assiste a um vídeo no monitor principal e o monitor vertical ao lado fica vazio. O **lenswall** captura a
janela do player e a replica, ao vivo e sem atraso, em várias **lentes** no vertical: cada uma mostra uma parte
diferente do mesmo quadro, e o enquadramento acompanha o conteúdo (rosto, câmera, legenda, movimento) sozinho.

![Zonas do monitor vertical](docs/zonas.svg)

## O que faz

- **Réplicas em tempo real, sem deriva.** A janela do player é capturada uma vez (PipeWire) e replicada na GPU em N
  células. O vídeo é decodificado só pelo player; nada de vários players tentando se sincronizar.
- **Lentes que seguem o conteúdo.** Um detector local acha a **câmera** do streamer (e a separa dos rostos do jogo),
  o **texto** (legendas, slides, terminal) e **onde há movimento**. Cada lente enquadra a seção inteira, centralizada.
- **Layouts pela ergonomia do olhar.** O topo exige levantar o pescoço; o ponto doce fica de ~60% para baixo. Cada
  lente fica sempre na mesma altura, e lentes parecidas ou sem conteúdo somem, deixando o espaço para as outras.
- **Perfis por tipo de vídeo**, com `auto` escolhendo sozinho: apresentador, jogo/streamer, código/palestra, filme.
- **Tudo local.** Nenhum quadro sai da máquina: captura, detecção, OCR e renderização rodam no seu computador.

## Os layouts

O layout que abre por padrão é o **espectro**. Cada perfil traz 3 layouts próprios; **tricromia**, **espectro**, **paredão**, **lupa** e **âncoras** valem para todos.

| Perfil | Lentes | Layouts |
|---|---|---|
| auto | escolhe apresentador ou jogo pelo tamanho do rosto (com histerese) | os do perfil escolhido |
| apresentador | fundo ◀▶, rosto, olhos, boca, terço inferior | assistir, expressão, foco |
| jogo / streamer | câmera, cantos ↗↙↘, texto, ação | assistir, metades, cantos |
| código / palestra | metades ◀▶, topo, terminal, barra lateral | metades, terminal, painéis |
| filme / série | terços ◀ central ▶, legenda, ação, close | cinema, ação, close |
| todos | | **tricromia** (o quadro 3×, empilhado: só vermelho, só azul, só verde), **espectro** (12 lentes com o quadro inteiro, uma por cor, sempre no mesmo lugar e tamanho para decorar o mapa; clique sobe a lente. `C` troca para faixas *adaptativas*: as cores da cena repartidas em 12 faixas de mesmo peso, com tamanho pela área colorida), **paredão** (o quadro remontado em ×5…×1 peças, a abstração cresce para cima) e **lupa** (o mouse escolhe o ponto; 5×, 3,2×, 2×), e **âncoras** (tecla `8`: 6 famílias de cor fixas, cada uma no seu lugar, só quadros inteiros; as 3 que mais preenchem o vídeo, pela média de minutos, ficam na largura toda, as outras em metades, e a cena colorida de referência fica pequena em cima; o contorno marca onde a cor mora. Estrutura estável: só reordena devagar. **Clique numa cor e depois noutra para trocá-las de lugar**: a disposição fica fixada e salva; clique direito volta ao automático) |

Regras dos layouts: o **panorama** é rígido (altura exata do vídeo, nunca estica); a faixa de **texto** e a da **câmera**
têm a altura do formato da lente, então preenchem a largura e ficam centradas; uma lente que mostra o mesmo que outra
(mais de 55% de uma dentro da outra) ou que não tem o que mostrar (texto sem texto, canto liso e escuro) sai.

## Filmes, séries e desenho

Cortes de cena em ritmo de filme (3 em 30 s) ligam o modo **cinema**: o `auto` vai para o perfil filme e rosto, câmera e
movimento deixam de guiar as lentes (cada plano é outro rosto), então o enquadramento fica parado. Um minuto sem corte
desliga. As **barras pretas** (letterbox/pillarbox) são achadas sozinhas e cortadas da área do vídeo; a marcação manual (`V`) tem prioridade.

## Painel e teclas (no visualizador)

Passe o mouse na borda **de cima** do monitor vertical (a faixa de menor valor da parede) e abre um painel: perfis,
miniaturas do desenho real de cada layout e os modos como botões liga/desliga, cada um com a sua tecla. `M` fixa o
painel, `Esc` fecha (sem painel, fecha o visualizador). Pela linha de comando: `parede replicas painel true|false`.

| Tecla | Ação |
|---|---|
| `1`–`7` / `Tab` | layout / próximo |
| `P` | perfil (auto → apresentador → jogo → código → filme) |
| `Z` | lentes ⇄ **paredão**: o quadro inteiro repetido em cada célula, preenchendo tudo |
| `F` / `Shift+F` | filtro de cor nas lentes: normal, preto e branco, noir, sépia, vívido, foco (só a lente maior em cores), matrix, foco matrix, âmbar, gelo, só vermelho/azul/verde e um personalizado |
| clique | no **espectro**: o clique esquerdo sobe a lente um tamanho (a última do tamanho de cima desce para o lugar dela); o direito solta todas. Pause o vídeo e explore cada cor. No mapa fixo o clique fica até soltar (botão direito) |
| `C` | espectro: cores **fixas** (padrão) ⇄ **adaptativas** (seguem a cena) |
| `Espaço` | vídeo cru em tela cheia, com o próprio vídeo desfocado ao fundo |
| `A` / `T` | rosto automático / **texto automático** liga e desliga |
| `L` | rótulos das lentes |
| `E` | editor de lentes: arraste um retângulo e aperte o número da lente; `V` marca a **área do vídeo** dentro da janela; `X` zera o perfil |
| `Esc` | fecha |

Também por linha de comando (o visualizador lê `~/.local/state/parede/controle.json` a cada 300 ms; espace os comandos):

```
parede replicas                       abre (a 1ª vez o KDE pergunta qual janela capturar)
parede replicas layout 1..8           perfil auto|apresentador|jogo|codigo|filme
parede replicas trocar vermelho azul   no layout âncoras: troca duas cores de lugar (laranja verde ciano azul roxo); `trocar soltar` volta ao automático
parede replicas cru|pecas|rotulos|auto|texto|editar [true|false]
parede replicas lente SLOT sx sy sw sh   marca uma lente (frações 0..1 do vídeo)
parede replicas filtro 0..13         filtro de cor (0 normal … 6 matrix … 13 personalizado)
parede replicas filtro manter #ff0000   só essa cor fica colorida, o resto em preto e branco
parede replicas filtro tinta #00ff41    tudo monocromático nessa cor
parede replicas escolher              esquece a janela capturada (o KDE pergunta de novo)
parede replicas parar
```

## Como funciona

![Arquitetura](docs/arquitetura.svg)

1. `parede-captura` pede ao **xdg-desktop-portal-kde** a captura de uma janela e abre `replicas.qml` (Qt Quick), que
   consome o nó PipeWire (`org.kde.pipewire`) e desenha as células com `ShaderEffectSource`.
2. O visualizador salva miniaturas do quadro em `$XDG_RUNTIME_DIR` (memória): 480 px a ~2,5/s e 960 px a cada ~3 s.
3. `parede-rosto` analisa as miniaturas: rostos (**YuNet**, OpenCV) **rastreados no tempo**, retângulo da câmera por
   bordas acumuladas, movimento por diferença de quadros e texto (**tesseract**), e grava `rosto.json` em frações.
4. O QML deriva as lentes dessas seções; o script do **KWin** põe a janela do visualizador em tela cheia no monitor em
   retrato.
5. *(opcional)* `parede-vigia` espelha o vídeo num `mpv` quando você sai da aba (por MPRIS), para a imagem continuar.

Detalhes e armadilhas em [docs/armadilhas.md](docs/armadilhas.md).

## Requisitos e instalação

Testado em **Arch Linux, KDE Plasma 6.7, Wayland, com o Zen Browser**. Só KDE: usa o KWin e o portal do KDE.

Sistema: `python-gobject`, `python-dbus`, `qt6-declarative` (`qml6`), `kpipewire`, `xdg-desktop-portal-kde`,
`tesseract` + `tesseract-data-por`, `socat`; `mpv` + `yt-dlp` só para o espelho de reserva.

```
git clone https://github.com/Serg-Ale/lenswall && cd lenswall
./install.sh            # scripts, visualizador, venv com OpenCV, modelo YuNet e o script do KWin (sem sudo)
parede replicas
```

`./install.sh --skip-deps` pula o venv e o modelo; `--no-kwin` não mexe no KWin. Para testar sem tocar na máquina:
`HOME=/tmp/casa ./install.sh --skip-deps --no-kwin`.

Testes da análise (rastreio de rostos, câmera, texto, movimento), com quadros sintéticos e sem o modelo:

```
~/.local/share/parede/env/bin/python -m unittest discover -s tests -v
```

## Limites

- Só captura o que o player desenha: aba em segundo plano ou janela minimizada ficam sem imagem (o `parede-vigia` cobre isso).
- A **área do vídeo** dentro da janela ainda é marcada à mão (`E`, depois `V`); fora da tela cheia, o cabeçalho e os controles
  do player entram nas lentes. Detectá-la sozinho é o próximo passo.
- O OCR depende de contraste e perde as pontas de frases sobre barras claras; a lente de texto sobra margem por isso.
- A câmera é achada por heurística (rosto pequeno + bordas); câmera sem borda nítida pode vir com uma faixa a mais ou a menos.
- Custo típico: análise ~15% de um núcleo; visualizador 25–50%, conforme o vídeo.
- As teclas do visualizador foram exercitadas pela linha de comando (mesmo caminho de código), não por teclado físico.

## Licença

MIT. O modelo YuNet é do [OpenCV Zoo](https://github.com/opencv/opencv_zoo) (MIT) e é baixado na instalação, não distribuído aqui.
