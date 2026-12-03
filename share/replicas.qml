// Parede de lentes: o mesmo quadro capturado (PipeWire) visto por lentes diferentes, empilhadas pela ergonomia
// do olhar num monitor alto: a importância da informação cai conforme se sobe na tela.
//   0-25%   pescoço: ambiente (fatias do quadro, escurecidas; nada que exija ler)
//   25-40%  apoio: lentes de relance
//   40-62%  visão geral: o panorama, sempre inteiro
//   62-100% ponto doce: as lentes que se consomem
// Mapa espacial: o que vem da esquerda do quadro aparece à esquerda, o que vem de cima aparece acima.
// Perfis (P): cada tipo de vídeo traz as próprias lentes e os 3 primeiros layouts; tricromia, paredão e lupa valem para todos.
// Lentes marcáveis: E abre o editor; arraste um retângulo e aperte o número da lente (V marca a área do vídeo).
// Painel: mouse no topo ou M (botões, miniaturas dos layouts, modos). Teclas: M painel · 1-8 layouts · Tab próximo · P perfil · Z lentes ⇄ paredão · F filtro · C espectro fixo ⇄ adaptativo · Espaço cru · L rótulos · E lentes · Esc.
// Lançado pelo parede-captura, que grava o nó PipeWire e o fd em ~/.local/state/parede/captura.json.
import QtQuick
import QtQuick.Effects
import QtQuick.Window
import org.kde.pipewire

Window {
    id: raiz
    // tela cheia pedida pelo próprio Qt (xdg_toplevel), no monitor em retrato: o KWin sozinho deixava a
    // janela com ~1048 px de altura porque o tamanho ainda estava sendo negociado
    screen: Qt.application.screens.find(t => t.height > t.width) || Qt.application.screens[Qt.application.screens.length - 1]
    visibility: Window.FullScreen
    width: 1080
    height: 2560
    title: "parede-replicas"
    color: "#0a0a0a"

    property int no: 0
    property int fdPortal: 0
    property string perfil: "auto"            // auto: escolhe sozinho entre apresentador e jogo/streamer pelo tamanho do rosto
    property string escolhaAuto: "jogo"
    readonly property string efetivo: perfil === "auto" ? escolhaAuto : perfil
    property int layoutAtual: 4      // o padrão é o espectro (3 do perfil + tricromia + espectro); mude aqui se mexer na ordem dos layouts
    property int filtro: 0           // F: filtro de cor das lentes (ver `filtros`)
    // sat: -1 cinza · tinta/forca: monocromático na cor (fósforo) · matiz/tol: só essa cor fica colorida · foco: só as lentes menores
    property var filtros: [
        {nome: "normal"},
        {nome: "preto e branco", sat: -1},
        {nome: "noir", sat: -1, contraste: 0.45, brilho: -0.06},
        {nome: "sépia", sat: -1, tinta: "#d9a066", forca: 0.9},
        {nome: "vívido", sat: 0.45, contraste: 0.18},
        {nome: "foco", foco: true, sat: -0.85, brilho: -0.18},                                // a lente maior em cores, o resto em cinza
        {nome: "matrix", sat: -1, tinta: "#00ff41", forca: 1, contraste: 0.35, brilho: -0.08},
        {nome: "foco matrix", foco: true, sat: -1, tinta: "#00ff41", forca: 1, contraste: 0.3, brilho: -0.1},  // a lente maior em cores, o resto em verde
        {nome: "âmbar", sat: -1, tinta: "#ffb000", forca: 1, contraste: 0.3, brilho: -0.05},
        {nome: "gelo", sat: -1, tinta: "#4cc9ff", forca: 1, contraste: 0.3, brilho: -0.05},
        {nome: "só vermelho", ok: true, sat: -1, matiz: 28 / 360, tol: 0.07, contraste: 0.15},   // ok: matiz e croma OKLCH (cor.frag, espaco = 1)
        {nome: "só azul", ok: true, sat: -1, matiz: 255 / 360, tol: 0.09, contraste: 0.15},
        {nome: "só verde", ok: true, sat: -1, matiz: 145 / 360, tol: 0.09, contraste: 0.15},
        {nome: "personalizado", ok: true, sat: -1, matiz: 322 / 360, tol: 0.08, contraste: 0.15}              // parede replicas filtro manter|tinta #rrggbb
    ]
    function matizOk(cor) {  // matiz OKLCH (0..1) de uma cor: a mesma conta do cor.frag
        var c = Qt.color(cor);
        function lin(v) { return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); }
        var r = lin(c.r), g = lin(c.g), b = lin(c.b);
        var l = Math.pow(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b, 1 / 3);
        var m = Math.pow(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b, 1 / 3);
        var s = Math.pow(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b, 1 / 3);
        var a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s, bb = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;
        return ((Math.atan2(bb, a) / (2 * Math.PI)) + 1) % 1;
    }
    function filtroCor(modo, cor) {  // troca o último filtro e o seleciona
        var f;
        if (modo === "tinta") f = {nome: "tinta " + cor, sat: -1, tinta: cor, forca: 1, contraste: 0.3, brilho: -0.05};
        else f = {nome: "só " + cor, ok: true, sat: -1, matiz: matizOk(cor), tol: 0.08, contraste: 0.15};
        filtros = filtros.slice(0, filtros.length - 1).concat([f]);
        filtro = filtros.length - 1;
    }
    readonly property var filtroAtual: filtros[filtro]
    readonly property int celulaMaior: {  // índice da célula de maior área: a que o olhar já está olhando
        var melhor = 0, area_ = -1;
        for (var i = 0; i < celulas.length; i++) {
            var c = celulas[i], a = c.vivo ? c.w * c.h : 0;
            if (a > area_) { area_ = a; melhor = i; }
        }
        return melhor;
    }
    property bool cru: false         // Espaço: o vídeo inteiro, sem cortes, com o próprio fundo desfocado
    property bool pecas: true        // Z: desligado, toda célula mostra o quadro inteiro preenchendo-a (o paredão)
    property bool rotulosFixos: false
    property bool editando: false
    property real foco_x: 0.5        // lupa: ponto do quadro (0..1) que o mouse aponta
    property real foco_y: 0.5
    property bool autoRosto: true    // A: as lentes de rosto seguem o rosto detectado (parede-rosto)
    property bool autoTexto: true    // T: a lente de texto/legenda aparece sozinha quando há texto (desligado: só a que você marcou)
    property var rosto: null         // último rosto detectado, em frações da janela capturada
    property var textos: []          // blocos de texto lidos (OCR), em frações da janela capturada
    property var acaoDet: null       // onde o conteúdo se mexe, em frações da janela capturada
    property var vazios: []          // lentes de canto cujo canto está liso e escuro (sem HUD)
    readonly property real gap: 6
    readonly property int total: 24  // máximo de células de qualquer layout
    property string estadoUrl: ""    // file:// da pasta de estado (lentes.json, controle.json, rosto.json); vem do captura.json
    property string runtimeDir: ""   // pasta em memória das miniaturas; vem do captura.json
    readonly property string arquivoLentes: estadoUrl + "/lentes.json"

    // marcações do usuário: {perfil, video: região da janela onde está o vídeo, perfis: {nome: {lente: região}}}
    property var salvo: ({})
    property var videoAuto: null     // o vídeo sem as barras pretas, achado pelo parede-rosto (frações da janela); null = sem barras
    property var bandasCor: null     // as 12 faixas {i: início, l: largura, tam: 0..3} do círculo de cores da cena (parede-rosto); null = faixas iguais
    property bool espectroFixo: true // C: 12 faixas de cor sempre iguais, cada uma num lugar fixo (padrão); desligado, as faixas seguem as cores da cena e os tamanhos a área
    readonly property var nomesCor: ["vermelho", "laranja", "amarelo", "lima", "verde", "turquesa", "ciano", "céu", "azul", "roxo", "magenta", "rosa"]
    // o mapa fixo do espectro: o tamanho de cada cor (0 grande, 1 média-grande, 2 média, 3 pequena). Dentro de cada tamanho a ordem é a das cores,
    // então vermelho e azul grandes no topo; amarelo e ciano médios-grandes; laranja, verde, roxo e magenta médios; lima, turquesa, céu e rosa pequenos
    readonly property var tamPadrao: [0, 2, 1, 3, 2, 3, 1, 3, 0, 2, 2, 3]
    property var fixados: []         // lentes do espectro que o usuário puxou com o clique: [[faixa, tamanho], ...] na ordem dos cliques
    property int cenaId: -1          // contador de cortes do parede-rosto: outro plano, outras cores: as lentes fixadas se soltam
    readonly property var tamEfetivo: {  // o tamanho de cada faixa: o do detector, com as lentes fixadas trocando de lugar com quem ocupava o tamanho delas
        var t = [], i, k;
        for (i = 0; i < 12; i++) t.push(espectroFixo ? tamPadrao[i] : (bandasCor ? bandasCor[i].tam : (i < 2 ? 0 : i < 4 ? 1 : i < 8 ? 2 : 3)));
        var presas = fixados.map(function (f) { return f[0]; });
        fixados.forEach(function (f) {
            var p = f[0], alvo = f[1], q = -1;
            if (t[p] === alvo) return;
            for (k = 0; k < 12; k++) if (k !== p && t[k] === alvo && presas.indexOf(k) < 0) q = k;      // a de maior índice entre as soltas (a mais embaixo)
            for (k = 0; q < 0 && k < 12; k++) if (k !== p && t[k] === alvo) q = k;                       // todas presas: tira de uma delas
            if (q < 0) return;
            t[q] = t[p];
            t[p] = alvo;
        });
        return t;
    }
    // clique numa lente do espectro: sobe um tamanho e troca de lugar com a última do tamanho de cima, que desce para o tamanho dela
    function promover(faixa) {
        var atual = tamEfetivo[faixa];
        if (atual === 0) return;
        fixados = fixados.filter(function (f) { return f[0] !== faixa; }).concat([[faixa, atual - 1]]);
    }
    property bool cinema: false      // cortes de cena em ritmo de filme: rosto, câmera e ação não guiam as lentes (cada plano é outro)
    readonly property var area: salvo.video || videoAuto || {sx: 0, sy: 0, sw: 1, sh: 1}  // onde o vídeo está dentro da janela capturada
    onAreaChanged: escreverArea()
    function escreverArea() {  // o detector mede as cores só dentro da área do vídeo (a marcada com V ou a achada sem barras)
        if (!runtimeDir) return;
        var x = new XMLHttpRequest();
        x.open("PUT", "file://" + runtimeDir + "/area.json");
        x.send(JSON.stringify([area.sx, area.sy, area.sw, area.sh]));
    }
    readonly property real proporcao: (area.sw * fonte.width) / (area.sh * fonte.height)  // proporção do vídeo, não da janela

    // lentes marcáveis de cada perfil: regiões do vídeo (frações) e os layouts de cada um; "0" na altura = a sobra
    readonly property var perfis: ({
        apresentador: {
            nome: "apresentador",
            slots: {
                fundoE: {sx: 0, sy: 0, sw: 0.26, sh: 0.62, nome: "fundo ◀", estrito: true},
                fundoD: {sx: 0.74, sy: 0, sw: 0.26, sh: 0.62, nome: "fundo ▶", estrito: true},
                rosto: {sx: 0.28, sy: 0, sw: 0.44, sh: 0.70, nome: "rosto"},
                olhos: {sx: 0.33, sy: 0.20, sw: 0.34, sh: 0.16, nome: "olhos"},
                boca: {sx: 0.38, sy: 0.44, sw: 0.24, sh: 0.16, nome: "boca"},
                terco: {sx: 0.02, sy: 0.70, sw: 0.62, sh: 0.28, nome: "terço inferior"}
            },
            layouts: [
                {nome: "assistir", bandas: [{h: 0.15, amb: 5, dim: 0.55}, {h: 0.13, c: ["fundoE", "fundoD"]},
                                            {h: 0.237, c: ["panorama"]}, {h: 0, c: ["rosto"]}, {auto: true, c: ["terco"]}]},
                {nome: "expressão", bandas: [{h: 0.12, amb: 5, dim: 0.55}, {h: 0.237, c: ["panorama"]},
                                             {h: 0.20, c: ["olhos"]}, {h: 0, c: ["boca"]}, {auto: true, c: ["terco"]}]},
                {nome: "foco", bandas: [{h: 0.10, amb: 5, dim: 0.55}, {h: 0, c: ["rosto"]},
                                        {h: 0.237, c: ["panorama"]}, {auto: true, c: ["terco"]}]}
            ]
        },
        jogo: {
            nome: "jogo / streamer",
            slots: {
                rosto: {sx: 0, sy: 0, sw: 0.22, sh: 0.28, nome: "rosto"},
                l1: {sx: 0.72, sy: 0, sw: 0.28, sh: 0.28, nome: "canto ↗"},
                l2: {sx: 0, sy: 0.72, sw: 0.28, sh: 0.28, nome: "canto ↙"},
                l3: {sx: 0.72, sy: 0.72, sw: 0.28, sh: 0.28, nome: "canto ↘"},
                texto: {sx: 0.12, sy: 0.68, sw: 0.76, sh: 0.30, nome: "texto"}
            },
            layouts: [
                {nome: "assistir", bandas: [{h: 0.12, amb: 5, dim: 0.55}, {auto: true, c: ["rosto"]},
                                            {h: 0.237, c: ["panorama"]}, {h: 0, c: ["acao"]}, {auto: true, c: ["texto"]}]},
                {nome: "metades", bandas: [{h: 0.12, amb: 5, dim: 0.55}, {h: 0.12, c: ["panorama", "rosto"]},
                                           {h: 0.38, c: ["meiaE"]}, {h: 0, c: ["meiaD"]}]},
                {nome: "cantos", bandas: [{h: 0.08, amb: 5, dim: 0.55}, {auto: true, c: ["rosto", "l1"]},
                                          {h: 0.237, c: ["panorama"]}, {h: 0.15, c: ["l2", "l3"]}, {h: 0, c: ["acao"]}]}
            ]
        },
        codigo: {
            nome: "código / palestra",
            slots: {
                esquerda: {sx: 0, sy: 0, sw: 0.5, sh: 1, nome: "metade ◀"},
                direita: {sx: 0.5, sy: 0, sw: 0.5, sh: 1, nome: "metade ▶"},
                topo: {sx: 0, sy: 0, sw: 1, sh: 0.2, nome: "topo"},
                terminal: {sx: 0, sy: 0.6, sw: 1, sh: 0.4, nome: "terminal"},
                lateral: {sx: 0, sy: 0.08, sw: 0.22, sh: 0.84, nome: "barra lateral"}
            },
            layouts: [
                {nome: "metades", bandas: [{h: 0.12, amb: 5, dim: 0.55}, {h: 0.237, c: ["panorama"]},
                                           {h: 0.325, c: ["esquerda"]}, {h: 0, c: ["direita"]}]},
                {nome: "terminal", bandas: [{h: 0.12, amb: 5, dim: 0.55}, {h: 0.237, c: ["panorama"]},
                                            {h: 0.15, c: ["topo"]}, {h: 0, c: ["terminal"]}]},
                {nome: "painéis", bandas: [{h: 0.12, amb: 5, dim: 0.55}, {h: 0.237, c: ["panorama"]},
                                           {h: 0.35, c: ["lateral", "direita"]}, {h: 0, c: ["terminal"]}]}
            ]
        },
        filme: {
            nome: "filme / série",
            slots: {
                terE: {sx: 0, sy: 0, sw: 0.34, sh: 1, nome: "terço ◀"},
                terC: {sx: 0.33, sy: 0, sw: 0.34, sh: 1, nome: "terço central"},
                terD: {sx: 0.66, sy: 0, sw: 0.34, sh: 1, nome: "terço ▶"},
                legenda: {sx: 0.10, sy: 0.78, sw: 0.80, sh: 0.20, nome: "legenda"}
            },
            layouts: [
                {nome: "cinema", bandas: [{h: 0.12, amb: 5, dim: 0.55}, {h: 0.237, c: ["panorama"]},
                                          {h: 0, c: ["terE", "terC", "terD"]}, {auto: true, c: ["legenda"]}]},
                {nome: "ação", bandas: [{h: 0.12, amb: 5, dim: 0.55}, {h: 0.237, c: ["panorama"]},
                                        {h: 0, c: ["acao"]}, {auto: true, c: ["legenda"]}]},
                {nome: "close", bandas: [{h: 0.10, amb: 5, dim: 0.55}, {h: 0, c: ["perto"]},
                                         {h: 0.237, c: ["panorama"]}, {auto: true, c: ["legenda"]}]}
            ]
        }
    })
    readonly property var ordemPerfis: ["auto", "apresentador", "jogo", "codigo", "filme"]
    readonly property var perfilAtual: perfis[efetivo]
    readonly property var slotsAtuais: Object.keys(perfilAtual.slots)

    // as cores das lentes "tri:": matiz (0..1 no círculo de cores) e a largura mantida; o resto vai para preto e branco
    readonly property var coresTri: ({
        vermelho: 0.0, laranja: 0.083, amarelo: 0.167, lima: 0.25, verde: 0.333, turquesa: 0.417,
        ciano: 0.5, "céu": 0.583, azul: 0.667, roxo: 0.75, magenta: 0.833, rosa: 0.917
    })
    // layouts 4 em diante valem para qualquer perfil
    readonly property var universais: [
        // o quadro inteiro três vezes, empilhado: em 9:16 três quadros 16:9 quase enchem a altura; cada um só deixa uma cor colorida
        {nome: "tricromia", bandas: [{h: 0, c: ["tri:vermelho:0.07"]}, {h: 0, c: ["tri:azul:0.1"]}, {h: 0, c: ["tri:verde:0.1"]}]},
        // as 12 lentes mostram o quadro INTEIRO, em 4 tamanhos que juntos enchem a tela (montarEspectro). Padrão: mapa fixo (12 cores sempre no mesmo
        // lugar e tamanho). Com `C` (adaptativo) o círculo de cores DA CENA é repartido em 12 faixas de peso parecido e as de mais área ficam maiores
        {nome: "espectro", bandas: []},
        {nome: "paredão", bandas: [{h: 0.15, amb: 5, dim: 0.5}, {h: 0.17, amb: 4, dim: 0.65}, {h: 0.20, amb: 3, dim: 0.8},
                                   {h: 0.23, amb: 2}, {h: 0, amb: 1}]},
        {nome: "lupa", bandas: [{h: 0.12, amb: 5, dim: 0.55}, {h: 0.18, c: ["z5"]}, {h: 0.20, c: ["z3"]},
                               {h: 0.237, c: ["ref"]}, {h: 0, c: ["z2"]}]},
        // as 3 cores mais preenchidas da cena (parede-rosto), cada uma numa lente com a altura da sua área e o zoom onde ela mora (montarAncoras)
        {nome: "âncoras", bandas: []}
    ]
    readonly property var layouts: perfilAtual.layouts.concat(universais)

    // a região de uma lente do perfil: a marcada pelo usuário, senão a derivada do rosto detectado, senão a padrão
    function regiao(slot) {
        var u = salvo.perfis && salvo.perfis[efetivo] && salvo.perfis[efetivo][slot];
        return u || autoRegiao(slot) || perfilAtual.slots[slot];
    }
    function marcada(slot) { return !!(salvo.perfis && salvo.perfis[efetivo] && salvo.perfis[efetivo][slot]); }
    function sufixo(slot) { return marcada(slot) ? "" : (autoRegiao(slot) ? " (auto)" : " (padrão)"); }

    function limitar(r) {
        var sx = Math.min(Math.max(r.sx, 0), 0.98), sy = Math.min(Math.max(r.sy, 0), 0.98);
        return {sx: sx, sy: sy, sw: Math.min(Math.max(r.sw, 0.06), 1 - sx), sh: Math.min(Math.max(r.sh, 0.06), 1 - sy)};
    }

    // retângulo da janela capturada ({x,y,w,h}) -> região do vídeo ({sx,sy,sw,sh})
    function aVideo(r) { return {sx: (r.x - area.sx) / area.sw, sy: (r.y - area.sy) / area.sh, sw: r.w / area.sw, sh: r.h / area.sh}; }

    // o bloco de texto lido que melhor serve de lente (o de mais letras); `soBaixo`: só metade de baixo do vídeo (legenda)
    function blocoTexto(soBaixo) {
        var melhor = null;
        for (var i = 0; i < textos.length; i++) {
            var v = aVideo(textos[i]), cy = v.sy + v.sh / 2;
            if (v.sx + v.sw / 2 < 0 || v.sx + v.sw / 2 > 1 || cy < 0 || cy > 1 || (soBaixo && cy < 0.5)) continue;
            if (textos[i].chars < 8 || (textos[i].w < 0.14 && textos[i].chars < 24)) continue;  // aviso miúdo do jogo não é legenda
            if (!melhor || textos[i].chars > melhor.chars) melhor = Object.assign({chars: textos[i].chars}, v);
        }
        if (!melhor) return null;
        // margem para o OCR que perde as pontas da frase (sobre a barra de progresso, fundo claro); a moldura fica CENTRADA
        // no bloco e, se passar da borda do vídeo, encolhe dos dois lados em vez de deslocar (senão o texto sai do centro)
        var padX = melhor.sw * 0.18 + 0.02, padY = melhor.sh * 0.35 + 0.012;
        var cx = melhor.sx + melhor.sw / 2, cy = melhor.sy + melhor.sh / 2;
        var w = Math.max(melhor.sw + 2 * padX, 0.40), h = melhor.sh + 2 * padY;
        w = Math.min(w, 2 * Math.min(cx, 1 - cx));
        h = Math.min(h, 2 * Math.min(cy, 1 - cy));
        return {sx: cx - w / 2, sy: cy - h / 2, sw: w, sh: h};
    }

    // regiões do vídeo derivadas do que foi detectado (rosto, câmera, texto); null se não há o que seguir
    function autoRegiao(slot) {
        if (!autoRosto) return null;
        if (ehTexto(slot)) return autoTexto ? blocoTexto(slot !== "texto") : null;
        if (!rosto || ["rosto", "olhos", "boca", "fundoE", "fundoD"].indexOf(slot) < 0) return null;
        var f = rosto, P = proporcao;
        function lx(x) { return (x - area.sx) / area.sw; }
        function ly(y) { return (y - area.sy) / area.sh; }
        var fx = lx(f.x), fy = ly(f.y), fw = f.w / area.sw, fh = f.h / area.sh;
        var cx = fx + fw / 2, cy = fy + fh / 2;
        if (cx < 0 || cx > 1 || cy < 0 || cy > 1) return null;
        if (slot === "rosto" && f.cam) {  // câmera num canto do jogo: a seção inteira da câmera, não o rosto ampliado
            var c = aVideo(f.cam);
            return limitar({sx: c.sx - 0.01, sy: c.sy - 0.01, sw: c.sw + 0.02, sh: c.sh + 0.02});
        }
        if ((slot === "olhos" || slot === "boca") && fw < 0.12) return null;  // rosto minúsculo: ampliar só gera pixels
        if (slot === "rosto") return limitar({sx: fx - 0.45 * fw, sy: fy - 0.55 * fh, sw: 1.9 * fw, sh: 2.6 * fh});
        if (slot === "olhos") {
            var ex = (lx(f.re[0]) + lx(f.le[0])) / 2, ey = (ly(f.re[1]) + ly(f.le[1])) / 2, d = Math.abs(lx(f.re[0]) - lx(f.le[0]));
            var ew = Math.max(2.6 * d, 0.08), eh = Math.max(0.85 * d * P, 0.05);
            return limitar({sx: ex - ew / 2, sy: ey - eh / 2, sw: ew, sh: eh});
        }
        if (slot === "boca") {
            var mx = (lx(f.rm[0]) + lx(f.lm[0])) / 2, my = (ly(f.rm[1]) + ly(f.lm[1])) / 2, mw = Math.abs(lx(f.rm[0]) - lx(f.lm[0]));
            var bw = Math.max(2.6 * mw, 0.08), bh = Math.max(1.4 * mw * P, 0.05);
            return limitar({sx: mx - bw / 2, sy: my - bh / 2, sw: bw, sh: bh});
        }
        if (slot === "fundoE") return limitar({sx: 0, sy: 0, sw: Math.min(Math.max(fx - 0.09, 0.08), 0.5), sh: 0.62});
        var dx = Math.min(Math.max(fx + fw + 0.09, 0.5), 0.92);  // fundoD
        return limitar({sx: dx, sy: 0, sw: 1 - dx, sh: 0.62});
    }

    // parte do quadro (frações) que cobre uma célula w×h, ampliada z vezes e centrada em (cx, cy)
    function cobrir(w, h, z, cx, cy) {
        var ca = w / h, vw, vh;
        if (ca >= proporcao) { vw = 1; vh = proporcao / ca; } else { vh = 1; vw = ca / proporcao; }
        vw /= z; vh /= z;
        return {sx: Math.min(Math.max(cx - vw / 2, 0), 1 - vw), sy: Math.min(Math.max(cy - vh / 2, 0), 1 - vh), sw: vw, sh: vh};
    }

    // a região r inteira, com o formato da célula (mostra um pouco do entorno em vez de cortar a região)
    function conter(r, w, h) {
        var ca = w / h, rw = r.sw * proporcao, rh = r.sh, vw, vh;
        if (ca >= rw / rh) { vh = rh; vw = rh * ca; } else { vw = rw; vh = rw / ca; }
        if (vw > proporcao) { vw = proporcao; vh = vw / ca; }
        if (vh > 1) { vh = 1; vw = vh * ca; }
        var cx = (r.sx + r.sw / 2) * proporcao, cy = r.sy + r.sh / 2;
        return {sx: Math.min(Math.max(cx - vw / 2, 0), proporcao - vw) / proporcao, sy: Math.min(Math.max(cy - vh / 2, 0), 1 - vh),
                sw: vw / proporcao, sh: vh};
    }

    // o recorte da região r com o formato da célula, sem sair dela (o fundo não pode puxar o rosto para dentro da lente)
    function dentro(r, w, h) {
        var ca = w / h, rw = r.sw * proporcao, rh = r.sh, vw, vh;
        if (ca > rw / rh) { vw = rw; vh = rw / ca; } else { vh = rh; vw = rh * ca; }
        var cx = r.sx + r.sw / 2, cy = r.sy + r.sh / 2;
        return {sx: cx - vw / proporcao / 2, sy: cy - vh / 2, sw: vw / proporcao, sh: vh};
    }

    // frações do vídeo -> frações da janela capturada
    function mapear(src) {
        return {sx: area.sx + src.sx * area.sw, sy: area.sy + src.sy * area.sh, sw: src.sw * area.sw, sh: src.sh * area.sh};
    }

    function celula(x, y, w, h, src, rotulo, dim, filtro) {
        var m = mapear(src);
        return {x: x, y: y, w: w, h: h, sx: m.sx, sy: m.sy, sw: m.sw, sh: m.sh, fit: 0, vivo: true, rotulo: rotulo, dim: dim, filtro: filtro || null};
    }

    // de onde (x, 0..1 no quadro) uma lente vem: as lentes de uma linha seguem essa ordem, para que o que está à
    // esquerda no vídeo apareça à esquerda na parede
    function origemX(tipo) {
        if (perfilAtual.slots[tipo]) { var r = regiao(tipo); return r.sx + r.sw / 2; }
        return 0.5;
    }
    function ordenar(tipos) {
        return tipos.map(function (t, i) { return {t: t, i: i, x: origemX(t)}; })
                    .sort(function (a, b) { return a.x - b.x || a.i - b.i; })
                    .map(function (o) { return o.t; });
    }

    // o quadro cobrindo a largura toda da faixa y..y+bh, cortado em n peças lado a lado (com fresta que tira, não encolhe)
    function fatias(y, bh, n, dim) {
        var W = width, g = gap, out = [], k = Math.max(W / proporcao, bh), offX = (W - proporcao * k) / 2, offY = (bh - k) / 2;
        for (var i = 0; i < n; i++) {
            var x0 = i * W / n + g / 2, x1 = (i + 1) * W / n - g / 2, y0 = g / 2, y1 = bh - g / 2;
            var src = pecas ? {sx: (x0 - offX) / k / proporcao, sw: (x1 - x0) / k / proporcao, sy: (y0 - offY) / k, sh: (y1 - y0) / k}
                            : cobrir(x1 - x0, y1 - y0, 1, 0.5, 0.5);
            out.push(celula(x0, y + y0, x1 - x0, y1 - y0, src, i === 0 ? (n > 1 ? "ambiente ×" + n : "quadro") : "", dim));
        }
        return out;
    }

    function ehTexto(slot) { return slot === "texto" || slot === "legenda" || slot === "terco"; }

    // a região da ação: onde há movimento (sem a câmera e o texto), com margem; sem movimento, o centro
    function regiaoAcao() {
        if (autoRosto && acaoDet) {
            var v = aVideo(acaoDet), cx = v.sx + v.sw / 2, cy = v.sy + v.sh / 2;
            var w = Math.min(Math.max(v.sw * 1.15, 0.3), 1), h = Math.min(Math.max(v.sh * 1.15, 0.3), 1);
            if (v.sw * v.sh < 0.7) return limitar({sx: cx - w / 2, sy: cy - h / 2, sw: w, sh: h});  // movimento no quadro todo não é foco
        }
        return {sx: 0.19, sy: 0.19, sw: 0.62, sh: 0.62};
    }

    // a região "de verdade" de uma lente, para comparar lentes entre si; null = não conta (panorama, lupa) ou não há conteúdo
    function intrinseca(tipo) {
        if (perfilAtual.slots[tipo]) {
            if (ehTexto(tipo) && !marcada(tipo) && autoRosto && !autoRegiao(tipo)) return null;  // sem texto lido, não há lente
            return regiao(tipo);
        }
        if (tipo === "acao") return regiaoAcao();
        if (tipo === "perto") return {sx: 0.29, sy: 0.29, sw: 0.42, sh: 0.42};
        if (tipo === "meiaE") return {sx: 0, sy: 0, sw: 0.5, sh: 1};
        if (tipo === "meiaD") return {sx: 0.5, sy: 0, sw: 0.5, sh: 1};
        return null;
    }

    // quem fica quando duas lentes mostram quase a mesma coisa: o que o usuário marcou, depois o texto lido, o rosto...
    function prioridade(tipo) {
        var base = ehTexto(tipo) ? 90 : (tipo === "rosto" ? 80 : (tipo === "olhos" || tipo === "boca" ? 70 : (tipo === "fundoE" || tipo === "fundoD" ? 60
                   : (tipo === "l1" || tipo === "l2" || tipo === "l3" ? 50 : (tipo === "acao" ? 40 : (tipo === "perto" ? 35 : 45))))));
        return base + (perfilAtual.slots[tipo] && marcada(tipo) ? 100 : 0);
    }

    // lente que não tem o que mostrar: texto sem texto lido, canto liso e escuro (o que o usuário marcou sempre fica)
    function semConteudo(tipo) {
        if (!pecas || !perfilAtual.slots[tipo] || marcada(tipo)) return false;
        if (ehTexto(tipo)) return !autoRegiao(tipo);
        if (!autoRosto) return false;
        return (tipo === "l1" || tipo === "l2" || tipo === "l3") && vazios.indexOf(tipo) >= 0;
    }

    // lentes que repetem outra (>55% de uma dentro da outra): sai a de menor prioridade, e o espaço vai para as demais
    function redundantes(tipos) {
        var fora = {};
        if (!pecas) return fora;
        tipos.forEach(function (t) { if (semConteudo(t)) fora[t] = true; });
        var itens = tipos.filter(function (t) { return !fora[t]; }).map(function (t) { return {t: t, r: intrinseca(t), p: prioridade(t)}; })
                         .filter(function (x) { return x.r; }).sort(function (a, b) { return b.p - a.p; });
        for (var i = 0; i < itens.length; i++) {
            if (fora[itens[i].t]) continue;
            for (var j = i + 1; j < itens.length; j++) {
                if (fora[itens[j].t]) continue;
                var A = itens[i].r, B = itens[j].r;
                var ix = Math.min(A.sx + A.sw, B.sx + B.sw) - Math.max(A.sx, B.sx), iy = Math.min(A.sy + A.sh, B.sy + B.sh) - Math.max(A.sy, B.sy);
                if (ix > 0 && iy > 0 && ix * iy > 0.55 * Math.min(A.sw * A.sh, B.sw * B.sh)) fora[itens[j].t] = true;
            }
        }
        return fora;
    }

    // altura de uma faixa "auto": o formato da lente (largura da célula / proporção da região), para a lente preencher a
    // largura inteira, caber inteira e ficar centrada, sem sobra preta dos lados. Texto até 30% da altura, câmera até 34%.
    function alturaAuto(tipos) {
        if (!pecas) return 0.12 * height;
        var wcel = width / tipos.length - gap, precisa = 0, algum = false;
        tipos.forEach(function (t) {
            var r = intrinseca(t);
            if (!r) return;
            algum = true;
            precisa = Math.max(precisa, wcel / ((r.sw * proporcao) / r.sh) + gap);
        });
        if (!algum) return 0;
        return Math.min(Math.max(precisa, 0.075 * height), (ehTexto(tipos[0]) ? 0.30 : 0.34) * height);
    }

    // uma lente numa célula w×h: devolve {src, rotulo}
    function lente(tipo, w, h) {
        if (tipo.indexOf("tri:") === 0) {  // o quadro inteiro com o filtro da própria lente (não o global)
            if (tipo.charAt(4) === "@") {  // "tri:@i": a faixa i do espectro da cena (ou, sem cor para repartir, a i-ésima de 12 iguais): o quadro inteiro
                var i = parseInt(tipo.substring(5)), f = espectroFixo || !bandasCor ? {i: i / 12 - 1 / 24, l: 1 / 12} : bandasCor[i];
                var centro = ((f.i + f.l / 2) % 1 + 1) % 1, graus = Math.round(centro * 360);
                // a tolerância passa um pouco da meia largura: faixas vizinhas se sobrepõem, e a soma das lentes não deixa emenda escura
                return {src: cobrir(w, h, 1, 0.5, 0.5), rotulo: espectroFixo ? nomesCor[i] : "cor " + (i + 1) + " · " + graus + "°",
                        filtro: {sat: -1, contraste: 0.1, matiz: centro, tol: Math.max(f.l / 2 * 1.5, 0.02)}};
            }
            var partes = tipo.substring(4).split(":"), nome = partes[0], matiz = coresTri[nome];  // "tri:cor" ou "tri:cor:tolerância"
            return {src: cobrir(w, h, 1, 0.5, 0.5), rotulo: "só " + nome,
                    filtro: matiz === undefined ? null : {sat: -1, contraste: 0.15, matiz: matiz, tol: partes[1] ? parseFloat(partes[1]) : 0.045}};
        }
        if (!pecas)
            return {src: cobrir(w, h, 1, 0.5, 0.5), rotulo: ""};
        if (perfilAtual.slots[tipo]) {
            var r = regiao(tipo);
            return {src: perfilAtual.slots[tipo].estrito ? dentro(r, w, h) : conter(r, w, h), rotulo: (tipo === "rosto" && rosto && rosto.cam && autoRosto && !marcada(tipo) ? "câmera" : perfilAtual.slots[tipo].nome) + sufixo(tipo)};
        }
        if (tipo === "panorama") return {src: cobrir(w, h, 1, 0.5, 0.5), rotulo: "panorama"};
        if (tipo === "acao") return {src: conter(regiaoAcao(), w, h), rotulo: autoRosto && acaoDet ? "ação (auto)" : "ação"};
        if (tipo === "perto") return {src: cobrir(w, h, 2.4, 0.5, 0.5), rotulo: "close 2,4×"};
        if (tipo === "meiaE") return {src: conter({sx: 0, sy: 0, sw: 0.5, sh: 1}, w, h), rotulo: "metade esquerda"};
        if (tipo === "meiaD") return {src: conter({sx: 0.5, sy: 0, sw: 0.5, sh: 1}, w, h), rotulo: "metade direita"};
        if (tipo === "ref") return {src: cobrir(w, h, 1, 0.5, 0.5), rotulo: "referência · mexa o mouse aqui"};
        var z = tipo === "z5" ? 5 : (tipo === "z3" ? 3.2 : 2);
        return {src: cobrir(w, h, z, foco_x, foco_y), rotulo: z + "× no ponto do mouse"};
    }

    readonly property var celulas: cru
        ? [{x: gap / 2, y: gap / 2, w: width - gap, h: height - gap, sx: area.sx, sy: area.sy, sw: area.sw, sh: area.sh, fit: 1, vivo: true, rotulo: "", dim: 1}]
        : montar(layoutAtual)

    // o espectro: 12 quadros inteiros em 4 tamanhos, cada um com a proporção do vídeo (sem corte nem barra). Linhas, de cima para baixo:
    // 2 grandes (largura toda) · 2 de "2/3 + duas de 1/3 empilhadas" (espelhadas) · 2 linhas de 2 médias. Quem tem mais área colorida
    // fica com os tamanhos maiores; dentro de cada tamanho, a ordem é a das cores. Tudo encolhe junto se a altura da tela não bastar.
    function montarEspectro() {
        var W = width, H = height, g = gap, p = proporcao, tam = [[], [], [], []], i;
        for (i = 0; i < 12; i++) tam[tamEfetivo[i]].push(i);
        var total = (2 + 2 * 2 / 3 + 2 / 2) * W / p, s = Math.min(1, H / total), U = W * s, x0 = (W - U) / 2, y = (H - total * s) / 2, out = [];
        function lente_(x, yy, w, h, faixa) {
            var l = lente("tri:@" + faixa, w - g, h - g);
            var c = celula(x + g / 2, yy + g / 2, w - g, h - g, l.src, l.rotulo, 1, l.filtro);
            c.faixa = faixa;  // qual faixa de cor esta célula mostra (o clique usa)
            out.push(c);
        }
        var hG = U / p, hL = U * 2 / 3 / p, hS = U / 3 / p, hM = U / 2 / p;
        lente_(x0, y, U, hG, tam[0][0]); y += hG;
        lente_(x0, y, U, hG, tam[0][1]); y += hG;
        lente_(x0, y, U * 2 / 3, hL, tam[1][0]); lente_(x0 + U * 2 / 3, y, U / 3, hS, tam[3][0]); lente_(x0 + U * 2 / 3, y + hS, U / 3, hS, tam[3][1]); y += hL;
        lente_(x0, y, U / 3, hS, tam[3][2]); lente_(x0, y + hS, U / 3, hS, tam[3][3]); lente_(x0 + U / 3, y, U * 2 / 3, hL, tam[1][1]); y += hL;
        for (var r = 0; r < 2; r++) {
            lente_(x0, y, U / 2, hM, tam[2][2 * r]); lente_(x0 + U / 2, y, U / 2, hM, tam[2][2 * r + 1]); y += hM;
        }
        return out;
    }

    // âncoras: a parede previsível e justa. 6 lentes IGUAIS (mesmo tamanho, a proporção exata do vídeo, quadro inteiro), uma por família de cor (OKLCH,
    // parede-rosto), empilhadas na ordem padrão (a sua, se você trocou). Cada uma tem ao lado uma coluna com o nome, a % do vídeo, uma barra e o
    // MAPA de onde a cor mora (grade 16×9). Nada na estrutura depende do conteúdo: só os números e o mapa mudam. Cor ausente escurece, não some.
    property var familias: null      // {a, mapa} do parede-rosto: área e mapa de cada família
    property string famJson: ""
    property var ancorasManual: null // disposição fixada pelo usuário: as 6 famílias de cima para baixo; null = a ordem padrão
    property int famSel: -1          // família selecionada pelo 1º clique, esperando o 2º para trocar de lugar
    readonly property var famNomes: ["vermelho", "laranja", "verde", "ciano", "azul", "roxo"]
    // matiz OKLCH e meia largura (graus) de cada família: os mesmos valores de FAMILIAS no parede-rosto (um teste confere)
    readonly property var famMatiz: [28, 85, 145, 200, 255, 322].map(function (g) { return g / 360; })
    readonly property var famMeia: [22, 35, 30, 22, 33, 40].map(function (g) { return g / 360; })
    readonly property var famCor: ["#e5484d", "#f5a524", "#46c35f", "#22c5d6", "#3b82f6", "#a855f7"]  // a cor do nome, da barra e do mapa
    // quais famílias quase não aparecem agora ("1" = ausente): uma string, para só mexer nas lentes quando algo cruza o limite
    readonly property string famAusentes: familias ? familias.a.map(function (a) { return a < 0.01 ? "1" : "0"; }).join("") : "000000"
    // a ordem padrão, de cima para baixo (índices de famNomes): ciano, azul, roxo, verde, vermelho, laranja. Em cima o olhar pouco usado, onde ficam as cores mais
    // raras (ciano ficou cinza 47% do tempo); azul e roxo sobem juntos nos vídeos medidos, então ficam vizinhos. Embaixo, no ponto doce, as mais constantes
    // (vermelho e laranja, presentes >95% do tempo e que também sobem juntas). O verde separa o bloco frio do quente (ele se exclui com o vermelho).
    readonly property var ordemPadrao: [3, 4, 5, 2, 0, 1]
    function telaAncoras() { return ancorasManual || ordemPadrao; }
    function trocarFamilias(a, b) {  // as duas cores trocam de lugar e a disposição inteira fica fixada (salva): é a sua
        var t = telaAncoras().slice(), i = t.indexOf(a), j = t.indexOf(b);
        if (i < 0 || j < 0 || i === j) return;
        t[i] = b; t[j] = a;
        ancorasManual = t;
        var n = copia(); n.ancoras = t; salvo = n; salvar();
    }
    function soltarAncoras() {  // volta à ordem padrão
        ancorasManual = null; famSel = -1;
        var n = copia(); delete n.ancoras; salvo = n; salvar();
    }
    // a geometria: 6 linhas de H/6; a lente tem a proporção do vídeo (w = h·p) e a coluna fica com o resto da largura. Vídeo mais largo que a linha
    // (w > W): a lente ocupa a largura toda e corta um pouco dos lados, sem coluna.
    readonly property var geoAncoras: {
        var h = height / 6, w = Math.min(width, h * proporcao);
        return {h: h, w: w, coluna: width - w >= 0.12 * width};
    }
    function montarAncoras() {
        var g = gap, G = geoAncoras, t = telaAncoras(), out = [];
        t.forEach(function (i, k) {
            var cl = celula(g / 2, k * G.h + g / 2, G.w - g, G.h - g, cobrir(G.w - g, G.h - g, 1, 0.5, 0.5), famNomes[i], famAusentes.charAt(i) === "1" ? 0.45 : 1,
                            {ok: true, sat: -1, contraste: 0.1, matiz: famMatiz[i], tol: famMeia[i] * 1.5});
            cl.familia = i;
            out.push(cl);
        });
        return out;
    }
    // as colunas ao lado das lentes (retângulos na tela): nome, % do vídeo, barra e mapa de onde a cor mora
    readonly property var colunasAncoras: layouts[layoutAtual].nome === "âncoras" && !cru && geoAncoras.coluna
        ? telaAncoras().map(function (i, k) { return {fam: i, x: geoAncoras.w, y: k * geoAncoras.h, w: width - geoAncoras.w, h: geoAncoras.h}; }) : []

    // as células do layout idx na tela inteira (o painel desenha as miniaturas com a mesma conta)
    function montar(idx) {
        if (layouts[idx].nome === "espectro") return montarEspectro();
        if (layouts[idx].nome === "âncoras") return montarAncoras();
        var W = width, H = height, g = gap, out = [], i, j;
        var bandas = layouts[idx].bandas, todos = [];
        bandas.forEach(function (b) { if (b.c) b.c.forEach(function (t) { todos.push(t); }); });
        var fora = redundantes(todos), itens = [], rigida = 0, elastica = 0, nflex = 0;
        // 1ª passada: o que fica e quanto cada faixa pede (faixa sem lente, ou de texto sem texto, some).
        // O panorama é RÍGIDO: tem a altura exata do vídeo, senão deixa de ser o quadro inteiro.
        for (i = 0; i < bandas.length; i++) {
            var b = bandas[i], c = b.c ? b.c.filter(function (t) { return !fora[t]; }) : null;
            if (b.c && c.length === 0) continue;
            var it = {b: b, c: c, h: -1, rigida: false};
            if (b.c && c.length === 1 && c[0] === "panorama") { it.h = (W - g) / proporcao + g; it.rigida = true; }
            else if (b.c && c.every(function (t) { return t.indexOf("tri:") === 0 && t.charAt(4) !== "@"; })) { it.h = (W / c.length - g) / proporcao + g; it.rigida = true; }  // cada lente é o quadro inteiro, então a faixa tem a altura dele
            else if (b.auto) { it.h = alturaAuto(c); if (it.h <= 0) continue; }
            else if (b.h > 0) it.h = b.h * H;
            if (it.h < 0) nflex++; else if (it.rigida) rigida += it.h; else elastica += it.h;
            itens.push(it);
        }
        // 2ª passada: a faixa flexível leva a sobra; sem flexível, as elásticas dividem a sobra; o rígido nunca estica
        var minFlex = 0.12 * H, livre = H - rigida, escala = 1, porFlex = 0;
        if (nflex > 0) {
            if (elastica + nflex * minFlex <= livre) porFlex = (livre - elastica) / nflex;
            else { escala = Math.max((livre - nflex * minFlex) / Math.max(elastica, 1), 0.2); porFlex = minFlex; }
        } else if (elastica > 0) {
            escala = Math.max(livre / elastica, 0.2);
        }
        var y = (nflex === 0 && elastica === 0) ? Math.max((H - rigida) / 2, 0) : 0;  // só o rígido: centrado na altura
        for (i = 0; i < itens.length; i++) {
            var qi = itens[i], bh = qi.h < 0 ? porFlex : (qi.rigida ? qi.h : qi.h * escala);
            if (qi.b.amb) {
                out = out.concat(fatias(y, bh, qi.b.amb, qi.b.dim === undefined ? 1 : qi.b.dim));
            } else {
                var w = W / qi.c.length, ordem = ordenar(qi.c);
                for (j = 0; j < ordem.length; j++) {
                    var cw = w - g, ch = bh - g, l = lente(ordem[j], cw, ch);
                    out.push(celula(j * w + g / 2, y + g / 2, cw, ch, l.src, l.rotulo, 1, l.filtro));
                }
            }
            y += bh;
        }
        return out;
    }
    // a lente de referência da lupa: o quadro inteiro, onde o mouse aponta (não é um índice fixo: o ambiente tem 5 células)
    readonly property var celulaRef: celulas.find(function (c) { return c.rotulo.indexOf("referência") === 0; }) || null
    readonly property var vazia: ({x: width / 2, y: height / 2, w: 0, h: 0, sx: 0, sy: 0, sw: 1, sh: 1, fit: 0, vivo: false, rotulo: "", dim: 1, filtro: null})
    readonly property bool rotulos: rotulosFixos || dica.opacity > 0.05

    function salvar() {
        var x = new XMLHttpRequest();
        x.open("PUT", arquivoLentes);
        x.send(JSON.stringify(salvo));
    }

    function irLayout(i) { layoutAtual = i; cru = false; }

    function copia() { return JSON.parse(JSON.stringify(salvo)); }

    function marcar(slot, r) {  // r em frações do vídeo (ou da janela, para "video")
        var n = copia(), reg = {sx: r.sx, sy: r.sy, sw: r.sw, sh: r.sh};
        if (slot === "video") {
            n.video = reg;
        } else {
            n.perfis = n.perfis || {};
            n.perfis[efetivo] = n.perfis[efetivo] || {};
            n.perfis[efetivo][slot] = Object.assign({}, perfilAtual.slots[slot], reg);
        }
        salvo = n;
        salvar();
    }

    function definirAutoTexto(v) {
        autoTexto = v;
        var n = copia();
        n.autoTexto = v;
        salvo = n;
        salvar();
    }

    function zerarPerfil() {
        var n = copia();
        if (n.perfis) delete n.perfis[efetivo];
        salvo = n;
        salvar();
    }

    function trocarPerfil(nome) {
        if (nome !== "auto" && !perfis[nome]) return;
        perfil = nome;
        layoutAtual = Math.min(layoutAtual, layouts.length - 1);
        var n = copia();
        n.perfil = nome;
        salvo = n;
        salvar();
    }

    Component.onCompleted: {
        var x = new XMLHttpRequest();
        x.open("GET", Qt.resolvedUrl("captura.json"), false);
        x.send();
        var j = JSON.parse(x.responseText);
        raiz.no = j.no;
        raiz.fdPortal = j.fd;
        raiz.estadoUrl = j.estado;
        raiz.runtimeDir = j.runtime;
        var l = new XMLHttpRequest();
        l.open("GET", arquivoLentes, false);
        try {
            l.send();
            if (l.responseText) {
                salvo = JSON.parse(l.responseText);
                if (salvo.perfil && (salvo.perfil === "auto" || perfis[salvo.perfil])) perfil = salvo.perfil;
                if (salvo.autoTexto === false) autoTexto = false;
                if (Array.isArray(salvo.ancoras) && salvo.ancoras.length === 6 && salvo.ancoras.slice().sort().join() === "0,1,2,3,4,5") ancorasManual = salvo.ancoras;
            }
        } catch (e) { }
        escreverArea();  // o detector precisa da área desde o começo, não só quando ela mudar
        dica.mostrar();
    }

    PipeWireSourceItem {
        id: fonte
        nodeId: raiz.no
        fd: raiz.fdPortal
        width: streamSize.width > 0 ? streamSize.width : 1920
        height: streamSize.height > 0 ? streamSize.height : 1080
        x: -width - 10  // fora da janela: só alimenta as células
    }

    // miniatura do quadro para o detector de rosto (parede-rosto): salva em memória 4 vezes por segundo
    Item {
        id: amostra
        x: -2000
        width: 480
        height: Math.round(480 * fonte.height / fonte.width)
        ShaderEffectSource { anchors.fill: parent; sourceItem: fonte; live: true }
        Timer {
            interval: 400
            running: raiz.autoRosto && fonte.ready
            repeat: true
            onTriggered: amostra.grabToImage(function (r) { r.saveToFile(raiz.runtimeDir + "/quadro.jpg"); })
        }
    }

    // miniatura maior, mais rara, para ler texto (OCR) e achar blocos de texto
    Item {
        id: amostraGrande
        x: -2000
        y: 800
        width: 960
        height: Math.round(960 * fonte.height / fonte.width)
        ShaderEffectSource { anchors.fill: parent; sourceItem: fonte; live: true }
        Timer {
            interval: 3000
            running: raiz.autoRosto && raiz.autoTexto && fonte.ready  // sem texto automático, nem lê (poupa CPU)
            repeat: true
            onTriggered: amostraGrande.grabToImage(function (r) { r.saveToFile(raiz.runtimeDir + "/quadro-grande.jpg"); })
        }
    }

    Repeater {
        model: raiz.total
        delegate: Item {
            id: cel
            required property int index
            readonly property var alvo: index < raiz.celulas.length ? raiz.celulas[index] : raiz.vazia
            x: alvo.x; y: alvo.y; width: alvo.w; height: alvo.h
            opacity: alvo.vivo ? alvo.dim : 0
            property real sx_: alvo.sx
            property real sy_: alvo.sy
            property real sw_: alvo.sw
            property real sh_: alvo.sh
            property real fit_: alvo.fit
            clip: true
            // filtro de cor: só vira camada (uma passada a mais na GPU) quando há filtro para esta célula
            // o da própria lente (tricromia) ou o global (F), que no "foco" poupa a lente maior
            readonly property var filtroCel: alvo.filtro ? alvo.filtro
                : (raiz.filtro !== 0 && (!raiz.filtroAtual.foco || index !== raiz.celulaMaior) ? raiz.filtroAtual : null)
            layer.enabled: filtroCel !== null
            layer.effect: ShaderEffect {
                fragmentShader: "cor.frag.qsb"   // ao lado do replicas.qml (compilado de cor.frag)
                property real sat: (cel.filtroCel || {}).sat || 0
                property real contraste: (cel.filtroCel || {}).contraste || 0
                property real brilho: (cel.filtroCel || {}).brilho || 0
                property real forcaTinta: (cel.filtroCel || {}).forca || 0
                property real matiz: (cel.filtroCel || {}).matiz === undefined ? -1 : cel.filtroCel.matiz
                property real tolerancia: (cel.filtroCel || {}).tol || 0.08
                property real espaco: (cel.filtroCel || {}).ok ? 1 : 0
                property color tinta: (cel.filtroCel || {}).tinta || "white"
            }

            Behavior on x { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
            Behavior on y { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
            Behavior on width { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
            Behavior on height { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
            Behavior on opacity { NumberAnimation { duration: 260 } }
            Behavior on sx_ { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
            Behavior on sy_ { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
            Behavior on sw_ { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
            Behavior on sh_ { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
            Behavior on fit_ { NumberAnimation { duration: 300 } }

            // a parte do quadro escolhida para esta célula
            ShaderEffectSource {
                anchors.fill: parent
                visible: cel.fit_ < 0.99
                sourceItem: fonte
                live: true
                textureSize: Qt.size(Math.max(1, Math.round(cel.alvo.w)), Math.max(1, Math.round(cel.alvo.h)))  // tamanho final da célula (não o animado: realocaria a cada quadro)
                sourceRect: Qt.rect(cel.sx_ * fonte.width, cel.sy_ * fonte.height, cel.sw_ * fonte.width, cel.sh_ * fonte.height)
            }

            // âncoras: a cor escolhida pelo 1º clique, esperando o 2º
            Rectangle {
                anchors.fill: parent
                visible: cel.alvo.familia !== undefined && cel.alvo.familia === raiz.famSel
                color: "transparent"
                border.width: 5
                border.color: "white"
            }

            // vídeo cru: o quadro inteiro sobre o próprio fundo desfocado
            Item {
                anchors.fill: parent
                visible: cel.fit_ > 0.01
                opacity: cel.fit_
                ShaderEffectSource {
                    id: fundo
                    anchors.fill: parent
                    visible: false
                    sourceItem: fonte
                    live: true
                    // o vídeo todo esticado até preencher: só a distribuição de cor (como o modo ambiente do YouTube), sem ampliar o centro
                    sourceRect: Qt.rect(raiz.area.sx * fonte.width, raiz.area.sy * fonte.height, raiz.area.sw * fonte.width, raiz.area.sh * fonte.height)
                }
                MultiEffect {
                    anchors.fill: parent
                    source: fundo
                    blurEnabled: true
                    blurMax: 64
                    blur: 1.0
                    brightness: -0.42
                }
                ShaderEffectSource {
                    anchors.centerIn: parent
                    readonly property real rw: raiz.area.sw * fonte.width
                    readonly property real rh: raiz.area.sh * fonte.height
                    readonly property real escala: Math.min(cel.width / rw, cel.height / rh)
                    width: rw * escala
                    height: rh * escala
                    sourceItem: fonte
                    live: true
                    sourceRect: Qt.rect(raiz.area.sx * fonte.width, raiz.area.sy * fonte.height, rw, rh)
                }
            }

            // rótulo da lente
            Rectangle {
                visible: raiz.rotulos && cel.alvo.rotulo !== ""
                x: 8; y: 8
                width: rotuloTexto.width + 14
                height: rotuloTexto.height + 6
                radius: 5
                color: "#b3000000"
                Text { id: rotuloTexto; anchors.centerIn: parent; color: "#f2f2f2"; font.pixelSize: 15; text: cel.alvo.rotulo }
            }
        }
    }

    // lupa: o retângulo mostra o que a primeira ampliação enxerga
    Repeater {
        model: raiz.layouts[raiz.layoutAtual].nome === "lupa" && raiz.pecas && !raiz.cru && !raiz.editando ? 1 : 0
        delegate: Rectangle {
            readonly property var ref: raiz.celulaRef || raiz.vazia
            readonly property real fw: 1 / 5
            x: ref.x + Math.min(Math.max(raiz.foco_x - fw / 2, 0), 1 - fw) * ref.w
            y: ref.y + Math.min(Math.max(raiz.foco_y - fw / 2, 0), 1 - fw) * ref.h
            width: ref.w * fw
            height: ref.h * fw
            color: "transparent"
            border.color: "#ffd24a"
            border.width: 2
            radius: 3
        }
    }

    // âncoras: a coluna de cada cor (nome, %, barra, mapa de onde ela mora)
    Repeater {
        model: raiz.colunasAncoras
        delegate: Rectangle {
            id: coluna
            required property var modelData
            readonly property string mapa: raiz.familias ? raiz.familias.mapa[modelData.fam] : ""
            readonly property real area: raiz.familias ? raiz.familias.a[modelData.fam] : 0
            readonly property color cor: raiz.famCor[modelData.fam]
            x: modelData.x; y: modelData.y; width: modelData.w; height: modelData.h
            color: "#121212"
            border.width: raiz.famSel === modelData.fam ? 5 : 0
            border.color: "white"
            Text {
                x: 14; y: 12
                text: raiz.famNomes[modelData.fam] + "  " + Math.round(coluna.area * 100) + "%"
                color: "white"; font.pixelSize: Math.max(14, coluna.height * 0.06); font.bold: true
            }
            Rectangle {  // a barra: 40% do vídeo da cor enche a barra
                x: 14; y: coluna.height * 0.06 + 28; height: 12; radius: 3
                width: Math.min(coluna.area / 0.4, 1) * (coluna.width - 28)
                color: coluna.cor
            }
            Canvas {  // o mapa: grade 16×9 do vídeo; mais forte onde mais da cor
                id: mapaTela
                x: 14; y: coluna.height * 0.06 + 56
                width: coluna.width - 28; height: width * 9 / 16
                onPaint: {
                    var c = getContext("2d"), m = coluna.mapa, cw = width / 16, ch = height / 9;
                    c.clearRect(0, 0, width, height);
                    c.fillStyle = "#1c1c1c";
                    c.fillRect(0, 0, width, height);
                    c.fillStyle = Qt.rgba(coluna.cor.r, coluna.cor.g, coluna.cor.b, 1);
                    for (var k = 0; k < m.length; k++) {
                        c.globalAlpha = Math.pow(parseInt(m.charAt(k)) / 9, 0.8);
                        if (c.globalAlpha > 0.02) c.fillRect((k % 16) * cw, Math.floor(k / 16) * ch, cw + 0.5, ch + 0.5);
                    }
                    c.globalAlpha = 1;
                }
                Connections { target: coluna; function onMapaChanged() { mapaTela.requestPaint(); } }
            }
        }
    }

    // espectro interativo: clique esquerdo puxa a lente para um tamanho maior (a que ocupava o lugar desce); direito solta todas
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        enabled: raiz.layouts[raiz.layoutAtual].nome === "espectro" && !raiz.cru && !raiz.editando
        cursorShape: Qt.PointingHandCursor
        onClicked: (m) => {
            if (m.button === Qt.RightButton) { raiz.fixados = []; return; }
            var c = raiz.celulas.find(function (c) { return m.x >= c.x && m.x <= c.x + c.w && m.y >= c.y && m.y <= c.y + c.h; });
            if (c && c.faixa !== undefined) raiz.promover(c.faixa);
        }
    }

    // âncoras: clique numa cor e depois noutra troca as duas de lugar (a disposição fica fixada e salva); clique na mesma cancela; direito volta ao automático
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        enabled: raiz.layouts[raiz.layoutAtual].nome === "âncoras" && !raiz.cru && !raiz.editando
        cursorShape: Qt.PointingHandCursor
        onClicked: (m) => {
            if (m.button === Qt.RightButton) { raiz.soltarAncoras(); return; }
            var dentro = function (c) { return m.x >= c.x && m.x <= c.x + c.w && m.y >= c.y && m.y <= c.y + c.h; };
            var c = raiz.celulas.find(dentro) || raiz.colunasAncoras.find(dentro), fam = c ? (c.familia !== undefined ? c.familia : c.fam) : undefined;
            if (fam === undefined || fam === raiz.famSel) raiz.famSel = -1;
            else if (raiz.famSel < 0) raiz.famSel = fam;
            else { raiz.trocarFamilias(raiz.famSel, fam); raiz.famSel = -1; }
        }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        enabled: raiz.layouts[raiz.layoutAtual].nome === "lupa" && !raiz.cru && !raiz.editando
        onPositionChanged: (m) => {
            var r = raiz.celulaRef;
            if (r && m.y >= r.y && m.y <= r.y + r.h) {
                raiz.foco_x = Math.min(Math.max((m.x - r.x) / r.w, 0), 1);
                raiz.foco_y = Math.min(Math.max((m.y - r.y) / r.h, 0), 1);
            }
        }
    }

    // editor de lentes: o quadro cru grande; arraste um retângulo e aperte o número da lente
    Item {
        id: editor
        anchors.fill: parent
        visible: raiz.editando
        z: 100
        property rect sel: Qt.rect(0, 0, 0, 0)
        property bool modoVideo: false   // V: mostra a janela inteira para marcar onde está o vídeo
        readonly property real fw: raiz.width - 40
        readonly property real fh: fw / (modoVideo ? fonte.width / fonte.height : raiz.proporcao)
        readonly property real ox: 20
        readonly property real oy: (raiz.height - fh) / 2
        Rectangle { anchors.fill: parent; color: "#f0000000" }
        ShaderEffectSource {
            x: editor.ox; y: editor.oy; width: editor.fw; height: editor.fh
            sourceItem: fonte
            live: true
            sourceRect: editor.modoVideo ? Qt.rect(0, 0, fonte.width, fonte.height)
                                         : Qt.rect(raiz.area.sx * fonte.width, raiz.area.sy * fonte.height, raiz.area.sw * fonte.width, raiz.area.sh * fonte.height)
        }
        Rectangle {  // a área do vídeo atual, vista na janela inteira
            visible: editor.modoVideo
            x: editor.ox + raiz.area.sx * editor.fw; y: editor.oy + raiz.area.sy * editor.fh
            width: raiz.area.sw * editor.fw; height: raiz.area.sh * editor.fh
            color: "transparent"; border.color: "#4ade80"; border.width: 2
        }
        Repeater {
            model: editor.modoVideo ? [] : raiz.slotsAtuais
            delegate: Rectangle {
                required property string modelData
                required property int index
                readonly property var r: raiz.regiao(modelData)
                x: editor.ox + r.sx * editor.fw; y: editor.oy + r.sy * editor.fh
                width: r.sw * editor.fw; height: r.sh * editor.fh
                color: "transparent"
                border.color: raiz.marcada(modelData) ? "#4ade80" : (raiz.autoRegiao(modelData) ? "#60a5fa" : "#80ffffff")
                border.width: 2
                Text { x: 4; y: 2; color: parent.border.color; font.pixelSize: 15; text: (index + 1) + " · " + raiz.perfilAtual.slots[modelData].nome }
            }
        }
        Rectangle {
            x: editor.sel.x; y: editor.sel.y; width: editor.sel.width; height: editor.sel.height
            color: "#33ffd24a"; border.color: "#ffd24a"; border.width: 2
        }
        MouseArea {
            property real x0: 0
            property real y0: 0
            anchors.fill: parent
            onPressed: (m) => { x0 = m.x; y0 = m.y; editor.sel = Qt.rect(m.x, m.y, 0, 0); }
            onPositionChanged: (m) => {
                var cx = Math.min(Math.max(m.x, editor.ox), editor.ox + editor.fw), cy = Math.min(Math.max(m.y, editor.oy), editor.oy + editor.fh);
                var ax = Math.min(Math.max(x0, editor.ox), editor.ox + editor.fw), ay = Math.min(Math.max(y0, editor.oy), editor.oy + editor.fh);
                editor.sel = Qt.rect(Math.min(ax, cx), Math.min(ay, cy), Math.abs(cx - ax), Math.abs(cy - ay));
            }
        }
        Text {
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 60 }
            color: "white"; font.pixelSize: 20; horizontalAlignment: Text.AlignHCenter
            text: editor.modoVideo ? "ÁREA DO VÍDEO\narraste um retângulo em volta do vídeo (sem a página) · V confirma · Esc volta"
                                   : "EDITOR · perfil " + raiz.perfilAtual.nome + "\narraste e aperte o número da lente (1-" + raiz.slotsAtuais.length
                                     + ") · V área do vídeo · X zera este perfil · E ou Esc sai"
        }
    }

    // dica: aparece ao trocar de layout e some sozinha
    Rectangle {
        id: dica
        function mostrar() { opacity = 1; apagar.restart(); }
        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 22 }
        width: texto.width + 28
        height: texto.height + 14
        radius: 10
        color: "#d9000000"
        opacity: 0
        z: 200
        Behavior on opacity { NumberAnimation { duration: 400 } }
        Timer { id: apagar; interval: 3500; onTriggered: dica.opacity = 0 }
        Text {
            id: texto
            anchors.centerIn: parent
            color: "white"
            font.pixelSize: 17
            horizontalAlignment: Text.AlignHCenter
            text: (raiz.perfil === "auto" ? "auto → " : "") + raiz.perfilAtual.nome + "  ·  " + (raiz.cru ? "vídeo cru" : raiz.layouts[raiz.layoutAtual].nome)
                  + (raiz.pecas ? "" : "  ·  paredão: quadro inteiro em cada célula")
                  + (raiz.layouts[raiz.layoutAtual].nome === "espectro" ? (raiz.espectroFixo ? "  ·  cores fixas" : "  ·  cores adaptativas") : "")
                  + (raiz.filtro !== 0 ? "  ·  filtro: " + raiz.filtroAtual.nome : "") + (raiz.cinema ? "  ·  cinema (cortes)" : "")
                  + (raiz.rosto && raiz.autoRosto ? "  ·  rosto auto" : "") + (raiz.autoTexto ? "  ·  texto auto" : "  ·  texto manual")
                  + "\nmouse no topo ou M abre o painel (botões e teclas) · Esc fecha"
        }
    }

    // o rosto detectado pelo parede-rosto (rosto.json): só atualiza se mexeu o bastante, para não refazer as lentes à toa
    Timer {
        interval: 250
        running: true
        repeat: true
        onTriggered: {
            var x = new XMLHttpRequest();
            x.open("GET", raiz.estadoUrl + "/rosto.json", false);
            try { x.send(); } catch (e) { return; }
            if (!x.responseText) return;
            var r;
            try { r = JSON.parse(x.responseText); } catch (e) { return; }
            raiz.textos = r.texto || [];
            raiz.vazios = r.vazios || [];
            var v = r.video ? {sx: r.video.x, sy: r.video.y, sw: r.video.w, sh: r.video.h} : null;
            if (JSON.stringify(v) !== JSON.stringify(raiz.videoAuto)) raiz.videoAuto = v;
            raiz.cinema = !!r.cinema;
            if (r.cena !== raiz.cenaId) { raiz.cenaId = r.cena; if (!raiz.espectroFixo) raiz.fixados = []; }  // no mapa fixo os cliques ficam até você soltar
            var novas = r.espectro || null, velhas = raiz.bandasCor;  // só troca se alguma faixa andou ou mudou de tamanho: as lentes não piscam à toa
            var mudou = !novas !== !velhas;
            if (novas && velhas) mudou = novas.some(function (b, i) { return b.tam !== velhas[i].tam || Math.abs(b.i - velhas[i].i) > 0.006 || Math.abs(b.l - velhas[i].l) > 0.006; });
            if (mudou) raiz.bandasCor = novas;
            var fj = r.familias ? JSON.stringify(r.familias) : "";  // só troca se algo mudou (o detector já arredonda: sem tremor)
            if (fj !== raiz.famJson) { raiz.famJson = fj; raiz.familias = r.familias || null; }
            if (raiz.cinema) {  // filme/série/desenho: o perfil é o de filme e nada de seguir rosto ou movimento
                raiz.acaoDet = null;
                if (raiz.rosto !== null) raiz.rosto = null;
                raiz.escolhaAuto = "filme";
                return;
            }
            if (raiz.escolhaAuto === "filme") raiz.escolhaAuto = "jogo";  // saiu do cinema: o tamanho do rosto decide de novo
            raiz.acaoDet = r.acao || null;
            if (!r.ok) { if (raiz.rosto !== null) raiz.rosto = null; return; }
            var a = raiz.rosto;
            if (!a || Math.abs(a.x - r.x) > 0.004 || Math.abs(a.y - r.y) > 0.004 || Math.abs(a.w - r.w) > 0.004 || Math.abs(a.h - r.h) > 0.004
                    || JSON.stringify(a.cam) !== JSON.stringify(r.cam))
                raiz.rosto = r;
            var fwv = r.w / raiz.area.sw;  // rosto grande = apresentador; pequeno = câmera num canto (streamer); no meio, mantém (histerese)
            if (fwv > 0.17 && raiz.escolhaAuto !== "apresentador") raiz.escolhaAuto = "apresentador";
            else if (fwv < 0.12 && raiz.escolhaAuto !== "jogo") raiz.escolhaAuto = "jogo";
        }
    }

    // controle externo (parede replicas layout N | perfil NOME | cru | pecas | editar | rotulos | lente ...): controle.json
    Timer {
        property string ultimo: ""
        interval: 300
        running: true
        repeat: true
        onTriggered: {
            var x = new XMLHttpRequest();
            x.open("GET", raiz.estadoUrl + "/controle.json", false);
            try { x.send(); } catch (e) { return; }
            if (!x.responseText || x.responseText === ultimo) return;
            ultimo = x.responseText;
            var c = JSON.parse(x.responseText);
            if (c.perfil !== undefined) raiz.trocarPerfil(c.perfil);
            if (c.layout !== undefined) raiz.irLayout(Math.min(c.layout, raiz.layouts.length - 1));
            if (c.cru !== undefined) raiz.cru = c.cru;
            if (c.pecas !== undefined) raiz.pecas = c.pecas;
            if (c.editar !== undefined) raiz.editando = c.editar;
            if (c.painel !== undefined) { painel.aberto = c.painel; painel.fixo = c.painel; }
            if (c.rotulos !== undefined) raiz.rotulosFixos = c.rotulos;
            if (c.auto !== undefined) raiz.autoRosto = c.auto;
            if (c.coresFixas !== undefined) { raiz.espectroFixo = c.coresFixas; raiz.fixados = []; }
            if (c.promover !== undefined) raiz.promover(c.promover);   // o mesmo que clicar na lente dessa faixa (0-11)
            if (c.soltar) raiz.fixados = [];
            if (c.trocar !== undefined) { if (c.trocar === "soltar") raiz.soltarAncoras(); else raiz.trocarFamilias(c.trocar[0], c.trocar[1]); }  // como clicar nas duas cores
            if (c.filtroCor !== undefined) raiz.filtroCor(c.filtroCor.modo, c.filtroCor.cor);
            if (c.filtro !== undefined) raiz.filtro = Math.min(Math.max(c.filtro, 0), raiz.filtros.length - 1);
            if (c.texto !== undefined) raiz.definirAutoTexto(c.texto);
            if (c.marcar !== undefined) raiz.marcar(c.marcar.slot, c.marcar);
            dica.mostrar();
        }
    }

    // painel de controle: mouse no topo (a faixa de menor valor da parede) ou M; M deixa fixo, Esc fecha
    component Botao: Rectangle {
        id: bt
        property string texto
        property string sub: ""
        property string tecla: ""
        property bool ativo: false
        property string ajuda: ""
        signal clicado
        signal ajudando(string texto, bool dentro)
        implicitHeight: 62
        radius: 12
        color: ativo ? "#2f6df6" : (ma.containsMouse ? "#323744" : "#23262e")
        border.color: ativo ? "#8fb2ff" : "#2e323c"
        Behavior on color { ColorAnimation { duration: 120 } }
        Column {
            anchors { left: parent.left; leftMargin: 14; right: parent.right; rightMargin: 40; verticalCenter: parent.verticalCenter }
            spacing: 1
            Text { width: parent.width; elide: Text.ElideRight; text: bt.texto; color: "white"; font.pixelSize: 18; font.bold: bt.ativo }
            Text { visible: bt.sub !== ""; width: parent.width; elide: Text.ElideRight; text: bt.sub; color: bt.ativo ? "#dbe6ff" : "#8b92a3"; font.pixelSize: 13 }
        }
        Rectangle {
            visible: bt.tecla !== ""
            anchors { right: parent.right; rightMargin: 10; top: parent.top; topMargin: 10 }
            width: Math.max(24, kt.width + 12); height: 24; radius: 6
            color: "#0f1115"; border.color: "#3a3f4b"
            Text { id: kt; anchors.centerIn: parent; text: bt.tecla; color: "#c7cbd6"; font.pixelSize: 13; font.family: "monospace" }
        }
        MouseArea {
            id: ma
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: bt.clicado()
            onContainsMouseChanged: bt.ajudando(bt.ajuda, containsMouse)
        }
    }

    MouseArea {  // faixa fina no topo que chama o painel
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 40
        z: 290
        hoverEnabled: true
        enabled: !raiz.editando && !painel.aberto
        onEntered: painel.aberto = true
    }

    Rectangle {
        id: painel
        property bool aberto: false
        property bool fixo: false
        readonly property var nomesPerfil: ({auto: "auto", apresentador: "apresentador", jogo: "jogo", codigo: "código", filme: "filme"})
        readonly property var teclasModo: ["Z", "Espaço", "A", "T", "L", "E"]
        function fechar() { aberto = false; fixo = false; }
        property string ajudaHover: ""
        function ajudar(t, dentro) { if (dentro) ajudaHover = t; else if (ajudaHover === t) ajudaHover = ""; }
        readonly property var descPerfil: ({
            auto: "Escolhe o perfil sozinho pelo tamanho do rosto no quadro: rosto grande é apresentador, câmera pequena num canto é jogo/streamer.",
            apresentador: "Uma pessoa falando para a câmera (podcast, aula, entrevista): o rosto fica grande e o resto vira apoio.",
            jogo: "Gameplay com a câmera do streamer num canto: câmera, cantos do jogo (vida, mapa), texto e onde há ação.",
            codigo: "Código, slides ou terminal: o texto é o que importa, então as lentes ampliam metades, terminal e barra lateral.",
            filme: "Filme ou série: o quadro em terços, a legenda sempre à vista e onde a cena se mexe."
        })
        readonly property var descLayout: ({
            "assistir": "Panorama no meio e, no ponto doce de baixo, o que você consome: rosto, ação e texto.",
            "expressão": "Olhos e boca ampliados para ler a expressão de quem fala.",
            "foco": "O rosto grande no ponto doce, com o panorama abaixo.",
            "metades": "O quadro dividido em esquerda e direita, ampliadas.",
            "cantos": "Os três cantos do jogo (HUD, mapa, vida) em lentes próprias.",
            "terminal": "A faixa do terminal ampliada, com o resto do código acima.",
            "painéis": "Barra lateral, topo e terminal cada um na sua lente.",
            "cinema": "O filme em terços (esquerda, centro, direita) com a legenda embaixo.",
            "ação": "Onde a cena se mexe ganha uma lente grande, acompanhando o movimento.",
            "close": "Uma ampliação do centro da cena, para ver detalhe.",
            "tricromia": "O quadro inteiro três vezes, empilhado: só o vermelho, só o azul e só o verde ficam coloridos.",
            "espectro": "12 lentes com o quadro inteiro, uma por cor, sempre no mesmo lugar para você decorar o mapa. Clique sobe a lente de tamanho (a de cima desce); clique direito solta. C troca para as faixas adaptativas, que seguem as cores da cena.",
            "paredão": "O mesmo quadro remontado em ×5 a ×1 peças; a abstração cresce para cima.",
            "âncoras": "Estrutura fixa, só quadros inteiros: 6 cores, cada uma no seu lugar. As 3 que mais preenchem o vídeo (média de minutos) ficam na largura toda, as outras em metades, e a cena colorida de referência fica pequena no canto de cima. O contorno marca onde a cor mora. Clique numa cor e depois noutra para trocá-las de lugar (a disposição fica fixada); clique direito volta à ordem padrão.",
            "lupa": "Mexa o mouse sobre a lente de referência: as ampliações (5×, 3,2×, 2×) seguem o ponto."
        })
        readonly property string ajudaPadrao: "Perfil em uso: " + raiz.perfilAtual.nome + (raiz.perfil === "auto" ? " (escolhido pelo auto)" : "") + ". "
            + descPerfil[raiz.efetivo] + "  Lentes: " + Object.keys(raiz.perfilAtual.slots).map(function (k) { return raiz.perfilAtual.slots[k].nome; }).join(", ") + "."
        visible: y > -height
        y: aberto && !raiz.editando ? 0 : -height
        Behavior on y { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        width: parent.width
        height: conteudo.height + 36
        z: 300
        color: "#f2101216"
        bottomLeftRadius: 20; bottomRightRadius: 20
        border.color: "#2a2e38"

        MouseArea { anchors.fill: parent; hoverEnabled: true }  // engole o mouse: a lupa embaixo não deve mexer
        HoverHandler {  // vê o mouse mesmo sobre os botões (um MouseArea pai perderia o hover para eles)
            id: sobre
            onHoveredChanged: if (hovered) esconder.stop(); else if (!painel.fixo) esconder.restart()
        }
        Timer { id: esconder; interval: 3000; onTriggered: if (!sobre.hovered && !painel.fixo) painel.aberto = false }

        Column {
            id: conteudo
            x: 28; y: 18
            width: parent.width - 56
            spacing: 14

            Row {
                width: parent.width
                Text {
                    width: parent.width - fixar.width
                    anchors.verticalCenter: parent.verticalCenter
                    color: "#c7cbd6"; font.pixelSize: 15; elide: Text.ElideRight
                    text: "<b>lenswall</b>  ·  perfil " + raiz.perfilAtual.nome + (raiz.perfil === "auto" ? " (auto)" : "")
                          + "  ·  " + (raiz.cru ? "vídeo cru" : raiz.layouts[raiz.layoutAtual].nome)
                }
                Botao {
                    id: fixar
                    width: 150; implicitHeight: 34
                    texto: painel.fixo ? "fixo" : "fixar"; tecla: "M"; ativo: painel.fixo
                    ajuda: "Fixar: mantém o painel aberto (senão ele fecha 3 s depois de você tirar o mouse). Tecla M."
                    onAjudando: (t, d) => painel.ajudar(t, d)
                    onClicado: painel.fixo = !painel.fixo
                }
            }

            Text { text: "PERFIL  (o tipo de vídeo decide as lentes)"; color: "#7d8496"; font.pixelSize: 12; font.letterSpacing: 1.5 }
            Row {
                spacing: 8
                Repeater {
                    model: raiz.ordemPerfis
                    delegate: Botao {
                        required property string modelData
                        width: (conteudo.width - 32) / 5
                        texto: painel.nomesPerfil[modelData]
                        sub: modelData === "auto" ? "agora: " + painel.nomesPerfil[raiz.escolhaAuto] : ""
                        tecla: modelData === "auto" ? "P" : ""
                        ativo: raiz.perfil === modelData
                        ajuda: (modelData === "auto" ? "Auto: " : "Perfil " + painel.nomesPerfil[modelData] + ": ") + painel.descPerfil[modelData]
                              + (modelData === "auto" ? " Agora: " + painel.nomesPerfil[raiz.escolhaAuto] + "." : "  Lentes: "
                                 + Object.keys(raiz.perfis[modelData].slots).map(function (k) { return raiz.perfis[modelData].slots[k].nome; }).join(", ") + ".")
                        onAjudando: (t, d) => painel.ajudar(t, d)
                        onClicado: raiz.trocarPerfil(modelData)
                    }
                }
            }

            Text { text: "LAYOUT  (cada miniatura é o desenho real das lentes)"; color: "#7d8496"; font.pixelSize: 12; font.letterSpacing: 1.5 }
            Row {
                spacing: 8
                Repeater {
                    model: painel.aberto ? raiz.layouts.map(function (l, i) { return {nome: l.nome, cs: raiz.montar(i)}; }) : []
                    delegate: Rectangle {
                        id: miniatura
                        required property var modelData
                        required property int index
                        readonly property bool ativo: !raiz.cru && raiz.layoutAtual === index
                        readonly property real esc: 0.075
                        width: (conteudo.width - 32) / 5
                        height: raiz.height * esc + 62
                        radius: 12
                        color: ativo ? "#1c2a4d" : (mm.containsMouse ? "#2a2e38" : "#1b1e25")
                        border.color: ativo ? "#8fb2ff" : "#2e323c"
                        border.width: ativo ? 2 : 1
                        Rectangle {
                            id: tela
                            anchors { top: parent.top; topMargin: 10; horizontalCenter: parent.horizontalCenter }
                            width: raiz.width * miniatura.esc; height: raiz.height * miniatura.esc
                            color: "#07080a"; radius: 3
                            Repeater {
                                model: miniatura.modelData.cs
                                delegate: Rectangle {
                                    required property var modelData
                                    visible: modelData.vivo
                                    x: modelData.x * miniatura.esc; y: modelData.y * miniatura.esc
                                    width: modelData.w * miniatura.esc; height: modelData.h * miniatura.esc
                                    radius: 2
                                    color: modelData.dim < 1 || modelData.rotulo.indexOf("ambiente") === 0 ? "#3b414f" : (modelData.fit === 1 ? "#5b7fd6" : "#7aa2f7")
                                }
                            }
                        }
                        Text {
                            anchors { bottom: parent.bottom; bottomMargin: 8; horizontalCenter: parent.horizontalCenter }
                            text: (miniatura.index + 1) + "  " + miniatura.modelData.nome
                            color: miniatura.ativo ? "white" : "#aeb4c2"; font.pixelSize: 15; font.bold: miniatura.ativo
                        }
                        MouseArea {
                            id: mm
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: raiz.irLayout(miniatura.index)
                            onContainsMouseChanged: painel.ajudar("Layout " + miniatura.modelData.nome + ": " + (painel.descLayout[miniatura.modelData.nome] || ""), containsMouse)
                        }
                    }
                }
            }

            Text { text: "MODOS"; color: "#7d8496"; font.pixelSize: 12; font.letterSpacing: 1.5 }
            Grid {
                columns: 3; spacing: 8
                readonly property real larg: (conteudo.width - 16) / 3
                Botao { width: parent.larg; texto: "Paredão"; sub: "o quadro inteiro em cada célula"; tecla: "Z"; ativo: !raiz.pecas; ajuda: "Paredão: cada célula mostra o quadro inteiro, preenchendo tudo. Bom para ver o vídeo todo em qualquer lugar da tela."; onAjudando: (t, d) => painel.ajudar(t, d); onClicado: raiz.pecas = !raiz.pecas }
                Botao { width: parent.larg; texto: "Vídeo cru"; sub: "inteiro, com fundo desfocado"; tecla: "Espaço"; ativo: raiz.cru; ajuda: "Vídeo cru: o vídeo inteiro, sem cortes, com o próprio vídeo desfocado ao fundo. Desliga as lentes."; onAjudando: (t, d) => painel.ajudar(t, d); onClicado: raiz.cru = !raiz.cru }
                Botao { width: parent.larg; texto: "Rosto auto"; sub: "lentes seguem o rosto"; tecla: "A"; ativo: raiz.autoRosto; ajuda: "Rosto auto: as lentes de rosto seguem o rosto detectado. Desligado, usam a região padrão ou a que você marcou."; onAjudando: (t, d) => painel.ajudar(t, d); onClicado: raiz.autoRosto = !raiz.autoRosto }
                Botao { width: parent.larg; texto: "Texto auto"; sub: "legenda aparece sozinha"; tecla: "T"; ativo: raiz.autoTexto; ajuda: "Texto auto: a lente de legenda/texto aparece sozinha quando há texto no quadro. Desligado, só a que você marcou."; onAjudando: (t, d) => painel.ajudar(t, d); onClicado: raiz.definirAutoTexto(!raiz.autoTexto) }
                Botao { width: parent.larg; texto: "Rótulos"; sub: "nome de cada lente"; tecla: "L"; ativo: raiz.rotulosFixos; ajuda: "Rótulos: mostra o nome de cada lente sobre ela, para saber o que cada uma enquadra."; onAjudando: (t, d) => painel.ajudar(t, d); onClicado: raiz.rotulosFixos = !raiz.rotulosFixos }
                Botao { width: parent.larg; texto: "Editar lentes"; sub: "arraste e marque"; tecla: "E"; ativo: false; ajuda: "Editar lentes: mostra o quadro cru; arraste um retângulo e aperte o número da lente para marcar ela à mão."; onAjudando: (t, d) => painel.ajudar(t, d); onClicado: { raiz.editando = true; editor.sel = Qt.rect(0, 0, 0, 0); } }
            }

            Rectangle {
                width: parent.width; height: 92; radius: 12
                color: "#171a21"; border.color: "#2e323c"
                Text {
                    anchors { fill: parent; margins: 14 }
                    verticalAlignment: Text.AlignVCenter
                    wrapMode: Text.WordWrap; elide: Text.ElideRight; maximumLineCount: 4
                    color: "#d7dbe6"; font.pixelSize: 15
                    text: painel.ajudaHover !== "" ? painel.ajudaHover : painel.ajudaPadrao
                }
            }

            Row {
                spacing: 8
                Text {
                    width: conteudo.width - fechar.width - 8
                    anchors.verticalCenter: parent.verticalCenter
                    color: "#7d8496"; font.pixelSize: 13; wrapMode: Text.WordWrap
                    text: "Teclas: 1-8 layout · Tab próximo · P perfil · M fixa o painel · Esc fecha"
                }
                Botao { id: fechar; width: 150; implicitHeight: 34; texto: "Encerrar"; onClicado: Qt.quit() }
            }
        }
    }

    Item {
        focus: true
        Keys.onPressed: (e) => {
            if (raiz.editando) {
                var r = editor.sel, k = e.key, valido = r.width > 12 && r.height > 12;
                var frac = {sx: (r.x - editor.ox) / editor.fw, sy: (r.y - editor.oy) / editor.fh, sw: r.width / editor.fw, sh: r.height / editor.fh};
                var numero = k >= Qt.Key_1 && k <= Qt.Key_9 ? k - Qt.Key_1 : -1;
                if (k === Qt.Key_Escape) { if (editor.modoVideo) editor.modoVideo = false; else raiz.editando = false; }
                else if (k === Qt.Key_E) raiz.editando = false;
                else if (k === Qt.Key_V) {
                    if (!editor.modoVideo) { editor.modoVideo = true; editor.sel = Qt.rect(0, 0, 0, 0); }
                    else if (valido) { raiz.marcar("video", frac); editor.modoVideo = false; editor.sel = Qt.rect(0, 0, 0, 0); }
                }
                else if (k === Qt.Key_X) raiz.zerarPerfil();
                else if (!editor.modoVideo && numero >= 0 && numero < raiz.slotsAtuais.length && valido) raiz.marcar(raiz.slotsAtuais[numero], frac);
                return;
            }
            if (e.key === Qt.Key_Escape) { if (painel.aberto) painel.fechar(); else Qt.quit(); return; }
            if (e.key >= Qt.Key_1 && e.key <= Qt.Key_8) raiz.irLayout(e.key - Qt.Key_1);
            else if (e.key === Qt.Key_Tab) raiz.irLayout((raiz.layoutAtual + 1) % raiz.layouts.length);
            else if (e.key === Qt.Key_M) { if (painel.fixo) painel.fechar(); else { painel.fixo = true; painel.aberto = true; } }
            else if (e.key === Qt.Key_P) raiz.trocarPerfil(raiz.ordemPerfis[(raiz.ordemPerfis.indexOf(raiz.perfil) + 1) % raiz.ordemPerfis.length]);
            else if (e.key === Qt.Key_Space) raiz.cru = !raiz.cru;
            else if (e.key === Qt.Key_Z) raiz.pecas = !raiz.pecas;
            else if (e.key === Qt.Key_L) raiz.rotulosFixos = !raiz.rotulosFixos;
            else if (e.key === Qt.Key_A) raiz.autoRosto = !raiz.autoRosto;
            else if (e.key === Qt.Key_C) { raiz.espectroFixo = !raiz.espectroFixo; raiz.fixados = []; }
            else if (e.key === Qt.Key_F) raiz.filtro = (raiz.filtro + (e.modifiers & Qt.ShiftModifier ? raiz.filtros.length - 1 : 1)) % raiz.filtros.length;
            else if (e.key === Qt.Key_T) raiz.definirAutoTexto(!raiz.autoTexto);
            else if (e.key === Qt.Key_E) { raiz.editando = true; editor.sel = Qt.rect(0, 0, 0, 0); }
            else return;
            dica.mostrar();
        }
    }
}
